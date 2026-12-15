using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;

namespace Reparo.Desktop;

internal sealed record Preferences(bool Updates=false, bool Reboot=false, bool CloseToTray=true,
    bool AutoCheck=true, int Hours=6, bool Force=true, bool CatchUpRestart=false, bool ForceAllRestart=false, int Limit=5,
    long SnoozedUntil=0, bool Welcomed=false, bool ShareDiagnostics=true, bool HideExcluded=false)
{
    internal const string Key=@"Software\Reparo\Desktop";
    internal static readonly int[] Frequencies=[1,3,6,12,24];
    internal bool Snoozed=>SnoozedUntil>DateTimeOffset.UtcNow.ToUnixTimeSeconds();
    internal static long Snooze(int hours, DateTimeOffset now)=>hours switch {
        -1=>long.MaxValue, 0=>0, 24=>new DateTimeOffset(now.LocalDateTime.Date.AddDays(1)).ToUnixTimeSeconds(),
        1 or 4=>now.AddHours(hours).ToUnixTimeSeconds(), _=>throw new ArgumentException("Unknown snooze duration.") };

    internal static Preferences Read()
    {
        using var key=Registry.CurrentUser.OpenSubKey(Key);
        return Read(key);
    }

    // The old shared permission cannot express two independent choices.
    internal static Preferences Read(RegistryKey? key)
    {
        int Number(string name,int fallback)=>key?.GetValue(name) is int value ? value : fallback;
        int hours=Number("Hours",6);
        return new(Number("NotifyUpdates",0)==1,Number("NotifyReboot",0)==1,Number("CloseToTray",1)==1,
            Number("AutoCheck",1)==1,Frequencies.Contains(hours)?hours:6,Number("Force",1)==1,
            Number("CatchUpRestart",0)==1,Number("ForceAllRestart",0)==1,Math.Clamp(Number("MaxReboots",5),1,10),
            key?.GetValue("SnoozedUntil") as long? ?? 0,Number("Welcomed",0)==1,Number("ShareDiagnostics",1)==1,Number("HideExcluded",0)==1);
    }

    internal void Save()
    {
        using var key=Registry.CurrentUser.CreateSubKey(Key);
        Save(key);
    }

    internal void Save(RegistryKey key)
    {
        key.SetValue("HideExcluded",HideExcluded ? 1 : 0);
        key.SetValue("NotifyUpdates",Updates ? 1 : 0);
        key.SetValue("NotifyReboot",Reboot ? 1 : 0);
        key.SetValue("CloseToTray",CloseToTray ? 1 : 0);
        key.SetValue("AutoCheck",AutoCheck ? 1 : 0);
        key.SetValue("Hours",Hours);
        key.SetValue("Force",Force ? 1 : 0);
        key.SetValue("CatchUpRestart",CatchUpRestart ? 1 : 0);
        key.SetValue("ForceAllRestart",ForceAllRestart ? 1 : 0);
        key.SetValue("MaxReboots",Limit);
        key.SetValue("SnoozedUntil",SnoozedUntil,RegistryValueKind.QWord);
        key.SetValue("Welcomed",Welcomed ? 1 : 0);
        key.SetValue("ShareDiagnostics",ShareDiagnostics ? 1 : 0);
    }

    internal Request CatchUpRequest()=>new(Scope.CatchUp,Force,CatchUpRestart,Limit:Limit);
    internal string Notification(Scan? last,Scan scan)
    {
        if (Snoozed) return "";
        var lines=new List<string>();
        if (Updates && (scan.Eligible>0 || scan.Windows>0) &&
            (last==null || scan.Eligible>last.Eligible || (scan.Windows??0)>(last.Windows??0)))
            lines.Add($"{scan.AppText} · {scan.WindowsText}");
        if (Reboot && scan.Reboot==true && last?.Reboot!=true) lines.Add(scan.RestartText);
        return string.Join("\n",lines);
    }
}

internal static class Startup
{
    private const string Path=@"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string Name="Reparo Desktop";
    internal static string Command => $"\"{Environment.ProcessPath}\" --tray";
    private static string? Current => (string?)Registry.GetValue(@"HKEY_CURRENT_USER\"+Path,Name,null);
    internal static bool Enabled => string.Equals(Current,Command,StringComparison.OrdinalIgnoreCase);
    // Existing pilots used the Run value for both preferences. Preserve that
    // behavior until the first explicit change, then store the seal separately.
    internal static bool ResolveTray(object? value,bool legacy)=>value is int n ? n==1 : legacy;
    internal static bool Tray=>ResolveTray(Registry.GetValue(@"HKEY_CURRENT_USER\"+Preferences.Key,"Tray",null),Enabled);
    internal static void SetTray(bool value)
    {
        using var key=Registry.CurrentUser.CreateSubKey(Preferences.Key);
        key.SetValue("Tray",value ? 1 : 0);
        if (Tray!=value) throw new InvalidOperationException("Could not verify the tray setting.");
    }
    internal static bool CanManage(string? value)=>value==null || string.Equals(value,Command,StringComparison.OrdinalIgnoreCase);

    internal static void Set(bool enable)
    {
        using var key=Registry.CurrentUser.CreateSubKey(Path);
        if (!CanManage((string?)key.GetValue(Name,null,RegistryValueOptions.DoNotExpandEnvironmentNames)))
            throw new InvalidOperationException("Another installation owns the startup entry.");
        SetTray(Tray);
        if (enable) key.SetValue(Name,Command);
        else key.DeleteValue(Name,false);
        if (Enabled!=enable) throw new InvalidOperationException("Startup readback failed.");
    }
}

internal sealed record Exclusion(string Key,string Name,string Mode,string Version)
{
    internal bool Applies(Package p)=>string.Equals(Key,p.Key,StringComparison.OrdinalIgnoreCase) &&
        (Mode is "Lock" or "Once" or "Always" || (Mode=="Version" && Version==p.Available));
    internal string Reason=>Mode switch { "Lock"=>"Locked to "+Version, "Once"=>"Skip next update", "Always"=>"Automatic updates off", _=>"Ignoring "+Version };
    internal static Exclusion From(Package p,string mode)
    {
        if (mode=="Lock" && !p.CanLock) throw new InvalidOperationException("Check the installed version before locking.");
        return new(p.Key,p.Name,mode,mode=="Lock"?p.Installed:p.Available);
    }
    public override string ToString()=>$"{Name}  ·  {Reason}  ·  {Key}";
    internal static Exclusion[] Read()
    {
        using var key=Registry.CurrentUser.OpenSubKey(Preferences.Key);
        return JsonSerializer.Deserialize<Exclusion[]>(key?.GetValue("Exclusions") as string ?? "[]") ?? [];
    }
    internal static void Change(string key,Exclusion? replacement)
    {
        var rules=Read().Where(r=>!string.Equals(r.Key,key,StringComparison.OrdinalIgnoreCase)).ToList();
        if (replacement!=null) rules.Add(replacement);
        using var store=Registry.CurrentUser.CreateSubKey(Preferences.Key);
        store.SetValue("Exclusions",JsonSerializer.Serialize(rules),RegistryValueKind.String);
    }
}
