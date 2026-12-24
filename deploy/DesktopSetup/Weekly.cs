using System;
using System.Globalization;
using System.IO;
using System.Text;
using System.Xml;

// Keep the historical task ID. The stable client reads it for its heartbeat.
// Only the EXE coordinates migration with the older, separately installed CLI.
public static class ReparoWeekly
{
    const string Name="Reparo-SelfUpdate-Tuesday-1000";
    const string Ns="http://schemas.microsoft.com/windows/2004/02/mit/task";
    const string Success="Weekly self-update scheduled for Friday at 11 AM local time.";
    const string Other="Custom self-update task left unchanged. Review its schedule in Task Scheduler.";

    public static string Plan(string xml, DateTime now)
    {
        var doc=new XmlDocument { XmlResolver=null };
        using (var input=XmlReader.Create(new StringReader(xml),new XmlReaderSettings { DtdProcessing=DtdProcessing.Prohibit }))
            doc.Load(input);
        var ns=new XmlNamespaceManager(doc.NameTable);
        ns.AddNamespace("t",Ns);
        Func<string,XmlNode> get=path=>doc.SelectSingleNode("/t:Task/"+path,ns);
        Func<string,string> value=path=>get(path)==null ? "" : get(path).InnerText;
        const string trigger="t:Triggers/t:CalendarTrigger/";
        const string week=trigger+"t:ScheduleByWeek/";
        const string action="t:Actions/t:Exec/";
        string root=Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        string script=Path.Combine(root,@"Reparo\Reparo.ps1");
        string shell=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        string worker="$ErrorActionPreference = 'Continue'; & '"+script.Replace("'","''")+"' -New; if ($null -ne $LASTEXITCODE) { exit [int]$LASTEXITCODE }";
        string managed=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),@"Reparo\Reparo.ps1");
        // The reviewed feed stays independent. Uninstalling the desktop restores
        // the standalone runtime as the next weekly caller.
        string entry="$ErrorActionPreference = 'Continue'; if ([IO.File]::Exists('"+managed.Replace("'","''")+"')) { & '"+
            managed.Replace("'","''")+"' -New } else { & '"+script.Replace("'","''")+"' -New }; if ($null -ne $LASTEXITCODE) { exit [int]$LASTEXITCODE }";
        const string prefix="-NoProfile -NonInteractive -ExecutionPolicy Bypass ";
        string args=value(action+"t:Arguments");
        string routed=prefix+"-EncodedCommand "+Convert.ToBase64String(Encoding.Unicode.GetBytes(entry));
        string principal=value("t:Principals/t:Principal/t:UserId");
        XmlNode days=get(week+"t:DaysOfWeek"),start=get(trigger+"t:StartBoundary");
        if (get("t:Actions/*[2]")!=null || get("t:Triggers/*[2]")!=null ||
            get("t:Principals/*[2]")!=null || get(trigger+"t:Repetition")!=null ||
            get(trigger+"t:EndBoundary")!=null || get(trigger+"t:RandomDelay")!=null ||
            get(action+"t:WorkingDirectory")!=null ||
            (principal!="S-1-5-18" && principal!="SYSTEM") ||
            !String.Equals(value(action+"t:Command"),shell,StringComparison.OrdinalIgnoreCase) ||
            (args!=routed && args!=prefix+"-EncodedCommand "+Convert.ToBase64String(Encoding.Unicode.GetBytes(worker)) &&
             args!=prefix+"-File \""+script+"\" -New") ||
            value(week+"t:WeeksInterval")!="1" || days==null || days.ChildNodes.Count!=1 || start==null)
            return null;
        get(action+"t:Arguments").InnerText=routed;
        if (days.FirstChild.LocalName=="Friday" && start.InnerText.EndsWith("T11:00:00",StringComparison.Ordinal))
            return args==routed ? xml : doc.OuterXml;
        if (days.FirstChild.LocalName!="Tuesday") return null;
        DateTime next=now.Date.AddHours(11);
        while (next.DayOfWeek!=DayOfWeek.Friday || next<=now) next=next.AddDays(1);
        start.InnerText=next.ToString("yyyy-MM-dd'T'HH:mm:ss",CultureInfo.InvariantCulture);
        days.ReplaceChild(doc.CreateElement("Friday",Ns),days.FirstChild);
        XmlNode description=get("t:RegistrationInfo/t:Description");
        if (description!=null) description.InnerText="Updates Reparo from its reviewed pinned release every Friday at 11:00 AM.";
        return doc.OuterXml;
    }

    public static string Migrate(string work)
    {
        try {
            dynamic service=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
            service.Connect();
            dynamic folder=service.GetFolder(@"\");
            string original;
            try { original=(string)folder.GetTask(Name).Xml; }
            catch (Exception e) {
                if (e.HResult!=unchecked((int)0x80070002)) throw;
                return "No weekly CLI task found. No new task created.";
            }
            string plan=Plan(original,DateTime.Now);
            if (plan==null) return Other;
            if (plan==original) return "Friday 11 AM schedule already configured.";
            if ((string)folder.GetTask(Name).Xml!=original) return Other;
            File.WriteAllText(Path.Combine(work,"prior-weekly.xml"),original);
            // Update only. Keep the SYSTEM identity and suppress registration triggers.
            folder.RegisterTask(Name,plan,4|32,"SYSTEM",null,5,null);
            string saved=(string)folder.GetTask(Name).Xml;
            if (Plan(saved,DateTime.Now)!=saved) {
                folder.RegisterTask(Name,original,4|32,"SYSTEM",null,5,null);
                return "Weekly task verification failed. Restored the previous task.";
            }
            return Success;
        } catch(Exception e) {
            return "Check weekly self-update in Task Scheduler. Schedule migration could not be verified (0x"+e.HResult.ToString("X8")+").";
        }
    }
}
