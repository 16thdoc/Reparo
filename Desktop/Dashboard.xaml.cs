using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Windows;

namespace Reparo.Desktop;

internal record Package(string Name,string Id,string Source,string Installed,string Available) : INotifyPropertyChanged
{
    public string Label => Source == "winget" ? "WinGet" : "Microsoft Store";
    public string Key => $"{Source}:{Id}";
    public bool ExplicitOnly { get; init; }
    public string Detail => ExplicitOnly ? $"{Id}   ·   Requires explicit selection" : Id;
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
    public string AppText => $"{Apps.Length} app update{(Apps.Length==1?"":"s")}";
    public string Tooltip => $"Reparo · {AppText} · {WindowsText} (cache)\n{RestartText} · {Time:t}" +
                    (Issues.Length>0 ? " · Partial check" : "");
}

internal enum Scope { Selected, Windows, ThirdParty, All }
internal record Request(Scope Target, bool Force=false, bool Reboot=false, string[]? Apps=null);

public partial class Dashboard : Window
{
    private Package[] apps = [];
    private bool busy;
    internal event Action<Request>? Requested;
    internal event Action? Check;
    internal event Action? PreferencesChanged;

    public Dashboard()
    {
        InitializeComponent();
        SelectAll.Click += (_,_) => {
            bool value=SelectAll.IsChecked==true;
            foreach(var row in apps) row.Chosen=value;
        };
        Refresh.Click += (_,_)=>Check?.Invoke();
        Selected.Click += (_,_)=>Requested?.Invoke(new(Scope.Selected, Force.IsChecked==true, false, Keys()));
        All.Click += (_,_)=>Requested?.Invoke(new(Scope.All,Force.IsChecked==true));
        Windows.Click += (_,_)=>Requested?.Invoke(new(Scope.Windows));
        Force.Click += (_,_)=>SelectionChanged();
        OnUpdates.Click += (_,_)=>PreferencesChanged?.Invoke();
        OnReboot.Click += (_,_)=>PreferencesChanged?.Invoke();
        SelectionChanged();
    }
    internal string[] Keys() => apps.Where(row=>row.Chosen).Select(row=>row.Key).ToArray();

    private void SelectionChanged()
    {
        int n=Keys().Length;
        SelectAll.IsEnabled=!busy && apps.Length!=0;
        SelectAll.IsChecked=n>0 && n==apps.Length;
        bool forced=Force.IsChecked==true;
        Policy.Text=forced ? "Open apps may close. Save your work first." : "Reparo won’t force apps to close.";
        Selected.IsEnabled=!busy && n>0;
        Selected.Content=(forced ? "Force selected" : "Update selected")+$"  ({n})";
        All.Content=forced ? "Force all" : "Update all";
    }

    internal void SetBusy(bool value, string message)
    {
        Status.Text=message;
        busy=value;
        Refresh.IsEnabled=Windows.IsEnabled=All.IsEnabled=Packages.IsEnabled=Force.IsEnabled=!busy;
        SelectionChanged();
    }

    internal void Display(Scan result)
    {
        var selected=new HashSet<string>(Keys(),StringComparer.OrdinalIgnoreCase);
        foreach (var row in apps) row.PropertyChanged-=Choose;
        apps=result.Apps;
        foreach(var row in apps)
        {
            row.Chosen=selected.Contains(row.Key);
            row.PropertyChanged+=Choose;
        }
        Packages.ItemsSource=apps;
        Empty.Visibility=apps.Length>0 ? Visibility.Collapsed : Visibility.Visible;
        Empty.Text=result.Issues.Length>0 ? "No selectable apps found. Some checks were incomplete." : "No app updates available.";
        Count.Text=result.AppText+(result.Issues.Length>0 ? " found  ·  partial check" : " available");
        ScanTime.Text=$"{result.WindowsText} (cached)    ·    Last checked {result.Time:t}";
        Reboot.Text=result.RestartText;
        SetBusy(false, result.Issues.Length==0 ?
            "Select individual apps above. Update all includes Windows and other configured sources." :
            string.Join("  ",result.Issues));
    }
    private void Choose(object? sender,PropertyChangedEventArgs args) => SelectionChanged();
}
