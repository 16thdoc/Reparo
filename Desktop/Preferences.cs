using Microsoft.Win32;
using System;
using System.Collections.Generic;

namespace Reparo.Desktop;

internal readonly record struct Preferences(bool Updates=false, bool Reboot=false)
{
    internal static Preferences Read()
    {
        using var key=Registry.CurrentUser.OpenSubKey(@"Software\Reparo\Desktop");
        return new(key?.GetValue("NotifyUpdates") is 1, key?.GetValue("NotifyReboot") is 1);
    }

    internal void Save()
    {
        using var key=Registry.CurrentUser.CreateSubKey(@"Software\Reparo\Desktop");
        key.SetValue("NotifyUpdates",Updates ? 1 : 0);
        key.SetValue("NotifyReboot",Reboot ? 1 : 0);
    }

    internal string Notification(Scan? last,Scan scan)
    {
        var lines=new List<string>();
        if (Updates && (scan.Apps.Length>0 || scan.Windows>0) &&
            (last==null || scan.Apps.Length>last.Apps.Length || (scan.Windows??0)>(last.Windows??0)))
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
    internal static bool CanManage(string? value)=>value==null || string.Equals(value,Command,StringComparison.OrdinalIgnoreCase);

    internal static void Set(bool enable)
    {
        using var key=Registry.CurrentUser.CreateSubKey(Path);
        if (!CanManage((string?)key.GetValue(Name,null,RegistryValueOptions.DoNotExpandEnvironmentNames)))
            throw new InvalidOperationException("Another installation owns the startup entry.");
        if (enable) key.SetValue(Name,Command);
        else key.DeleteValue(Name,false);
        if (Enabled!=enable) throw new InvalidOperationException("Startup readback failed.");
    }
}
