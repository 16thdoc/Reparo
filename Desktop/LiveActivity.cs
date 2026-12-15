using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Reparo.Desktop;

// Display-only. A log entry must never become a command, a retry or a process control.
internal sealed record LiveActivity(int Schema,int Pid,string Start,Guid Trace,string Stage,string Label,
    string Worker,string[] History,int Updated,int Skipped,int Failed,int Pending)
{
    internal string Session {get;init;}="";
    internal int Index {get;init;}
    internal int Total {get;init;}
    internal string Title=>Total>0 ? $"WinGet   ·   {Index} of {Total}   ·   {Label}" : $"{Stage}   ·   {Label}";
    internal string Counts=>$"{Updated} updated     {Skipped} skipped     {Failed} failed     {Pending} pending";
    internal static string[] Roots=>new[]{
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),"Reparo","Logs"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Reparo","Logs"),
        Path.Combine(WindowPlan.Root,"Logs")};
    private static readonly JsonSerializerOptions Options=new(){PropertyNameCaseInsensitive=true,MaxDepth=8};

    internal static LiveActivity? Find()
    {
        foreach(var root in Roots.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            try {
                foreach(var file in new DirectoryInfo(root).EnumerateFiles("reparo_*_RUNNING.log")
                    .OrderByDescending(f=>f.LastWriteTimeUtc).Take(12))
                    if (Read(file.FullName) is {} current) return current;
            } catch(Exception) { /* Some sessions belong to other accounts. */ }
        }
        return null;
    }

    internal static LiveActivity? Read(string file)
    {
        try {
            if (!file.EndsWith("_RUNNING.log",StringComparison.Ordinal) || !File.Exists(file)) return null;
            var session=file[..^"_RUNNING.log".Length];
            var data=new FileInfo(session+"_activity.json");
            if (!data.Exists || data.Length>65536 || data.Attributes.HasFlag(FileAttributes.ReparsePoint)) return null;
            var a=JsonSerializer.Deserialize<LiveActivity>(File.ReadAllBytes(data.FullName),Options);
            if (a is not {Schema:1,History.Length:<=24,Label.Length:<=140,Stage.Length:<=32} || a.Trace==Guid.Empty ||
                !Regex.IsMatch(Path.GetFileName(session),@"^reparo_.+_"+a.Pid+@"_\d{4}-\d{2}-\d{2}_\d{6}$")) return null;
            using var process=Process.GetProcessById(a.Pid);
            if (process.StartTime.ToUniversalTime().Ticks.ToString()!=a.Start || process.HasExited) return null;
            return (a with {Session=session}).Step();
        } catch(Exception) {return null;}
    }

    private LiveActivity Step()
    {
        if (string.IsNullOrEmpty(Worker) || !Worker.StartsWith(Path.GetFileName(Session)+"_",StringComparison.Ordinal)
            || !Regex.IsMatch(Worker,@"^[\w.-]+\.stdout\.raw$")) return this;
        try {
            var file=new FileInfo(Path.Combine(Path.GetDirectoryName(Session)!,Worker));
            if (!file.Exists || file.Attributes.HasFlag(FileAttributes.ReparsePoint)) return this;
            using var input=new FileStream(file.FullName,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);
            var bytes=new byte[Math.Min(32768,input.Length)];
            input.Position=(input.Length-bytes.Length)&~1L;
            var n=input.Read(bytes);
            string text=(n>1 && (bytes[1]==0 || bytes[0]==255)?Encoding.Unicode:Encoding.UTF8).GetString(bytes,0,n);
            var matches=Regex.Matches(text,@"(?m)^\uFEFF?REPARO-ACTIVITY (\d{1,5}) (\d{1,5}) ([^\r\n]{1,80})\r?$");
            if (matches.Count==0) return this;
            var m=matches[^1];
            int index=int.Parse(m.Groups[1].Value), total=int.Parse(m.Groups[2].Value);
            if (index>0 && index<=total) return this with {Index=index,Total=total,Label=m.Groups[3].Value};
        } catch(Exception) { /* A worker may close and remove its temporary file at any time. */ }
        return this;
    }
}
