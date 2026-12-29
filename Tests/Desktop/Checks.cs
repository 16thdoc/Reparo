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
        AppContext.SetSwitch("Switch.System.Windows.Media.ShouldRenderEvenWhenNoDisplayDevicesAreAvailable",true);
        System.Windows.Media.RenderOptions.ProcessRenderMode=System.Windows.Interop.RenderMode.SoftwareOnly;
        if(args is ["--inspect-pilot"]) { StatusChecks.Inspect(); return; }
        if(args is ["--review-receipts"]) {
            // Read only local history, with no desktop events or service requests.
            int matched=0, unverified=0;
            foreach(var file in PatchHistory.Logs()) {
                if(file.Name.EndsWith("_STALE.log")) continue;
                var receipt=RunDetails.Read(file.FullName);
                if(receipt?.Terminal==true && Journal.Report(file.FullName)!="No final report in this log.") matched++;
                else unverified++;
                if(matched+unverified>=32) break;
            }
            Console.WriteLine($"Matched {matched} finished local runs. Unverified {unverified}.");
            return;
        }
        Expect(Engine.Receipt("RESULT 123 0")== (123,0),"service PID and success");
        Expect(Engine.Receipt("RESULT 42 -1")== (42,-1),"service negative exit preserved");
        foreach(var response in new[]{"BUSY","REJECTED","UNKNOWN","RESULT 0 0","RESULT 75 0 extra","RESULT 5 0\n"})
        {
            bool refused=false;
            try { Engine.Receipt(response); } catch(InvalidOperationException) { refused=true; }
            Expect(refused,"reject ambiguous broker receipt");
        }
        var publisher=new Package("Parsec","Parsec.Parsec","winget","150-103a","150.104.1.0");
        Expect(publisher.Detail.Contains("individually") && !(publisher with {Source="msstore"}).Detail.Contains("individually"),
            "only exact Parsec source gets the publisher action");
        var app = new Application();
        var window = new Dashboard();
        string Offer(string state,string version)=>System.Text.Json.JsonSerializer.Serialize(new {
            channel="desktop-edge",installed=DesktopOffer.Version,available="2.0.0-preview."+version,state,approval=new string('A',64)});
        string offered=Offer("Available","28");
        var newer=DesktopOffer.Parse(offered,DesktopOffer.Version);
        var same=DesktopOffer.Parse(Offer("Current","27"),DesktopOffer.Version);
        var older=DesktopOffer.Parse(Offer("Ahead","7"),DesktopOffer.Version);
        Expect(newer.CanInstall && !same.CanInstall && !older.CanInstall,"desktop offer uses numeric order and never downgrades");
        foreach(string invalidOffer in new[]{offered.Replace("desktop-edge","stable"),Offer("Available","7"),
            Offer("Current","28"),Offer("Available","018"),Offer("Available","65536"),
            offered.Replace(new string('A',64),"file.exe"),offered.Replace("}",",\"path\":\"bad\"}"),
            offered.Replace("preview.27","preview.26")})
        {
            bool rejected=false;
            try { DesktopOffer.Parse(invalidOffer,DesktopOffer.Version); } catch(InvalidDataException) { rejected=true; }
            Expect(rejected,"reject inconsistent or malformed desktop offer");
        }
        string Receipt(string state)=>System.Text.Json.JsonSerializer.Serialize(new {
            ticket="match",pid=31,state,checkedUtc="2026-12-14T17:00:00Z"});
        Expect(SelfUpdate.Match(Receipt("Ready"),"match",31)=="Ready" &&
            SelfUpdate.Match(Receipt("Ready"),"old",31)==null && SelfUpdate.Match(Receipt("Ready"),"match",32)==null,
            "both correlation ticket and process must match");
        foreach (var state in new[]{"Failed","Deferred","Unknown","Updated"})
        {
            bool cancelled=false;
            try { SelfUpdate.Match(Receipt(state),"match",31); } catch(IOException) { cancelled=true; }
            Expect(cancelled,"no exit without explicit readiness");
        }
        Expect(SelfUpdate.History(Receipt("Ready")).Contains("unconfirmed") &&
            SelfUpdate.History(Receipt("Updated")).Contains("verified") &&
            SelfUpdate.History(Receipt("RestartPending")).Contains("Restart pending"),"handoff and completion are distinct in History");
        string guard=Engine.Describe(new(Scope.Selected,true,false,["winget:Parsec.Parsec"]));
        Expect(guard.Contains("without closing") && guard.Contains("reopen") && !guard.Contains("Force can close"),"Parsec-only force preserves remote access");
        Expect(Engine.Describe(new(Scope.All,true,false)).Contains("Running clients are skipped") &&
            !Engine.Describe(new(Scope.Windows,false,false)).Contains("Parsec"),"Force All describes only relevant publisher work");
        Expect(Engine.Describe(new(Scope.Selected,false,false,["winget:Parsec.Parsec"])).Contains("check Parsec"),"ordinary selection only verifies Parsec");
        foreach(var action in new Request[] { new(Scope.All),new(Scope.All,true),new(Scope.Windows,true),
            new(Scope.Windows),new(Scope.ThirdParty),new(Scope.ThirdParty,true),new(Scope.CatchUp),
            new(Scope.CatchUp,true),new(Scope.Cancel),new(Scope.Selected,true,false,["winget:Microsoft.PowerShell"]),
            new(Scope.Selected,false,false,["scoop:beszel-agent"]) })
            Expect(!Engine.Describe(action).Contains("Continue?"),
                $"no confirmation for {action.Target} force={action.Force}");
        Expect(Engine.Describe(new(Scope.All,true,true)).Contains("countdown") &&
            Engine.Describe(new(Scope.CatchUp,true,true,Limit:3)).Contains("3 restarts"),"restart policy shown inline");
        var planner=new Planner(true,["winget:Microsoft.PowerShell"]);
        Expect(planner.Wake.IsChecked==true && planner.Power.SelectedIndex==0 &&
               planner.When.SelectedIndex==1 && planner.Hours.Text=="2","one-time defaults wake on and no power action");
        var canvas=(FrameworkElement)planner.Content;
        if (canvas is System.Windows.Controls.DockPanel panel) panel.Background=planner.Background;
        canvas.Measure(new Size(574,610)); canvas.Arrange(new Rect(0,0,574,610)); canvas.UpdateLayout();
        var plannerShot=new RenderTargetBitmap(574,610,96,96,PixelFormats.Pbgra32);
        plannerShot.Render(canvas);
        var plannerPng=new PngBitmapEncoder();
        plannerPng.Frames.Add(BitmapFrame.Create(plannerShot));
        using(var image=File.Create(Path.Combine(Path.GetDirectoryName(args[0])!,"planner.png"))) plannerPng.Save(image);
        foreach(var finish in Enum.GetValues<Finish>()){
            planner.Power.SelectedIndex=(int)finish;
            Expect(planner.Details.Text.Contains(Host.LockWarning)==(finish is Finish.Restart or Finish.Shutdown),
                $"planner discloses locked closure for explicit actions only ({finish})");
        }
        planner.Close();
        LockedPowerChecks.Run(Expect);
        TrayChecks.Run(Path.GetDirectoryName(args[0])!,Expect);
        var now=new DateTimeOffset(2026,12,21,18,0,0,TimeSpan.Zero);
        var planned=new OncePlan(Guid.NewGuid(),OncePlan.AfterDelay(now,2,15),
            new(Scope.Selected,true,Apps:["winget:Microsoft.PowerShell"]),Finish.Shutdown,true).Validate();
        var restoredPlan=System.Text.Json.JsonSerializer.Deserialize<OncePlan>(System.Text.Json.JsonSerializer.Serialize(planned))!.Validate();
        Expect(!restoredPlan.Due(now) && restoredPlan.Due(now.AddMinutes(135)) && restoredPlan.Expired(now.AddMinutes(165)) &&
            restoredPlan.Run.Apps![0]=="winget:Microsoft.PowerShell","plan round trip, due and expiry");
        Expect(OncePlan.AtClock(now,"10:30 PM").LocalDateTime.Hour==22,"local clock input");
        var moved=planned.Postpone(now);
        Expect(moved.Id!=planned.Id && moved.Start==planned.Start.AddMinutes(15) &&
               moved.After==planned.After && moved.Run==planned.Run && moved.Wake,"editing retires the old ticket and keeps the selected action");
        Expect(planned.Postpone(planned.Start.AddMinutes(2)).Start==planned.Start.AddMinutes(17),"postponing a late plan starts from now");
        foreach(var invalid in new[]{now.AddDays(31),now.AddMinutes(-30)}) {
            bool refused=false;
            try { (planned with {Start=invalid}).Postpone(now); }
            catch(Exception e) when(e is ArgumentException or InvalidOperationException) {refused=true;}
            Expect(refused,"postpone cannot revive an expired plan or exceed the scheduling limit");
        }
        Expect(!planned.Expired(planned.Start.AddMinutes(30).AddTicks(-1)) &&
               planned.Expired(planned.Start.AddMinutes(30)) && !planned.Due(planned.Start.AddTicks(-1)),"start and expiration boundaries");
        foreach(var finish in Enum.GetValues<Finish>()){
            Expect(!OncePlan.ShouldFinish(finish,false,true,true) && !OncePlan.ShouldFinish(finish,true,true,false),
                $"no {finish} on server or unfinished worker");
            Expect(OncePlan.ShouldFinish(finish,true,false,true)==(finish is Finish.Restart or Finish.Shutdown) &&
                   OncePlan.ShouldFinish(finish,true,true,true)==(finish!=Finish.None),"explicit power after a completed pass, independent of app failures");
        }
        Expect(!OncePlan.IsWorkstation("ServerNT") && !OncePlan.IsWorkstation("LanmanNT") &&
            !OncePlan.IsWorkstation(null) && OncePlan.IsWorkstation("WinNT"),"server and domain controller protection");
        Expect(Engine.HealthDue(true,null,null,null,null) && !Engine.HealthDue(false,null,null,null,null) &&
            !Engine.HealthDue(true,DesktopOffer.Version,null,null,null) && !Engine.HealthDue(true,null,"1",null,null) &&
            !Engine.HealthDue(true,null,null,"1",null) && !Engine.HealthDue(true,null,null,null,"1"),
            "per-build health check respects all sharing opt-outs and skips repeats");
        var updateDialog=new DesktopUpdate(window);
        Expect(window.Title=="Reparo" && updateDialog.Current.Text=="2.0.1 RC9" &&
            !window.DesktopVersion.Text.Contains("preview"),"public name and build use the file version");
        foreach (var offer in new[]{older,same,newer})
        {
            updateDialog.Display(offer);
            Expect(updateDialog.Offered.Text==DesktopOffer.DisplayVersion(offer.Available) && (updateDialog.Install.Visibility==Visibility.Visible)==offer.CanInstall,
                "only a newer verified release offers Install and reopen");
        }
        {
            var body=(FrameworkElement)updateDialog.Content;
            if (body is System.Windows.Controls.DockPanel frame) frame.Background=updateDialog.Background;
            var bounds=new Size(502,380);
            body.Measure(bounds);
            body.Arrange(new Rect(bounds));
            body.UpdateLayout();
            Expect(updateDialog.Details.ActualHeight>=60 && updateDialog.Install.ActualHeight>=32,"desktop confirmation text and action fit");
            var shot=new RenderTargetBitmap(502,380,96,96,PixelFormats.Pbgra32);
            shot.Render(body);
            var capture=new PngBitmapEncoder();
            capture.Frames.Add(BitmapFrame.Create(shot));
            using var file=File.Create(Path.Combine(Path.GetDirectoryName(args[0])!,"self-update.png"));
            capture.Save(file);
        }
        updateDialog.Close();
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
            bool startup=false;
            Host.ConfigureMenu(trayMenu,()=>clicks.Add("open"),()=>clicks.Add("scan"),Record,()=>clicks.Add("exit"),
                ()=>clicks.Add("history"),()=>clicks.Add("settings"),v=>startup=v,()=>clicks.Add("disable"),h=>clicks.Add("quiet"+h),
                ()=>startup,()=>new(Scope.CatchUp),()=>false,()=>true,()=>clicks.Add("clear"));
            foreach(System.Windows.Forms.ToolStripItem item in trayMenu.Items)
                if (item is System.Windows.Forms.ToolStripMenuItem entry) {
                    item.PerformClick();
                    foreach(System.Windows.Forms.ToolStripItem child in entry.DropDownItems) child.PerformClick();
                }
            Expect(startup,"tray startup toggle");
            Expect(string.Join("|",clicks)=="open|scan|-Update|-Force|-Force -AllowReboot|-CatchUp|-WindowsUpdate|-WindowsUpdate -Force|-ThirdParty|quiet1|quiet4|quiet24|quiet-1|quiet0|history|clear|settings|exit|disable","actual tray menu click routing");
        }
        clicks.Clear();
        window.Requested+=Record;
        window.Check+=()=>clicks.Add("scan");
        void Click(ButtonBase b) => b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent,b));
        Click(window.Selected);
        Click(window.Windows);
        Click(window.All);
        Click(window.Refresh);
        Expect(string.Join("|",clicks)=="-App winget:Mozilla.Firefox,winget:7zip.7zip -Force|-WindowsUpdate -Force|-Force|scan","forced dashboard actions keep exact targets and reboot disabled");
        clicks.Clear();
        window.Force.IsChecked=false;
        Click(window.Force);
        Click(window.Selected);
        Click(window.Windows);
        Click(window.All);
        Expect(string.Join("|",clicks)=="-App winget:Mozilla.Firefox,winget:7zip.7zip|-WindowsUpdate|-Update","ordinary dashboard actions omit Force");
        window.SetBusy(true,"Fixture in progress");
        Expect(!window.DesktopUpdates.IsEnabled && !window.All.IsEnabled && !window.Windows.IsEnabled && !window.Selected.IsEnabled && !window.Refresh.IsEnabled,"no concurrent maintenance through the dashboard");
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
        Expect(Engine.Arguments(new(Scope.Windows,true)) is ["-WindowsUpdate","-Force"] &&
            Engine.Describe(new(Scope.Windows,true)).Contains("public Windows Update") &&
            !Engine.Describe(new(Scope.Windows,true)).Contains("close matching") &&
            !Engine.Describe(new(Scope.ThirdParty,true)).Contains("WSUS"),"forced Windows stays scoped, with an explicit source");
        Expect(Engine.Arguments(new(Scope.Windows)) is ["-WindowsUpdate"],"Windows only");
        foreach(var request in new Request[]{new(Scope.Windows),new(Scope.Windows,true),new(Scope.CatchUp,true,true,Limit:2),new(Scope.Cancel)})
        {
            var outcome=Engine.Run(request).GetAwaiter().GetResult();
            Expect(!outcome.Success && outcome.Summary.Contains("Skipped") &&
                outcome.Summary.Contains("reparo "+string.Join(" ",Engine.Arguments(request))),
                request.Target+" returns the exact administrator command without a worker");
            bool refused=false;
            try { Engine.Worker(request); } catch(InvalidOperationException) { refused=true; }
            Expect(refused,request.Target+" cannot reach the normal worker");
        }
        foreach(var request in new Request[]{new(Scope.All),new(Scope.All,true,true),new(Scope.ThirdParty),
            new(Scope.Selected,true,false,["winget:Example.App"])})
        {
            var worker=Engine.Worker(request);
            Expect(!worker.UseShellExecute && worker.CreateNoWindow && string.IsNullOrEmpty(worker.Verb) &&
                worker.ArgumentList.Contains("-NonInteractive") && !worker.ArgumentList.Contains("-AllowReboot") &&
                !worker.ArgumentList.Contains("-DesktopOwner"),request.Target+" never requests elevation or restart");
        }
        Expect(Engine.ScheduleCommand(new(true,120,90,true)).Contains("-Mode SetSchedule -Minute 120 -Minutes 90 -Aggressive -Owner ") &&
            Engine.ScheduleCommand(new()).Contains("-Mode RemoveSchedule -Owner "),"schedule instructions require separate administrator action");
        Expect(Engine.Arguments(new(Scope.ThirdParty)) is ["-ThirdParty"],"third-party only");
        Expect(Engine.Arguments(new(Scope.Selected,true,false,window.Keys())) is ["-App","winget:Mozilla.Firefox,winget:7zip.7zip","-Force"],"exact selection across the desktop boundary");
        foreach(var invalid in new Request[]{new(Scope.Selected),new(Scope.Selected,true,true,window.Keys()),new(Scope.Selected,false,false,["winget:foo -Force"]),new(Scope.Windows,true,true)})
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
        const string valid="Test Browser   My.Browser    1.1  1.2 winget\n";
        Expect(Engine.Parse(valid+valid+"2 upgrades available.","winget",0) is {Partial:true,Apps.Length:0},"ambiguous IDs cannot run twice");
        Expect(Engine.Parse(valid+"No available upgrade found.","winget",0).Partial,"empty message must agree with the rows");
        Expect(Engine.Parse(valid+"1 upgrade available.","winget",1) is {Partial:true,Apps.Length:0},"failed source cannot authorize a partial queue");
        Expect(Engine.Parse(valid.Replace("1.2","1.2…")+"1 upgrade available.","winget",0) is {Partial:true,Apps.Length:0},"truncated version is never actionable");
        Expect(!Engine.Parse(valid.Replace("Test Browser","Test Brow…")+"1 upgrade available.","winget",0).Partial,"display-name truncation preserves an exact offer");
        Expect(Engine.Parse(valid.Replace("My.Browser","My.Brow…")+"1 upgrade available.","winget",0) is {Partial:true,Apps.Length:0},"truncated ID is never actionable");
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
        Expect(Engine.Arguments(new(Scope.CatchUp,true,true,Limit:3)) is ["-CatchUp","-Force","-AllowReboot","-MaxReboots","3"],"bounded Catch Up");
        Expect(Engine.Arguments(new(Scope.CatchUp,false,true)) is ["-CatchUp","-AllowReboot","-MaxReboots","5"],"restart independent of Force");
        Expect(Engine.Arguments(new(Scope.Cancel)) is ["-CancelCatchUp"],"cooperative cancellation");
        foreach(bool startup in new[]{true,false}) {
            Expect(Startup.ResolveTray(null,startup)==startup,"legacy pilot migration");
            Expect(Startup.ResolveTray(1,startup) && !Startup.ResolveTray(0,startup),"independent tray choice");
        }
        var rules=new Exclusion[]{new("winget:Mozilla.Firefox","Mozilla Firefox","Version","146.0.1")};
        var held=Exclusion.From(scan.Apps[0],"Lock");
        var locked=Host.Filter(scan,[held]);
        Expect(held.Version=="146.0" && locked.Apps[0].Patch.Label=="Locked" && !locked.Apps[0].Selectable &&
            held.Applies(scan.Apps[0] with {Available="150"}) && !held.Applies(scan.Apps[0] with {Source="msstore"}),"hold installed build by source across future offers");
        Expect((locked.Apps[0] with {Installed="147"}).Detail.Contains("146.0") &&
            !(scan.Apps[0] with {Installed="Unknown"}).CanLock,"hold survives drift and unknown versions cannot be locked");
        window.Display(locked);
        window.HideExcluded.IsChecked=true;
        Expect(window.Packages.Items.Count==4,"hide excludes locked entries");
        window.FilterBy.SelectedIndex=9;
        Expect(window.Packages.Items.Count==1 && !window.SelectAll.IsEnabled,"lock filter reveals holds with selection disabled");
        Click(window.ClearView);
        window.SelectAll.IsChecked=true;
        Click(window.SelectAll);
        window.FilterText.Text="7zip.";
        Expect(window.Keys() is ["winget:7zip.7zip"],"query scopes selection and deselects hidden entries");
        window.FilterText.Text="no such item";
        Expect(window.Keys().Length==0 && !window.Selected.IsEnabled && window.Empty.Visibility==Visibility.Visible,"empty filter is not an empty scan");
        Click(window.ClearView);
        window.Display(scan);
        Expect(window.Packages.Items.Count==5 && window.Keys().Length==0,"clear and unlock do not reselect hidden entries");
        var filtered=Host.Filter(scan,rules);
        Expect(filtered.Eligible==4 && !filtered.Apps[0].Selectable && filtered.Apps[1].Selectable,"only matching version excluded");
        Expect(!rules[0].Applies(scan.Apps[0] with { Available="147" }) && !rules[0].Applies(scan.Apps[0] with {Source="msstore"}),"version and source identity");
        Expect(new Preferences(true,true,SnoozedUntil:long.MaxValue).Notification(null,scan)=="","snooze preserves hovering");
        Expect(new WindowPlan(true,120,60,true,false).Arguments() is ["-Mode","SetSchedule","-Minute","120","-Minutes","60","-Aggressive"],"schedule restart separate");
        Expect(new WindowPlan().Arguments() is ["-Mode","RemoveSchedule"],"schedule opt out");
        var welcome=new Options(window,new(),false,false,new(),[],true);
        Expect(welcome.Manual.IsChecked==true && !welcome.SignIn && !welcome.ShowTray,"first run manual by default");
        welcome.Monitor.IsChecked=true;
        Expect(welcome.ShowTray && !welcome.SignIn,"monitor without sign-in");
        var options=new Options(window,new(),false,false,new(),rules);
        Expect(options.Selection()==new Preferences() && options.Plan()==new WindowPlan(),"default settings roundtrip");
        options.Duration.SelectedIndex=Array.IndexOf(WindowPlan.Lengths,90);
        options.At.SelectedIndex=47;
        Expect(options.Plan().Minutes==90 && options.WindowTime.Text.Contains("next day"),"90 minute window spans midnight");
        options.At.SelectedIndex=4;
        Expect((options.Plan() with { Enabled=true }).Arguments() is ["-Mode","SetSchedule","-Minute","120","-Minutes","90"] &&
            !options.WindowTime.Text.Contains("next day"),"90 minute schedule command");
        options.Duration.SelectedIndex=Array.IndexOf(WindowPlan.Lengths,120);
        Expect(options.Selection().ShareDiagnostics && welcome.WelcomeDiagnostics.IsChecked==true,"diagnostic disclosure and default");
        options.ShareDiagnostics.IsChecked=false;
        var folder=Path.GetDirectoryName(args[0])!;
        var cli=Directory.CreateTempSubdirectory("reparo-cli-");
        try {
            var active=Path.Combine(folder,"managed");
            string prepended=cli.FullName+@"\;"+active;
            Expect(Engine.ShellSelected(active+";other",active,cli.FullName),"managed shell first");
            Expect(Engine.ShellSelected(prepended,active,cli.FullName),"Reparo CLI prefix keeps PowerShell current");
            Expect(!Engine.ShellSelected("other;"+prepended,active,cli.FullName),"unknown command folder leaves update visible");
            File.WriteAllText(Path.Combine(cli.FullName,"pwsh.cmd"),"");
            Expect(!Engine.ShellSelected(prepended,active,cli.FullName),"shadowed shell stays visible");
        } finally {
            File.Delete(Path.Combine(cli.FullName,"pwsh.cmd"));
            cli.Delete();
        }
        var reportPath=Path.Combine(folder,"update_COMPLETE.log");
        using(var lease=OncePlan.HoldPlan(folder)){
            bool blocked=false;
            try { using var second=OncePlan.HoldPlan(folder); } catch(IOException){blocked=true;}
            Expect(blocked,"two desktop sessions cannot consume the same timer");
        }
        using(OncePlan.HoldPlan(folder)) Expect(true,"a completed plan releases its lock");
        bool Terminal(string status="COMPLETE",bool done=true,string id="update",string worker="command-success",
            string? machine=null,string? suffix=null)
        {
            var log=Path.Combine(folder,"update_"+(suffix??status)+".log");
            var receipt=new {
                schema="reparo-repair/1",platform="windows",host=machine??Environment.MachineName,run_id=id,
                parent=new {execution_finished=done,reported_status=status},finality=new {parent_finished=done},
                records=new {child=new {id="child",phase="worker",outcome=worker}},workers=new {child=new {id="child"}},
                desktop_report=new {Updated=Array.Empty<string>()}
            };
            File.WriteAllText(RunDetails.Receipt(log),System.Text.Json.JsonSerializer.Serialize(receipt));
            return RunDetails.Read(log)?.Terminal==true;
        }
        Expect(Terminal() && Terminal("FAILED",worker:"failed"),"both successful and failed terminal passes qualify for explicit power");
        Expect(!Terminal(done:false) && !Terminal("RUNNING") && !Terminal("FAILED",suffix:"COMPLETE"),"unfinished and inconsistent runs cannot trigger power");
        Expect(!Terminal(id:"stale") && !Terminal(machine:"wrong-host"),"require this machine and run");
        Expect(!Terminal(worker:"pending") && !Terminal(worker:"unknown"),"wait for a verifiable worker result");
        ActivityState ReadState(int failed,int blocked,int pending,int gaps,bool selected=false)
        {
            var sample=new {
                counts=new {failed,blocked,pending_unknown=pending,evidence_gaps=gaps},
                desktop_report=new {Skipped=new[]{new {Software="Demo",Reason="prompt-free user worker"}}},
                attention=new[]{new {backend="syslog",outcome="warning"}}
            };
            File.WriteAllText(RunDetails.Receipt(reportPath),System.Text.Json.JsonSerializer.Serialize(sample));
            return Engine.ClassifyUpdate(RunDetails.Read(reportPath),selected,false,true);
        }
        Expect(ReadState(0,0,0,0)==ActivityState.Finished,"telemetry warning and prose independent from installation");
        Expect(RunDetails.Read(reportPath) is {Terminal:false},"legacy reports display without authorizing power");
        Expect(ReadState(0,1,0,0)==ActivityState.Partial && ReadState(0,0,1,0)==ActivityState.Partial &&
               ReadState(0,0,0,1)==ActivityState.Partial && ReadState(0,0,0,0,true)==ActivityState.Partial,"partial work remains visible");
        Expect(ReadState(1,0,0,0)==ActivityState.Failed && Engine.ClassifyUpdate(null,false,false,true)==ActivityState.Failed,"failed packages and missing receipt cannot succeed");
        File.Delete(RunDetails.Receipt(reportPath));
        var local=new DiagnosticLog(folder);
        string log=Path.Combine(folder,"diagnostics.jsonl");
        File.WriteAllText(log,new string('x',DiagnosticLog.MaxBytes));
        local.Record(ActivityKind.Update,ActivityState.Failed,request:new(Scope.Selected,true,false,["private-app"]),
            scan:scan with {Issues=["private-detail"]},error:new IOException("private-token"));
        string row=File.ReadAllText(log);
        Expect(!row.Contains("private") && row.Contains("Failed") && !row.Contains("Firefox") &&
            File.Exists(Path.Combine(folder,"diagnostics.previous.jsonl")),"local diagnostics rotate and omit package and exception text");
        new DiagnosticLog(log).Record(ActivityKind.Scan,ActivityState.Started);
        Expect(File.ReadAllText(log)==row,"log write failure is isolated");
        options.StartupToggle.IsChecked=true;
        Expect(options.SignIn && !options.ShowTray,"startup without tray");
        Expect(!options.Minimize.IsEnabled && (string)options.Minimize.Content=="Minimize and close to system tray",
            "tray behavior has a single explicit switch that requires a tray");
        // This probe never takes focus, draws content, or registers a tray icon.
        var probe=new Window { ShowInTaskbar=false, ShowActivated=false, Opacity=0, Width=50, Height=50 };
        bool hideOnMinimize=true;
        Host.TrackMinimize(probe,()=>hideOnMinimize);
        probe.Show();
        probe.WindowState=WindowState.Minimized;
        Expect(!probe.IsVisible && probe.WindowState==WindowState.Normal,"minimize hides a normal window to tray");
        probe.Show();
        probe.WindowState=WindowState.Maximized;
        probe.WindowState=WindowState.Minimized;
        Expect(!probe.IsVisible && probe.WindowState==WindowState.Maximized,"minimize keeps maximized state for tray reopen");
        hideOnMinimize=false;
        // WPF won't show a maximized window with ShowActivated=false.
        probe.WindowState=WindowState.Normal;
        probe.Show();
        probe.WindowState=WindowState.Minimized;
        Expect(probe.IsVisible && probe.WindowState==WindowState.Minimized,"no tray or disabled preference keeps normal minimize");
        probe.Close();
        options.Tray.IsChecked=true;
        Click(options.Tray);
        options.Updates.IsChecked=true;
        options.Hours.SelectedIndex=0;
        Expect(options.Selection().Updates && !options.Selection().Reboot && options.Selection().Hours==1,"independent alert switches");
        Click(window.CatchUp);
        Expect(clicks[^1]=="-CatchUp -Force","dashboard Catch Up routing");
        var scratch=@"Software\ReparoDesktopChecks-"+Guid.NewGuid().ToString("N");
        try
        {
            using var registry=Microsoft.Win32.Registry.CurrentUser.CreateSubKey(scratch);
            registry.SetValue("AllowRestart",1);
            Expect(Preferences.Read(registry)==new Preferences(),"old blanket consent grants neither permission");
            foreach (bool catchUp in new[]{false,true})
            foreach (bool all in new[]{false,true})
            {
                options.CatchUpRestart.IsChecked=catchUp;
                options.ForceAllRestart.IsChecked=all;
                options.Limit.SelectedItem=3;
                options.Selection().Save(registry);
                var saved=Preferences.Read(registry);
                window.RestartSettings=saved;
                Expect(saved.CatchUpRestart==catchUp && saved.ForceAllRestart==all && !saved.ShareDiagnostics && !options.Plan().Reboot,
                    $"saved restart choices Catch Up={catchUp}, Force All={all}, schedule independent");
                Click(window.All);
                Expect(clicks[^1]==(all?"-Force -AllowReboot":"-Force"),"Force All reads only its switch");
                Click(window.CatchUp);
                Expect(clicks[^1]==(catchUp?"-CatchUp -Force -AllowReboot -MaxReboots 3":"-CatchUp -Force") &&
                    clicks[^1]==string.Join(" ",Engine.Arguments(saved.CatchUpRequest())),"Catch Up agrees with tray and limit");
                window.Force.IsChecked=false;
                Click(window.All);
                Expect(clicks[^1]=="-Update","regular Update ignores both switches");
                Click(window.CatchUp);
                Expect(clicks[^1]==(catchUp?"-CatchUp -AllowReboot -MaxReboots 3":"-CatchUp"),"ordinary Catch Up independent");
                window.Force.IsChecked=true;
            }
        }
        finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKey(scratch,false); }
        options.ForceAllRestart.IsChecked=options.CatchUpRestart.IsChecked=false;
        options.Limit.SelectedItem=5;
        window.RestartSettings=new();
        window.OnUpdates.IsEnabled=window.OnReboot.IsEnabled=false;
        window.Status.Text="Sample data     ·    Select individual apps above. Update all includes Windows and other configured sources.";
        // Measure and render the real WPF content without showing a window or starting a tray.
        var size=new Size(990,786);
        var page=(FrameworkElement)window.Content;
        page.Measure(size);
        page.Arrange(new Rect(size));
        page.UpdateLayout();
        var bmp=new RenderTargetBitmap((int)size.Width,(int)size.Height,96,96,PixelFormats.Pbgra32);
        bmp.Render(page);
        var png=new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(bmp));
        using (var f=File.Create(args[0])) png.Save(f);
        using(var self=System.Diagnostics.Process.GetCurrentProcess())
        {
            var sample=new LiveActivity(1,self.Id,self.StartTime.ToUniversalTime().Ticks.ToString(),Guid.NewGuid(),
                "Running","Checking software","",["01:04:00   Scanning","01:04:06   Installing updates"],2,1,0,0);
            var prefix=Path.Combine(Path.GetDirectoryName(args[0])!,$"reparo_TEST_{self.Id}_2026-12-15_020000");
            var running=prefix+"_RUNNING.log";
            File.WriteAllText(running,"");
            void Publish(LiveActivity a)=>File.WriteAllText(prefix+"_activity.json",System.Text.Json.JsonSerializer.Serialize(a));
            Publish(sample with {Start="0"});
            Expect(LiveActivity.Read(running)==null,"reused process cannot reattach a stale run");
            var worker=prefix+"_Winget_test.stdout.raw";
            File.WriteAllText(worker,"REPARO-ACTIVITY 2 5 Old\nREPARO-ACTIVITY 3 5 Visual Studio Code\r\n");
            Publish(sample with {Worker=Path.GetFileName(worker)});
            var snapshot=LiveActivity.Read(running);
            Expect(snapshot is {Index:3,Total:5,Label:"Visual Studio Code"},"read current package, not stale progress");
            window.ShowActivity(snapshot);
            Expect(window.Meter.Value==2 && !window.Meter.IsIndeterminate && window.Status.Text.Contains("2 updated"),"no speculative completions");
            page.Measure(size); page.Arrange(new Rect(size)); page.UpdateLayout();
            var live=new RenderTargetBitmap((int)size.Width,(int)size.Height,96,96,PixelFormats.Pbgra32);
            live.Render(page);
            var pixel=new byte[4];
            live.CopyPixels(new Int32Rect(30,20,1,1),pixel,4,0);
            Expect(pixel[3]!=0,"off-screen dashboard capture is not blank");
            PatchRow[] retry=[new("Failed","Firefox","Mozilla.Firefox","winget","146.0","146.0.1","network"),
                new("Failed","Missing","missing","winget","1","2","network")];
            Expect(window.RetryTargets(retry) is ["winget:Mozilla.Firefox"],"retry intersects exact IDs with current eligible offers");
            window.SetBusy(true,"Running");
            Expect(window.RetryTargets(retry).Length==0,"busy runs cannot retry");
            window.SetBusy(false,"Done");
            var shot=new PngBitmapEncoder();
            shot.Frames.Add(BitmapFrame.Create(live));
            using (var f=File.Create(Path.Combine(Path.GetDirectoryName(args[0])!,"activity.png"))) shot.Save(f);
            window.ShowActivity(sample);
            Expect(window.Meter.IsIndeterminate,"no percentage for unmeasured work");
            Publish(sample with {Worker="../"+Path.GetFileName(worker)});
            Expect(LiveActivity.Read(running)?.Total==0,"ignore worker paths outside session");
            File.Delete(running);
            Expect(LiveActivity.Read(running)==null,"completed log ends progress");
            File.WriteAllText(prefix+"_diagnostics.json",System.Text.Json.JsonSerializer.Serialize(new {diagnostics=new {trace=sample.Trace}}));
            Expect(Journal.FindTrace(prefix+"_COMPLETE.log")==sample.Trace,"diagnostic receipt associated with correct run");
            window.ShowActivity(null);
        }
        welcome.Manual.IsChecked=true;
        options.Tray.IsChecked=false;
        options.StartupToggle.IsChecked=false;
        options.Updates.IsChecked=false;
        options.Hours.SelectedIndex=2;
        Click(options.Tray);
        foreach(var pair in new[]{(welcome,"welcome"),(options,"settings"),(options,"updates"),(options,"schedule"),(options,"diagnostics")})
        {
            if (pair.Item2=="updates") options.Tabs.SelectedItem=options.UpdatesTab;
            if (pair.Item2=="diagnostics") { options.ShareDiagnostics.IsChecked=true; options.Tabs.SelectedItem=options.DiagnosticsTab; }
            if (pair.Item2=="schedule") options.Tabs.SelectedItem=options.ScheduleTab;
            var content=(FrameworkElement)pair.Item1.Content;
            var extent=new Size(670,609);
            content.Measure(extent);
            content.Arrange(new Rect(extent));
            content.UpdateLayout();
            var shot=new RenderTargetBitmap(670,609,96,96,PixelFormats.Pbgra32);
            shot.Render(content);
            var format=new PngBitmapEncoder();
            format.Frames.Add(BitmapFrame.Create(shot));
            using var output=File.Create(Path.Combine(Path.GetDirectoryName(args[0])!,pair.Item2+".png"));
            format.Save(output);
        }
        StatusChecks.Run(window,folder,Expect);
        welcome.Close();
        options.Close();
        window.Close();
        app.Shutdown();
        Console.WriteLine($"{passed} desktop checks passed");
    }
}
