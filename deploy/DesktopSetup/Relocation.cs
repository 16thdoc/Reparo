using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Threading;
using System.Xml;
using Microsoft.Win32;

// Relocate only entries created by Reparo. A customized job, profile entry
// or unknown updater is never replaced by matching a filename alone.
internal sealed class Relocation
{
    internal static readonly string Legacy=Path.Combine(Setup.Programs,Config.Registration);
    internal static readonly string Updates=Path.Combine(Setup.Programs,
        Config.Name=="Reparo"?"Reparo Preview Updates":"Reparo Validation Updates 01a26ec3");
    const string Run=@"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Login="Reparo Desktop";
    const string Client="Update-ReparoPreview.ps1";
    const string TaskNS="http://schemas.microsoft.com/windows/2004/02/mit/task";
    static string Tray(string path) { return "\""+Path.Combine(path,"Reparo.Desktop.exe")+"\" --tray"; }
    static bool Equal(string x,string y) { return String.Equals(x,y,StringComparison.OrdinalIgnoreCase); }

    internal static string NewStartup(string command)
    {
        return Equal(command,Tray(Legacy)) ? Tray(Setup.Target) : null;
    }
    internal static string Daily(string xml,string sid)
    {
        string name="Reparo-Daily-"+sid;
        var doc=new XmlDocument { XmlResolver=null };
        using(var r=XmlReader.Create(new StringReader(xml),new XmlReaderSettings { DtdProcessing=DtdProcessing.Prohibit }))
            doc.Load(r);
        var ns=new XmlNamespaceManager(doc.NameTable);
        ns.AddNamespace("t",TaskNS);
        Func<string,XmlNode> get=p=>doc.SelectSingleNode("/t:Task/"+p,ns);
        Func<string,string> text=p=>get(p)==null?"":get(p).InnerText;
        const string user="t:Principals/t:Principal/";
        const string action="t:Actions/t:Exec/";
        const string prefix="-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File \"";
        const string suffix="\" -Mode Scheduled";
        var arg=get(action+"t:Arguments");
        var cwd=get(action+"t:WorkingDirectory");
        string shell=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        if (arg==null || get("t:Actions/*[2]")!=null || get("t:Principals/*[2]")!=null ||
            text("t:RegistrationInfo/t:Description")!="Reparo Desktop Preview / "+name+" / "+sid ||
            text(user+"t:UserId")!=sid || text(user+"t:LogonType")!="InteractiveToken" ||
            text(user+"t:RunLevel")!="HighestAvailable" || !Equal(text(action+"t:Command"),shell) ||
            !Equal(arg.InnerText,prefix+Path.Combine(Legacy,"CatchUp.ps1")+suffix) ||
            (cwd!=null && !Equal(cwd.InnerText,Legacy) && !Equal(cwd.InnerText,Environment.SystemDirectory))) return null;
        arg.InnerText=prefix+Path.Combine(Setup.Target,"CatchUp.ps1")+suffix;
        if (cwd!=null && Equal(cwd.InnerText,Legacy)) cwd.InnerText=Setup.Target;
        return doc.OuterXml;
    }

    static string Enrolled { get { return Path.Combine(Updates,Client); } }
    static bool KnownClient(string hash)
    {
        return hash=="AE4A0860CE6FB678018ECBF6D9B2789568A2418B6D78D08F68730C6DACFAA848" ||
               hash=="F8DB563A83FB9E38676883EB6679846AAFD209613D86B64588D742565419F8EF" ||
               hash=="96C3701C211FBE9735457B9D18EFF1F37F045B1CA259367E427BBDDDF5E579A4" ||
               hash=="43AB5545C3344CBCEC2E828BFB8543B2EB785E674BE993A37D7EF72177592B48";
    }
#if !VALIDATION
    string sid,name,original,plan,startup,oldClient;
    dynamic folder;
#endif
    internal void Inspect()
    {
        Setup.CheckPath(Legacy);
        Setup.CheckPath(Updates);
#if !VALIDATION
        using(var user=WindowsIdentity.GetCurrent()) sid=user.User.Value;
        startup=NewStartup(Registry.GetValue(@"HKEY_CURRENT_USER\"+Run,Login,null) as string);
        Setup.CheckPath(Enrolled);
        if(File.Exists(Enrolled)) {
            string hash=Setup.HashFile(Enrolled);
            if(KnownClient(hash)) oldClient=hash;
        }
        name="Reparo-Daily-"+sid;
        dynamic scheduler=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
        scheduler.Connect();
        folder=scheduler.GetFolder(@"\");
        foreach(dynamic t in folder.GetTasks(1)) {
            string n=t.Name;
            if(!n.StartsWith("Reparo-CatchUp-",StringComparison.OrdinalIgnoreCase) &&
                !n.StartsWith("Reparo-Daily-",StringComparison.OrdinalIgnoreCase)) continue;
            string xml=t.Xml;
            if(xml.IndexOf(Legacy+@"\",StringComparison.OrdinalIgnoreCase)>=0) {
                if(n!=name || (int)t.State==4 || (plan=Daily(xml,sid))==null)
                    throw new IOException("Wait for active Catch Up or maintenance to finish and check the existing Reparo task. No task was replaced.");
                original=xml;
            }
        }
#endif
    }

    internal void Apply(string work)
    {
#if !VALIDATION
        var log=Path.Combine(work,"migration.log");
        Action<string> note=s=>File.AppendAllText(log,s+Environment.NewLine);
        if (startup!=null) {
            using(var key=Registry.CurrentUser.OpenSubKey(Run,true)) {
                if(key==null || NewStartup(key.GetValue(Login,null,RegistryValueOptions.DoNotExpandEnvironmentNames) as string)!=startup)
                    throw new IOException("The Reparo sign-in setting changed during installation.");
                key.SetValue(Login,startup,RegistryValueKind.String);
                if((string)key.GetValue(Login)!=startup) throw new IOException("Check Start with Windows.");
            }
            note("Updated the installing user's existing tray command.");
        }
        if(plan!=null) {
            if((string)folder.GetTask(name).Xml!=original) throw new IOException("The daily task changed during setup.");
            File.WriteAllText(Path.Combine(work,"prior-daily.xml"),original);
            // Update only. Preserve the existing interactive principal, trigger,
            // enabled state and settings and suppress registration triggers.
            folder.RegisterTask(name,plan,4|32,sid,null,3,null);
            string saved=(string)folder.GetTask(name).Xml;
            if(saved.IndexOf(Legacy+@"\",StringComparison.OrdinalIgnoreCase)>=0 ||
                saved.IndexOf(Path.Combine(Setup.Target,"CatchUp.ps1"),StringComparison.OrdinalIgnoreCase)<0)
                throw new IOException("Verify the daily Reparo task before running maintenance.");
            note("Moved the daily action and working directory.");
        }
        if (oldClient!=null) {
            string source=Path.Combine(Setup.Target,Client);
            string temp=Path.Combine(work,"controller.tmp");
            Setup.CheckPath(Enrolled); Setup.CheckPath(source);
            if(Setup.HashFile(Enrolled)!=oldClient) throw new IOException("The enrolled updater changed during installation.");
            File.Copy(source,temp,false);
            File.Replace(temp,Enrolled,Path.Combine(work,"previous-controller.ps1"));
            if(Setup.HashFile(Enrolled)!=Setup.HashFile(source)) throw new IOException("Check the enrolled updater.");
            note("Updated the enrolled controller without changing its schedule or channel.");
        } else if(File.Exists(Enrolled)) note("Existing updater left unchanged. Verify enrollment if it used a custom client.");
#endif
    }

    // Old update clients hold this exclusive lock until the last payload
    // check and the tray or GUI relaunch. Direct installers need no view.
    internal static bool FromOldUpdater()
    {
        string gate=Path.Combine(Updates,"update.lock");
        Setup.CheckPath(gate);
        if(!File.Exists(gate) || Equal(Setup.Target,Legacy)) return false;
        try { using(File.Open(gate,FileMode.Open,FileAccess.ReadWrite,FileShare.None)) return false; }
        catch(IOException e) {
            if((e.HResult & 0xffff)!=32) throw;
            return true;
        }
    }
    internal static void StartReadback(string work)
    {
        string exe=Path.Combine(work,"Readback.exe");
        using(var source=Assembly.GetExecutingAssembly().GetManifestResourceStream("Readback.exe"))
        using(var dest=new FileStream(exe,FileMode.CreateNew,FileAccess.Write,FileShare.None)) source.CopyTo(dest);
        using(var helper=Process.Start(new ProcessStartInfo(exe) {UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=work})) {
            for(int i=0;i<200;i++) {
                if (File.Exists(Path.Combine(work,"readback.ready"))) return;
                if (helper.HasExited) break;
                Thread.Sleep(100);
            }
        }
        throw new IOException("The older updater could not verify the new folder. Check the setup receipt and reopen Reparo.");
    }
}
