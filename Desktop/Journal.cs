using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;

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
    internal static Guid? FindTrace(string file)
    {
        try
        {
            var info=new FileInfo(file[..file.LastIndexOf('_')]+"_diagnostics.json");
            if (!info.Exists || info.Length>256*1024 || info.Attributes.HasFlag(FileAttributes.ReparsePoint)) return null;
            using var doc=JsonDocument.Parse(File.ReadAllBytes(info.FullName));
            return doc.RootElement.GetProperty("diagnostics").GetProperty("trace").GetGuid();
        }
        catch(Exception) { return null; }
    }

    internal static void CopyId(Guid id)
    {
        try { Clipboard.SetText(id.ToString()); }
        catch(System.Runtime.InteropServices.ExternalException) {
            MessageBox.Show("Clipboard is busy. Select the ID in the report to copy it manually.","Reparo");
        }
    }

    internal static string WithTrace(string file,string report)=>
        FindTrace(file) is Guid id ? "Diagnostic ID    "+id+"\n\n"+report : report;

    internal static string Report(string file)
    {
        var lines=File.ReadLines(file).SkipWhile(s=>!s.Contains("Pending reboot  |",StringComparison.Ordinal))
            .TakeWhile(s=>!s.Contains("REPARO-REPAIR-HANDOFF/1"))
            .Select(s=>System.Text.RegularExpressions.Regex.Replace(s,@"^\[[^\]]+\]\s?","")).ToArray();
        return lines.Length>0 ? string.Join(Environment.NewLine,lines) : "No final report in this log.";
    }

    internal static void Show(Dashboard owner)=>new ResultsWindow(owner,true,null,"").ShowDialog();
    internal static void ShowResult(Dashboard owner,string? file,string fallback,Package? focus=null)=>
        new ResultsWindow(owner,false,file,fallback,focus).ShowDialog();
}
