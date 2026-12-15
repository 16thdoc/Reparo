using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace Reparo.Desktop;

internal record Job(string State,string Message,int Passes,int Restarts,int Limit,string Owner,string Id)
{
    internal static string FileName=>Path.Combine(WindowPlan.Root,"catchup.json");
    internal bool Active=>State is "Running" or "Countdown" or "Waiting" or "Restarting";
    internal string Summary=>$"Catch Up · {State}   |   Pass {Passes}   ·   Restarts {Restarts}/{Limit}\n{Message}";
    internal static Job? Read()
    {
        if (!File.Exists(FileName)) return null;
        return JsonSerializer.Deserialize<Job>(File.ReadAllText(FileName)) ?? throw new InvalidDataException("Unreadable Catch Up state.");
    }
}

internal static class Journal
{
    internal static string Report(string file)
    {
        var lines=File.ReadLines(file).SkipWhile(s=>!s.Contains("Pending reboot  |",StringComparison.Ordinal))
            .TakeWhile(s=>!s.Contains("REPARO-REPAIR-HANDOFF/1"))
            .Select(s=>System.Text.RegularExpressions.Regex.Replace(s,@"^\[[^\]]+\]\s?","")).ToArray();
        return lines.Length>0 ? string.Join(Environment.NewLine,lines) : "No final report in this log.";
    }

    internal static string Versions(string json)
    {
        using var doc=JsonDocument.Parse(json);
        var summary=new StringBuilder();
        if (!doc.RootElement.TryGetProperty("desktop_report",out var report)) return "";
        foreach(var name in new[]{"Updated","Failed","Skipped","Pending"})
        {
            if (!report.TryGetProperty(name,out var rows) || rows.ValueKind!=JsonValueKind.Array || rows.GetArrayLength()==0) continue;
            summary.AppendLine(name=="Updated" ? "Reported updates · installed → offered" : name);
            foreach(var row in rows.EnumerateArray())
            {
                string Get(string field)=>row.TryGetProperty(field,out var v)?v.ToString():"";
                var before=Get("CurrentVersion");
                var after=Get("Version");
                var delta=after is "" or "-" ? "" : $"    {(before.Length==0?"?":before)} → {after}";
                var why=Get("Reason");
                summary.AppendLine($"{Get("Software")}   [{Get("Method")}]{delta}"+(why.Length==0?"":"\n    "+why));
            }
            summary.AppendLine();
        }
        return summary.ToString();
    }
    internal static void Show(Dashboard owner)
    {
        var panel=new DockPanel { Margin=new Thickness(20) };
        var heading=new TextBlock { Text="Maintenance history",FontFamily=new FontFamily("Palatino Linotype"),FontSize=30,
            Foreground=Brushes.Maroon,Margin=new Thickness(0,0,0,14) };
        DockPanel.SetDock(heading,Dock.Top);
        panel.Children.Add(heading);
        if (SelfUpdate.LastAttempt() is string attempt)
        {
            var recent=new TextBlock { Text=attempt,TextWrapping=TextWrapping.Wrap,Foreground=Brushes.Maroon,
                Margin=new Thickness(0,0,0,14) };
            DockPanel.SetDock(recent,Dock.Top);
            panel.Children.Add(recent);
        }
        var list=new ListBox { Width=240,Margin=new Thickness(0,0,13,0),Background=Brushes.FloralWhite };
        var text=new TextBox { IsReadOnly=true,TextWrapping=TextWrapping.Wrap,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
            Padding=new Thickness(16),Background=Brushes.OldLace,Text="No completed sessions found." };
        panel.Children.Add(list);
        panel.Children.Add(text);
        var logs=new List<FileInfo>();
        foreach(var path in new[]{
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),"Reparo","Logs"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Reparo","Logs"),
            Path.Combine(WindowPlan.Root,"Logs")})
        {
            try
            {
                if (Directory.Exists(path)) logs.AddRange(new DirectoryInfo(path).EnumerateFiles("reparo_*.log")
                    .Where(f=>f.Name.EndsWith("_COMPLETE.log") || f.Name.EndsWith("_FAILED.log")));
            }
            catch(Exception e) { text.Text=e.Message; }
        }
        foreach(var item in logs.OrderByDescending(f=>f.LastWriteTime))
            list.Items.Add(new ListBoxItem{Content=item.LastWriteTime.ToString("MMM d, yyyy   HH:mm:ss")+
                (item.Name.EndsWith("_FAILED.log")?"   Failed":"   Complete"),Tag=item.FullName,Padding=new Thickness(5,8,0,8)});
        list.SelectionChanged+=(_,_)=>{
            if (list.SelectedItem is not ListBoxItem {Tag:string file}) return;
            try
            {
                var receipt=file[..file.LastIndexOf('_')]+"_repair.json";
                text.Text=(File.Exists(receipt)?Versions(File.ReadAllText(receipt)):"")+Report(file)+"\n\n"+file;
                text.ScrollToHome();
            }
            catch(Exception e) { text.Text=e.Message; }
        };
        if (list.Items.Count!=0) list.SelectedIndex=0;
        TitleBar.StyleWindow(new Window{Title="Reparo · Journal",Owner=owner,Content=panel,Width=950,Height=610,MinWidth=625,MinHeight=390,
            Background=owner.Page.Background,WindowStartupLocation=WindowStartupLocation.CenterOwner}).ShowDialog();
    }
}
