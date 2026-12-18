using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace Reparo.Desktop;

public partial class ResultsWindow : Window
{
    private readonly Dashboard dashboard;
    private readonly bool history;
    private PatchRow[] rows=[];
    private PatchRow[] candidates=[];
    private string[] targets=[];
    private Guid? trace;
    private string empty="";

    internal ResultsWindow(Dashboard owner,bool showHistory,string? file,string fallback,Package? focus=null)
    {
        InitializeComponent();
        dashboard=owner;
        if(owner.IsLoaded) Owner=owner;
        history=showHistory;
        if(history){Width=1060;MinWidth=865;Title="Reparo   ·   Maintenance history";}
        TitleBar.StyleWindow(this);
        foreach(var button in FilterBar.Children.OfType<RadioButton>()) button.Checked+=(_,_)=>Filter();
        Details.Click+=(_,_)=>ShowDetails(Technical.Visibility!=Visibility.Visible);
        Copy.Click+=(_,_)=>{if(trace.HasValue) Journal.CopyId(trace.Value);};
        Retry.Click+=(_,_)=>{
            if(targets.Length==0)return;
            Close();
            dashboard.Retry(candidates,targets);
        };
        if(!history)
        {
            Navigation.Visibility=Visibility.Collapsed;
            Display(file,fallback,focus);
            return;
        }
        Self.Text=SelfUpdate.LastAttempt()??"";
        int initial=-1;
        foreach(var f in PatchHistory.Logs())
        {
            var status=f.Name.EndsWith("_STALE.log")?"Interrupted":f.Name.EndsWith("_FAILED.log")?"Failed":"Complete";
            // Do not open on a successful CLI self-check with no package report.
            if(initial<0 && (status!="Complete" || File.Exists(RunDetails.Receipt(f.FullName)))) initial=Sessions.Items.Count;
            var title=new StackPanel();
            title.Children.Add(new TextBlock {Text=f.LastWriteTime.ToString("MMM d, yyyy   HH:mm:ss"),FontWeight=FontWeights.SemiBold});
            title.Children.Add(new TextBlock {Text=status,FontSize=12,Foreground=status=="Complete"?Brushes.DarkSlateGray:Brushes.Maroon});
            Sessions.Items.Add(new ListBoxItem {Content=title,Tag=f.FullName});
        }
        Sessions.SelectionChanged+=(_,_)=>{
            if(Sessions.SelectedItem is ListBoxItem {Tag:string name}) Display(name,"",null);
        };
        if(Sessions.Items.Count==0) Display(null,"No completed maintenance runs found.",null);
        else
        {
            Sessions.SelectedIndex=Math.Max(0,initial);
            Sessions.ScrollIntoView(Sessions.SelectedItem);
        }
    }

    private void ShowDetails(bool show)
    {
        Technical.Visibility=show?Visibility.Visible:Visibility.Collapsed;
        Details.Content=show?"Back to summary":"Technical details";
        if(show){Technical.ScrollToHome();Technical.Focus();}
    }

    internal static string Category(PatchRow row)=>row.State.Label switch {
        "Blocked"=>"Blocked", "Restart app"=>"Restart app", "Unavailable"=>"Unavailable",
        _=>row.Group=="Failed"?"Issues":row.Group };

    internal static string Summary(IEnumerable<PatchRow> rows)
    {
        var counts=rows.GroupBy(Category).ToDictionary(g=>g.Key,g=>g.Count());
        return string.Join("   ·   ",new[]{"Updated","Issues","Blocked","Restart app","Pending","Skipped","Unavailable"}
            .Where(counts.ContainsKey).Select(key=>$"{counts[key]} {(key=="Issues"?"failed":key.ToLowerInvariant())}"));
    }
    private void Filter()
    {
        ShowDetails(false);
        var filter=FilterBar.Children.OfType<RadioButton>().FirstOrDefault(b=>b.IsChecked==true)?.Tag as string;
        var displayed=rows.Where(r=>filter is null or "All" || Category(r)==filter).ToArray();
        Rows.ItemsSource=displayed;
        if(displayed.Length>0) Rows.ScrollIntoView(displayed[0]);
        Message.Text=rows.Length==0?empty:"No items in this category.";
        Message.Visibility=displayed.Length==0?Visibility.Visible:Visibility.Collapsed;
    }

    private void Display(string? file,string fallback,Package? focus)
    {
        var interrupted=file?.EndsWith("_STALE.log",StringComparison.OrdinalIgnoreCase)==true;
        var data=file==null?null:RunDetails.Read(file);
        var report=fallback;
        var stamp="";
        trace=file==null?null:Journal.FindTrace(file);
        if(file!=null)
        {
            try {
                var info=new FileInfo(file);
                if(!info.Exists || info.Attributes.HasFlag(FileAttributes.ReparsePoint)) throw new IOException();
                var span=info.LastWriteTimeUtc-info.CreationTimeUtc;
                stamp=info.LastWriteTime.ToString("MMMM d, yyyy    ·    h:mm:ss tt")+
                    (span.TotalSeconds>=0?$"    ·    Duration {(int)span.TotalHours:00}:{span.Minutes:00}:{span.Seconds:00}":"");
                if(string.IsNullOrEmpty(report)) report=Journal.Report(file);
            }
            catch(Exception e) when(e is IOException or UnauthorizedAccessException){
                if(report.Length==0)report="This log is unavailable. Check the run in History before retrying.";
            }
        }
        if(trace==null && report.StartsWith("Diagnostic ID    ",StringComparison.Ordinal) &&
            Guid.TryParse(report.Split('\n')[0]["Diagnostic ID    ".Length..],out var guid)) trace=guid;
        Copy.Visibility=trace.HasValue?Visibility.Visible:Visibility.Collapsed;
        Copy.ToolTip=trace?.ToString();
        string[] lines=report.Split('\n').Select(t=>t.TrimEnd()).ToArray();
        var restart=lines.FirstOrDefault(t=>t.StartsWith("Pending reboot  |",StringComparison.OrdinalIgnoreCase))?.Split('|').Last().Trim();
        Restart.Text=restart is {Length:>0}?restart:data?.Restart switch {
            "pending" or "required"=>"Restart pending", _=>"Restart status unknown"};
        var actions=lines.SkipWhile(t=>!t.Equals("Recommended actions",StringComparison.OrdinalIgnoreCase)).Skip(1)
            .TakeWhile(t=>t.StartsWith(' ')).Select(t=>t.Trim()).Where(t=>t.Length>0 && t!="None");
        var notes=data?.Notes??[];
        rows=(data?.Rows??[]).OrderByDescending(r=>focus!=null && r.Key.Equals(focus.Key,StringComparison.OrdinalIgnoreCase))
            .ThenBy(r=>Category(r) switch {"Issues"=>0,"Blocked"=>1,"Restart app"=>2,"Pending"=>3,"Skipped"=>4,"Unavailable"=>6,_=>5}).ToArray();
        string? advice=interrupted?"Interrupted run. Check availability again before retrying.":
            report.Contains("Skipped automatic restart.",StringComparison.Ordinal)?"Automatic restart skipped. Administrator privileges required.":
            focus?.Patch.Reason??notes.FirstOrDefault(n=>n.StartsWith("Policy blocks") || n.StartsWith("Could not read Windows Update policy") ||
                n.StartsWith("Windows Update ") && n.Contains(" failed."))??actions.FirstOrDefault()??notes.FirstOrDefault();
        ActionText.Text=advice;
        ActionText.ToolTip=advice;
        Advice.Visibility=string.IsNullOrWhiteSpace(advice)?Visibility.Collapsed:Visibility.Visible;
        Heading.Text=focus?.Name??(interrupted?"Run interrupted":history?"Maintenance history":"Update results");
        When.Text=stamp.Length>0?stamp:"Latest recorded response";
        empty=string.IsNullOrWhiteSpace(report) || report=="No final report in this log."?"No package summary was recorded for this run.":report;
        Technical.Text=string.Join("\n\n",new[]{trace.HasValue && !report.StartsWith("Diagnostic ID    ",StringComparison.Ordinal)?"Diagnostic ID    "+trace:null,
            string.Join("\n",rows.Select(r=>r.Group+"   "+r.Software+"   "+r.Caption+"\n    "+r.Reason)),
            string.Join("\n",notes),report,file}.Where(s=>!string.IsNullOrWhiteSpace(s)));
        FilterBar.Visibility=rows.Length>0?Visibility.Visible:Visibility.Collapsed;
        All.Content=$"All   {rows.Length}";
        foreach(var button in FilterBar.Children.OfType<RadioButton>().Where(b=>b!=All))
        {
            string key=(string)button.Tag;
            int count=rows.Count(r=>Category(r)==key);
            button.Content=$"{(key=="Issues"?"Failed":key)}   {count}";
            button.Visibility=count==0?Visibility.Collapsed:Visibility.Visible;
        }
        All.IsChecked=true;
        Filter();
        candidates=interrupted?[]:rows.Where(r=>focus==null || r.Key.Equals(focus.Key,StringComparison.OrdinalIgnoreCase)).ToArray();
        targets=dashboard.RetryTargets(candidates);
        Retry.Visibility=targets.Length==0?Visibility.Collapsed:Visibility.Visible;
        Retry.Content=targets.Length==1?"Retry one without force":$"Retry {targets.Length} without force";
    }
}
