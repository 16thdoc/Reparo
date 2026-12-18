using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Principal;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace Reparo.Desktop;

internal record DesktopOffer(string State,string Installed,string Available,string Approval)
{
    internal bool CanInstall=>State=="Available";
    internal static readonly string Version=typeof(DesktopOffer).Assembly
        .GetCustomAttribute<AssemblyInformationalVersionAttribute>()!.InformationalVersion.Split('+')[0];

    // The existing updater signs off on the original version grammar. Keep
    // the wire identity separate from each release's public name.
    internal static string DisplayVersion(string value)=>value switch {
        "2.0.0-preview.22"=>"2.0.1 RC4",
        "2.0.0-preview.21"=>"2.0.1 RC4 (pilot)",
        "2.0.0-preview.20"=>"2.0.1 RC3",
        "2.0.0-preview.19"=>"2.0.1 RC2",
        "2.0.0-preview.18"=>"2.0.1 RC1",
        _=>value.Replace("-preview.", ".", StringComparison.Ordinal)
    };

    internal static DesktopOffer Parse(string text,string expected)
    {
        using var doc=JsonDocument.Parse(text);
        string Field(string key)=>doc.RootElement.GetProperty(key).GetString()??"";
        static int Number(string value)
        {
            var match=Regex.Match(value,@"\A2\.0\.0-preview\.([1-9][0-9]{0,4})\z");
            if (!match.Success || !int.TryParse(match.Groups[1].Value,out int n) || n is <4 or >65535)
                throw new InvalidDataException("Invalid desktop version.");
            return n;
        }
        if (doc.RootElement.EnumerateObject().Count()!=5) throw new InvalidDataException("Unexpected offer fields.");
        var offer=new DesktopOffer(Field("state"),Field("installed"),Field("available"),Field("approval"));
        int difference=Number(offer.Available)-Number(offer.Installed);
        if (Field("channel")!="desktop-edge" || offer.Installed!=expected ||
            offer.State!=(difference>0?"Available":difference<0?"Ahead":"Current") ||
            !Regex.IsMatch(offer.Approval,@"\A[A-F0-9]{64}\z"))
            throw new InvalidDataException("The desktop update could not be verified.");
        return offer;
    }
}

internal static class SelfUpdate
{
    private static readonly string Result=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
        "Reparo Preview Updates","desktop-action.json");
    private static ProcessStartInfo Controller(bool approve=false)
    {
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")){
            WorkingDirectory=Environment.SystemDirectory,UseShellExecute=approve,CreateNoWindow=!approve,
            RedirectStandardOutput=!approve,RedirectStandardError=!approve,WindowStyle=ProcessWindowStyle.Hidden
        };
        if (approve) start.Verb="runas";
        foreach (var arg in new[]{"-NoProfile","-NoLogo","-NonInteractive","-ExecutionPolicy","Bypass","-File",
            Path.Combine(AppContext.BaseDirectory,"Update-ReparoPreview.ps1"),"-Mode",approve?"Desktop":"Inspect"})
            start.ArgumentList.Add(arg);
        return start;
    }

    internal static async Task<DesktopOffer> Inspect()
    {
        using var check=Process.Start(Controller())??throw new IOException("The update check could not start.");
        var output=check.StandardOutput.ReadToEndAsync();
        var error=check.StandardError.ReadToEndAsync();
        using var timeout=new CancellationTokenSource(TimeSpan.FromSeconds(80));
        try { await check.WaitForExitAsync(timeout.Token); }
        catch(OperationCanceledException)
        {
            if (!check.HasExited) check.Kill(); // Only the read-only metadata probe.
            throw new IOException("The update check timed out.");
        }
        await error;
        if (check.ExitCode!=0) throw new IOException("Couldn’t verify both update sources. Check your connection and try again.");
        return DesktopOffer.Parse(await output,DesktopOffer.Version);
    }

    internal static string? Match(string json,string ticket,int pid)
    {
        using var doc=JsonDocument.Parse(json);
        var r=doc.RootElement;
        if (r.GetProperty("ticket").GetString()!=ticket || r.GetProperty("pid").GetInt32()!=pid) return null;
        return r.GetProperty("state").GetString() switch {
            "Ready"=>"Ready",
            "Deferred"=>throw new IOException("Reparo is in use. Let maintenance finish and close other sessions first."),
            _=>throw new IOException("The update could not be verified. Check the offer again before retrying.")
        };
    }

    internal static string History(string json)
    {
        using var doc=JsonDocument.Parse(json);
        var r=doc.RootElement;
        string status=r.GetProperty("state").GetString() switch {
            "Updated"=>"Installed and verified.",
            "RestartPending"=>"Installed and verified. Restart pending.",
            "Current"=>"Already current.",
            "Deferred"=>"Deferred. Finish maintenance and close other sessions.",
            "Ready"=>"Handoff requested. Completion unconfirmed.",
            "Failed"=>"Couldn’t verify completion. Check the installed version before retrying.",
            _=>throw new InvalidDataException("Unknown desktop state.")
        };
        var date=r.GetProperty("checkedUtc").GetDateTimeOffset().ToLocalTime();
        return $"Reparo update · {date:g}    {status}";
    }

    internal static string? LastAttempt()
    {
        if (!File.Exists(Result)) return null;
        try {
            using var stream=new FileStream(Result,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);
            if (stream.Length>4096) throw new InvalidDataException();
            using var reader=new StreamReader(stream);
            return History(reader.ReadToEnd());
        } catch { return "The last desktop update result could not be read."; }
    }

    internal static async Task<bool> Apply(DesktopOffer offer,Func<bool> approveOnce)
    {
        if (!offer.CanInstall) throw new InvalidOperationException("No newer desktop build is available.");
        var ticket=Guid.NewGuid().ToString("N");
        using var release=new EventWaitHandle(false,EventResetMode.AutoReset,
            @"Local\ReparoDesktopRelease-"+ticket,out bool created);
        if (!created) throw new IOException("Duplicate update request.");
        string reply=await Engine.Service("-DesktopUpdate",offer.Approval,ticket);
        int pid;
        if (reply=="UNAVAILABLE")
        {
            if (!approveOnce()) return false;
            using var user=WindowsIdentity.GetCurrent();
            var start=Controller(true);
            foreach (string arg in new[]{"-Approval",offer.Approval,"-Ticket",ticket,"-Owner",user.User!.Value})
                start.ArgumentList.Add(arg);
            try
            {
                using var updater=Process.Start(start)??throw new IOException("Updater did not start.");
                pid=updater.Id;
            }
            catch(System.ComponentModel.Win32Exception e) when(e.NativeErrorCode==1223) {return false;}
        }
        else
        {
            if (reply=="BUSY") throw new IOException("Maintenance is already running.");
            var match=Regex.Match(reply,@"\ASTARTED ([1-9][0-9]{0,9})\z");
            if (!match.Success || !int.TryParse(match.Groups[1].Value,out pid))
                throw new IOException("The service did not confirm the request. Check History before retrying.");
        }
        // Do not close on a launch acknowledgement, a previous ticket or a timeout.
        var clock=Stopwatch.StartNew();
        while (clock.Elapsed<TimeSpan.FromMinutes(7))
        {
            await Task.Delay(350);
            if (File.Exists(Result))
            {
                using var stream=new FileStream(Result,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);
                if (stream.Length>4096) throw new InvalidDataException("Invalid update receipt.");
                using var reader=new StreamReader(stream);
                if (Match(await reader.ReadToEndAsync(),ticket,pid)=="Ready")
                {
                    if (Job.Read()?.Active==true) throw new IOException("Finish Catch Up before updating Reparo.");
                    if (!release.Set()) throw new IOException("Could not acknowledge the update.");
                    return true;
                }
            }
            try { using var worker=Process.GetProcessById(pid); if (worker.HasExited) break; }
            catch (ArgumentException) { break; }
            catch (System.ComponentModel.Win32Exception) { /* Higher integrity. Wait for the protected receipt. */ }
        }
        throw new IOException("The updater didn't confirm readiness. Reparo will stay open. Check History before retrying.");
    }
}
