using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Windows;

namespace Reparo.Desktop;

internal record Package(string Name,string Id,string Source,string Installed,string Available) : INotifyPropertyChanged
{
    public string Label => Source switch { "winget"=>"WinGet","scoop"=>"Scoop",_=>"Microsoft Store" };
    public string Key => $"{Source}:{Id}";
    public bool ExplicitOnly { get; init; }
    public string? Rule {get; init;}
    public string? LockedVersion {get;init;}
    public bool CanLock=>LockedVersion==null && PatchRow.Known(Installed) && Installed.Length<=100 && !Installed.Any(char.IsControl);
    public bool CanExclude=>LockedVersion==null && Source!="scoop";
    public bool HasRule=>Rule!=null;
    public bool Tracked=>Source=="scoop" && Key!="scoop:beszel-agent";
    public bool Selectable=>Rule==null && !Tracked;
    internal PatchState? Previous {get;init;}
    public PatchState Patch=>LockedVersion is string v
        ?new("Locked",v==Installed?$"Locked to {v}. Unlock before updating.":$"Locked to {v}. Found {Installed}. Review this change before unlocking.")
        :Rule!=null?new("Excluded",Rule):Previous??
        (Key.Equals("winget:Microsoft.PowerShell",StringComparison.OrdinalIgnoreCase)
            ?new("Pending","Install the verified stable runtime side by side. Existing shells and the MSI stay in place.")
            :Key is "winget:henrygd.beszel-agent" or "scoop:beszel-agent"
            ?new("Pending","Reparo verifies the agent and restarts the monitoring service.")
            :new("Pending",ExplicitOnly?"Requires explicit selection.":""));
    public string Detail=>Patch.Reason.Length>0 ? Patch.Reason.Split(". ",2)[0].TrimEnd('.')+"." :
        Key.Equals("winget:Parsec.Parsec",StringComparison.OrdinalIgnoreCase) ? "Select individually to verify   ·   Force updates Parsec when closed" : Id;
    public string Hint=>string.Join("\n",new[]{Id,Patch.Reason,
        Patch.Label=="Pending" && Patch.Report==null?"No matching result in recent runs.":"",
        Tracked?"Scoop · Verified against the local bucket. Individual selection is unavailable.":"",
        Patch.Attempts>1?$"{Patch.Attempts} consecutive reports for this version pair.":"",
        Patch.Report!=null?"Click the status to see the last matching run.":""}.Where(t=>t.Length>0));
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
    internal Scan MarkNew(Scan? previous)
    {
        if (previous==null || previous.Issues.Length>0 || Issues.Length>0) return this;
        return this with { Apps=Apps.Select(p=>p.Patch.Label=="Pending" && p.Previous==null &&
            PatchRow.Known(p.Available) && !previous.Apps.Any(a=>a.Key.Equals(p.Key,StringComparison.OrdinalIgnoreCase)
                && a.Available==p.Available)
            ?p with {Previous=new("New",p.ExplicitOnly?"New offer. Requires explicit selection.":"First seen since the previous check.")}
            :p).ToArray() };
    }
    public string RestartText => Reboot switch {true=>"Reboot pending",false=>"No reboot pending",_=>"Reboot unknown"};
    public string WindowsText => Windows is int n ? $"{n} Windows update{(n==1?"":"s")}" : "Windows count unknown";
    public int Eligible=>Apps.Count(a=>a.Selectable);
    public int Tracked=>Apps.Count(a=>a.Tracked);
    public int Excluded=>Apps.Count(a=>a.Rule!=null);
    public string AppText => $"{Eligible} app update{(Eligible==1?"":"s")}"+(Excluded>0?$" · {Excluded} excluded":"")+(Tracked>0?$" · {Tracked} tracked":"");
    public string Tooltip => $"Reparo · {AppText} · {WindowsText} (cache)\n{RestartText} · {Time:t}" +
                    (Issues.Length>0 ? " · Partial check" : "");
}

internal enum Scope { Selected, Windows, ThirdParty, All, CatchUp, Cancel }
internal record Request(Scope Target, bool Force=false, bool Reboot=false, string[]? Apps=null,int Limit=5);

public partial class Dashboard : Window
{
    private Package[] apps = [];
    private Package[] visible = [];
    private string emptyText="Looking for available updates…";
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
            menu.PlacementTarget is FrameworkElement {DataContext:Package package} &&
            (mode=="Restore"?package.HasRule:mode=="Lock"?package.CanLock:package.CanExclude))
            RuleChanged?.Invoke(package,mode);
    }
    private void PatchClick(object sender,RoutedEventArgs args)
    {
        if(sender is FrameworkElement {DataContext:Package p} && p.Patch.Report is string file)
            Reparo.Desktop.Journal.ShowResult(this,file,"",p);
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
        DesktopVersion.Text="The update ledger   ·   "+DesktopOffer.DisplayVersion(DesktopOffer.Version);
        FilterText.TextChanged+=(_,_)=>ApplyFilter();
        FilterBy.SelectionChanged+=(_,_)=>ApplyFilter();
        HideExcluded.Checked+=(_,_)=>ApplyFilter();
        HideExcluded.Unchecked+=(_,_)=>ApplyFilter();
        HideExcluded.Click+=(_,_)=>PreferencesChanged?.Invoke();
        ClearView.Click+=(_,_)=>{FilterText.Clear(); FilterBy.SelectedIndex=0; HideExcluded.IsChecked=false; PreferencesChanged?.Invoke();};
        SelectAll.Click += (_,_) => {
            bool value=SelectAll.IsChecked==true;
            foreach(var row in visible) row.Chosen=value && row.Selectable;
        };
        Refresh.Click += (_,_)=>Check?.Invoke();
        Selected.Click += (_,_)=>Requested?.Invoke(new(Scope.Selected, Force.IsChecked==true, false, Keys()));
        All.Click += (_,_)=>Requested?.Invoke(new(Scope.All,Force.IsChecked==true,RestartSettings.ForceAllRestart && Force.IsChecked==true));
        CatchUp.Click += (_,_)=>Requested?.Invoke((RestartSettings with { Force=Force.IsChecked==true }).CatchUpRequest());
        CancelJob.Click += (_,_)=>Requested?.Invoke(new(Scope.Cancel));
        Windows.Click += (_,_)=>Requested?.Invoke(new(Scope.Windows,Force.IsChecked==true));
        Force.Click += (_,_)=>{ SelectionChanged(); PreferencesChanged?.Invoke(); };
        OnUpdates.Click += (_,_)=>PreferencesChanged?.Invoke();
        OnReboot.Click += (_,_)=>PreferencesChanged?.Invoke();
        SelectionChanged();
    }
    internal string[] RetryTargets(IEnumerable<PatchRow> rows)
    {
        if (busy || CatchUpActive) return [];
        var keys=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var row in rows)
        {
            if(row.Group!="Failed" || row.State.Label!="Error" || row.Reason.Contains("SHA-256 mismatch",StringComparison.OrdinalIgnoreCase) ||
                !PatchRow.Known(row.Installed) || !PatchRow.Known(row.Available)) continue;
            var matches=apps.Where(a=>a.Selectable && a.Patch.Label!="Blocked" &&
                a.Key.Equals(row.Key,StringComparison.OrdinalIgnoreCase) &&
                a.Installed==row.Installed && a.Available==row.Available).ToArray();
            if(matches.Length==1) keys.Add(matches[0].Key);
        }
        return keys.ToArray();
    }
    internal void Retry(PatchRow[] rows,string[] keys)
    {
        if (busy || CatchUpActive || keys.Length==0) return;
        var fresh=RetryTargets(rows);
        if (keys.SequenceEqual(fresh,StringComparer.OrdinalIgnoreCase)) Requested?.Invoke(new(Scope.Selected,false,false,fresh));
        else Check?.Invoke();
    }

    private void ApplyFilter()
    {
        string query=FilterText.Text.Trim();
        string choice=(FilterBy.SelectedItem as System.Windows.Controls.ComboBoxItem)?.Content?.ToString()??"All";
        bool hides=HideExcluded.IsChecked==true && choice is not ("Excluded" or "Locked");
        HideExcluded.IsEnabled=choice is not ("Excluded" or "Locked");
        bool Show(Package p)
        {
            if (hides && p.HasRule) return false;
            if (query.Length!=0 && !new[]{p.Name,p.Key,p.Label,p.Installed,p.Available,p.Patch.Label}.Any(t=>t.Contains(query,StringComparison.OrdinalIgnoreCase))) return false;
            return choice switch {
                "Needs attention"=>p.Patch.Label is "Blocked" or "Error" or "Check again" or "Restart app",
                "Ready"=>p.Selectable && p.Patch.Label is "Pending" or "New",
                "Excluded"=>p.HasRule, "Locked"=>p.LockedVersion!=null,
                "All"=>true, _=>choice==p.Patch.Label
            };
        }
        visible=apps.Where(Show).ToArray();
        foreach(var p in apps) if (p.Chosen && !Show(p)) p.Chosen=false;
        Packages.ItemsSource=visible;
        Showing.Text=$"{visible.Length} of {apps.Length}";
        Empty.Visibility=visible.Length==0 ? Visibility.Visible : Visibility.Collapsed;
        Empty.Text=apps.Length==0?emptyText:"No matches. Clear filters to show all apps.";
        SelectionChanged();
    }

    internal string[] Keys() => visible.Where(row=>row.Chosen && row.Selectable).Select(row=>row.Key).ToArray();

    private void SelectionChanged()
    {
        int n=Keys().Length;
        SelectAll.IsEnabled=!busy && visible.Any(a=>a.Selectable);
        SelectAll.IsChecked=n>0 && n==visible.Count(a=>a.Selectable);
        bool forced=Force.IsChecked==true;
        Policy.Text=forced ? "Save work. Apps may close." : "Reparo won’t force apps to close.";
        Selected.IsEnabled=!busy && !CatchUpActive && n>0;
        Selected.Content=(forced ? "Force selected" : "Update selected")+$"  ({n})";
        All.Content=forced ? (RestartSettings.ForceAllRestart ? "Force all + restart if needed" : "Force all") : "Update all";
        All.ToolTip=Engine.Describe(new(Scope.All,forced,forced && RestartSettings.ForceAllRestart));
        var plan=(RestartSettings with {Force=forced}).CatchUpRequest();
        CatchUp.Content=plan.Reboot ? "Catch Up + restarts" : "Catch Up";
        CatchUp.ToolTip=Engine.Describe(plan);
        Selected.ToolTip=n==0 ? "Select an app first." : Engine.Describe(new(Scope.Selected,forced,false,Keys()));
    }

    private Guid? liveTrace;
    private string stepKey="";
    private readonly System.Diagnostics.Stopwatch stepTime=new();
    private void CopyTrace(object sender,RoutedEventArgs args)
    {
        if (liveTrace is Guid trace) Reparo.Desktop.Journal.CopyId(trace);
    }

    internal void ShowActivity(LiveActivity? current)
    {
        liveTrace=current?.Trace;
        Live.Visibility=current==null?Visibility.Collapsed:Visibility.Visible;
        if (current==null) { Meter.IsIndeterminate=false; return; }
        string step=$"{current.Trace}/{current.Stage}/{current.Index}/{current.Label}";
        if(step!=stepKey) { stepKey=step; stepTime.Restart(); }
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
        Status.Text=current.Counts+(current.Total>0 ?
            $"     ·     {Math.Max(0,current.Total-current.Index)} left after this app     ·     {(int)stepTime.Elapsed.TotalMinutes}:{stepTime.Elapsed.Seconds:00} on this app":"");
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
            row.Chosen=row.Selectable && selected.Contains(row.Key);
            row.PropertyChanged+=Choose;
        }
        emptyText=result.Issues.Length>0 ? "No selectable apps found. Some checks were incomplete." : "No app updates available.";
        ApplyFilter();
        int attention=apps.Count(p=>p.Patch.Label is "Blocked" or "Error" or "Check again" or "Restart app");
        Count.Text=$"{apps.Length} app update{(apps.Length==1?"":"s")}"+
            (attention>0?$"  ·  {attention} need{(attention==1?"s":"")} attention":"")+
            (result.Issues.Length>0 ? "  ·  partial check" : "");
        ScanTime.Text=$"{result.WindowsText} (cached)    ·    Last checked {result.Time:t}";
        Reboot.Text=result.RestartText;
        SetBusy(false, result.Issues.Length==0 ?
            "Right-click to lock or exclude an app. Filters affect selection only. Update all includes Windows." :
            string.Join("  ",result.Issues));
    }
    private void Choose(object? sender,PropertyChangedEventArgs args) => SelectionChanged();
}
