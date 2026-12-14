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
            Scope.ThirdParty=>"WinGet, Microsoft Store, Chocolatey and Scoop",
            _=>run.Force ? "All Force sources, including Windows, apps, developer tools and WSL" : "All standard Reparo sources, including Windows"
        };
        return scope+(run.Force ? "\n\nForce can close matching apps after five seconds. Unsaved changes may be lost." : "")+
            (run.Reboot ? "\n\nWindows may restart automatically. Save your work now." : "\n\nReparo will not request an automatic reboot.")+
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
            foreach(string a in new[]{"upgrade","--source",source,"--include-unknown","--disable-interactivity"}) start.ArgumentList.Add(a);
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

    internal static async Task Schedule(WindowPlan plan)
    {
        var start=Worker("CatchUp.ps1",plan.Arguments(),true);
        using var process=Process.Start(start) ?? throw new InvalidOperationException("Task settings were not saved.");
        await process.WaitForExitAsync();
        if (process.ExitCode!=0 || (plan.Enabled ? WindowPlan.Read()!=plan : File.Exists(WindowPlan.ScheduleFile)))
            throw new InvalidOperationException("Could not verify the scheduled task. Check your account and Windows Task Scheduler.");
    }

    private static ProcessStartInfo Worker(string name,string[] args,bool admin)
    {
        string script=Path.Combine(AppContext.BaseDirectory,name);
        if (!File.Exists(script)) throw new FileNotFoundException("Reparo.ps1 is missing.");
        if (admin && !script.StartsWith(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles)+@"\",StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Machine-wide actions require installation in Program Files.");
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")) {
            UseShellExecute=admin,CreateNoWindow=!admin,WindowStyle=ProcessWindowStyle.Hidden,
            WorkingDirectory=AppContext.BaseDirectory
        };
        if (admin)
        {
            start.Verb="runas";
            using var current=System.Security.Principal.WindowsIdentity.GetCurrent();
            args=[..args,name=="CatchUp.ps1"?"-Owner":"-DesktopOwner",current.User!.Value];
        }
        foreach(var arg in new[]{"-NoLogo","-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File",script}.Concat(args))
            start.ArgumentList.Add(arg);
        return start;
    }

    internal static async Task<(bool Success,string Summary)> Run(Request run,Guid? trace=null)
    {
        var args=Arguments(run);
        bool admin=run.Target!=Scope.Selected;
        var start=Worker("Reparo.ps1",args,admin);
        var previous=Job.Read();
        var began=DateTime.UtcNow.AddSeconds(-2);
        using var process=Process.Start(start) ?? throw new InvalidOperationException("Worker was not started.");
        await process.WaitForExitAsync();
        DiagnosticLog.Current.Record(ActivityKind.Update,ActivityState.WorkerExited,request:run,trace:trace,exit:process.ExitCode,pid:process.Id);
        if (run.Target is Scope.Cancel or Scope.CatchUp)
        {
            var job=Job.Read();
            if (job==null || (run.Target==Scope.CatchUp && job.Id==previous?.Id))
                return (false,"Could not verify the job. Run reparo2 -CatchUpStatus in an administrator terminal.");
            return (process.ExitCode==0 && job.State!="Stopped",job.Summary);
        }
        var root=Path.Combine(admin ? Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData) : Local,"Reparo","Logs");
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
                    return (process.ExitCode==0 && files[0].Name.EndsWith("_COMPLETE.log",StringComparison.OrdinalIgnoreCase), report+"\n\n"+files[0].FullName);
                }
            }
        }
        catch(Exception) { /* Never repeat a run when its result is inaccessible. */ }
        return (false,$"Worker {process.Id} exited with code {process.ExitCode}. Result unverified. Inspect {root} before retrying.");
    }
}
