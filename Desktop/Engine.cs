using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Reparo.Desktop;

internal static class Engine
{
    private static readonly Regex Id = new(@"\A(winget|msstore):[A-Za-z0-9][A-Za-z0-9._+-]{0,159}\z",RegexOptions.CultureInvariant);
    private static readonly Regex Row = new(@"^(?<name>.+)\s+(?<id>(?=[\w+.-]*[A-Za-z])[\w+-]+(?:\.[\w+-]+)+|[A-Z0-9]{12})\s+(?<old>(?:[<>]=?\s+)?\S+)\s+(?<new>\S+)(?:\s+(?<source>winget|msstore))?\s*$",
        RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(200));
    private static readonly string Local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    internal static string[] Arguments(Request run)
    {
        if (run.Limit is <1 or >10) throw new ArgumentException("Invalid restart limit.");
        if (run.Reboot && run.Target!=Scope.CatchUp && (!run.Force || run.Target!=Scope.All)) throw new ArgumentException("Allow reboot requires a force-all request.");
        if (run.Target!=Scope.Selected && run.Apps!=null) throw new ArgumentException("Bad selection.");
        var args = new List<string>();
        switch (run.Target)
        {
            case Scope.Cancel when !run.Force: return ["-CancelCatchUp"];
            case Scope.CatchUp: args.Add("-CatchUp"); break;
            case Scope.Selected:
                if (run.Apps is not {Length:>0} || run.Apps.Any(a=>!Id.IsMatch(a))) throw new ArgumentException("Select exact app IDs first.");
                string targets = string.Join(',',run.Apps.Distinct(StringComparer.OrdinalIgnoreCase));
                if (targets.Length>16000) throw new ArgumentException("Select fewer apps at a time.");
                args.Add("-App");
                args.Add(targets);
                break;
            case Scope.Windows when !run.Force: args.Add("-WindowsUpdate"); break;
            case Scope.ThirdParty: args.Add("-ThirdParty"); break;
            case Scope.All: if (!run.Force) args.Add("-Update"); break;
            default: throw new ArgumentException("Invalid scope.");
        }
        if (run.Force) args.Add("-Force");
        if (run.Reboot) args.Add("-AllowReboot");
        if (run.Target==Scope.CatchUp && run.Reboot) args.AddRange(["-MaxReboots",run.Limit.ToString()]);
        return args.ToArray();
    }

    internal static string Describe(Request run)
    {
        _ = Arguments(run);
        var scope = run.Target switch {
            Scope.CatchUp=>"Repeat full Windows and app updates until no further work is reported. Stop on failure or stalled progress."+
                (run.Reboot?$" Up to {run.Limit} restarts. Sign back in after each one.":" Sign back in after each manual restart to resume."),
            Scope.Selected=>string.Join("\n",run.Apps!.Take(10))+(run.Apps!.Length>10 ? $"\n… and {run.Apps.Length-10} more selected apps" : ""),
            Scope.Windows=>"Windows updates only",
            Scope.ThirdParty=>"Check third-party apps for this account",
            _=>"Check all selected sources for this account"
        };
        return scope+(run.Force ? "\n\nForce can close matching apps after five seconds. Unsaved changes may be lost." : "")+
            "\n\nReparo will skip and report work that needs administrator approval or has no verified prompt-free installer."+
            (run.Reboot ? " Restart permission only applies in an administrator run." : "")+
            "\n\nContinue?";
    }

    // Textual WinGet output can be localized, truncated or incomplete. Never turn
    // an unreadable result into a clean machine or an executable package ID.
    internal static (Package[] Apps, bool Partial) Parse(string text,string source,int exit)
    {
        if (source!="winget" && source!="msstore") throw new ArgumentException("Invalid source");
        var rows = new List<Package>();
        bool partial = exit!=0;
        bool explicitOnly=false;
        var total=Regex.Match(text,@"(?im)^\s*(\d+)\s+upgrades?\s+available");
        foreach (string line in text.Split('\n'))
        {
            if (line.Length>2048) { partial=true; continue; }
            if (line.Contains("require explicit targeting",StringComparison.OrdinalIgnoreCase) ||
                Regex.IsMatch(line,@"(?i)^\s*\d+\s+upgrades?\s+available\.?\s*$"))
            { explicitOnly=true; continue; }
            var match=Row.Match(line.Trim());
            if (!match.Success) continue;
            string value(string key)=>match.Groups[key].Value.Trim();
            var row = new Package(value("name"),value("id"),source,value("old"),value("new")) { ExplicitOnly=explicitOnly };
            if ((value("source")!="" && value("source")!=source) || !Id.IsMatch(row.Key) ||
                line.Contains('…') || row.Id.Contains("..",StringComparison.Ordinal))
            { partial=true; continue; }
            rows.Add(row);
        }
        var unique=rows.GroupBy(a=>a.Key,StringComparer.OrdinalIgnoreCase).Where(g=>g.Count()==1).Select(g=>g.First()).ToArray();
        if (rows.Count!=unique.Length || (total.Success && total.Groups[1].Value!=unique.Length.ToString())) partial=true;
        if (!total.Success && !Regex.IsMatch(text,@"(?i)no (available upgrade|applicable upgrade|installed package|packages) found")) partial=true;
        return (unique,partial);
    }

    private static async Task<(Package[] Apps,bool Partial)> ScanSource(string source)
    {
        try
        {
            var start = new ProcessStartInfo(Path.Combine(Local,@"Microsoft\WindowsApps\winget.exe")) {
                CreateNoWindow=true,UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,
                StandardOutputEncoding=Encoding.UTF8
            };
            foreach(string a in new[]{"upgrade","--source",source,"--include-unknown","--disable-interactivity","--authentication-mode","silent"}) start.ArgumentList.Add(a);
            using var process = Process.Start(start)!;
            var read=process.StandardOutput.ReadToEndAsync();
            var error=process.StandardError.ReadToEndAsync();
            try
            {
                await Task.WhenAll(process.WaitForExitAsync(),read,error).WaitAsync(TimeSpan.FromSeconds(90));
            }
            catch(TimeoutException)
            {
                // Only our own read-only discovery process is eligible for cancellation.
                if (!process.HasExited) process.Kill();
                return ([],true);
            }
            var result=Parse(await read,source,process.ExitCode);
            return (result.Apps,result.Partial || !string.IsNullOrWhiteSpace(await error));
        }
        catch (Exception) { return ([],true); }
    }

    private static bool? Restart()
    {
        try
        {
            using var servicing=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending");
            using var update=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired");
            return servicing!=null || update!=null;
        }
        catch (Exception) { return null; }
    }

    // Reuse any outstanding WUA read after a timeout. Never create a queue of searches.
    private static Task<int?>? search;
    private static int? CachedWindows()
    {
        try
        {
            dynamic session=Activator.CreateInstance(Type.GetTypeFromProgID("Microsoft.Update.Session",true)!)!;
            dynamic finder=session.CreateUpdateSearcher();
            finder.Online=false;
            dynamic result=finder.Search("IsInstalled=0 and IsHidden=0");
            if ((int)result.ResultCode!=2) return null;
            return (int)result.Updates.Count;
        }
        catch(Exception) { return null; }
    }

    internal static async Task<Scan> Discover()
    {
        var issues=new List<string>();
        if (search==null || search.IsCompleted) search=Task.Run(CachedWindows);
        var packages=await ScanSource("winget");
        var store=await ScanSource("msstore");
        int? windows=null;
        try { windows=await search.WaitAsync(TimeSpan.FromSeconds(30)); } catch(TimeoutException) { }
        bool? reboot=Restart();
        if (packages.Partial) issues.Add("WinGet check incomplete.");
        if (store.Partial) issues.Add("Store check incomplete.");
        if (windows==null) issues.Add("Windows cache unavailable.");
        if (reboot==null) issues.Add("Restart status unknown.");
        return new Scan(packages.Apps.Concat(store.Apps).OrderBy(p=>p.Name).ToArray(),windows,reboot,issues.ToArray(),DateTime.Now);
    }

    // The tray is always a standard process. Do not request elevation, register
    // an on-demand privileged launcher, or change the caller's Windows policy.
    internal static string? AdminAction(Request request)
    {
        var args=Arguments(request);
        if (request.Target is not (Scope.Windows or Scope.CatchUp or Scope.Cancel)) return null;
        string name=request.Target switch { Scope.Windows=>"Windows Update", Scope.Cancel=>"Cancel Catch Up", _=>"Catch Up" };
        return $"Skipped {name}. Administrator approval is required. No UAC prompt was opened.\n\n"+
            (request.Target==Scope.Cancel ? "The existing job is still active.\n\n" : "")+
            "Run this in an administrator terminal for your signed-in account.\n\nreparo2 "+string.Join(" ",args)+
            (request.Force ? "\n\nForce can close apps with unsaved work." : "")+
            (request.Reboot ? $"\n\nThis allows up to {request.Limit} automatic restarts." : "");
    }

    internal static string ScheduleCommand(WindowPlan plan)
    {
        using var current=System.Security.Principal.WindowsIdentity.GetCurrent();
        return "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "+
            "\"$env:ProgramFiles\\Reparo Desktop Preview\\CatchUp.ps1\" "+string.Join(" ",plan.Arguments())+" -Owner "+current.User!.Value;
    }

    internal static bool ScheduleMatches(WindowPlan plan)=>plan.Enabled
        ? WindowPlan.Read()==plan : !File.Exists(WindowPlan.ScheduleFile);

    internal static ProcessStartInfo Worker(Request request)
    {
        if (AdminAction(request)!=null) throw new InvalidOperationException("Administrator action skipped.");
        string script=Path.Combine(AppContext.BaseDirectory,"Reparo.ps1");
        if (!File.Exists(script)) throw new FileNotFoundException("Reparo.ps1 is missing.");
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")) {
            UseShellExecute=false,CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden,
            WorkingDirectory=AppContext.BaseDirectory
        };
        foreach(var arg in new[]{"-NoLogo","-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File",script}.Concat(Arguments(request with { Reboot=false })))
            start.ArgumentList.Add(arg);
        return start;
    }

    internal static async Task<(bool Success,string Summary)> Run(Request run,Guid? trace=null)
    {
        if (AdminAction(run) is string reason) return (false,reason);
        var start=Worker(run);
        var began=DateTime.UtcNow.AddSeconds(-2);
        using var process=Process.Start(start) ?? throw new InvalidOperationException("Worker was not started.");
        await process.WaitForExitAsync();
        DiagnosticLog.Current.Record(ActivityKind.Update,ActivityState.WorkerExited,request:run,trace:trace,exit:process.ExitCode,pid:process.Id);
        var root=Path.Combine(Local,"Reparo","Logs");
        try
        {
            var files=new DirectoryInfo(root).GetFiles($"reparo_*_{process.Id}_*.log")
                .Where(f=>f.LastWriteTimeUtc>=began && !f.Name.EndsWith("_RUNNING.log",StringComparison.OrdinalIgnoreCase)).ToArray();
            if (files.Length==1)
            {
                var lines=File.ReadLines(files[0].FullName).SkipWhile(s=>!s.Contains("Pending reboot  |",StringComparison.Ordinal)).TakeWhile(s=>!s.Contains("REPARO-REPAIR-HANDOFF/1")).ToArray();
                if (lines.Length!=0)
                {
                    var report=string.Join(Environment.NewLine,lines.Select(s=>Regex.Replace(s,@"^\[[^\]]+\]\s?","")));
                    bool needsReview=report.Contains("administrator privileges required",StringComparison.OrdinalIgnoreCase)
                        || report.Contains("prompt-free",StringComparison.OrdinalIgnoreCase);
                    if (run.Reboot) report+="\n\nSkipped automatic restart. Administrator privileges required.";
                    return (!needsReview && !run.Reboot && process.ExitCode==0 && files[0].Name.EndsWith("_COMPLETE.log",StringComparison.OrdinalIgnoreCase), report+"\n\n"+files[0].FullName);
                }
            }
        }
        catch(Exception) { /* Never repeat a run when its result is inaccessible. */ }
        return (false,$"Worker {process.Id} exited with code {process.ExitCode}. Result unverified. Inspect {root} before retrying.");
    }
}
