using Microsoft.Win32;
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;

namespace Reparo.Desktop;

internal enum Finish { None, IfPending, Restart, Shutdown }

// The user owns the intent. Only the existing, typed service operations can run elevated.
// The wake task receives a random identifier, never commands or app IDs.
internal sealed record OncePlan(Guid Id, DateTimeOffset Start, Request Run, Finish After, bool Wake)
{
    internal const string Key=@"Software\Reparo\Desktop";
    internal const string Value="NextUpdate";
    internal static bool IsWorkstation(string? type)=>string.Equals(type,"WinNT",StringComparison.OrdinalIgnoreCase);
    internal static bool Workstation
    {
        get {
            try {return IsWorkstation(Registry.GetValue(@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\ProductOptions","ProductType",null) as string);}
            catch {return false;}
        }
    }
    internal static string Label(Finish finish)=>finish switch {
        Finish.Restart=>"Restart", Finish.Shutdown=>"Shut down", Finish.IfPending=>"Restart if pending", _=>"Stay on"
    };
    internal static bool ShouldFinish(Finish finish,bool workstation,bool? pending,bool completed)
        =>completed && workstation && (finish is Finish.Restart or Finish.Shutdown || finish==Finish.IfPending && pending==true);

    internal OncePlan Validate()
    {
        if (Id==Guid.Empty || !Enum.IsDefined(After) || Run is null ||
            Run.Target is not (Scope.All or Scope.Selected or Scope.ThirdParty or Scope.Windows) ||
            Run.Reboot || Run.Apps is {Length:>100} || Run.Apps?.Any(string.IsNullOrWhiteSpace)==true)
            throw new InvalidDataException("Invalid one-time update.");
        _=Engine.Arguments(Run);
        return this;
    }
    internal static DateTimeOffset AfterDelay(DateTimeOffset now,int hours,int minutes)
    {
        if(hours is <0 or >744 || minutes is <0 or >=60 || hours*60+minutes is <1 or >44640)
            throw new ArgumentException("Choose a delay between one minute and 31 days.");
        return now.AddMinutes(hours*60+minutes);
    }
    internal static DateTimeOffset AtClock(DateTimeOffset now,string time)
    {
        if(!DateTime.TryParseExact(time.Trim(),new[]{"HH:mm","H:mm","h:mm tt","h:mmtt","h tt","htt"},
            CultureInfo.InvariantCulture,DateTimeStyles.AllowWhiteSpaces,out var parsed))
            throw new ArgumentException("Enter a local time such as 22:30 or 10:30 PM.");
        var target=DateTime.SpecifyKind(now.LocalDateTime.Date.Add(parsed.TimeOfDay),DateTimeKind.Unspecified);
        if(target<=now.LocalDateTime) target=target.AddDays(1);
        if(TimeZoneInfo.Local.IsInvalidTime(target) || TimeZoneInfo.Local.IsAmbiguousTime(target))
            throw new ArgumentException("That clock time crosses a time change. Choose a delay instead.");
        return new DateTimeOffset(target);
    }
    internal bool Expired(DateTimeOffset now)=>now-Start>=TimeSpan.FromMinutes(30);
    internal bool Due(DateTimeOffset now)=>now>=Start && !Expired(now);
    internal OncePlan Postpone(DateTimeOffset now)
    {
        if(Expired(now)) throw new InvalidOperationException("The scheduled update expired. Create a new plan.");
        var at=(Start>now?Start:now).AddMinutes(15);
        if(at-now>TimeSpan.FromDays(31)) throw new ArgumentException("The new start would be more than 31 days away.");
        return this with {Id=Guid.NewGuid(),Start=at};
    }
    internal string Remaining(DateTimeOffset now)
    {
        var m=(int)Math.Ceiling((Start-now).TotalMinutes);
        string wait=m>0 ? m>=60?$"{m/60}h {m%60}m":$"{m}m":"Due now";
        return $"{wait}  ·  {Start.ToLocalTime():ddd h:mm tt}  ·  {Label(After)}";
    }
    internal static OncePlan? Read()
    {
        using var key=Registry.CurrentUser.OpenSubKey(Key);
        if(key?.GetValue(Value) is not string data) return null;
        if(data.Length>32000) throw new InvalidDataException("Update plan is too large.");
        return (JsonSerializer.Deserialize<OncePlan>(data)??throw new InvalidDataException("Invalid schedule.")).Validate();
    }
    // Two signed-in sessions can share HKCU even though each has a desktop
    // instance. Keep compare, replace and consume exclusive across sessions.
    internal static FileStream HoldPlan(string? directory=null)
    {
        directory??=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Reparo","Desktop");
        Directory.CreateDirectory(directory);
        return new FileStream(Path.Combine(directory,"NextUpdate.lock"),FileMode.OpenOrCreate,
            FileAccess.ReadWrite,FileShare.None,1,FileOptions.DeleteOnClose);
    }
    internal static bool Forget(Guid id)
    {
        using var lease=HoldPlan();
        using var key=Registry.CurrentUser.OpenSubKey(Key,true);
        if(key==null || Read()?.Id!=id) return false;
        key.DeleteValue(Value,true);
        return Read()==null;
    }
    internal async Task Save(OncePlan? previous)
    {
        Validate();
        var data=JsonSerializer.Serialize(this);
        if(data.Length>32000)throw new InvalidDataException("Select fewer apps for this plan.");
        using var lease=HoldPlan();
        if(Read()?.Id!=previous?.Id)throw new IOException("The scheduled update changed. Reopen the planner.");
        using var key=Registry.CurrentUser.CreateSubKey(Key);
        var reply=await Engine.Service("-Mode","ArmOnce","-Due",Start.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture),
            "-Ticket",Id.ToString("N"),"-Wake",Wake?"1":"0");
        if(reply=="UNAVAILABLE" || Engine.Receipt(reply).Exit!=0)
            throw new IOException("Could not schedule the update. Check the maintenance service and try again.");
        key.SetValue(Value,data);
        if(key.GetValue(Value) as string!=data || Read()?.Id!=Id) throw new IOException("Could not verify the saved plan.");
    }
    internal async Task Disarm()
    {
        var reply=await Engine.Service("-Mode","RemoveOnce","-Ticket",Id.ToString("N"));
        if(reply=="UNAVAILABLE" || Engine.Receipt(reply).Exit!=0)
            throw new IOException("Update cancelled locally. The old wake trigger may remain until it expires.");
    }
}
