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
        var command=args.Length==0 ? "--open" : args.Length==1 ? args[0] : "";
        if (command is not ("--tray" or "--open" or "--enable" or "--disable")) return 2;
        try
        {
            using var identity=WindowsIdentity.GetCurrent();
            if (new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator) ||
                Process.GetCurrentProcess().SessionId==0 || !Environment.UserInteractive) return 3;
            var prefix=@"Local\ReparoDesktop2-"+identity.User!.Value;
            using var open=new EventWaitHandle(false,EventResetMode.AutoReset,prefix+"-open");
            using var reload=new EventWaitHandle(false,EventResetMode.AutoReset,prefix+"-reload");
            using var live=new EventWaitHandle(false,EventResetMode.ManualReset,prefix+"-visible");
            if (command is "--enable" or "--disable")
            {
                bool enable=command=="--enable";
                Startup.Set(enable);
                reload.Set();
                if (enable)
                {
                    if (!live.WaitOne(0))
                    {
                        using var child=Process.Start(new ProcessStartInfo(Environment.ProcessPath!,"--tray"){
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
            app.Startup+=(_,_)=>host.Start(command=="--open");
            return app.Run();
        }
        catch(Exception error)
        {
            if (command=="--open") MessageBox.Show(error.Message,"Reparo");
            return 1;
        }
    }
}

internal sealed class Host : IDisposable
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
    private bool checking,updating,failed,leaving;
    private string results="";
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
        window.Closing+=(_,e)=>{
            if (leaving) return;
            if (tray.Visible || updating) { e.Cancel=true; window.Hide(); }
            else { e.Cancel=true; app.Dispatcher.BeginInvoke(Exit); }
        };
        window.Results.Click+=(_,_)=>ShowResults();
        tray.MouseClick+=(_,e)=>{if (e.Button==Forms.MouseButtons.Left) Open();};
        ConfigureMenu(menu,Open,()=>_=Refresh(),request=>_=Update(request),Exit);
        tray.ContextMenuStrip=menu;
        timer.Tick+=(_,_)=>_=Refresh();
        animation.Tick+=(_,_)=>Draw();
    }

    internal static void ConfigureMenu(Forms.ContextMenuStrip menu, Action open, Action check, Action<Request> requestUpdate, Action exit)
    {
        menu.Items.Add("Open Reparo",null,(_,_)=>open());
        menu.Items.Add("Check now",null,(_,_)=>check());
        menu.Items.Add(new Forms.ToolStripSeparator());
        void Action(string title,Request request) => menu.Items.Add(title,null,(_,_)=>requestUpdate(request));
        Action("Update",new(Scope.All));
        Action("Force update…",new(Scope.All,true));
        Action("Force update and allow reboot…",new(Scope.All,true,true));
        Action("Windows only…",new(Scope.Windows));
        Action("Third-party only…",new(Scope.ThirdParty));
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("Exit until next sign-in",null,(_,_)=>exit());
    }

    internal void Start(bool show)
    {
        if (show) Open();
        Sync();
        if (!leaving) _=Refresh();
    }

    internal void Open()
    {
        window.Show();
        if (window.WindowState==WindowState.Minimized) window.WindowState=WindowState.Normal;
        window.Activate();
    }

    internal void Sync()
    {
        bool enabled=Startup.Enabled;
        bool fresh=enabled && !tray.Visible;
        window.TrayState.Text=enabled ? "Tray on  ·  Checks every 6 hours" : "Tray off  ·  reparo2 -Tray Enable";
        window.OnReboot.IsEnabled=window.OnUpdates.IsEnabled=enabled;
        timer.IsEnabled=enabled;
        Draw();
        tray.Visible=enabled;
        if (enabled) live.Set(); else live.Reset();
        if (fresh && last!=null) _=Refresh();
        if (!enabled && !window.IsVisible && !updating) Exit();
    }

    private void Save()
    {
        var updated=new Preferences(window.OnUpdates.IsChecked==true,window.OnReboot.IsChecked==true);
        try { updated.Save(); settings=updated; }
        catch(Exception error)
        {
            window.OnUpdates.IsChecked=settings.Updates;
            window.OnReboot.IsChecked=settings.Reboot;
            MessageBox.Show(window,error.Message,"Could not save notification settings");
        }
    }

    private void Draw()
    {
        if (leaving) return;
        var state=Seal.State(last,updating,checking,failed);
        var next=Seal.Draw(state,frame++);
        tray.Icon=next;
        icon?.Dispose();
        icon=next;
        string prefix=updating?"Updating · ":checking?"Checking · ":failed?"Review results · ":"";
        var text=prefix+(last?.Tooltip??"Reparo · Updates and reboot unknown");
        tray.Text=text[..Math.Min(127,text.Length)];
        animation.IsEnabled=updating || checking;
    }

    private async Task Refresh()
    {
        if (leaving || checking || updating) return;
        checking=true;
        window.SetBusy(true,"Checking WinGet, Store and the Windows Update cache…");
        Draw();
        try
        {
            var current=await Engine.Discover();
            if (leaving) return;
            var notice=settings.Notification(last,current);
            last=current;
            window.Display(current);
            if (failed) window.Status.Text="Last update needs attention. View results before retrying.  "+string.Join(" ",current.Issues);
            if (tray.Visible && notice.Length>0) tray.ShowBalloonTip(8000,"Reparo",notice,Forms.ToolTipIcon.Info);
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(StatePath)!);
                string staging=StatePath+"."+Environment.ProcessId+".tmp";
                File.WriteAllText(staging,JsonSerializer.Serialize(new {
                    pid=Environment.ProcessId, session=Process.GetCurrentProcess().SessionId, tray=tray.Visible, checkedAt=current.Time,
                    apps=current.Apps.Length, windows=current.Windows,reboot=current.Reboot,
                    issues=current.Issues, notifyUpdates=settings.Updates,notifyReboot=settings.Reboot,
                    tooltip=current.Tooltip, state=Seal.State(current,false,false,failed).ToString()
                }));
                File.Move(staging,StatePath,true);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
        catch(Exception)
        {
            last=null;
            window.Display(new Scan([],null,null,["Check failed. Update and restart status unknown."],DateTime.Now));
        }
        finally { checking=false; Draw(); }
    }

    private async Task Update(Request request)
    {
        if (updating || checking || leaving) { Open(); return; }
        updating=true;
        bool started=false;
        try
        {
            Open();
            if (MessageBox.Show(window,Engine.Describe(request),"Reparo · Confirm update",MessageBoxButton.YesNo,
                MessageBoxImage.Warning,MessageBoxResult.No)!=MessageBoxResult.Yes) return;
            started=true;
            window.SetBusy(true,"Update in progress. You can close this window while Reparo works.");
            Draw();
            var outcome=await Engine.Run(request);
            failed=!outcome.Success;
            results=outcome.Summary;
        }
        catch(Exception error) { results=error.Message; failed=true; }
        finally
        {
            updating=false;
            window.Results.Visibility=results.Length>0?Visibility.Visible:Visibility.Collapsed;
            window.SetBusy(false,failed ? "Review the last update results before retrying." : "Ready");
            Draw();
            if (!tray.Visible && !window.IsVisible) Exit();
            else if (started) _=Refresh();
        }
    }

    private void ShowResults()
    {
        var text=new System.Windows.Controls.TextBox {
            Text=results, IsReadOnly=true,TextWrapping=TextWrapping.Wrap,VerticalScrollBarVisibility=System.Windows.Controls.ScrollBarVisibility.Auto,
            Padding=new Thickness(20), FontSize=14,Background=window.Background
        };
        new Window { Title="Reparo · Last update",Content=text,Owner=window,Height=520,Width=740,
            WindowStartupLocation=WindowStartupLocation.CenterOwner }.ShowDialog();
    }

    private void Exit()
    {
        if (updating) { Open(); return; }
        leaving=true;
        app.Shutdown();
    }

    public void Dispose()
    {
        leaving=true;
        animation.Stop();
        timer.Stop();
        live.Reset();
        tray.Visible=false;
        tray.Dispose();
        menu.Dispose();
        icon?.Dispose();
    }
}
