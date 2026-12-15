using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Text.Json;
using System.Windows;

namespace Reparo.Desktop;

internal record Package(string Name,string Id,string Source,string Installed,string Available) : INotifyPropertyChanged
{
    public string Label => Source == "winget" ? "WinGet" : "Microsoft Store";
    public string Key => $"{Source}:{Id}";
    public bool ExplicitOnly { get; init; }
    public string? Rule {get; init;}
    public bool Selectable=>Rule==null;
    public string Detail => Rule!=null ? Rule+"   ·   "+Id : Key.Equals("winget:Parsec.Parsec",StringComparison.OrdinalIgnoreCase) ? "Select individually to verify   ·   Force updates Parsec when closed" : ExplicitOnly ? $"{Id}   ·   Requires explicit selection" : Id;
    public event PropertyChangedEventHandler? PropertyChanged;
    private bool chosen;
    public bool Chosen
    {
        get => chosen;
        set { if (value != chosen) { chosen=value; PropertyChanged?.Invoke(this,new(nameof(Chosen))); } }
    }
}

internal record Scan(Package[] Apps, int? Windows, bool? Reboot, string[] Issues, DateTime Time)
{
    public string RestartText => Reboot switch {true=>"Reboot pending",false=>"No reboot pending",_=>"Reboot unknown"};
    public string WindowsText => Windows is int n ? $"{n} Windows update{(n==1?"":"s")}" : "Windows count unknown";
    public int Eligible=>Apps.Count(a=>a.Rule==null);
    public string AppText => $"{Eligible} app update{(Eligible==1?"":"s")}"+(Eligible<Apps.Length?$" · {Apps.Length-Eligible} excluded":"");
    public string Tooltip => $"Reparo · {AppText} · {WindowsText} (cache)\n{RestartText} · {Time:t}" +
                    (Issues.Length>0 ? " · Partial check" : "");
}

internal enum Scope { Selected, Windows, ThirdParty, All, CatchUp, Cancel }
internal record Request(Scope Target, bool Force=false, bool Reboot=false, string[]? Apps=null,int Limit=5);

public partial class Dashboard : Window
{
    private Package[] apps = [];
    private bool busy;
    internal event Action<Request>? Requested;
    internal event Action? Check;
    internal event Action? PreferencesChanged;
    internal event Action<Package,string>? RuleChanged;
    internal Preferences RestartSettings=new();
    internal bool CatchUpActive;
    internal void RefreshSelection()=>SelectionChanged();
    private void RuleClick(object sender,RoutedEventArgs args)
    {
        if (!busy && sender is System.Windows.Controls.MenuItem { Tag:string mode, Parent:System.Windows.Controls.ContextMenu menu } &&
            menu.PlacementTarget is FrameworkElement {DataContext:Package package}) RuleChanged?.Invoke(package,mode);
    }

    public Dashboard()
    {
        InitializeComponent();
        TitleBar.StyleWindow(this);
        Meter.Cursor=System.Windows.Input.Cursors.Hand;
        Meter.MouseLeftButtonUp+=(_,_)=>Steps.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Button.ClickEvent));
        Steps.Click+=(_,_)=>{
            Ledger.Visibility=Ledger.Visibility==Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
            Steps.Content=Ledger.Visibility==Visibility.Visible ? "Hide activity" : "Activity";
            Events.ScrollToEnd();
        };
        DesktopVersion.Text="The update ledger   ·   "+DesktopOffer.Version;
        SelectAll.Click += (_,_) => {
            bool value=SelectAll.IsChecked==true;
            foreach(var row in apps) row.Chosen=value && row.Rule==null;
        };
        Refresh.Click += (_,_)=>Check?.Invoke();
        Selected.Click += (_,_)=>Requested?.Invoke(new(Scope.Selected, Force.IsChecked==true, false, Keys()));
        All.Click += (_,_)=>Requested?.Invoke(new(Scope.All,Force.IsChecked==true,RestartSettings.ForceAllRestart && Force.IsChecked==true));
        CatchUp.Click += (_,_)=>Requested?.Invoke((RestartSettings with { Force=Force.IsChecked==true }).CatchUpRequest());
        CancelJob.Click += (_,_)=>Requested?.Invoke(new(Scope.Cancel));
        Windows.Click += (_,_)=>Requested?.Invoke(new(Scope.Windows));
        Force.Click += (_,_)=>{ SelectionChanged(); PreferencesChanged?.Invoke(); };
        OnUpdates.Click += (_,_)=>PreferencesChanged?.Invoke();
        OnReboot.Click += (_,_)=>PreferencesChanged?.Invoke();
        SelectionChanged();
    }
    internal string[] RetryTargets(JsonElement report)
    {
        var targets=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (busy || CatchUpActive || !report.TryGetProperty("Failed",out var rows) || rows.ValueKind!=JsonValueKind.Array) return [];
        foreach(var row in rows.EnumerateArray())
        {
            if (!row.TryGetProperty("PackageId",out var id) || !row.TryGetProperty("Method",out var method)) continue;
            var matches=apps.Where(a=>a.Rule==null && string.Equals(a.Id,id.GetString(),StringComparison.OrdinalIgnoreCase)
                && (string.Equals(a.Source,method.GetString(),StringComparison.OrdinalIgnoreCase)
                    || string.Equals(a.Label,method.GetString(),StringComparison.OrdinalIgnoreCase))).ToArray();
            if (matches.Length==1) targets.Add(matches[0].Key);
        }
        return targets.ToArray();
    }
    internal void Retry(string[] keys)
    {
        if (busy || CatchUpActive || keys.Length==0) return;
        var fresh=apps.Where(p=>p.Rule==null && keys.Contains(p.Key)).Select(p=>p.Key).ToArray();
        if (fresh.Length==keys.Length) Requested?.Invoke(new(Scope.Selected,false,false,fresh));
        else Check?.Invoke();
    }

    internal string[] Keys() => apps.Where(row=>row.Chosen && row.Rule==null).Select(row=>row.Key).ToArray();

    private void SelectionChanged()
    {
        int n=Keys().Length;
        SelectAll.IsEnabled=!busy && apps.Any(a=>a.Rule==null);
        SelectAll.IsChecked=n>0 && n==apps.Count(a=>a.Rule==null);
        bool forced=Force.IsChecked==true;
        Policy.Text=forced ? "Save work. Apps may close." : "Reparo won’t force apps to close.";
        Selected.IsEnabled=!busy && !CatchUpActive && n>0;
        Selected.Content=(forced ? "Force selected" : "Update selected")+$"  ({n})";
        All.Content=forced ? "Force all" : "Update all";
    }

    private Guid? liveTrace;
    private void CopyTrace(object sender,RoutedEventArgs args)
    {
        if (liveTrace is Guid trace) Reparo.Desktop.Journal.CopyId(trace);
    }

    internal void ShowActivity(LiveActivity? current)
    {
        liveTrace=current?.Trace;
        Live.Visibility=current==null?Visibility.Collapsed:Visibility.Visible;
        if (current==null) { Meter.IsIndeterminate=false; return; }
        Operation.Text=current.Title;
        Operation.ToolTip=current.Title;
        var elapsed=DateTime.UtcNow-new DateTime(long.Parse(current.Start),DateTimeKind.Utc);
        Elapsed.Text=$"{(int)elapsed.TotalHours:00}:{elapsed.Minutes:00}:{elapsed.Seconds:00}";
        Identifier.Text="Diagnostic ID    "+current.Trace;
        Meter.IsIndeterminate=current.Total==0;
        Meter.Maximum=Math.Max(1,current.Total);
        Meter.Value=Math.Max(0,current.Index-1);
        string events=string.Join(Environment.NewLine,current.History);
        if (Events.Text!=events) { Events.Text=events; Events.ScrollToEnd(); }
        Status.Text=current.Counts;
    }

    internal void SetBusy(bool value, string message)
    {
        Status.Text=message;
        busy=value;
        Refresh.IsEnabled=Force.IsEnabled=!busy;
        DesktopUpdates.IsEnabled=CatchUp.IsEnabled=Windows.IsEnabled=All.IsEnabled=Packages.IsEnabled=!busy && !CatchUpActive;
        SelectionChanged();
    }

    internal void Display(Scan result)
    {
        var selected=new HashSet<string>(Keys(),StringComparer.OrdinalIgnoreCase);
        foreach (var row in apps) row.PropertyChanged-=Choose;
        apps=result.Apps;
        foreach(var row in apps)
        {
            row.Chosen=row.Rule==null && selected.Contains(row.Key);
            row.PropertyChanged+=Choose;
        }
        Packages.ItemsSource=apps;
        Empty.Visibility=apps.Length>0 ? Visibility.Collapsed : Visibility.Visible;
        Empty.Text=result.Issues.Length>0 ? "No selectable apps found. Some checks were incomplete." : "No app updates available.";
        Count.Text=result.AppText+(result.Issues.Length>0 ? " found  ·  partial check" : " available");
        ScanTime.Text=$"{result.WindowsText} (cached)    ·    Last checked {result.Time:t}";
        Reboot.Text=result.RestartText;
        SetBusy(false, result.Issues.Length==0 ?
            "Right-click an app for exclusions. Update all includes Windows and other configured sources." :
            string.Join("  ",result.Issues));
    }
    private void Choose(object? sender,PropertyChangedEventArgs args) => SelectionChanged();
}
