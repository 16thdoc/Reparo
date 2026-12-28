using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using Forms=System.Windows.Forms;

namespace Reparo.Desktop;

internal sealed partial class Host
{
    private OncePlan? nextPlan;
    private string timingHint="";
    private bool managingPlan,counting,cancelPower;
    private Finish pendingAction;
    private void CancelPower()
    {
        cancelPower=true;
        DisplayTiming("Power action cancelled.");
    }
    private readonly Forms.ToolStripMenuItem nextMenu=new("Scheduled update");
    private readonly Forms.ToolStripMenuItem stopPower=new("Cancel power action");

    private bool InUse=>updating || checking || leaving || activity!=null || window.CatchUpActive;
    private bool DialogOpen=>optionsOpen || window.OwnedWindows.Count>0;
    private void ConfigureTiming()
    {
        var popup=new ContextMenu {PlacementTarget=window.PlanButton};
        int index=5;
        void Add(string title,Action click,string? tip=null)
        {
            var item=new MenuItem {Header=title,ToolTip=tip};
            item.Click+=(_,_)=>click();
            popup.Items.Add(item);
            menu.Items.Insert(index++,new Forms.ToolStripMenuItem(title,null,(_,_)=>click()){ToolTipText=tip});
        }
        void StartAll(Finish after)
        {
            if(InUse || managingPlan){Open();window.Status.Text="Finish the current operation first.";return;}
            _=Update(new(Scope.All,window.Force.IsChecked==true),after);
        }
        if(OncePlan.Workstation)
        {
            Add("Update and restart",()=>StartAll(Finish.Restart),LockWarning);
            Add("Update and shut down",()=>StartAll(Finish.Shutdown),LockWarning);
        }
        Add("Schedule an update…",()=>_=EditPlan());
        menu.Items.Insert(index++,nextMenu);
        nextMenu.DropDownItems.Add("Run now",null,(_,_)=>_=RunPlan(true));
        nextMenu.DropDownItems.Add("Edit…",null,(_,_)=>_=EditPlan());
        nextMenu.DropDownItems.Add("Postpone 15 minutes",null,(_,_)=>_=EditPlan(true));
        nextMenu.DropDownItems.Add("Cancel scheduled update",null,(_,_)=>_=CancelPlan());
        menu.Items.Insert(index,stopPower);
        stopPower.Click+=(_,_)=>CancelPower();
        window.PlanButton.Click+=(_,_)=>popup.IsOpen=true;
        window.StartNext.Click+=(_,_)=>_=RunPlan(true);
        window.DelayNext.Click+=(_,_)=>_=EditPlan(true);
        window.EditNext.Click+=(_,_)=>_=EditPlan();
        window.CancelNext.Click+=(_,_)=>_=CancelPlan();
    }

    internal const string LockWarning="Save work before locking. Reparo may close your apps and discard unsaved changes.";
    private void DisplayTiming(string countdown="")
    {
        var before=timingHint;
        bool power=pendingAction!=Finish.None;
        timingHint=power && cancelPower?"Power action cancelled.":counting?countdown:power?
            $"After updates  ·  {OncePlan.Label(pendingAction)}":nextPlan is {} p?
            $"{p.Run.Target} {(p.Run.Force?"· Force ":"")}· {p.Remaining(DateTimeOffset.UtcNow)}":"";
        window.NextPanel.Visibility=timingHint.Length==0?Visibility.Collapsed:Visibility.Visible;
        window.NextText.Text=timingHint;
        window.NextText.ToolTip=pendingAction is Finish.Restart or Finish.Shutdown?LockWarning:null;
        window.PlanActions.Visibility=power?Visibility.Collapsed:Visibility.Visible;
        window.CancelNext.Content=power?"Cancel power action":"Cancel";
        window.CancelNext.IsEnabled=power?!cancelPower:!managingPlan;
        window.PlanButton.IsEnabled=!managingPlan && !InUse && !counting;
        window.PlanActions.IsEnabled=!managingPlan && !InUse;
        nextMenu.Available=!power && nextPlan!=null;
        nextMenu.Text="Scheduled  ·  "+timingHint;
        nextMenu.Enabled=!managingPlan;
        stopPower.Available=power && !cancelPower;
        if(timingHint!=before) Draw();
    }

    private void PollOnce()
    {
        if (managingPlan || counting || leaving) return;
        try {
            nextPlan=OncePlan.Read();
            var now=DateTimeOffset.UtcNow;
            if(nextPlan?.Expired(now)==true){
                OncePlan.Forget(nextPlan.Id);
                nextPlan=null;
                window.Status.Text="Scheduled start missed by 30 minutes. No late update or power action.";
            }
            DisplayTiming();
            if(nextPlan?.Due(now)==true && !InUse && !DialogOpen) _=RunPlan(false);
        } catch(Exception e){window.Status.Text="Schedule unavailable. "+e.Message;}
    }

    private void PlanProblem(Exception e)
    {
        Open();
        window.Status.Text=e.Message;
    }

    private async Task EditPlan(bool postpone=false)
    {
        if(managingPlan || InUse || DialogOpen){Open();return;}
        managingPlan=true;
        try {
            var old=OncePlan.Read();
            if(postpone){
                if(old==null)return;
                var now=DateTimeOffset.UtcNow;
                await old.Postpone(now).Save(old);
                return;
            }
            Open();
            var dialog=new Planner(window.Force.IsChecked==true,window.Keys(),old){Owner=window};
            if(dialog.ShowDialog()!=true || dialog.Result is not {} plan)return;
            if(!dialog.Immediate){await plan.Save(old);return;}
            if(InUse)throw new InvalidOperationException("An update is in progress. The schedule is unchanged.");
            if(old!=null)await Consume(old);
            await Update(plan.Run,plan.After,fromPlan:true);
        } catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false;PollOnce();}
    }

    private async Task Consume(OncePlan plan)
    {
        if(!OncePlan.Forget(plan.Id))throw new IOException("The scheduled update changed.");
        nextPlan=null;
        DisplayTiming();
        // The old ticket can never authorize a second launch, even if cleanup fails.
        try {await plan.Disarm();}
        catch(Exception e){window.Status.Text=e.Message;}
    }

    private async Task CancelPlan()
    {
        if(pendingAction!=Finish.None){CancelPower();return;}
        if(managingPlan || nextPlan==null)return;
        managingPlan=true;
        try {await Consume(nextPlan);}
        catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false; PollOnce();}
    }

    private async Task RunPlan(bool manual)
    {
        if(managingPlan || InUse || DialogOpen || nextPlan is not {} plan || (!manual && !plan.Due(DateTimeOffset.UtcNow)))return;
        managingPlan=true;
        try {
            await Consume(plan);
            if(InUse || plan.Expired(DateTimeOffset.UtcNow))throw new IOException("Scheduled run missed. Start a new update when ready.");
            await Update(plan.Run,plan.After,fromPlan:true);
        } catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false;PollOnce();}
    }

    private static bool Installing()
    {
        try {
            if (LiveActivity.Find()!=null) return true;
            using var progress=Microsoft.Win32.Registry.LocalMachine.OpenSubKey(
                @"SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress");
            if(progress!=null) return true;
            if(Mutex.TryOpenExisting(@"Global\_MSIExecute",out var mutex)){
                using(mutex){
                    try {if(!mutex.WaitOne(0))return true;}
                    catch(AbandonedMutexException){}
                    mutex.ReleaseMutex();
                }
            }
            foreach(string name in new[]{"winget","setup","TiWorker","UpdateAssistant","Windows10UpgraderApp"})
            {
                foreach(var process in Process.GetProcessesByName(name))
                    using(process) if(!process.HasExited)return true;
            }
            return false;
        } catch { return true; }
    }

    // Accept only a normal request at first. A pending-reboot preference is never
    // permission to force closure, even if the same Windows error is returned.
    internal static async Task DispatchPower(Finish after,Func<string,Task<int>> request,
        Func<Task<bool>> stillAllowed,Func<string,int,int> retry,Action<string> report)
    {
        if(after is not (Finish.IfPending or Finish.Restart or Finish.Shutdown))return;
        string command=after==Finish.Shutdown?"/s":"/r";
        int code=await request(command);
        if(code==0)return;
        if(code!=1271 || after is not (Finish.Restart or Finish.Shutdown)){
            report($"Windows refused the power action ({code}).");
            return;
        }
        report("Windows returned 1271. Checking the locked session.");
        if(!await stillAllowed()){
            report("Locked retry skipped. Cancelled or final checks no longer passed.");
            return;
        }
        try {
            int result=retry(command,code);
            report(result==0?"Windows accepted the locked-session retry.":
                $"Windows refused the locked-session retry ({result}).");
        } catch(Exception e){report("Locked power action stopped (1271). "+e.Message);}
    }

    private async Task FinishRun(Finish after,string? file)
    {
        void Report(string message){
            results+="\n"+message;
            window.Status.Text=message;
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(StatePath)!);
                File.AppendAllText(Path.Combine(Path.GetDirectoryName(StatePath)!,"power.log"),
                    $"{DateTimeOffset.UtcNow:O} {Path.GetFileName(file)} {after} {message}\n");
            } catch(IOException){} catch(UnauthorizedAccessException){}
        }
        var run=file==null?null:RunDetails.Read(file);
        if(cancelPower || leaving){Report("Power action cancelled.");return;}
        bool Completed(RunDetails? details)=>details?.Terminal==true && File.Exists(file) && Journal.Report(file!)!="No final report in this log.";
        bool complete=Completed(run);
        bool? pending=run?.InstallerRestart==true || run?.Restart is "new" or "pre-existing"?true:Engine.Restart();
        if(!OncePlan.ShouldFinish(after,OncePlan.Workstation,pending,complete)){
            Report(!complete?"No power action. Update completion could not be verified.":
                pending==false?"No restart required.":"Automatic restart unavailable.");
            return;
        }
        counting=true;
        Open();
        try {
            var action=after==Finish.Shutdown?"Shut down":"Restart";
            // A process that outlives its launcher gets time to finish. Never force it.
            for(int i=0;await Task.Run(Installing);i++)
            {
                if(cancelPower || leaving){Report("Power action cancelled.");return;}
                if(i>=60){Report("Power action skipped. Another installer may still be active.");return;}
                DisplayTiming($"{action} waiting for installers to finish");
                await Task.Delay(2000);
            }
            for(int left=30;left>0 && !cancelPower && !leaving;left--){
                // A modal Results or Settings window can obscure the only cancel button.
                if(!tray.Visible && (DialogOpen || !window.IsEnabled || !window.IsVisible || window.WindowState==WindowState.Minimized)){
                    Report("Power action cancelled. Countdown unavailable.");return;
                }
                DisplayTiming($"{action} in {left}s · "+(after is Finish.Restart or Finish.Shutdown?
                    "Save work. Apps may close while locked.":"Save your work"));
                await Task.Delay(1000);
            }
            if(cancelPower || leaving || await Task.Run(Installing) || !OncePlan.Workstation || cancelPower || leaving){
                Report(cancelPower || leaving?"Power action cancelled.":"Power action skipped. Installer activity or role changed.");
                return;
            }
            Report(action+" requested after results were saved.");
            await DispatchPower(after,async command=>{
                using var power=Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"shutdown.exe"),
                    command+" /t 0"){UseShellExecute=false,CreateNoWindow=true});
                if(power==null)throw new IOException("Windows could not start the requested power action.");
                await power.WaitForExitAsync();
                return power.ExitCode;
            },async ()=>{
                if(cancelPower || leaving || file==null || await Task.Run(Installing))return false;
                return OncePlan.Workstation && Completed(RunDetails.Read(file)) && !cancelPower && !leaving;
            },Reparo.Power.LockedSession.Retry,Report);
        } catch(Exception e){Report("Power action failed. "+e.Message);}
        finally {counting=false;DisplayTiming();}
    }
}
