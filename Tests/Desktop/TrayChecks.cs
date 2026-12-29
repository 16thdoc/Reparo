using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using Reparo.Desktop;
using Forms=System.Windows.Forms;

internal static class TrayChecks
{
    internal static void Run(string folder,Action<bool,string> expect)
    {
        var launcher=new Package("Hytale Launcher","HypixelStudios.Hytale","winget","1","2");
        var source=new Scan([launcher],0,false,[],DateTime.Now);
        var excluded=Host.Filter(source,[Exclusion.From(launcher,"Always")]);
        var status=new TrayStatus();
        // RC7 selected one item, exited successfully, and reported only a policy skip.
        var file=Path.Combine(folder,"reparo_TEST_tray_COMPLETE.log");
        File.WriteAllText(file,"Tray test");
        RunDetails Receipt(object[] items,int failed=0,int blocked=0,int pending=0,int gaps=0)
        {
            File.WriteAllText(RunDetails.Receipt(file),JsonSerializer.Serialize(new {
                counts=new {failed,blocked,pending_unknown=pending,evidence_gaps=gaps},
                desktop_report=new {Skipped=items}
            }));
            return RunDetails.Read(file)!;
        }
        var legacy=new {PackageId=launcher.Id,Software=launcher.Name,CurrentVersion="-",Version="-",Method="winget",Reason="Version locked."};
        var policy=new {PackageId=launcher.Id,Software=launcher.Name,CurrentVersion="1",Version="2",Method="winget",Reason="User preference",Excluded=true};
        var busy=new {PackageId="Other.App",Software="Other",Method="winget",Reason="Files in use.",Excluded=false};
        ActivityState Result(RunDetails details)=>Engine.ClassifyUpdate(details,true,false,true);
        var oldRun=Receipt([legacy]);
        status.Record(Result(oldRun)!=ActivityState.Finished);
        var badge=status.Describe(excluded);
        expect(badge.State==SealState.Ready && !badge.Text.Contains("Review results") && badge.Text.Contains("1 excluded"),
            "legacy selected Hytale exclusion with no other updates is ready");
        expect(oldRun.Rows.Single().State.Label=="Excluded" && ResultsWindow.Summary(oldRun.Rows)=="1 skipped",
            "history preserves the skipped item and reason");
        foreach(var mode in new[]{"Always","Once","Version","Lock"}){
            var filtered=Host.Filter(source,[Exclusion.From(launcher,mode)]);
            expect(filtered.Eligible==0 && filtered.Excluded==1 && status.Describe(filtered).State==SealState.Ready,
                $"{mode} alone never raises an alert");
        }
        var neutral=Receipt([policy]);
        expect(Result(neutral)==ActivityState.Finished && neutral.Rows.Single().IsExcluded,"typed policy skip");
        var restored=PatchHistory.Annotate([launcher],[new FileInfo(file)],null).Single();
        expect(restored.Selectable && restored.Patch.Label=="Pending","removed or consumed rule does not linger");
        expect(Result(Receipt([legacy,busy]))==ActivityState.Partial && Result(Receipt([policy,busy]))==ActivityState.Partial,
            "a real blocker alongside an exclusion still needs attention");
        expect(Result(Receipt([new {Reason="Version locked.",Excluded=false}]))==ActivityState.Partial &&
            Result(Receipt([new {Reason="Version locked.",Excluded="true"}]))==ActivityState.Partial &&
            Result(Receipt([new {Reason="Version locked file could not be replaced."}]))==ActivityState.Partial,
            "malformed or incidental lock descriptions are not policy skips");
        expect(Result(Receipt([policy],failed:1))==ActivityState.Failed &&
            Result(Receipt([policy],blocked:1))==ActivityState.Partial &&
            Result(Receipt([policy],pending:1))==ActivityState.Partial &&
            Result(Receipt([policy],gaps:1))==ActivityState.Partial &&
            Engine.ClassifyUpdate(neutral,true,true,true)==ActivityState.Partial &&
            Engine.ClassifyUpdate(neutral,true,false,false)==ActivityState.Failed,
            "failures, gaps, blocked and incomplete runs override exclusions");
        var reboot=excluded with {Reboot=true};
        status.Record(true);
        expect(status.Describe(reboot).State==SealState.Attention && status.Describe(reboot).Text.Contains("Review results"),
            "failure displays review alert");
        using var menu=new Forms.ContextMenuStrip();
        bool busyNow=false;
        int clears=0;
        void Unexpected()=>throw new Exception("Unexpected tray action");
        Host.ConfigureMenu(menu,Unexpected,Unexpected,_=>Unexpected(),Unexpected,Unexpected,Unexpected,
            _=>Unexpected(),Unexpected,_=>Unexpected(),()=>false,()=>new(Scope.CatchUp),()=>false,
            ()=>!busyNow && status.ShowAlert,()=>{clears++;status.Clear();});
        var clear=menu.Items.OfType<Forms.ToolStripMenuItem>().Single(m=>m.Text=="Clear tray status");
        busyNow=true;
        clear.PerformClick();
        expect(clears==0 && status.ShowAlert && status.Describe(excluded,updating:true).State==SealState.Updating &&
            status.Describe(excluded,catchUp:true).State==SealState.Updating &&
            status.Describe(excluded,checking:true).State==SealState.Checking,"activity wins even if the menu was already open");
        busyNow=false;
        clear.PerformClick();
        clear.PerformClick();
        expect(clears==1 && status.NeedsReview && !status.ShowAlert && status.Describe(excluded).State==SealState.Ready &&
            !status.Describe(excluded).Text.Contains("Review results"),"clear acknowledges only this alert and retains review details");
        expect(status.Describe(reboot).State==SealState.Reboot && status.Describe(reboot).Text.Contains("Reboot pending") &&
            status.Describe(source).State==SealState.Available && status.Describe(excluded with {Windows=2}).State==SealState.Available &&
            status.Describe(null).State==SealState.Unknown && status.Describe(excluded with {Issues=["incomplete"]}).State==SealState.Unknown,
            "clear preserves reboot, app, Windows and unknown status");
        status.Record(true);
        expect(status.Describe(excluded).State==SealState.Attention,"a later failure raises a fresh alert");
        status.Record(false);
        expect(!status.NeedsReview && !status.ShowAlert,"success retires the previous alert");
    }
}
