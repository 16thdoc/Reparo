using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Security.Principal;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using Forms=System.Windows.Forms;

namespace Reparo.Desktop;

internal static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        var command=args.Length==0 ? "--open" : args.Length==1 && args[0]!="--scheduled" ? args[0] : "";
        if(args.Length==2 && args[0]=="--scheduled" && Guid.TryParseExact(args[1],"N",out var ticket))
        {
            try {
                var plan=OncePlan.Read();
                if(plan==null || plan.Id!=ticket || plan.Expired(DateTimeOffset.UtcNow)) return 0;
                command="--scheduled";
            } catch {return 2;}
        }
        if (command is not ("--scheduled" or "--tray" or "--resident" or "--open" or "--enable" or "--disable" or "--startup-enable" or "--startup-disable")) return 2;
        try
        {
            using var identity=WindowsIdentity.GetCurrent();
            if (new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator) ||
                Process.GetCurrentProcess().SessionId==0 || !Environment.UserInteractive) return 3;
            var prefix=@"Local\ReparoDesktop2-"+identity.User!.Value;
            using var open=new EventWaitHandle(false,EventResetMode.AutoReset,prefix+"-open");
            using var reload=new EventWaitHandle(false,EventResetMode.AutoReset,prefix+"-reload");
            using var live=new EventWaitHandle(false,EventResetMode.ManualReset,prefix+"-visible");
            if (command is "--startup-enable" or "--startup-disable")
            {
                Startup.Set(command=="--startup-enable");
                reload.Set();
                return 0;
            }
            if (command is "--enable" or "--disable")
            {
                bool enable=command=="--enable";
                Startup.SetTray(enable);
                reload.Set();
                if (enable)
                {
                    if (!live.WaitOne(0))
                    {
                        using var child=Process.Start(new ProcessStartInfo(Environment.ProcessPath!,"--resident"){
                            UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=AppContext.BaseDirectory});
                        if (!live.WaitOne(10000)) return 4;
                    }
                }
                else for(int attempt=0; live.WaitOne(0);attempt++)
                {
                    if (attempt>=50) return 4;
                    Thread.Sleep(100);
                }
                return 0;
            }
            if (command=="--tray" && !Startup.Enabled) return 0;
            if (command=="--resident" && !Startup.Tray) return 0;
            if (command=="--tray" && !Startup.Tray) command="--open";
            using var singleton=new Mutex(true,prefix+"-instance",out bool created);
            if (!created)
            {
                if (command=="--open") open.Set(); else reload.Set();
                return 0;
            }

            var app=new Application { ShutdownMode=ShutdownMode.OnExplicitShutdown };
            using var host=new Host(app,live);
            var signals=new DispatcherTimer { Interval=TimeSpan.FromMilliseconds(350) };
            signals.Tick+=(_,_)=>{
                if (open.WaitOne(0)) host.Open();
                if (reload.WaitOne(0)) host.Sync();
            };
            signals.Start();
            app.Startup+=(_,_)=>host.Start(command=="--open",command=="--scheduled");
            return app.Run();
        }
        catch(Exception error)
        {
            if (command=="--open") MessageBox.Show(error.Message,"Reparo");
            return 1;
        }
    }
}

internal sealed partial class Host : IDisposable
{
    private readonly Application app;
    private readonly EventWaitHandle live;
    private readonly Dashboard window=new();
    private readonly Forms.NotifyIcon tray=new();
    private readonly Forms.ContextMenuStrip menu=new();
    private readonly DispatcherTimer timer=new() {Interval=TimeSpan.FromHours(6)};
    private readonly DispatcherTimer animation=new() {Interval=TimeSpan.FromMilliseconds(220)};
    private Preferences settings;
    private Scan? last;
    private Icon? icon;
    private int frame;
    private (string State,int Passes,int Restarts)? lastJob;
    private readonly TrayStatus trayStatus=new();
    private bool checking,updating,leaving,optionsOpen,exitWhenDone;
    private readonly DispatcherTimer progress=new() {Interval=TimeSpan.FromSeconds(2)};
    private string results="";
    private string? resultFile;
    private static readonly string StatePath=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "Reparo","Desktop","status.json");

    internal Host(Application app,EventWaitHandle live)
    {
        this.app=app;
        this.live=live;
        settings=Preferences.Read();
        window.OnUpdates.IsChecked=settings.Updates;
        window.OnReboot.IsChecked=settings.Reboot;
        window.Check+=()=>_=Refresh();
        window.Requested+=run=>_=Update(run);
        window.PreferencesChanged+=Save;
        window.SettingsButton.Click+=(_,_)=>OptionsDialog();
        window.DesktopUpdates.Click+=(_,_)=>CheckDesktop();
        window.Journal.Click+=(_,_)=>Journal.Show(window);
        window.TraySwitch.Click+=(_,_)=>Change(()=>Startup.SetTray(window.TraySwitch.IsChecked==true));
        window.RuleChanged+=(package,mode)=>{
            Change(()=>Exclusion.Change(package.Key,mode=="Restore"?null:Exclusion.From(package,mode)));
            ApplyRules();
        };
        progress.Tick+=(_,_)=>{ PollJob(); _=Watch(); PollOnce(); };
        TrackMinimize(window,()=>!leaving && tray.Visible && settings.CloseToTray);
        window.Closing+=(_,e)=>{
            if (leaving) return;
            if(counting){CancelPower();e.Cancel=true;return;}
            if ((tray.Visible && settings.CloseToTray) || updating) {
                e.Cancel=true;
                exitWhenDone=updating && !(tray.Visible && settings.CloseToTray);
                window.Hide();
            }
            else { e.Cancel=true; app.Dispatcher.BeginInvoke(Exit); }
        };
        window.Results.Click+=(_,_)=>ShowResults();
        tray.MouseClick+=(_,e)=>{if (e.Button==Forms.MouseButtons.Left) Open();};
        ConfigureMenu(menu,Open,()=>_=Refresh(),request=>_=Update(request),Exit,
            ()=>{ Open(); Journal.Show(window); },()=>OptionsDialog(),
            value=>Change(()=>Startup.Set(value)),()=>Change(()=>Startup.SetTray(false)),
            hours=>Change(()=>(settings with {SnoozedUntil=Preferences.Snooze(hours,DateTimeOffset.Now)}).Save()),
            ()=>Startup.Enabled,()=>window.RestartSettings.CatchUpRequest(),()=>window.CatchUpActive,
            ()=>trayStatus.ShowAlert && !InUse && !counting && !managingPlan,ClearTrayStatus);
        ConfigureTiming();
        tray.ContextMenuStrip=menu;
        timer.Tick+=(_,_)=>_=Refresh();
        animation.Tick+=(_,_)=>Draw();
    }

    internal static void ConfigureMenu(Forms.ContextMenuStrip menu,Action open,Action check,Action<Request> requestUpdate,Action exit,
        Action history,Action options,Action<bool> startup,Action disable,Action<int> snooze,Func<bool> isStartup,Func<Request> catchUp,Func<bool> active,
        Func<bool> canClear,Action clearStatus)
    {
        menu.Items.Add("Open Reparo",null,(_,_)=>open());
        menu.Items.Add("Check now",null,(_,_)=>check());
        menu.Items.Add(new Forms.ToolStripSeparator());
        void Action(string title,Request request)
        {
            var entry=menu.Items.Add(title,null,(_,_)=>requestUpdate(request));
            entry.ToolTipText=Engine.Describe(request);
        }
        Action("Update",new(Scope.All));
        Action("Force update",new(Scope.All,true));
        if(OncePlan.Workstation) Action("Force and restart if needed",new(Scope.All,true,true));
        var run=menu.Items.Add("Catch Up",null,(_,_)=>requestUpdate(active()?new(Scope.Cancel):catchUp()));
        menu.Items.Add(new Forms.ToolStripSeparator());
        Action("Windows only",new(Scope.Windows));
        Action("Force Windows only",new(Scope.Windows,true));
        Action("Third-party only",new(Scope.ThirdParty));
        menu.Items.Add(new Forms.ToolStripSeparator());
        var quiet=new Forms.ToolStripMenuItem("Snooze notifications");
        foreach(var (name,hours) in new[]{("One hour",1),("Four hours",4),("Until tomorrow",24),("Indefinitely",-1),("Resume notifications",0)})
            quiet.DropDownItems.Add(name,null,(_,_)=>snooze(hours));
        menu.Items.Add(quiet);
        menu.Items.Add("Maintenance history",null,(_,_)=>history());
        var clear=menu.Items.Add("Clear tray status",null,(_,_)=>{if(canClear())clearStatus();});
        clear.ToolTipText="Dismiss the last alert. Keep history, available updates and reboot reminders.";
        clear.Enabled=canClear();
        menu.Items.Add("Settings",null,(_,_)=>options());
        var toggle=new StartupSwitch(isStartup());
        toggle.Click+=(_,_)=>{startup(!isStartup());toggle.Value=isStartup();};
        menu.Items.Add(toggle);
        menu.Items.Add(new Forms.ToolStripSeparator());
        var leave=menu.Items.Add("Exit until next sign-in",null,(_,_)=>exit());
        menu.Items.Add("Disable system tray",null,(_,_)=>disable());
        menu.Opening+=(_,_)=>{
            clear.Enabled=canClear();
            toggle.Value=isStartup();
            leave.Text=toggle.Value?"Exit until next sign-in":"Exit Reparo";
            bool running=active();
            var plan=catchUp();
            run.Text=running?"Cancel Catch Up":plan.Reboot?"Catch Up and allow restarts…":"Catch Up";
            run.ToolTipText=running?"Stop after the active installer finishes.":Engine.Describe(plan);
        };
    }

    private sealed class StartupSwitch : Forms.ToolStripMenuItem
    {
        internal bool Value;
        internal StartupSwitch(bool value):base("Start with Windows") { Value=value; AccessibleRole=Forms.AccessibleRole.CheckButton; }
        protected override void OnPaint(Forms.PaintEventArgs e)
        {
            base.OnPaint(e);
            float scale=e.Graphics.DpiX/96f;
            var g=e.Graphics;
            var state=g.Save();
            g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.TranslateTransform(Width-44*scale,Height/2f-8*scale);
            g.ScaleTransform(scale,scale);
            var fill=Value?Brushes.Maroon:Brushes.DimGray;
            g.FillEllipse(fill,0,0,16,16);
            g.FillRectangle(fill,8,0,15,16);
            g.FillEllipse(fill,15,0,16,16);
            g.FillEllipse(Brushes.FloralWhite,Value?17:2,2,12,12);
            g.Restore(state);
        }
    }

    private void Change(Action write)
    {
        try { write(); }
        catch(Exception e) { window.Status.Text=e.Message; }
        settings=Preferences.Read();
        Sync();
    }

    private void CheckDesktop()
    {
        if (optionsOpen || leaving || checking || updating || activity!=null || window.CatchUpActive) return;
        optionsOpen=updating=true;
        bool ready=false;
        try
        {
            var dialog=new DesktopUpdate(window){Owner=window};
            dialog.Loaded+=async (_,_)=>await dialog.Check();
            ready=dialog.ShowDialog()==true;
        }
        finally
        {
            optionsOpen=updating=false;
            if (ready || exitWhenDone) Exit();
            else Draw();
        }
    }

    private void OptionsDialog(bool first=false)
    {
        if (optionsOpen) { Open(); return; }
        optionsOpen=true;
        try
        {
            Open();
            var dialog=new Options(window,settings,Startup.Tray,Startup.Enabled,WindowPlan.Read(),Exclusion.Read(),first){Owner=window};
            if (dialog.ShowDialog()==true)
            {
                settings=Preferences.Read();
                Sync();
                ApplyRules();
            }
        }
        catch(Exception e) { window.Status.Text=e.Message; }
        finally { optionsOpen=false; }
    }

    private void ApplyRules()
    {
        if (last==null || updating || checking) return;
        last=Filter(last,Exclusion.Read());
        window.Display(last);
        Draw();
        SaveTrayStatus(last);
    }
    internal static Scan Filter(Scan scan,Exclusion[] rules)=>scan with {
        Apps=Array.ConvertAll(scan.Apps,p=>{
            var rule=Array.Find(rules,r=>r.Applies(p));
            return p with {Rule=rule?.Reason,LockedVersion=rule?.Mode=="Lock"?rule.Version:null};
        })
    };

    private LiveActivity? activity;
    private bool watching;
    private async Task Watch()
    {
        if (watching || leaving) return;
        watching=true;
        try
        {
            var next=await Task.Run(LiveActivity.Find);
            if (leaving || (next==null && activity==null)) return;
            var previous=activity;
            activity=next;
            if (next!=null)
            {
                window.SetBusy(true,next.Counts);
                window.ShowActivity(next);
            }
            else
            {
                window.ShowActivity(null);
                if (!updating && previous!=null && !window.CatchUpActive)
                {
                    var file=previous.Session+(File.Exists(previous.Session+"_FAILED.log")?"_FAILED.log":"_COMPLETE.log");
                    trayStatus.Record(previous.Failed>0 || !File.Exists(file) || file.EndsWith("_FAILED.log") || RunDetails.Read(file)?.Status!=ActivityState.Finished);
                    resultFile=File.Exists(file)?file:null;
                    results="Diagnostic ID    "+previous.Trace+"\n\n"+previous.Counts;
                    try { results+="\n\n"+Journal.Report(file); }
                    catch(Exception) { results+="\n\nFinal report unavailable. Check History before retrying."; }
                    window.Results.Visibility=Visibility.Visible;
                    window.SetBusy(checking,"Run ended. View results for details.");
                    _=Refresh();
                }
                else if (!updating && !checking) PollJob();
            }
            if (previous?.Trace!=next?.Trace) Draw();
        }
        finally { watching=false; }
    }

    private void PollJob()
    {
        try
        {
            if (settings.SnoozedUntil!=0 && !settings.Snoozed)
            {
                settings=settings with { SnoozedUntil=0 };
                Sync();
                last=null;
            }
            var job=Job.Read();
            if (job!=null && lastJob!=(job.State,job.Passes,job.Restarts))
            {
                lastJob=(job.State,job.Passes,job.Restarts);
                var state=job.State=="Complete"? ActivityState.Finished :
                    Enum.TryParse<ActivityState>(job.State,out var kind) && Enum.IsDefined(kind)? kind:ActivityState.Stopped;
                DiagnosticLog.Current.Record(ActivityKind.CatchUp,state,job:job);
            }
            bool active=job?.Active==true;
            if (job?.State=="Stopped" && (window.CatchUpActive || results.Length==0))
            {
                trayStatus.Record(true);
                resultFile=null;
                results=job.Summary;
                window.Results.Visibility=Visibility.Visible;
            }
            window.CancelJob.Visibility=active ? Visibility.Visible : Visibility.Collapsed;
            bool changed=window.CatchUpActive!=active;
            window.CatchUpActive=active;
            if (active || changed)
                window.SetBusy(checking || updating,job?.Summary ?? "Check Catch Up status.");
            if (changed)
            {
                Draw();
                if (!active && !updating && !checking) _=Refresh();
            }
        }
        catch(Exception) { window.Status.Text="Catch Up status unavailable. Check reparo -CatchUpStatus."; }
    }

    internal void Start(bool show,bool scheduled=false)
    {
        if (show || scheduled && !Startup.Tray) Open();
        Sync();
        if (leaving) return;
        PollJob();
        progress.Start();
        PollOnce();
        if (scheduled || updating || managingPlan) return;
        _=Watch();
        if (show && !settings.Welcomed && !Startup.Tray && !Startup.Enabled && !window.CatchUpActive) OptionsDialog(true);
        else if (!settings.Welcomed && (Startup.Tray || Startup.Enabled)) Change((settings with { Welcomed=true }).Save);
        if (!leaving && !window.CatchUpActive) {
            _=Engine.ReportBuild(settings.ShareDiagnostics);
            _=Refresh();
        }
    }

    // Listen at the window level so the caption, keyboard and taskbar agree.
    // Restore the prior state while hidden so reopening a maximized window works.
    internal static void TrackMinimize(Window dashboard,Func<bool> toTray)
    {
        var restore=dashboard.WindowState==WindowState.Maximized ? WindowState.Maximized : WindowState.Normal;
        dashboard.StateChanged+=(_,_)=>{
            if (dashboard.WindowState!=WindowState.Minimized) { restore=dashboard.WindowState; return; }
            if (!toTray() || !dashboard.IsVisible) return;
            dashboard.Hide();
            dashboard.WindowState=restore;
        };
    }

    internal void Open()
    {
        exitWhenDone=false;
        window.Show();
        if (window.WindowState==WindowState.Minimized) window.WindowState=WindowState.Normal;
        window.Activate();
    }

    internal void Sync()
    {
        bool enabled=Startup.Tray;
        window.TraySwitch.IsChecked=enabled;
        window.TrayState.Text=!enabled?"Tray off":settings.Snoozed?"Alerts snoozed":
            settings.AutoCheck?$"Checks every {settings.Hours}h":"Manual checks";
        window.OnReboot.IsEnabled=window.OnUpdates.IsEnabled=enabled;
        window.OnReboot.IsChecked=settings.Reboot;
        window.OnUpdates.IsChecked=settings.Updates;
        window.Force.IsChecked=settings.Force;
        window.HideExcluded.IsChecked=settings.HideExcluded;
        window.RestartSettings=OncePlan.Workstation ? settings : settings with {CatchUpRestart=false,ForceAllRestart=false};
        window.RefreshSelection();
        timer.Interval=TimeSpan.FromHours(settings.Hours);
        timer.IsEnabled=settings.AutoCheck;
        Draw();
        tray.Visible=enabled;
        if (enabled) live.Set(); else live.Reset();
        if (!enabled && !window.IsVisible && !updating) Exit();
    }

    private void Save()
    {
        var updated=settings with { Updates=window.OnUpdates.IsChecked==true,Reboot=window.OnReboot.IsChecked==true,Force=window.Force.IsChecked==true,HideExcluded=window.HideExcluded.IsChecked==true };
        Change(updated.Save);
    }

    private void ClearTrayStatus()
    {
        trayStatus.Clear();
        Draw();
        SaveTrayStatus(last);
    }

    // Keep local diagnostics consistent with the badge between six-hour scans.
    private void SaveTrayStatus(Scan? current)
    {
        try
        {
            var status=trayStatus.Describe(current);
            Directory.CreateDirectory(Path.GetDirectoryName(StatePath)!);
            string staging=StatePath+"."+Environment.ProcessId+".tmp";
            File.WriteAllText(staging,JsonSerializer.Serialize(new {
                pid=Environment.ProcessId, session=Process.GetCurrentProcess().SessionId, tray=tray.Visible, checkedAt=current?.Time,
                apps=current?.Eligible, excluded=current?.Excluded, windows=current?.Windows,reboot=current?.Reboot,
                issues=current?.Issues, notifyUpdates=settings.Updates,notifyReboot=settings.Reboot,
                tooltip=status.Text, state=status.State.ToString()
            }));
            File.Move(staging,StatePath,true);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private void Draw()
    {
        if (leaving) return;
        var status=trayStatus.Describe(last,updating || activity!=null,checking,window.CatchUpActive,timingHint);
        var next=Seal.Draw(status.State,frame++);
        tray.Icon=next;
        icon?.Dispose();
        icon=next;
        tray.Text=status.Text;
        animation.IsEnabled=updating || activity!=null || checking;
    }

    private async Task Refresh()
    {
        if (leaving || checking || updating || managingPlan || activity!=null || window.CatchUpActive) return;
        checking=true;
        var clock=Stopwatch.StartNew();
        var trace=Guid.NewGuid();
        DiagnosticLog.Current.Record(ActivityKind.Scan,ActivityState.Started,trace:trace);
        window.SetBusy(true,"Checking WinGet, Store and the Windows Update cache…");
        Draw();
        try
        {
            var current=Filter(await Engine.Discover(),Exclusion.Read()).MarkNew(last);
            DiagnosticLog.Current.Record(ActivityKind.Scan,current.Issues.Length==0? ActivityState.Finished:ActivityState.Partial,clock,current,trace:trace);
            if (leaving) return;
            var notice=settings.Notification(last,current);
            last=current;
            window.Display(current);
            if (resultFile!=null && RunDetails.Read(resultFile) is {Rows.Length: >0} run)
                window.Status.Text="Last run   ·   "+ResultsWindow.Summary(run.Rows)+"  "+string.Join(" ",current.Issues);
            else if (trayStatus.NeedsReview) window.Status.Text="Last update needs attention. View results before retrying.  "+string.Join(" ",current.Issues);
            if (tray.Visible && notice.Length>0) tray.ShowBalloonTip(8000,"Reparo",notice,Forms.ToolTipIcon.Info);
            SaveTrayStatus(current);
        }
        catch(Exception error)
        {
            DiagnosticLog.Current.Record(ActivityKind.Scan,ActivityState.Failed,clock,error:error,trace:trace);
            last=null;
            window.Display(new Scan([],null,null,["Check failed. Update and restart status unknown."],DateTime.Now));
            SaveTrayStatus(null);
        }
        finally {
            checking=false;
            if (activity!=null) { window.SetBusy(true,activity.Counts); window.ShowActivity(activity); }
            Draw();
        }
    }

    private bool cancelling;
    private async Task Update(Request request,Finish after=Finish.None,bool fromPlan=false)
    {
        if (!OncePlan.Workstation) { request=request with { Reboot=false }; after=Finish.None; }
        if (request.Reboot && request.Target!=Scope.CatchUp)
        {
            after=Finish.IfPending;
            request=request with { Reboot=false };
        }
        if (request.Target==Scope.Cancel)
        {
            Open();
            if (leaving || cancelling || !window.CatchUpActive) return;
            cancelling=true;
            resultFile=null;
            try { results=(await Engine.Run(request,Guid.NewGuid())).Summary; }
            catch(Exception ex) { results=ex.Message; }
            finally { cancelling=false; window.Results.Visibility=Visibility.Visible; PollJob(); }
            return;
        }
        if (InUse || (managingPlan && !fromPlan) || optionsOpen) { Open(); return; }
        updating=true;
        pendingAction=after;
        cancelPower=false;
        bool started=false;
        var trace=Guid.NewGuid();
        var clock=new Stopwatch();
        try
        {
            Open();
            started=true;
            clock.Start();
            DiagnosticLog.Current.Record(ActivityKind.Update,ActivityState.Started,request:request,trace:trace);
            window.SetBusy(true,"Update in progress. You can close this window while Reparo works.");
            DisplayTiming();
            Draw();
            var outcome=await Engine.Run(request,trace);
            trayStatus.Record(!outcome.Success);
            DiagnosticLog.Current.Record(ActivityKind.Update,outcome.Status,clock,request:request,trace:trace);
            window.Results.Content="View results";
            resultFile=outcome.File;
            results=outcome.Summary;
            if(after!=Finish.None)
                await FinishRun(after,outcome.File);
        }
        catch(Exception error)
        {
            DiagnosticLog.Current.Record(ActivityKind.Update,ActivityState.Failed,clock,request:request,error:error,trace:trace);
            resultFile=null;
            results=error.Message;
            trayStatus.Record(true);
        }
        finally
        {
            updating=false;
            pendingAction=Finish.None;
            DisplayTiming();
            activity=null;
            window.ShowActivity(null);
            window.Results.Visibility=results.Length>0?Visibility.Visible:Visibility.Collapsed;
            window.SetBusy(false,trayStatus.NeedsReview ? "Review the last update results before retrying." : "Ready");
            Draw();
            PollJob();
            if (exitWhenDone || (!tray.Visible && !window.IsVisible)) Exit();
            else if (started && !window.CatchUpActive) {
                if(fromPlan) managingPlan=false;
                _=Refresh();
            }
        }
    }

    private void ShowResults()=>Journal.ShowResult(window,resultFile,results);

    private void Exit()
    {
        if (pendingAction!=Finish.None) CancelPower();
        if (updating) { exitWhenDone=true; window.Hide(); tray.Visible=false; live.Reset(); return; }
        leaving=true;
        app.Shutdown();
    }

    public void Dispose()
    {
        leaving=true;
        animation.Stop();
        timer.Stop();
        progress.Stop();
        live.Reset();
        tray.Visible=false;
        tray.Dispose();
        menu.Dispose();
        icon?.Dispose();
    }
}
