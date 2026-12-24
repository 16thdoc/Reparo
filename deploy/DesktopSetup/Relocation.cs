using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.Text.RegularExpressions;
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
    static readonly string Launcher=Path.Combine(Setup.Target,"Reparo.Background.exe");

    // Match the complete action and account. Do not infer ownership from a
    // name or a substring. Preserve triggers, settings, token and run level.
    internal static string PlanTask(string xml,string sid,string name)
    {
        var doc=new XmlDocument { XmlResolver=null };
        using(var r=XmlReader.Create(new StringReader(xml),new XmlReaderSettings { DtdProcessing=DtdProcessing.Prohibit }))
            doc.Load(r);
        var ns=new XmlNamespaceManager(doc.NameTable);
        ns.AddNamespace("t",TaskNS);
        Func<string,XmlNode> get=p=>doc.SelectSingleNode("/t:Task/"+p,ns);
        Func<string,string> text=p=>get(p)==null?"":get(p).InnerText;
        const string user="t:Principals/t:Principal/";
        const string action="t:Actions/t:Exec/";
        const string prefix="-NoProfile -NonInteractive -WindowStyle Hidden ";
        var arg=get(action+"t:Arguments");
        var cwd=get(action+"t:WorkingDirectory");
        string shell=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        if (arg==null || get("t:Actions/*[2]")!=null || get("t:Principals/*[2]")!=null ||
            text(user+"t:UserId")!=sid || text(user+"t:LogonType")!="InteractiveToken" ||
            !Equal(text(action+"t:Command"),shell)) return null;
        string level=text(user+"t:RunLevel"),description=text("t:RegistrationInfo/t:Description");
        string mode;
        if (name=="Reparo-Managed-Heartbeat" || name=="Reparo-Managed-Update" || name=="Reparo-Managed-CatchUp") {
            mode=name.Substring("Reparo-Managed-".Length);
            if ((level!="" && level!="LeastPrivilege") || cwd!=null ||
                description!="Reparo pilot. Only Heartbeat runs on a timer. No forced updates or automatic restarts." ||
                !Equal(arg.InnerText,"-NoLogo "+prefix+"-File \""+Path.Combine(Updates,@"Managed\Pilot.ps1")+"\" -Mode "+mode)) return null;
        } else if (name=="Reparo-Desktop-Preview-Update") {
            if (level!="HighestAvailable" || cwd==null || !Equal(cwd.InnerText,Updates) ||
                description!="Update the Reparo desktop preview from the reviewed preview channel for this signed-in account." ||
                !Equal(arg.InnerText,prefix+"-File \""+Enrolled+"\" -Mode Automatic")) return null;
            mode="Automatic";
        } else {
            if (level!="HighestAvailable" || description!="Reparo Desktop Preview / "+name+" / "+sid ||
                (cwd!=null && !Equal(cwd.InnerText,Legacy) && !Equal(cwd.InnerText,Setup.Target) && !Equal(cwd.InnerText,Environment.SystemDirectory))) return null;
            string suffix;
            if (name=="Reparo-Daily-"+sid) {
                mode="Scheduled";
                suffix="CatchUp.ps1\" -Mode Scheduled";
            } else if (Regex.IsMatch(name,@"\AReparo-CatchUp-[a-f0-9]{32}\z")) {
                string run=name.Substring("Reparo-CatchUp-".Length);
                mode="Resume "+run;
                suffix="Reparo.ps1\" -ResumeCatchUp "+run;
            } else return null;
            string begin=prefix+"-ExecutionPolicy Bypass -File \"";
            if (!Equal(arg.InnerText,begin+Legacy+@"\"+suffix) && !Equal(arg.InnerText,begin+Setup.Target+@"\"+suffix)) return null;
            if (cwd!=null && Equal(cwd.InnerText,Legacy)) cwd.InnerText=Setup.Target;
        }
        get(action+"t:Command").InnerText=Launcher;
        arg.InnerText=mode;
        return doc.OuterXml;
    }

    static string Enrolled { get { return Path.Combine(Updates,Client); } }
    static bool KnownClient(string hash)
    {
        return hash=="C1CC385F108F4BCD928C444181743643E33D5847A6F60D901A10A1C3DADDBCDB" ||
               hash=="FB073DAA7C5BF2EA7F126873AB5E5D51F894F549574768A84FB83CE3C2266C43" ||
               hash=="AE4A0860CE6FB678018ECBF6D9B2789568A2418B6D78D08F68730C6DACFAA848" ||
               hash=="F8DB563A83FB9E38676883EB6679846AAFD209613D86B64588D742565419F8EF" ||
               hash=="96C3701C211FBE9735457B9D18EFF1F37F045B1CA259367E427BBDDDF5E579A4" ||
               hash=="43AB5545C3344CBCEC2E828BFB8543B2EB785E674BE993A37D7EF72177592B48";
    }
#if !VALIDATION
    string sid,startup,oldClient;
    sealed class Change { internal string Name, Before, After; }
    readonly List<Change> changes=new List<Change>();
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
        string pilot=Path.Combine(Updates,@"Managed\Pilot.ps1");
        dynamic scheduler=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
        scheduler.Connect();
        folder=scheduler.GetFolder(@"\");
        foreach(dynamic t in folder.GetTasks(1)) {
            string n=t.Name;
            if (!n.StartsWith("Reparo-",StringComparison.OrdinalIgnoreCase)) continue;
            string xml=t.Xml;
            string after=PlanTask(xml,sid,n);
            if (after==null) {
                if ((n.StartsWith("Reparo-CatchUp-") || n.StartsWith("Reparo-Daily-")) &&
                    xml.IndexOf(Legacy+@"\",StringComparison.OrdinalIgnoreCase)>=0)
                    throw new IOException("Check the existing legacy Reparo task. No task was replaced.");
                continue;
            }
            if (n=="Reparo-Desktop-Preview-Update" && oldClient==null) continue;
            if (n.StartsWith("Reparo-Managed-")) {
                Setup.CheckPath(pilot);
                if (!File.Exists(pilot)) continue;
            }
            if ((int)t.State==4 && n!="Reparo-Desktop-Preview-Update")
                throw new IOException("A Reparo task is running. Wait for it to finish before updating.");
            changes.Add(new Change {Name=n,Before=xml,After=after});
        }
#endif
    }

    internal void Apply(string work)
    {
#if !VALIDATION
        var log=Path.Combine(work,"migration.log");
        Action<string> note=s=>File.AppendAllText(log,s+Environment.NewLine);
        string shim=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),@"Reparo\bin\reparo.cmd");
        Setup.CheckPath(shim);
        // Retire only the unmodified standalone Windows shim on the standard
        // path. Do not remove the pinned script, other binaries or settings.
        if (File.Exists(shim) && Setup.HashFile(shim)=="8118F97E76D426E1DE59E0C3D935DFB5805461A1820B3EC0430A28ED9C91A3F9" &&
            File.Exists(Path.Combine(Setup.Target,@"bin\reparo.cmd")) && File.Exists(Path.Combine(Setup.Target,@"bin\reparo2.cmd"))) {
            string archive=Path.Combine(work,"prior-command.cmd.bak");
            File.Move(shim,archive);
            note("Archived the matching standalone command. Both public names use the installed Reparo engine.");
        }
        if (startup!=null) {
            using(var key=Registry.CurrentUser.OpenSubKey(Run,true)) {
                if(key==null || NewStartup(key.GetValue(Login,null,RegistryValueOptions.DoNotExpandEnvironmentNames) as string)!=startup)
                    throw new IOException("The Reparo sign-in setting changed during installation.");
                key.SetValue(Login,startup,RegistryValueKind.String);
                if((string)key.GetValue(Login)!=startup) throw new IOException("Check Start with Windows.");
            }
            note("Updated the installing user's existing tray command.");
        }
        Setup.CheckPath(Launcher);
        if (!File.Exists(Launcher)) throw new IOException("Missing Reparo background launcher.");
        foreach(var change in changes) {
            if ((string)folder.GetTask(change.Name).Xml!=change.Before)
                throw new IOException("A Reparo task changed during setup.");
            File.WriteAllText(Path.Combine(work,"prior-"+change.Name+".xml"),change.Before);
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
        var saved=new Stack<Change>();
        try {
            foreach(var change in changes) {
                if ((string)folder.GetTask(change.Name).Xml!=change.Before)
                    throw new IOException("A Reparo task changed during migration.");
                // UPDATE | IGNORE_REGISTRATION_TRIGGERS. Retain the existing ACL.
                folder.RegisterTask(change.Name,change.After,4|32,sid,null,3,null);
                saved.Push(change);
                dynamic task=folder.GetTask(change.Name);
                var actual=new XmlDocument { XmlResolver=null };
                actual.LoadXml((string)task.Xml);
                var result=new XmlDocument { XmlResolver=null };
                result.LoadXml(change.After);
                if (!Equal(actual.GetElementsByTagName("Command",TaskNS)[0].InnerText,Launcher) ||
                    actual.GetElementsByTagName("Arguments",TaskNS)[0].InnerText!=result.GetElementsByTagName("Arguments",TaskNS)[0].InnerText)
                    throw new IOException("Reparo task action verification failed.");
                note("Migrated "+change.Name+" to the background launcher.");
            }
        } catch {
            foreach(var change in saved) {
                try { folder.RegisterTask(change.Name,change.Before,4|32,sid,null,3,null); }
                catch { note("Check rollback of "+change.Name+". Original XML retained."); }
            }
            if (oldClient!=null && Setup.HashFile(Enrolled)==Setup.HashFile(Path.Combine(Setup.Target,Client)))
                File.Replace(Path.Combine(work,"previous-controller.ps1"),Enrolled,null);
            throw;
        }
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
