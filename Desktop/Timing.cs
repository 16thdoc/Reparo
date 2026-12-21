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
    private readonly Forms.ToolStripMenuItem nextMenu=new("Scheduled update");
    private readonly Forms.ToolStripMenuItem stopPower=new("Cancel power action");

    private bool InUse=>updating || checking || leaving || activity!=null || window.CatchUpActive;
    private void ConfigureTiming()
    {
        var popup=new ContextMenu {PlacementTarget=window.PlanButton};
        int index=5;
        void Add(string title,Action click)
        {
            var item=new MenuItem {Header=title};
            item.Click+=(_,_)=>click();
            popup.Items.Add(item);
            menu.Items.Insert(index++,new Forms.ToolStripMenuItem(title,null,(_,_)=>click()));
        }
        void StartAll(Finish after)
        {
            if(InUse || managingPlan){Open();window.Status.Text="Finish the current operation first.";return;}
            _=Update(new(Scope.All,window.Force.IsChecked==true),after);
        }
        if(OncePlan.Workstation)
        {
            Add("Update and restart",()=>StartAll(Finish.Restart));
            Add("Update and shut down",()=>StartAll(Finish.Shutdown));
        }
        Add("Schedule an update…",()=>_=EditPlan());
        menu.Items.Insert(index++,nextMenu);
        nextMenu.DropDownItems.Add("Run now",null,(_,_)=>_=RunPlan(true));
        nextMenu.DropDownItems.Add("Edit…",null,(_,_)=>_=EditPlan());
        nextMenu.DropDownItems.Add("Postpone 15 minutes",null,(_,_)=>_=EditPlan(true));
        nextMenu.DropDownItems.Add("Cancel scheduled update",null,(_,_)=>_=CancelPlan());
        menu.Items.Insert(index,stopPower);
        stopPower.Click+=(_,_)=>cancelPower=true;
        window.PlanButton.Click+=(_,_)=>popup.IsOpen=true;
        window.StartNext.Click+=(_,_)=>_=RunPlan(true);
        window.DelayNext.Click+=(_,_)=>_=EditPlan(true);
        window.EditNext.Click+=(_,_)=>_=EditPlan();
        window.CancelNext.Click+=(_,_)=>_=CancelPlan();
    }

    private void DisplayTiming(string countdown="")
    {
        var before=timingHint;
        timingHint=counting?countdown:nextPlan is {} p?
            $"{p.Run.Target} {(p.Run.Force?"· Force ":"")}· {p.Remaining(DateTimeOffset.UtcNow)}":"";
        window.NextPanel.Visibility=timingHint.Length==0?Visibility.Collapsed:Visibility.Visible;
        window.NextText.Text=timingHint;
        window.PlanActions.Visibility=counting?Visibility.Collapsed:Visibility.Visible;
        window.CancelNext.Content=counting?"Cancel power action":"Cancel";
        window.PlanButton.IsEnabled=!managingPlan && !InUse && !counting;
        window.PlanActions.IsEnabled=!managingPlan && !InUse;
        nextMenu.Available=!counting && nextPlan!=null;
        nextMenu.Text="Scheduled  ·  "+timingHint;
        nextMenu.Enabled=!managingPlan;
        stopPower.Available=counting;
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
            if(nextPlan?.Due(now)==true && !InUse && !optionsOpen) _=RunPlan(false);
        } catch(Exception e){window.Status.Text="Schedule unavailable. "+e.Message;}
    }

    private void PlanProblem(Exception e)
    {
        Open();
        window.Status.Text=e.Message;
    }

    private async Task EditPlan(bool postpone=false)
    {
        if(managingPlan || InUse){Open();return;}
        managingPlan=true;
        try {
            var old=OncePlan.Read();
            if(postpone){
                if(old==null)return;
                var now=DateTimeOffset.UtcNow;
                await (old with { Id=Guid.NewGuid(), Start=(old.Start>now?old.Start:now).AddMinutes(15) }).Save();
                return;
            }
            Open();
            var dialog=new Planner(window.Force.IsChecked==true,window.Keys(),old){Owner=window};
            if(dialog.ShowDialog()!=true || dialog.Result is not {} plan)return;
            if(!dialog.Immediate){await plan.Save();return;}
            if(InUse)throw new InvalidOperationException("An update is in progress. The schedule is unchanged.");
            if(old!=null)await Consume(old);
            await Update(plan.Run,plan.After);
        } catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false;PollOnce();}
    }

    private async Task Consume(OncePlan plan)
    {
        if(OncePlan.Read()?.Id!=plan.Id)throw new IOException("The scheduled update changed.");
        OncePlan.Forget(plan.Id);
        nextPlan=null;
        DisplayTiming();
        // The old ticket can never authorize a second launch, even if cleanup fails.
        try {await plan.Disarm();}
        catch(Exception e){window.Status.Text=e.Message;}
    }

    private async Task CancelPlan()
    {
        if(counting){cancelPower=true;return;}
        if(managingPlan || nextPlan==null)return;
        managingPlan=true;
        try {await Consume(nextPlan);}
        catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false; PollOnce();}
    }

    private async Task RunPlan(bool manual)
    {
        if(managingPlan || InUse || nextPlan is not {} plan || (!manual && !plan.Due(DateTimeOffset.UtcNow)))return;
        managingPlan=true;
        try {
            await Consume(plan);
            if(InUse || plan.Expired(DateTimeOffset.UtcNow))throw new IOException("Scheduled run missed. Start a new update when ready.");
            await Update(plan.Run,plan.After);
        } catch(Exception e){PlanProblem(e);}
        finally {managingPlan=false;PollOnce();}
    }

    private static bool Installing()
    {
        try {
            if (LiveActivity.Find()!=null) return true;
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
        bool complete=run!=null && (file!.EndsWith("_COMPLETE.log",StringComparison.OrdinalIgnoreCase) ||
                                     file.EndsWith("_FAILED.log",StringComparison.OrdinalIgnoreCase));
        bool? pending=run?.InstallerRestart==true || run?.Restart is "new" or "pre-existing"?true:Engine.Restart();
        if(!OncePlan.ShouldFinish(after,OncePlan.Workstation,pending,complete)){
            Report(!complete?"No power action. Update completion could not be verified.":
                pending==false?"No restart required.":"Automatic restart unavailable.");
            return;
        }
        counting=true;
        cancelPower=false;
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
                DisplayTiming($"{action} in {left}s · Save your work");
                await Task.Delay(1000);
            }
            if(await Task.Run(Installing) || !OncePlan.Workstation || cancelPower || leaving){
                Report(cancelPower || leaving?"Power action cancelled.":"Power action skipped. Installer activity or role changed.");
                return;
            }
            Report(action+" requested after results were saved.");
            using var power=Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"shutdown.exe"),
                after==Finish.Shutdown?"/s /t 0":"/r /t 0"){UseShellExecute=false,CreateNoWindow=true});
            if(power==null)throw new IOException("Windows could not start the requested power action.");
            await power.WaitForExitAsync();
            if(power.ExitCode!=0)Report($"Windows refused the power action ({power.ExitCode}).");
        } catch(Exception e){Report("Power action failed. "+e.Message);}
        finally {counting=false;DisplayTiming();}
    }
}
