using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Reparo.Desktop;

internal record PatchState(string Label,string Reason="",int Attempts=0,string? Report=null)
{
    public string Badge=>Attempts>1 ? $"{Label}  ×{Attempts}" : Label;
    public string Ink=>Label switch {
        "Error" or "Blocked"=>"#822235", "Skipped" or "Check again" or "Restart app"=>"#805011",
        "Locked"=>"#644316", "Excluded"=>"#63585D", "New"=>"#325D32", "Updated"=>"#235845", _=>"#34556C" };
    public string Paper=>Label switch {
        "Error" or "Blocked"=>"#F7DDDA", "Skipped" or "Check again" or "Restart app"=>"#F8EAC7",
        "Locked"=>"#F4E4BC", "Excluded"=>"#EDE6E1", "New"=>"#E0EED3", "Updated"=>"#DBEBDC", _=>"#E1ECF0" };
}

internal record PatchRow(string Group,string Name,string Id,string Method,string Installed,string Available,string Reason)
{
    // Earlier receipts had only a reason. Recognize the specific Reparo messages,
    // never a general substring such as "lock" that could describe an installer.
    internal bool? PolicySkip {get;init;}
    internal bool IsExcluded=>Group=="Skipped" && (PolicySkip??(
        Reason is "Version locked." or "Reparo version lock configured" or "version lock" or
            "protected from Reparo-managed updates" or "Skipped once by your Reparo preference." or
            "Automatic updates disabled for this app." or "ScanSnap is excluded from Reparo-managed updates." or
            "Hytale Launcher updates invoke an interactive uninstall prompt and are excluded from unattended maintenance." ||
        (Known(Available) && Reason==$"Ignored version {Available}.") ||
        (Reason.StartsWith("Version locked to ",StringComparison.Ordinal) &&
            (Reason.EndsWith(". Unlock in Reparo to update.",StringComparison.Ordinal) ||
             Reason.EndsWith(". Review the changed version before unlocking.",StringComparison.Ordinal)))));
    internal string Source=>Method.ToLowerInvariant() switch {
        "winget/msstore" or "msstore" or "microsoft store"=>"msstore", _=>Method.ToLowerInvariant() };
    internal string Identity=>Source=="scoop" ? Name : Id;
    internal string Key=>Source+":"+Identity;
    internal static bool Known(string value)=>!string.IsNullOrWhiteSpace(value) && value!="-" && !value.Equals("unknown",StringComparison.OrdinalIgnoreCase);
    public string Software=>!string.IsNullOrWhiteSpace(Name)?Name:Id.Length>0?Id:"Unspecified item";
    public string Versions=>Known(Available)?(Known(Installed)?Installed+" → "+Available:"Offered "+Available):Known(Installed)?"Installed "+Installed:"";
    public string Caption=>string.Join("    ·    ",new[]{State.Label!=Group && Group is "Failed" or "Skipped" ? Group : "", Source switch {
        "winget"=>"WinGet","msstore"=>"Microsoft Store","scoop"=>"Scoop",_=>Method }, Versions}.Where(v=>v.Length>0));
    private bool Has(string value)=>Reason.Contains(value,StringComparison.OrdinalIgnoreCase);
    public PatchState State {
        get {
            if(Group=="Updated") return new("Updated");
            if(IsExcluded) return new("Excluded",Reason);
            if(Group=="Pending" && Has("Application restart required")) return new("Restart app",Reason);
            if(Group=="Pending" && Has("Installed version unverified")) return new("Check again",Reason);
            if(Group=="Skipped" && Has("optional executable absent")) return new("Unavailable","Optional tool unavailable in this session.");
            if(Has("SHA-256 mismatch")) return new("Error",Reason);
            if(Key.Equals("winget:Microsoft.PowerShell",StringComparison.OrdinalIgnoreCase) &&
              (Has("Runtime host protected") || Has("PowerShell deferred upgrade blocked")))
                return new("Blocked","Reparo protects its PowerShell runtime. Check the installer and channel before upgrading separately.");
            if(Has("No verified prompt-free user installer"))
            {
                if(Has("Portable ZIP requires separate validation"))
                    return new("Blocked","WinGet offered a portable ZIP archive. Verify the user installation, package version and publisher hash.");
                if(Has("User inventory did not return"))
                    return new("Blocked","The user inventory did not identify one exact upgrade. Check the package ID and source in the signed-in account.");
                if(Has("User manifest did not return"))
                    return new("Blocked","The user manifest did not identify a single installer type. Check the package source.");
                return new("Blocked","No verified unattended installer for this user. Review the publisher’s update options.");
            }
            if(Has("still running") || Has("files in use") || Has("file in use"))
                return new("Blocked",Name.Equals("beszel-agent",StringComparison.OrdinalIgnoreCase)
                    ?"The Beszel agent is running. Schedule service downtime before retrying."
                    :"Files are in use. Save work and close the app before retrying.");
            if(Has("Runtime host protected")) return new("Blocked","Reparo protects this runtime during selected updates.");
            if(Has("blocked") || Has("administrator privileges required") || Has("access denied")) return new("Blocked",Reason);
            return new(Group switch {"Failed"=>"Error","Skipped"=>"Skipped",_=>"Pending"},Reason);
        }
    }
    public string Explanation=>Group=="Updated" && Reason.Equals("updated",StringComparison.OrdinalIgnoreCase) ? "" : State.Reason.Length>0 ? State.Reason : Reason;
}

internal record RunDetails(PatchRow[] Rows,string[] Notes,string Restart,ActivityState Status=ActivityState.Partial)
{
    internal bool InstallerRestart {get;init;}
    internal bool Terminal {get;init;}
    // History may display older or incomplete receipts. Only a matching, finished
    // run with every child accounted for can authorize an unattended power action.
    private static bool IsTerminal(JsonElement root,string log)
    {
        static bool Field(JsonElement obj,string name,JsonValueKind kind,out JsonElement value) {
            value=default;
            return obj.ValueKind==JsonValueKind.Object && obj.TryGetProperty(name,out value) && value.ValueKind==kind;
        }
        static string? Text(JsonElement obj,string name)=>Field(obj,name,JsonValueKind.String,out var v)?v.GetString():null;
        var name=Path.GetFileNameWithoutExtension(log);
        int split=name.LastIndexOf('_');
        if(split<=0 || !Path.GetExtension(log).Equals(".log",StringComparison.OrdinalIgnoreCase)) return false;
        var status=name[(split+1)..];
        if(status is not ("COMPLETE" or "FAILED") || Text(root,"schema")!="reparo-repair/1" ||
            Text(root,"platform")!="windows" || Text(root,"run_id")!=name[..split] ||
            !string.Equals(Text(root,"host"),Environment.MachineName,StringComparison.OrdinalIgnoreCase) ||
            !Field(root,"parent",JsonValueKind.Object,out var parent) || Text(parent,"reported_status")!=status ||
            !Field(parent,"execution_finished",JsonValueKind.True,out _) ||
            !Field(root,"finality",JsonValueKind.Object,out var final) ||
            !Field(final,"parent_finished",JsonValueKind.True,out _) ||
            !Field(root,"workers",JsonValueKind.Object,out var workers) ||
            !Field(root,"records",JsonValueKind.Object,out var records)) return false;
        foreach(var worker in workers.EnumerateObject())
        {
            if(Text(worker.Value,"id")!=worker.Name ||
               !Field(records,worker.Name,JsonValueKind.Object,out var record) ||
               Text(record,"id")!=worker.Name || Text(record,"phase")!="worker" ||
               Text(record,"outcome") is not ("command-success" or "failed")) return false;
        }
        return true;
    }
    internal static readonly string[] Groups=["Failed","Pending","Skipped","Updated"];
    internal static string Receipt(string log)=>log[..log.LastIndexOf('_')]+"_repair.json";
    internal static RunDetails? Read(string log)
    {
        try {
            var f=new FileInfo(Receipt(log));
            if(!f.Exists || f.Length>8*1024*1024 || f.Attributes.HasFlag(FileAttributes.ReparsePoint)) return null;
            using var doc=JsonDocument.Parse(File.ReadAllBytes(f.FullName));
            var root=doc.RootElement;
            if(!root.TryGetProperty("desktop_report",out var report) || report.ValueKind!=JsonValueKind.Object) return null;
            var rows=new List<PatchRow>();
            foreach(var group in Groups)
            {
                if(!report.TryGetProperty(group,out var arr) || arr.ValueKind!=JsonValueKind.Array) continue;
                foreach(var row in arr.EnumerateArray())
                {
                    if(row.ValueKind!=JsonValueKind.Object) continue;
                    string Field(string key)=>row.TryGetProperty(key,out var v) && v.ValueKind==JsonValueKind.String ? v.GetString()!.Trim() : "";
                    if(Field("Method")=="wsl/apt" && Field("Reason").StartsWith("apt commands succeeded",StringComparison.OrdinalIgnoreCase)) continue;
                    rows.Add(new(group,Field("Software"),Field("PackageId"),Field("Method"),Field("CurrentVersion"),Field("Version"),Field("Reason")){
                        PolicySkip=row.TryGetProperty("Excluded",out var excluded)?excluded.ValueKind==JsonValueKind.True:null
                    });
                }
            }
            if(root.TryGetProperty("records",out var raw) && raw.ValueKind==JsonValueKind.Object)
            {
                var distros=new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
                foreach(var item in raw.EnumerateObject())
                {
                    var entry=item.Value;
                    if(entry.ValueKind!=JsonValueKind.Object || !entry.TryGetProperty("backend",out var b) || b.ValueKind!=JsonValueKind.String ||
                       b.GetString() is not string key || !key.StartsWith("WslApt:",StringComparison.OrdinalIgnoreCase) ||
                       !entry.TryGetProperty("outcome",out var o) || !o.ValueEquals("changed") ||
                       !entry.TryGetProperty("delta",out var d) || d.ValueKind!=JsonValueKind.Object ||
                       !d.TryGetProperty("effect",out var effect) || !effect.ValueEquals("version-change")) continue;
                    distros[key[7..]]=distros.GetValueOrDefault(key[7..])+1;
                }
                foreach(var (name,count) in distros.OrderBy(p=>p.Key))
                    rows.Add(new("Updated",name,"","WSL","","",$"{count} dependency updates verified"));
            }
            string[] notes=report.TryGetProperty("Notes",out var n) && n.ValueKind==JsonValueKind.Array
                ?n.EnumerateArray().Where(s=>s.ValueKind==JsonValueKind.String).Select(s=>s.ToString()).ToArray():[];
            string reboot=root.TryGetProperty("consequences",out var c) && c.ValueKind==JsonValueKind.Object &&
                c.TryGetProperty("os_reboot",out var r)?r.ToString():"";
            var state=ActivityState.Partial;
            if(root.TryGetProperty("counts",out var counts) && counts.ValueKind==JsonValueKind.Object)
            {
                int Count(string key)=>counts.TryGetProperty(key,out var v) && v.ValueKind==JsonValueKind.Number &&
                    v.TryGetInt32(out int value) && value>=0 ? value : -1;
                if(Count("failed")>0 || rows.Any(r=>r.Group=="Failed")) state=ActivityState.Failed;
                else if(Count("failed")==0 && Count("blocked")==0 && Count("pending_unknown")==0 &&
                        Count("evidence_gaps")==0 && !rows.Any(r=>r.Group=="Pending"))
                    state=ActivityState.Finished;
            }
            return new(rows.ToArray(),notes,reboot,state) {
                Terminal=IsTerminal(root,log),
                InstallerRestart=c.ValueKind==JsonValueKind.Object && c.TryGetProperty("installer_restart",out var ir) && ir.ToString()=="required"
            };
        } catch(Exception e) when(e is IOException or UnauthorizedAccessException or JsonException or InvalidOperationException or ArgumentException){return null;}
    }
}

internal static class PatchHistory
{
    internal static IEnumerable<FileInfo> Logs()
    {
        var logs=new List<FileInfo>();
        foreach(var dir in new[]{
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),"Reparo","Logs"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Reparo","Logs"),
            Path.Combine(WindowPlan.Root,"Logs")})
        {
            try {
                if(Directory.Exists(dir)) logs.AddRange(new DirectoryInfo(dir).EnumerateFiles("reparo_*.log")
                    .Where(f=>!f.Attributes.HasFlag(FileAttributes.ReparsePoint) &&
                        (f.Name.EndsWith("_COMPLETE.log") || f.Name.EndsWith("_FAILED.log") || f.Name.EndsWith("_STALE.log"))));
            } catch(Exception e) when(e is IOException or UnauthorizedAccessException){ }
        }
        return logs.OrderByDescending(f=>f.LastWriteTimeUtc);
    }
    internal static Package[] Annotate(Package[] current,IEnumerable<FileInfo> history,string? scoop)
    {
        var byKey=new Dictionary<string,List<(PatchRow Row,string Log)>>(StringComparer.OrdinalIgnoreCase);
        foreach(var file in history.Where(f=>!f.Name.EndsWith("_STALE.log")).Take(32))
        {
            var report=RunDetails.Read(file.FullName);
            if(report==null) continue;
            // Each source/package has at most one vote per run. Errors precede skips.
            foreach(var row in report.Rows.Where(r=>r.Identity.Length>0 && r.Source is "winget" or "msstore" or "scoop")
                .DistinctBy(r=>r.Key,StringComparer.OrdinalIgnoreCase))
            {
                // Selection can reject the runtime before it resolves either version.
                // This policy message is neither a versioned attempt nor a new offer.
                if(row.Group=="Skipped" && !PatchRow.Known(row.Installed) && !PatchRow.Known(row.Available) &&
                    row.Reason.Contains("Runtime host protected",StringComparison.OrdinalIgnoreCase)) continue;
                if(!byKey.TryGetValue(row.Key,out var found)) byKey[row.Key]=found=[];
                found.Add((row,file.FullName));
            }
        }
        var all=current.ToList();
        if(!string.IsNullOrWhiteSpace(scoop))
        {
            var agent=ScoopAgent(scoop);
            if(agent!=null) all.Add(agent);
            foreach(var records in byKey.Values)
            {
                var row=records[0].Row;
                if(row.Source=="scoop" && row.Group!="Updated" && !row.Name.Equals("beszel-agent",StringComparison.OrdinalIgnoreCase) && ConfirmScoop(row,scoop))
                    all.Add(new(row.Name,row.Name,"scoop",row.Installed,row.Available));
            }
        }
        return all.Select(p=>{
            PatchState? state=null;
            if(byKey.TryGetValue(p.Key,out var records))
            {
                bool Match(PatchRow row)=>PatchRow.Known(row.Installed) && PatchRow.Known(row.Available) &&
                    row.Installed==p.Installed && row.Available==p.Available;
                var (last,file)=records[0];
                // A consumed skip-once or removed rule should not mark a new scan
                // excluded. Only the active rules apply to current offers.
                if(Match(last) && !last.IsExcluded)
                {
                    int attempts=records.TakeWhile(r=>Match(r.Row) && !r.Row.IsExcluded && r.Row.Group!="Updated").Count();
                    state=last.Group=="Updated"
                        ?new("Check again","The same version is still offered after a reported update. Verify the installed version.",0,file)
                        :last.State with {Attempts=attempts,Report=file};
                }
            }
            return p with {Previous=state};
        }).OrderBy(p=>p.Name,StringComparer.CurrentCultureIgnoreCase).ToArray();
    }

    private static string ScoopMetadata(string dir,string name)
    {
        string current=Path.Combine(dir,"scoop-"+name);
        return File.Exists(current) ? current : Path.Combine(dir,name);
    }

    private static Package? ScoopAgent(string root)
    {
        try {
            if(!Path.IsPathFullyQualified(root)) return null;
            string dir=Path.Combine(root,"apps","beszel-agent","current");
            using var owner=JsonDocument.Parse(File.ReadAllBytes(ScoopMetadata(dir,"install.json")));
            if(owner.RootElement.GetProperty("bucket").GetString()!="beszel") return null;
            using var installed=JsonDocument.Parse(File.ReadAllBytes(ScoopMetadata(dir,"manifest.json")));
            using var offer=JsonDocument.Parse(File.ReadAllBytes(Path.Combine(root,"buckets","beszel","beszel-agent.json")));
            if(Version.TryParse(installed.RootElement.GetProperty("version").GetString(),out var old) &&
               Version.TryParse(offer.RootElement.GetProperty("version").GetString(),out var next) && next>old)
                return new("beszel-agent","beszel-agent","scoop",old.ToString(),next.ToString());
        } catch(Exception e) when(e is IOException or UnauthorizedAccessException or JsonException or KeyNotFoundException or InvalidOperationException or ArgumentException) {}
        return null;
    }
    // A Scoop report is never an executable target. Confirm the installed and
    // cached offer versions in the user's own bucket before showing a tracked row.
    private static bool ConfirmScoop(PatchRow row,string root)
    {
        static bool Safe(string value)=>Regex.IsMatch(value,@"\A[A-Za-z0-9][A-Za-z0-9_.+-]{0,126}\z") && !value.Contains("..");
        static string Field(string path,string property)
        {
            var file=new FileInfo(path);
            if(!file.Exists || file.Length>1024*1024 || file.Attributes.HasFlag(FileAttributes.ReparsePoint)) return "";
            using var doc=JsonDocument.Parse(File.ReadAllBytes(path));
            return doc.RootElement.TryGetProperty(property,out var v)?v.GetString()??"":"";
        }
        try {
            if(!Safe(row.Name) || !Path.IsPathFullyQualified(root) || !PatchRow.Known(row.Installed) || !PatchRow.Known(row.Available) ||
               row.Installed==row.Available) return false;
            string dir=Path.Combine(root,"apps",row.Name,"current");
            string bucket=Field(ScoopMetadata(dir,"install.json"),"bucket");
            if(!Safe(bucket) || Field(ScoopMetadata(dir,"manifest.json"),"version")!=row.Installed) return false;
            string folder=Path.Combine(root,"buckets",bucket);
            string leaf=row.Name+".json";
            return Field(Path.Combine(folder,"bucket",leaf),"version")==row.Available ||
                Field(Path.Combine(folder,leaf),"version")==row.Available;
        } catch(Exception e) when(e is IOException or UnauthorizedAccessException or JsonException or ArgumentException or InvalidOperationException){return false;}
    }
}
