using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;

namespace Reparo.Desktop;

internal partial class Planner : Window
{
    private readonly string[] keys;
    private readonly bool workstation=OncePlan.Workstation;
    private readonly Scope[] scopes=[Scope.All,Scope.Windows,Scope.ThirdParty,Scope.Selected];
    internal OncePlan? Result {get;private set;}
    internal bool Immediate {get;private set;}
    internal Planner(bool force,string[] selected,OncePlan? existing=null)
    {
        InitializeComponent();
        TitleBar.StyleWindow(this);
        keys=existing?.Run.Apps??selected;
        Profile.Text=workstation?"Workstation   ·   Runs once":"Server or unverified role   ·   Automatic power actions off";
        When.ItemsSource=new[]{"Now","After a delay","At a specific time"};
        When.SelectedIndex=1;
        foreach(int delay in new[]{15,30,60,120,240}){
            var button=new Button{Content=delay<60?$"{delay}m":$"{delay/60}h"};
            button.Click+=(_,_)=>SetDelay(delay);
            Presets.Children.Add(button);
        }
        Targets.ItemsSource=new[]{"Everything","Windows only","Third-party apps only",$"Selected apps ({keys.Length})"}.Take(keys.Length>0?4:3);
        Targets.SelectedIndex=Array.IndexOf(scopes,existing?.Run.Target??Scope.All);
        Force.IsChecked=existing?.Run.Force??force;
        Wake.IsChecked=existing?.Wake??true;
        Power.ItemsSource=new[]{"Stay on","Restart if pending","Always restart","Shut down"};
        Power.SelectedIndex=workstation?(int)(existing?.After??Finish.None):0;
        Power.IsEnabled=workstation;
        if(existing!=null) SetDelay(Math.Max(1,(int)Math.Ceiling((existing.Start-DateTimeOffset.UtcNow).TotalMinutes)));
        When.SelectionChanged+=(_,_)=>Describe();
        Power.SelectionChanged+=(_,_)=>Describe();
        Hours.TextChanged+=(_,_)=>Describe();
        Minutes.TextChanged+=(_,_)=>Describe();
        Clock.TextChanged+=(_,_)=>Describe();
        Commit.Click+=(_,_)=>{
            try {
                Immediate=When.SelectedIndex==0;
                var scope=scopes[Targets.SelectedIndex];
                Result=new OncePlan(Guid.NewGuid(),StartAt().ToUniversalTime(),
                    new Request(scope,Force.IsChecked==true,Apps:scope==Scope.Selected?keys:null),
                    workstation?(Finish)Power.SelectedIndex:Finish.None,Wake.IsChecked==true).Validate();
                DialogResult=true;
            } catch(Exception error){Preview.Text=error.Message;}
        };
        Describe();
    }

    private void SetDelay(int value){Hours.Text=(value/60).ToString(); Minutes.Text=(value%60).ToString("00");}
    private DateTimeOffset StartAt()
    {
        var now=DateTimeOffset.Now;
        return When.SelectedIndex switch{
            0=>now, 2=>OncePlan.AtClock(now,Clock.Text),
            _ when int.TryParse(Hours.Text,out int h) && int.TryParse(Minutes.Text,out int m)=>OncePlan.AfterDelay(now,h,m),
            _=>throw new ArgumentException("Enter hours and minutes.")};
    }
    private void Describe()
    {
        DelayPanel.Visibility=When.SelectedIndex==1?Visibility.Visible:Visibility.Collapsed;
        ClockPanel.Visibility=When.SelectedIndex==2?Visibility.Visible:Visibility.Collapsed;
        Wake.Visibility=When.SelectedIndex!=0?Visibility.Visible:Visibility.Collapsed;
        Commit.Content=When.SelectedIndex==0?"Start now":"Schedule update";
        Details.Text=(When.SelectedIndex==0?"":"Stay signed in. Wake depends on Windows settings. A missed start expires after 30 minutes. ")+
            (Power.SelectedIndex>0?"App failures still allow this action. Cancel during the 30-second countdown.":"")+
            ((Finish)Power.SelectedIndex is Finish.Restart or Finish.Shutdown?" "+Host.LockWarning:"");
        try { Preview.Text=When.SelectedIndex==0?"Start immediately":$"Starts {StartAt():ddd, MMM d · h:mm tt}"; }
        catch(ArgumentException e){ Preview.Text=e.Message; }
    }
}
