using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Text.Json;
using System.Threading.Tasks;

namespace Reparo.Desktop;

internal static class Engine
{
    private static readonly Regex Id = new(@"\A(?:(?:winget|msstore):[A-Za-z0-9][A-Za-z0-9._+-]{0,159}|scoop:beszel-agent)\z",RegexOptions.CultureInvariant);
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
            case Scope.Windows: args.Add("-WindowsUpdate"); break;
            case Scope.ThirdParty: args.Add("-ThirdParty"); break;
            case Scope.All: if (!run.Force) args.Add("-Update"); break;
            default: throw new ArgumentException("Invalid scope.");
        }
        if (run.Force) args.Add("-Force");
        if (run.Reboot) args.Add("-AllowReboot");
        if (run.Target==Scope.CatchUp && run.Reboot) args.AddRange(["-MaxReboots",run.Limit.ToString()]);
        return args.ToArray();
    }

    internal static string? RestartQuestion(Request run)
    {
        _ = Arguments(run);
        if (!run.Reboot) return null;
        return run.Target==Scope.CatchUp
            ? $"Catch Up can restart Windows up to {run.Limit} times. Save your work before continuing.\n\nAllow automatic restarts for this run?"
            : "Force all can close apps and restart Windows. Save your work before continuing.\n\nAllow an automatic restart for this run?";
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
        if (run.Force && run.Target is Scope.All or Scope.Windows or Scope.CatchUp)
            scope+="\n\nOn WSUS clients, Force goes directly to public Windows Update for this pass. Windows policy still applies.";
        if (run.Target==Scope.Windows)
            return scope+"\n\nNo app updates or automatic restarts.";
        if (run.Apps?.Any(a=>a.Equals("winget:henrygd.beszel-agent",StringComparison.OrdinalIgnoreCase) ||
            a=="scoop:beszel-agent")==true)
            scope+="\n\nBeszel monitoring will pause briefly while the agent service restarts.";
        if (run.Apps?.Contains("winget:Microsoft.PowerShell",StringComparer.OrdinalIgnoreCase)==true)
            scope+="\n\nPowerShell installs side by side. Open shells keep their current version.";
        bool parsec=run.Apps?.Contains("winget:Parsec.Parsec",StringComparer.OrdinalIgnoreCase)==true;
        if (run.Force && (parsec || run.Target is Scope.All or Scope.ThirdParty or Scope.CatchUp))
            scope+="\n\nIf Parsec is closed, Force can update its program files and reopen it without closing a remote session. Running clients are skipped.";
        else if (parsec)
            scope+="\n\nReparo will check Parsec's running version and drivers. Close Parsec and choose Force to update it.";
        return scope+(run.Force && (!parsec || run.Apps!.Length>1) ? "\n\nForce can close matching apps after five seconds. Unsaved changes may be lost." : "")+
            (run.Reboot ? "\n\nReparo will ask before allowing automatic restarts." : "");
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

    // The preserved MSI still advertises the Store migration. Only suppress
    // that row when the verified machine selection covers the exact offer.
    internal static bool CoveredShell(Package p, Version? active)
    {
        return active!=null && p.Key.Equals("winget:Microsoft.PowerShell",StringComparison.OrdinalIgnoreCase) &&
            Version.TryParse(p.Available,out var v) && v.Major==7 && v.Build>=0 && v.Revision<=0 &&
            active>=new Version(v.Major,v.Minor,v.Build);
    }

    internal static bool ShellSelected(string? machinePath,string directory,string cli)
    {
        var parts=machinePath?.Split(';');
        if (parts==null || parts.Length==0) return false;
        if (parts[0].TrimEnd('\\').Equals(directory,StringComparison.OrdinalIgnoreCase)) return true;
        // Match the engine's only exception for an MSI-prepended Reparo CLI.
        if (parts.Length<2 || !parts[0].TrimEnd('\\').Equals(cli,StringComparison.OrdinalIgnoreCase) ||
            !parts[1].TrimEnd('\\').Equals(directory,StringComparison.OrdinalIgnoreCase)) return false;
        var bin=new DirectoryInfo(cli);
        return bin.Exists && !bin.Attributes.HasFlag(FileAttributes.ReparsePoint) &&
            !bin.EnumerateFileSystemInfos().Any(f=>Path.GetFileNameWithoutExtension(f.Name)
                .Equals("pwsh",StringComparison.OrdinalIgnoreCase));
    }

    private static Version? ManagedShell()
    {
        try {
            string root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),@"PowerShell\Reparo");
            string record=Path.Combine(root,"current.json");
            if (!File.Exists(record)) return null;
            byte[] data=File.ReadAllBytes(record);
            using var doc=JsonDocument.Parse(data);
            var item=doc.RootElement;
            string? arch=item.GetProperty("Architecture").GetString();
            if (item.GetProperty("schema").GetString()!="reparo-powershell/1" || arch is not ("x64" or "arm64") ||
                !Version.TryParse(item.GetProperty("Version").GetString(),out var v) || v.Major!=7 || v.Build<0 || v.Revision!=-1) return null;
            string dir=Path.Combine(root,$"{v}-{arch}");
            string exe=Path.Combine(dir,"pwsh.exe");
            string cli=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),@"Reparo\bin");
            if (!ShellSelected(Environment.GetEnvironmentVariable("Path",EnvironmentVariableTarget.Machine),dir,cli) ||
                !data.SequenceEqual(File.ReadAllBytes(Path.Combine(dir,"reparo-package.json"))) ||
                new[]{root,record,dir,exe}.Any(f=>File.GetAttributes(f).HasFlag(FileAttributes.ReparsePoint))) return null;
            string product=FileVersionInfo.GetVersionInfo(exe).ProductVersion??"";
            return Regex.IsMatch(product,@"\A"+Regex.Escape(v.ToString())+@"(?:\.0)?(?:\s|\+|\z)") ? v : null;
        } catch(Exception e) when(e is IOException or UnauthorizedAccessException or JsonException or KeyNotFoundException or InvalidOperationException) { return null; }
    }

    internal static bool HealthDue(bool share,string? previous,string? noDiagnostics,string? noRegistry,string? noReports)
        => share && previous!=DesktopOffer.Version && noDiagnostics!="1" && noRegistry!="1" && noReports!="1";

    // One bounded check when this user starts an installed build. A health
    // observation never schedules maintenance or submits installer output.
    internal static async Task ReportBuild(bool share)
    {
        try {
            string location=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"Reparo");
            if(!string.Equals(Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory),location,StringComparison.OrdinalIgnoreCase)) return;
            using var user=System.Security.Principal.WindowsIdentity.GetCurrent();
            if (user.IsSystem || new System.Security.Principal.WindowsPrincipal(user).IsInRole(
                System.Security.Principal.WindowsBuiltInRole.Administrator)) return;
            using var key=Registry.CurrentUser.CreateSubKey(Preferences.Key);
            if(!HealthDue(share,key.GetValue("HealthAttempt") as string,
                Environment.GetEnvironmentVariable("REPARO_DIAGNOSTICS_DISABLE"),
                Environment.GetEnvironmentVariable("REPARO_REGISTRY_DISABLE"),
                Environment.GetEnvironmentVariable("REPARO_REPORT_SKIP"))) return;
            var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")) {
                UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=Environment.SystemDirectory
            };
            foreach(string a in new[]{"-NoLogo","-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File",
                Path.Combine(location,"Reparo.ps1"),"-ReportDiagnostics"}) start.ArgumentList.Add(a);
            using var child=Process.Start(start);
            if(child==null) return;
            await child.WaitForExitAsync();
            if(child.ExitCode==0) key.SetValue("HealthAttempt",DesktopOffer.Version);
        } catch(Exception e) when(e is IOException or UnauthorizedAccessException or InvalidOperationException or
                                  System.ComponentModel.Win32Exception or System.Security.SecurityException) {
            // Reporting is best effort. Lack of delivery never blocks startup.
        }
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
        var scoop=Environment.GetEnvironmentVariable("SCOOP")??Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),"scoop");
        var apps=await Task.Run(()=>{
            var runtime=ManagedShell();
            return PatchHistory.Annotate([..packages.Apps.Where(p=>!CoveredShell(p,runtime)),..store.Apps],PatchHistory.Logs(),scoop);
        });
        return new Scan(apps,windows,reboot,issues.ToArray(),DateTime.Now);
    }

    // Standard-only fallback after the service is unavailable. No automatic
    // approval request or second attempt after an uncertain result.
    internal static string? AdminAction(Request request)
    {
        var args=Arguments(request);
        if (request.Target is not (Scope.Windows or Scope.CatchUp or Scope.Cancel)) return null;
        string name=request.Target switch { Scope.Windows=>"Windows Update", Scope.Cancel=>"Cancel Catch Up", _=>"Catch Up" };
        return $"Skipped {name}. Administrator approval is required. No UAC prompt was opened.\n\n"+
            (request.Target==Scope.Cancel ? "The existing job is still active.\n\n" : "")+
            "Run this in an administrator terminal for your signed-in account.\n\nreparo "+string.Join(" ",args)+
            (request.Force && request.Target!=Scope.Windows ? "\n\nForce can close apps with unsaved work." : "")+
            (request.Reboot ? $"\n\nThis allows up to {request.Limit} automatic restarts." : "");
    }

    internal static string ScheduleCommand(WindowPlan plan)
    {
        using var current=System.Security.Principal.WindowsIdentity.GetCurrent();
        return "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "+
            "\"$env:ProgramFiles\\Reparo\\CatchUp.ps1\" "+string.Join(" ",plan.Arguments())+" -Owner "+current.User!.Value;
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
            WorkingDirectory=Environment.SystemDirectory
        };
        foreach(var arg in new[]{"-NoLogo","-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File",script}.Concat(Arguments(request with { Reboot=false })))
            start.ArgumentList.Add(arg);
        return start;
    }

    private static readonly string Broker=Path.Combine(AppContext.BaseDirectory,"Reparo.Maintenance.exe");
    internal static async Task<string> Service(params string[] args)
    {
        if (!File.Exists(Broker)) return "UNAVAILABLE";
        var start=new ProcessStartInfo(Broker) {
            WorkingDirectory=Environment.SystemDirectory,UseShellExecute=false,CreateNoWindow=true,
            RedirectStandardOutput=true
        };
        start.ArgumentList.Add(args.Length==0?"--ping":"--request");
        foreach(string arg in args) start.ArgumentList.Add(arg);
        using var p=Process.Start(start) ?? throw new InvalidOperationException("Could not contact maintenance.");
        var text=p.StandardOutput.ReadToEndAsync();
        await p.WaitForExitAsync();
        return (await text).Trim();
    }

    internal static (int Pid,int Exit) Receipt(string message)
    {
        var result=Regex.Match(message,@"\ARESULT ([1-9][0-9]{0,9}) (-?[0-9]{1,10})\z");
        if (!result.Success || !int.TryParse(result.Groups[1].Value,out int pid) || !int.TryParse(result.Groups[2].Value,out int exit))
            throw new InvalidOperationException(message switch {
                "BUSY"=>"Maintenance is already running. Check the current results.",
                "REJECTED"=>"The maintenance service rejected this request.",
                _=>"Maintenance could not be confirmed. Review the logs before retrying."
            });
        return (pid,exit);
    }

    internal static async Task<bool> Schedule(WindowPlan plan)
    {
        var reply=await Service(plan.Arguments());
        if (reply=="UNAVAILABLE") return false;
        if (Receipt(reply).Exit!=0 || !ScheduleMatches(plan))
            throw new InvalidOperationException("Schedule change could not be verified. Review the schedule before retrying.");
        return true;
    }

    // This path is offered only after a manual confirmation and an unavailable
    // service. A refused or ambiguous request never falls through to another run.
    private static ProcessStartInfo Once(Request request)
    {
        using var user=System.Security.Principal.WindowsIdentity.GetCurrent();
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")) {
            UseShellExecute=true,Verb="runas",WindowStyle=ProcessWindowStyle.Hidden,WorkingDirectory=Environment.SystemDirectory
        };
        foreach(string arg in new[]{"-NoLogo","-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File",
            Path.Combine(AppContext.BaseDirectory,"Reparo.ps1"),"-DesktopOwner",user.User!.Value}.Concat(Arguments(request)))
            start.ArgumentList.Add(arg);
        return start;
    }

    internal static ActivityState ClassifyUpdate(RunDetails? details,bool selected,bool restartSkipped,bool complete)
    {
        if(!complete || details is null || details.Status==ActivityState.Failed) return ActivityState.Failed;
        if(restartSkipped || (selected && details.Rows.Any(row=>row.Group=="Skipped"))) return ActivityState.Partial;
        return details.Status;
    }

    internal static async Task<(bool Success,string Summary,string? File,ActivityState Status)> Run(Request run,Guid? trace=null,Func<bool>? offerOnce=null)
    {
        var began=DateTime.UtcNow.AddSeconds(-2);
        bool elevated=true;
        int pid,code;
        var reply=await Service(Arguments(run));
        if (reply=="UNAVAILABLE")
        {
            elevated=offerOnce?.Invoke()==true;
            if (!elevated && AdminAction(run) is string reason) return (false,reason,null,ActivityState.Skipped);
            var start=elevated?Once(run):Worker(run);
            if (!elevated) start.Environment["REPARO_USER_ONLY"]="1";
            try
            {
                using var process=Process.Start(start) ?? throw new InvalidOperationException("Worker was not started.");
                await process.WaitForExitAsync();
                pid=process.Id;code=process.ExitCode;
            }
            catch(System.ComponentModel.Win32Exception ex) when(ex.NativeErrorCode==1223)
            { return (false,"Approval cancelled. No update started.",null,ActivityState.Cancelled); }
        }
        else (pid,code)=Receipt(reply);
        DiagnosticLog.Current.Record(ActivityKind.Update,ActivityState.WorkerExited,request:run,trace:trace,exit:code,pid:pid);
        if (run.Target is Scope.CatchUp or Scope.Cancel)
        {
            var job=Job.Read();
            var description=job?.Summary??"No active Catch Up job.";
            if (run.Target==Scope.Cancel && code==0 && job?.Active==true)
                description="Cancellation requested. The current pass can finish.\n"+description;
            bool ok=code==0 && (run.Target==Scope.Cancel || (job!=null && job.State!="Stopped"));
            return (ok,description,null,ok?ActivityState.Finished:ActivityState.Failed);
        }
        var root=Path.Combine(elevated?Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData):Local,"Reparo","Logs");
        try
        {
            var files=new DirectoryInfo(root).GetFiles($"reparo_*_{pid}_*.log")
                .Where(f=>f.LastWriteTimeUtc>=began && !f.Name.EndsWith("_RUNNING.log",StringComparison.OrdinalIgnoreCase)).ToArray();
            if (files.Length==1)
            {
                var report=Journal.Report(files[0].FullName);
                var details=RunDetails.Read(files[0].FullName);
                var state=ClassifyUpdate(details,run.Target==Scope.Selected,run.Reboot && !elevated,
                    code==0 && files[0].Name.EndsWith("_COMPLETE.log",StringComparison.OrdinalIgnoreCase)
                    && report!="No final report in this log.");
                if (run.Reboot && !elevated) report+="\n\nSkipped automatic restart. Administrator privileges required.";
                return (state==ActivityState.Finished,Journal.WithTrace(files[0].FullName,report),files[0].FullName,state);
            }
        }
        catch(Exception) { /* Never repeat a run when its result is inaccessible. */ }
        return (false,$"Worker {pid} exited with code {code}. Result unverified. Inspect {root} before retrying.",null,ActivityState.Failed);
    }
}
