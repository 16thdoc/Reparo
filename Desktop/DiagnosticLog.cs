using System;
using System.Diagnostics;
using System.IO;
using System.Text.Json;

namespace Reparo.Desktop;

// Local-only desktop timeline. Deliberately no message, path, argument,
// package, window-title or exception-text field. Never used as updater input.
internal enum ActivityKind { Scan, Update, CatchUp, DesktopCheck, DesktopInstall }
internal enum ActivityState { Started, Finished, Partial, WorkerExited, Failed, Skipped, Cancelled, Running, Waiting, Countdown, Restarting, Stopped, HandedOff }
internal sealed class DiagnosticLog(string folder)
{
    private readonly object gate=new();
    internal static readonly DiagnosticLog Current=new(Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Reparo","Desktop"));
    internal const int MaxBytes=512*1024;
    internal void Record(ActivityKind kind,ActivityState state,Stopwatch? clock=null,
        Scan? scan=null,Request? request=null,Exception? error=null,Job? job=null,Guid? trace=null,int? exit=null,int? pid=null)
    {
        try
        {
            var line=JsonSerializer.Serialize(new {
                at=DateTimeOffset.UtcNow, trace, kind=kind.ToString(), state=state.ToString(),
                durationMs=clock?.ElapsedMilliseconds, apps=scan?.Eligible, windows=scan?.Windows,
                pendingRestart=scan?.Reboot, issues=scan?.Issues.Length, scope=request?.Target.ToString(),
                force=request?.Force, restart=request?.Reboot, selection=request?.Apps?.Length,
                pass=job?.Passes, restarts=job?.Restarts, hresult=error?.HResult, exit, pid
            });
            lock(gate)
            {
                Directory.CreateDirectory(folder);
                string file=Path.Combine(folder,"diagnostics.jsonl");
                if (File.Exists(file) && new FileInfo(file).Length+line.Length+1>MaxBytes)
                    File.Move(file,Path.Combine(folder,"diagnostics.previous.jsonl"),true);
                File.AppendAllText(file,line+"\n");
            }
        }
        catch(Exception) { /* A locked or full log must not block an update. */ }
    }
}
