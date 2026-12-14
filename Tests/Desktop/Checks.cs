using System;
using System.IO;
using System.Collections.Generic;
using System.Windows.Controls.Primitives;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Reparo.Desktop;

internal static class Checks
{
    static int passed;
    static void Expect(bool value,string name)
    {
        if (!value) throw new Exception(name);
        Console.WriteLine($"PASS  {name}");
        passed++;
    }

    [STAThread]
    static void Main(string[] args)
    {
        var app = new Application();
        var window = new Dashboard();
        var scan = new Scan([
            new("Mozilla Firefox","Mozilla.Firefox","winget","146.0","146.0.1"),
            new("7-Zip","7zip.7zip","winget","25.00","25.01"),
            new("Windows Terminal","9N0DX20HK701","msstore","1.23.12811","1.23.13401"),
            new("Visual Studio Code","Microsoft.VisualStudioCode","winget","1.107.0","1.107.1"),
            new("VLC media player","VideoLAN.VLC","winget","3.0.21","3.0.22")
        ],2,true,[],new DateTime(2026,12,14,9,42,0));
        window.Display(scan);
        Expect(!window.Selected.IsEnabled,"no implicit selection");
        scan.Apps[0].Chosen=scan.Apps[1].Chosen=true;
        Expect(window.Keys() is ["winget:Mozilla.Firefox","winget:7zip.7zip"],"selection preserves source and ID");
        Expect(window.OnUpdates.IsChecked==false && window.OnReboot.IsChecked==false,"notifications off initially");
        Expect(window.Force.IsChecked==true,"visible force default");
        var clicks=new List<string>();
        void Record(Request request) => clicks.Add(string.Join(" ",Engine.Arguments(request)));
        using(var trayMenu=new System.Windows.Forms.ContextMenuStrip())
        {
            Host.ConfigureMenu(trayMenu,()=>clicks.Add("open"),()=>clicks.Add("scan"),Record,()=>clicks.Add("exit"));
            foreach(System.Windows.Forms.ToolStripItem item in trayMenu.Items)
                if (item is System.Windows.Forms.ToolStripMenuItem) item.PerformClick();
            Expect(string.Join("|",clicks)=="open|scan|-Update|-Force|-Force -AllowReboot|-WindowsUpdate|-ThirdParty|exit","actual tray menu click routing");
        }
        clicks.Clear();
        window.Requested+=Record;
        window.Check+=()=>clicks.Add("scan");
        void Click(ButtonBase b) => b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent,b));
        Click(window.Selected);
        Click(window.Windows);
        Click(window.All);
        Click(window.Refresh);
        Expect(string.Join("|",clicks)=="-App winget:Mozilla.Firefox,winget:7zip.7zip -Force|-WindowsUpdate|-Force|scan","forced dashboard actions keep exact targets and reboot disabled");
        clicks.Clear();
        window.Force.IsChecked=false;
        Click(window.Force);
        Click(window.Selected);
        Click(window.All);
        Expect(string.Join("|",clicks)=="-App winget:Mozilla.Firefox,winget:7zip.7zip|-Update","ordinary dashboard actions omit Force");
        window.SetBusy(true,"Fixture in progress");
        Expect(!window.All.IsEnabled && !window.Windows.IsEnabled && !window.Selected.IsEnabled && !window.Refresh.IsEnabled,"no concurrent maintenance through the dashboard");
        window.SetBusy(false,"Ready");
        window.Force.IsChecked=true;
        Click(window.Force);
        window.SelectAll.IsChecked=true;
        Click(window.SelectAll);
        Expect(window.Keys().Length==5,"select-all targets listed apps");
        window.SelectAll.IsChecked=false;
        Click(window.SelectAll);
        Expect(window.Keys().Length==0 && !window.Selected.IsEnabled,"deselect-all prevents an empty run");
        scan.Apps[0].Chosen=scan.Apps[1].Chosen=true;
        Expect(Engine.Arguments(new(Scope.All)) is ["-Update"],"normal tray action");
        Expect(Engine.Arguments(new(Scope.All,true)) is ["-Force"],"force alone never grants reboot consent");
        Expect(Engine.Arguments(new(Scope.All,true,true)) is ["-Force","-AllowReboot"],"explicit reboot consent");
        Expect(Engine.Arguments(new(Scope.Windows)) is ["-WindowsUpdate"],"Windows only");
        Expect(Engine.Arguments(new(Scope.ThirdParty)) is ["-ThirdParty"],"third-party only");
        Expect(Engine.Arguments(new(Scope.Selected,true,false,window.Keys())) is ["-App","winget:Mozilla.Firefox,winget:7zip.7zip","-Force"],"exact selection across the desktop boundary");
        foreach(var invalid in new Request[]{new(Scope.Selected),new(Scope.Selected,true,true,window.Keys()),new(Scope.Selected,false,false,["winget:foo -Force"]),new(Scope.Windows,true)})
        {
            bool rejected=false;
            try { Engine.Arguments(invalid); } catch(ArgumentException) { rejected=true; }
            Expect(rejected,"reject invalid request");
        }
        Expect(!new Preferences().Updates && !new Preferences().Reboot,"default off for both notification types");
        foreach(bool updates in new[]{true,false}) foreach(bool reboot in new[]{true,false})
        {
            var prefs=new Preferences(updates,reboot);
            var note=prefs.Notification(null,scan);
            Expect(note.Contains("5 app updates")==updates && note.Contains("Reboot pending")==reboot && prefs.Notification(scan,scan)=="","independent notifications without repeats");
        }
        Expect(scan.Tooltip.Contains("Reboot pending") && scan.Tooltip.Contains("5 app updates") && scan.Tooltip.Contains("2 Windows updates"),"hover always covers updates and reboot");
        Expect(Startup.CanManage(null) && Startup.CanManage(Startup.Command) && !Startup.CanManage("other.exe"),"startup entry ownership");
        var parsed=Engine.Parse("Test Browser   My.Browser    1.1  1.2 winget\r\n1 upgrade available.","winget",0);
        Expect(!parsed.Partial && parsed.Apps is [{Key:"winget:My.Browser"}],"recognize exact source rows");
        var extra=Engine.Parse("App One   My.One  1.2  1.3\n2 upgrades available.\nThe following packages have an upgrade available, but require explicit targeting for upgrade:\nTool   Example.Tool   < 150.1 150.1\n","winget",0);
        Expect(!extra.Partial && extra.Apps is [{ExplicitOnly:false},{Key:"winget:Example.Tool",Installed:"< 150.1",Available:"150.1",ExplicitOnly:true}],"recognize separate explicit-only rows with comparison versions");
        Expect(Engine.Parse("", "winget",1).Partial && Engine.Parse("Test  My.App  1.0 2.0\n2 upgrades available.", "winget",0).Partial,"unreadable or incomplete source never all-clear");
        var unknown=new Scan([],null,null,["incomplete"],DateTime.Now);
        Expect(Seal.State(unknown,false,false,false)==SealState.Unknown && unknown.Tooltip.Contains("unknown"),"honest partial discovery");
        Expect(Seal.State(scan,false,false,false)==SealState.Reboot && Seal.State(scan,false,false,true)==SealState.Attention,"failed and reboot take priority");
        Expect(Seal.State(scan,true,false,false)==SealState.Updating && Seal.State(scan,false,true,false)==SealState.Checking,"active operation takes priority");
        foreach (var state in Enum.GetValues<SealState>())
        {
            using var icon=Seal.Draw(state,4);
            Expect(icon.Width==32 && icon.Height==32,"tray frame "+state);
        }
        window.OnUpdates.IsEnabled=window.OnReboot.IsEnabled=false;
        window.Status.Text="Preview data    ·    Select individual apps above. Update all includes Windows and other configured sources.";
        // Measure and render the real WPF content without showing a window or starting a tray.
        var size=new Size(990,747);
        var page=window.Page;
        page.Measure(size);
        page.Arrange(new Rect(size));
        page.UpdateLayout();
        var bmp=new RenderTargetBitmap((int)size.Width,(int)size.Height,96,96,PixelFormats.Pbgra32);
        bmp.Render(page);
        var png=new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(bmp));
        using (var f=File.Create(args[0])) png.Save(f);
        window.Close();
        app.Shutdown();
        Console.WriteLine($"{passed} desktop checks passed");
    }
}
