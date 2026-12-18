using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Reparo.Desktop;

internal static class StatusChecks
{
    // Explicit read-only check. No installs, dispatch, settings writes or raw logs in output.
    internal static void Inspect()
    {
        var scan=Host.Filter(Engine.Discover().GetAwaiter().GetResult(),Exclusion.Read());
        var app=new Application();
        var dashboard=new Dashboard();
        dashboard.Display(scan);
        Console.WriteLine($"Apps {scan.Eligible} tracked {scan.Tracked} partial {scan.Issues.Length} restart {scan.RestartText}");
        foreach(var p in scan.Apps.Where(p=>p.Id.Contains("beszel",StringComparison.OrdinalIgnoreCase) ||
            p.Id.Equals("Microsoft.PowerShell",StringComparison.OrdinalIgnoreCase)))
        {
            Console.WriteLine($"{p.Key} {p.Installed} -> {p.Available} {p.Patch.Label} attempts {p.Patch.Attempts} linked {p.Patch.Report!=null}");
            if(p.Patch.Report!=null)
            {
                var viewer=new ResultsWindow(dashboard,false,p.Patch.Report,"",p);
                Console.WriteLine($"Matched {((PatchRow)viewer.Rows.Items[0]).Key==p.Key} rows {viewer.Rows.Items.Count} reason {viewer.ActionText.Text.Length>0} retry {viewer.Retry.Visibility}");
                viewer.Close();
            }
        }
        var history=new ResultsWindow(dashboard,true,null,"");
        Console.WriteLine($"History {history.Sessions.Items.Count} runs. Latest {history.Rows.Items.Count} items.");
        history.Close();
        dashboard.Close();
        app.Shutdown();
    }

    private static void Render(Window window,string path,int width,int height)
    {
        var content=(FrameworkElement)window.Content;
        var size=new Size(width,height);
        content.Measure(size);
        content.Arrange(new Rect(size));
        content.UpdateLayout();
        var image=new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);
        image.Render(content);
        var format=new PngBitmapEncoder();
        format.Frames.Add(BitmapFrame.Create(image));
        using var output=File.Create(path);
        format.Save(output);
    }

    internal static void Run(Dashboard window,string folder,Action<bool,string> expect)
    {
        string root=Directory.CreateDirectory(Path.Combine(folder,"fixtures")).FullName;
        var scoop=Directory.CreateDirectory(Path.Combine(root,"apps","beszel-agent","current")).FullName;
        var bucket=Directory.CreateDirectory(Path.Combine(root,"buckets","beszel")).FullName;
        File.WriteAllText(Path.Combine(scoop,"install.json"),"""{"bucket":"beszel"}""");
        File.WriteAllText(Path.Combine(scoop,"manifest.json"),"""{"version":"0.18.7"}""");
        var offer=Path.Combine(bucket,"beszel-agent.json");
        File.WriteAllText(offer,"""{"version":"0.21.2"}""");
        FileInfo Log(string id,PatchRow[] rows,string result="COMPLETE")
        {
            var prefix=Path.Combine(root,"reparo_TEST_"+id);
            var log=prefix+"_"+result+".log";
            File.WriteAllText(log,"Pending reboot  |  Restart pending\nRecommended actions\n  Save your work and restart to finish applying updates.");
            File.WriteAllText(prefix+"_diagnostics.json",JsonSerializer.Serialize(new {diagnostics=new {trace=Guid.NewGuid()}}));
            var report=rows.GroupBy(r=>r.Group).ToDictionary(g=>g.Key,g=>g.Select(r=>new {
                Software=r.Name,PackageId=r.Id,r.Method,CurrentVersion=r.Installed,Version=r.Available,r.Reason }));
            File.WriteAllText(prefix+"_repair.json",JsonSerializer.Serialize(new {desktop_report=report}));
            return new FileInfo(log);
        }
        PatchRow shell=new("Failed","PowerShell 7","Microsoft.PowerShell","winget","7.6.11.0","7.7.1.0","PowerShell deferred upgrade blocked: owner/channel/technology is unverified.");
        PatchRow agent=new("Skipped","beszel-agent","","scoop","0.18.7","0.21.2","Instances of beszel-agent are still running.");
        PatchRow firefox=new("Failed","Mozilla Firefox","Mozilla.Firefox","winget","146.0","146.0.1","The download timed out. Check the connection and try again.");
        PatchRow terminal=new("Skipped","Windows Terminal","9N0DX20HK701","winget/msstore","1.23.12811","1.23.13401","Skipped by the publisher until the next check.");
        PatchRow windows=new("Pending","Windows security update","","Windows Update","","","Restart Windows to finish installation.");
        PatchRow zip=new("Updated","7-Zip","7zip.7zip","winget","25.00","25.01","Updated");
        var latest=Log("recent",[zip,windows,terminal,agent,shell,firefox],"FAILED");
        var previous=Log("prior",[firefox,shell,shell,agent]);
        var stale=Log("unfinished",[firefox with {Group="Updated"}],"STALE");
        var bad=Log("broken",[shell]);
        File.WriteAllText(Path.Combine(root,"reparo_TEST_broken_repair.json"),"{");
        static Package App(PatchRow r)=>new(r.Name,r.Id,r.Source,r.Installed,r.Available);
        Package[] scan=[App(shell),App(firefox),App(terminal),new("VLC media player","VideoLAN.VLC","winget","3.0.21","3.0.22")];
        var rejected=Log("guard",[shell with {Group="Skipped",Installed="-",Available="-",Reason="Runtime host protected during a selected run."}]);
        var rows=PatchHistory.Annotate(scan,[bad,stale,latest,rejected,previous],root);
        Package Find(string key)=>rows.Single(p=>p.Key==key);
        expect(Find("winget:Microsoft.PowerShell").Patch is {Label:"Blocked",Attempts:2},"protected runtime with distinct repeated reports");
        expect(PatchHistory.Annotate([App(shell)],[rejected],null).Single().Patch is {Label:"Pending",Attempts:0,Report:null},
            "unversioned runtime guard neither counts nor hides verified attempts");
        expect(Find("winget:Mozilla.Firefox").Patch is {Label:"Error",Attempts:2} && Find("winget:Mozilla.Firefox").Patch.Report==latest.FullName,"latest matching failure despite stale or unreadable files");
        expect(Find("msstore:9N0DX20HK701").Patch.Label=="Skipped","normalize Store method");
        expect(Find("winget:VideoLAN.VLC").Patch.Label=="Pending","pending without past attempt");
        expect(Find("scoop:beszel-agent") is {Selectable:true,CanExclude:false,Patch.Label:"Blocked"},"confirmed service blocker can retry through the dedicated adapter");
        expect((Find("winget:Mozilla.Firefox") with {Rule="Ignore this version"}).Patch.Label=="Excluded","rules override older results");
        var offerChanged=App(firefox) with {Available="147.0"};
        var changed=PatchHistory.Annotate([offerChanged,App(firefox) with {Source="msstore"},App(firefox) with {Installed="145.0"},
            App(firefox) with {Id="Another.Firefox"},App(zip)],[latest],null);
        expect(changed.Count(p=>p.Patch.Label=="Pending")==4 && changed.Single(p=>p.Id=="7zip.7zip").Patch.Label=="Check again","source, ID and both versions are required, still offered success is flagged");
        var endor=agent with {Method="winget",Id="henrygd.beszel-agent",Installed="0.21.0",Reason="No verified prompt-free user installer. Review the package with its publisher."};
        var archive=endor with {Reason="No verified prompt-free user installer. Portable ZIP requires separate validation."};
        expect(archive.State.Label=="Blocked" && archive.Explanation.Contains("ZIP archive"),"user archive guard is distinct in results");
        expect((endor with {Reason="No verified prompt-free user installer. User inventory did not return exactly one matching upgrade."}).Explanation.Contains("inventory"),"inventory issue shown in results");
        expect((endor with {Reason="No verified prompt-free user installer. User manifest did not return a single readable installer type."}).Explanation.Contains("manifest"),"manifest issue shown in results");
        var later=Log("another",[endor]);
        expect(PatchHistory.Annotate([App(endor),App(firefox)],[later,latest],null).All(p=>p.Patch.Label is "Blocked" or "Error"),"unrelated package results survive a selected run");
        File.WriteAllText(offer,"""{"version":"0.22.0"}""");
        expect(PatchHistory.Annotate([],[latest],root).Single() is {Available:"0.22.0",Previous:null},"changed offer clears old service failure");
        expect(Engine.CoveredShell(App(shell),new Version("7.7.1")) &&
            !Engine.CoveredShell(App(shell),new Version("7.7.0")) && !Engine.CoveredShell(App(shell),null) &&
            !Engine.CoveredShell(App(shell) with {Source="msstore"},new Version("7.7.1")) &&
            !Engine.CoveredShell(App(shell) with {Available="7.7.1.1"},new Version("7.7.1")),
            "only verified stable runtime covers a matching MSI offer");
        expect(Engine.Arguments(new Request(Scope.Selected,false,false,["scoop:beszel-agent"])).Last()=="scoop:beszel-agent","bounded Scoop target");
        bool invalid=false;
        try { Engine.Arguments(new Request(Scope.Selected,false,false,["scoop:arbitrary"])); } catch(ArgumentException) { invalid=true; }
        expect(invalid,"other Scoop entries remain read only");
        File.WriteAllText(Path.Combine(scoop,"scoop-install.json"),"""{"bucket":"beszel"}""");
        File.WriteAllText(Path.Combine(scoop,"scoop-manifest.json"),"""{"version":"0.21.2"}""");
        expect(PatchHistory.Annotate([],[latest],root).Single() is {Installed:"0.21.2",Available:"0.22.0"},
            "current Scoop metadata supersedes legacy files");
        var current=new Scan(rows,2,true,[],DateTime.Now);
        var newer=current with {Apps=[offerChanged]};
        expect(newer.MarkNew(current).Apps[0].Patch.Label=="New" && newer.MarkNew(null).Apps[0].Patch.Label=="Pending" &&
            newer.MarkNew(current with {Issues=["partial"]}).Apps[0].Patch.Label=="Pending","new offer only between complete checks");
        window.Display(current.MarkNew(current with {Apps=scan[..3]}));
        window.Results.Visibility=Visibility.Visible;
        window.Results.Content="View results";
        window.SetBusy(false,"Click a past result for details. Right-click an app for exclusions. Update all includes Windows.");
        expect(window.RetryTargets([firefox,shell,agent,terminal,firefox]) is ["winget:Mozilla.Firefox"],"no blocked, skipped, tracked or duplicate retries");
        Render(window,Path.Combine(folder,"patches.png"),990,786);
        var viewer=new ResultsWindow(window,false,latest.FullName,"");
        Render(viewer,Path.Combine(folder,"results.png"),930,620);
        expect(viewer.Rows.Items.Count==6 && viewer.Restart.Text=="Restart pending" && viewer.Copy.Visibility==Visibility.Visible &&
            viewer.Retry.Visibility==Visibility.Visible && viewer.Technical.Text.Contains("146.0 → 146.0.1"),"structured report, diagnostic ID, eligible retry and version changes");
        viewer.Issues.IsChecked=true;
        expect(viewer.Rows.Items.Count==1,"failed filter isolates installer errors");
        viewer.Blocked.IsChecked=true;
        expect(viewer.Rows.Items.Count==2,"blocked items separate from errors");
        var staged=windows with {Reason="Application restart required. Fully quit and reopen the app, then check again."};
        var absent=terminal with {Reason="optional executable absent in this context"};
        expect(ResultsWindow.Category(staged)=="Restart app" && ResultsWindow.Category(absent)=="Unavailable" &&
            ResultsWindow.Summary([agent,firefox,zip,staged,absent]).Contains("1 failed"),"separate pending activation and missing tools");
        expect(window.RetryTargets([firefox with {Reason="Installer SHA-256 mismatch (HRESULT 0x8A150011)."}]).Length==0,"no blind retry after hash mismatch");
        viewer.Skipped.IsChecked=true;
        expect(viewer.Rows.Items.Count==1,"skipped filter separates actionable blockers");
        viewer.Details.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
        expect(viewer.Technical.Visibility==Visibility.Visible && viewer.Technical.Text.Contains("owner/channel/technology"),"technical reason retained");
        viewer.Close();
        var focused=new ResultsWindow(window,false,latest.FullName,"",Find("scoop:beszel-agent"));
        expect(focused.Retry.Visibility==Visibility.Collapsed && ((PatchRow)focused.Rows.Items[0]).Key==agent.Key,"focus cannot retry a different app");
        focused.Close();
        var fallback=new ResultsWindow(window,false,bad.FullName,"Worker failed. Review this run.");
        expect(fallback.Message.Text.StartsWith("Worker failed") && fallback.Retry.Visibility==Visibility.Collapsed,"text fallback on damaged receipt");
        fallback.Close();
        var interrupted=new ResultsWindow(window,false,stale.FullName,"");
        expect(interrupted.Heading.Text.Contains("interrupted") && interrupted.Retry.Visibility==Visibility.Collapsed,"interrupted runs cannot retry");
        interrupted.Close();
        window.Display(newer);
        expect(window.RetryTargets([firefox]).Length==0,"changed offer blocks old retries");
    }
}
