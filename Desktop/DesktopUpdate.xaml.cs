using System;
using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows;

namespace Reparo.Desktop;

public partial class DesktopUpdate : Window
{
    private DesktopOffer? offer;
    private bool installing;

    internal DesktopUpdate(Dashboard dashboard)
    {
        InitializeComponent();
        Resources.MergedDictionaries.Add(dashboard.Resources);
        TitleBar.StyleWindow(this);
        Current.Text=DesktopOffer.DisplayVersion(DesktopOffer.Version);
        Closing+=(_,e)=>e.Cancel=installing;
        Install.Click+=async (_,_)=>await Apply();
    }

    internal void Display(DesktopOffer value)
    {
        offer=value;
        Offered.Text=DesktopOffer.DisplayVersion(value.Available);
        Install.Visibility=value.CanInstall?Visibility.Visible:Visibility.Collapsed;
        Details.Text=value.State switch {
            "Available"=>"Reparo will verify the installer and reopen this dashboard. Tray settings and schedules stay the same. Windows won’t restart.",
            "Ahead"=>"You’re running a newer build. Reparo will keep this version. Your scheduled updates stay the same.",
            _=>"You’re up to date on this channel. Scheduled desktop and Tuesday updates are managed separately."
        };
    }

    internal async Task Check()
    {
        var trace=Guid.NewGuid();
        var clock=Stopwatch.StartNew();
        DiagnosticLog.Current.Record(ActivityKind.DesktopCheck,ActivityState.Started,trace:trace);
        try
        {
            var value=await SelfUpdate.Inspect();
            DiagnosticLog.Current.Record(ActivityKind.DesktopCheck,ActivityState.Finished,clock,trace:trace);
            if (IsVisible) Display(value);
        }
        catch(Exception e)
        {
            DiagnosticLog.Current.Record(ActivityKind.DesktopCheck,ActivityState.Failed,clock,error:e,trace:trace);
            Offered.Text="Unavailable";
            Details.Text=e is IOException?e.Message:"The desktop update could not be verified. Nothing changed.";
        }
    }

    private async Task Apply()
    {
        if (installing || offer?.CanInstall!=true) return;
        try { if (Job.Read()?.Active==true) {Details.Text="Finish Catch Up before updating Reparo.";return;} }
        catch { Details.Text="Check Catch Up status before updating Reparo.";return; }
        installing=true;
        Install.IsEnabled=Dismiss.IsEnabled=false;
        Details.Text="Verifying your chosen build and downloading the installer. Keep this window open…";
        var trace=Guid.NewGuid();
        var clock=Stopwatch.StartNew();
        DiagnosticLog.Current.Record(ActivityKind.DesktopInstall,ActivityState.Started,trace:trace);
        try
        {
            bool ready=await SelfUpdate.Apply(offer,()=>MessageBox.Show(this,
                "The maintenance service is unavailable. Request one administrator approval for this Reparo update?",
                "Reparo · Desktop update",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)==MessageBoxResult.Yes);
            installing=false;
            DiagnosticLog.Current.Record(ActivityKind.DesktopInstall,ready?ActivityState.HandedOff:ActivityState.Cancelled,clock,trace:trace);
            if (ready) {DialogResult=true;return;}
            Details.Text="Update cancelled. Reparo is still on the installed version.";
        }
        catch(Exception e)
        {
            DiagnosticLog.Current.Record(ActivityKind.DesktopInstall,ActivityState.Failed,clock,error:e,trace:trace);
            Details.Text=e is IOException?e.Message:"Couldn’t confirm this request. Check the desktop update log before retrying.";
        }
        finally
        {
            installing=false;
            Dismiss.IsEnabled=true;
            Install.Visibility=Visibility.Collapsed;
        }
    }
}
