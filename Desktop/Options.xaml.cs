using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Principal;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;

namespace Reparo.Desktop;

internal sealed record WindowPlan(bool Enabled=false,int Minute=120,int Minutes=120,bool Force=false,bool Reboot=false)
{
    internal static readonly int[] Lengths=[30,60,90,120,180,240,360];
    internal static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"Reparo Maintenance");
    internal static string ScheduleFile=>Path.Combine(Root,"schedule-"+WindowsIdentity.GetCurrent().User!.Value+".json");
    internal static WindowPlan Read()=>File.Exists(ScheduleFile)
        ? JsonSerializer.Deserialize<WindowPlan>(File.ReadAllText(ScheduleFile)) ?? throw new InvalidDataException("Unreadable schedule.")
        : new();
    internal string[] Arguments()
    {
        if (!Enabled) return ["-Mode","RemoveSchedule"];
        if (Minute<0 || Minute>=1440 || Minute%30!=0 || !Lengths.Contains(Minutes)) throw new ArgumentException("Choose a maintenance window.");
        var args=new List<string>{"-Mode","SetSchedule","-Minute",Minute.ToString(),"-Minutes",Minutes.ToString()};
        if (Force) args.Add("-Aggressive");
        if (Reboot) args.Add("-AutoRestart");
        return args.ToArray();
    }
}

public partial class Options : Window
{
    private readonly Preferences original;
    private readonly WindowPlan previous;
    private readonly bool welcome;
    private readonly HashSet<string> restored=new(StringComparer.OrdinalIgnoreCase);
    private bool saving;
    private static readonly int[] Delays=[0,1,4,24,-1];

    internal Options(Dashboard dashboard,Preferences prefs,bool tray,bool startup,WindowPlan plan,Exclusion[] rules,bool first=false)
    {
        InitializeComponent();
        TitleBar.StyleWindow(this);
        Resources.MergedDictionaries.Add(dashboard.Resources);
        var style=new Style(typeof(CheckBox),(Style)dashboard.Resources["Switch"]);
        style.Setters.Add(new Setter(MarginProperty,new Thickness(0,9,0,9)));
        Resources[typeof(CheckBox)]=style;
        original=prefs;
        previous=plan;
        welcome=first;
        Tray.IsChecked=tray;
        StartupToggle.IsChecked=WelcomeStartup.IsChecked=startup;
        Minimize.IsChecked=prefs.CloseToTray;
        Scan.IsChecked=prefs.AutoCheck;
        Hours.ItemsSource=Preferences.Frequencies.Select(n=>n==1?"1 hour":$"{n} hours");
        Hours.SelectedIndex=Array.IndexOf(Preferences.Frequencies,prefs.Hours);
        Updates.IsChecked=prefs.Updates;
        Reboot.IsChecked=prefs.Reboot;
        Quiet.ItemsSource=new[]{ "Resume now","One hour","Four hours","Until tomorrow","Indefinitely","Keep current snooze" };
        Quiet.SelectedIndex=prefs.Snoozed?5:0;
        Force.IsChecked=prefs.Force;
        ShareDiagnostics.IsChecked=WelcomeDiagnostics.IsChecked=prefs.ShareDiagnostics;
        WelcomeDiagnostics.Click+=(_,_)=>ShareDiagnostics.IsChecked=WelcomeDiagnostics.IsChecked;
        CatchUpRestart.IsChecked=prefs.CatchUpRestart;
        ForceAllRestart.IsChecked=prefs.ForceAllRestart;
        Limit.ItemsSource=Enumerable.Range(1,10);
        Limit.SelectedItem=prefs.Limit;
        foreach(var rule in rules) Rules.Items.Add(rule);
        Restore.Click+=(_,_)=>{
            if (Rules.SelectedItem is Exclusion e) { restored.Add(e.Key); Rules.Items.Remove(e); }
        };
        Schedule.IsChecked=plan.Enabled;
        At.ItemsSource=Enumerable.Range(0,48).Select(n=>$"{n/2:00}:{n%2*30:00}");
        Duration.ItemsSource=WindowPlan.Lengths.Select(n=>$"{n} minutes");
        At.SelectedIndex=plan.Minute/30;
        Duration.SelectedIndex=Array.IndexOf(WindowPlan.Lengths,plan.Minutes);
        At.SelectionChanged+=(_,_)=>ShowWindow();
        Duration.SelectionChanged+=(_,_)=>ShowWindow();
        ShowWindow();
        ScheduledForce.IsChecked=plan.Force;
        ScheduledRestart.IsChecked=plan.Reboot;
        if (first)
        {
            Heading.Text="Welcome to Reparo";
            Apply.Content="Continue";
            Welcome.Visibility=Visibility.Visible;
            Tabs.Visibility=Visibility.Collapsed;
            Hint.Text="Notifications are off by default.";
        }
        else Hint.Text="Changes apply to this Windows account.";
        foreach(var toggle in new[]{Tray,Scan,Schedule}) toggle.Click+=(_,_)=>EnableChoices();
        EnableChoices();
        Closing+=(_,e)=>e.Cancel=saving;
        Apply.Click+=async (_,_)=>{
            if (saving) return;
            if (Welcome.IsVisible && Automatic.IsChecked==true)
            {
                Welcome.Visibility=Visibility.Collapsed;
                Tabs.Visibility=Visibility.Visible;
                Tabs.SelectedItem=ScheduleTab;
                StartupToggle.IsChecked=WelcomeStartup.IsChecked;
                Heading.Text="Scheduled maintenance";
                Schedule.IsChecked=true;
                EnableChoices();
                Apply.Content="Save settings";
                Hint.Text="Review the time, Force and restart settings.";
                return;
            }
            saving=true;
            Page.IsEnabled=false;
            try
            {
                var next=Plan();
                if (next!=previous && (next.Enabled || previous.Enabled) && !Engine.ScheduleMatches(next) && !await Engine.Schedule(next))
                {
                    var text=new TextBox {
                        IsReadOnly=true,TextWrapping=TextWrapping.Wrap,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                        Background=Page.Background,Padding=new Thickness(20),FontSize=14,
                        Text="Schedule unchanged. This change needs administrator approval.\n\n"+
                            (next.Enabled ? $"Daily at {At.SelectedItem} while signed in for {next.Minutes} minutes.\n"+
                                (next.Force?"Force can close apps with unsaved work.\n":"")+
                                (next.Reboot?"Automatic restarts allowed in this window.\n":"") : "Remove daily maintenance.\n")+
                            "\nRun the following command in an administrator PowerShell window for this account, then choose Save settings again.\n\n"+
                            Engine.ScheduleCommand(next)
                    };
                    TitleBar.StyleWindow(new Window { Title="Reparo · Schedule",Content=text,Owner=this,Height=360,Width=620,
                        WindowStartupLocation=WindowStartupLocation.CenterOwner }).ShowDialog();
                    return;
                }
                foreach(string key in restored) Exclusion.Change(key,null);
                if (ShowTray!=Startup.Tray) Startup.SetTray(ShowTray);
                if (SignIn!=Startup.Enabled) Startup.Set(SignIn);
                Selection().Save();
                saving=false;
                DialogResult=true;
            }
            catch(Exception e) { MessageBox.Show(this,e.Message,"Reparo · Check settings before retrying"); }
            finally { saving=false; Page.IsEnabled=true; }
        };
    }

    internal bool ShowTray=>Welcome.Visibility==Visibility.Visible ? Monitor.IsChecked==true : Tray.IsChecked==true;
    internal bool SignIn=>(Welcome.Visibility==Visibility.Visible ? WelcomeStartup : StartupToggle).IsChecked==true;
    internal Preferences Selection()=>original with {
        Welcomed=welcome || original.Welcomed, Force=Force.IsChecked==true, ShareDiagnostics=ShareDiagnostics.IsChecked==true,
        CatchUpRestart=CatchUpRestart.IsChecked==true, ForceAllRestart=ForceAllRestart.IsChecked==true,
        Limit=Limit.SelectedIndex+1,Updates=Updates.IsChecked==true,Reboot=Reboot.IsChecked==true,
        AutoCheck=Scan.IsChecked==true,CloseToTray=Minimize.IsChecked==true,Hours=Preferences.Frequencies[Hours.SelectedIndex],
        SnoozedUntil=Quiet.SelectedIndex==5 ? original.SnoozedUntil : Preferences.Snooze(Delays[Quiet.SelectedIndex],DateTimeOffset.Now)
    };
    internal WindowPlan Plan()=>new(Schedule.IsChecked==true,At.SelectedIndex*30,WindowPlan.Lengths[Duration.SelectedIndex],
        ScheduledForce.IsChecked==true,ScheduledRestart.IsChecked==true);
    private void ShowWindow()
    {
        if (At.SelectedIndex<0 || Duration.SelectedIndex<0) { WindowTime.Text=""; return; }
        var start=DateTime.Today.AddMinutes(At.SelectedIndex*30);
        var end=start.AddMinutes(WindowPlan.Lengths[Duration.SelectedIndex]);
        WindowTime.Text=$"{start:t} – {end:t}"+(start.Date!=end.Date?"  (next day)":"")+"  ·  Local time";
    }
    private void EnableChoices()
    {
        Minimize.IsEnabled=Updates.IsEnabled=Reboot.IsEnabled=Quiet.IsEnabled=Tray.IsChecked==true;
        Hours.IsEnabled=Scan.IsChecked==true;
        ScheduleOptions.IsEnabled=Schedule.IsChecked==true;
    }
}
