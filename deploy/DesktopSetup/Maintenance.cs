// Preview maintenance broker. Built for .NET Framework 4.8 so service startup
// has no dependency on the WPF runtime, installed SDKs or a user profile.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

[assembly: System.Reflection.AssemblyFileVersion("2.0.1.5")]

internal static class MaintenancePlan
{
    // Each alternative is a complete invocation. No paths, task names, owner,
    // installer arguments, command fragments, extra flags or implicit defaults.
    private const string App = @"(?:(?:winget|msstore):[A-Za-z0-9][A-Za-z0-9._+-]{0,159}|scoop:beszel-agent)";
    private static readonly Regex Allowed = new Regex(
        @"\A(?:-Version|-Update|-WindowsUpdate(?: -Force)?|-Force(?: -AllowReboot)?|-ThirdParty(?: -Force)?"+
        @"|-DesktopUpdate [0-9A-F]{64} [a-f0-9]{32}"+
        @"|-App "+App+@"(?:,"+App+@"){0,99}(?: -Force)?"+
        @"|-CatchUp(?: -Force)?(?: -AllowReboot -MaxReboots (?:[1-9]|10))?|-CancelCatchUp"+
        @"|-Mode ArmOnce -Due [1-9][0-9]{9} -Ticket [a-f0-9]{32} -Wake [01]|-Mode RemoveOnce -Ticket [a-f0-9]{32}"+
        @"|-Mode RemoveSchedule|-Mode SetSchedule -Minute (?:0|[1-9][0-9]{0,3}) -Minutes (?:30|60|90|120|180|240|360)(?: -Aggressive)?(?: -AutoRestart)?)\z",
        RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(200));

    internal static bool Valid(string text)
    {
        if (String.IsNullOrEmpty(text) || text.Length>16032 || text.Contains("..") || !Allowed.IsMatch(text)) return false;
        if (text.StartsWith("-Mode SetSchedule ",StringComparison.Ordinal))
        {
            int minute=Int32.Parse(text.Split(' ')[3],System.Globalization.CultureInfo.InvariantCulture);
            return minute<1440 && minute%30==0;
        }
        return true;
    }
}

internal sealed class Maintenance : ServiceBase
{
    #if PREVIOUS
    const string NameId="ReparoMaintenanceValidation01a26ec3", Folder="Reparo Validation 01a26ec3";
    #elif VALIDATION
    const string NameId="ReparoMaintenanceValidation01a26ec3", Folder="Reparo Validation RC5 01a26ec3";
    #else
    const string NameId="ReparoMaintenancePreview", Folder="Reparo";
    #endif
    const string Endpoint=NameId+"-v1";
    static readonly string Root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),Folder);
    static readonly string Program=Path.Combine(Root,"Reparo.Maintenance.exe");
    static readonly SecurityIdentifier Admins=new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid,null);
    static readonly SecurityIdentifier SystemSid=new SecurityIdentifier(WellKnownSidType.LocalSystemSid,null);
    static readonly SecurityIdentifier Network=new SecurityIdentifier(WellKnownSidType.NetworkSid,null);
    static readonly Encoding Utf8=new UTF8Encoding(false,true);
    SecurityIdentifier owner;
    string installingOwner;
    static bool ValidLocation()
    {
        return String.Equals(typeof(Maintenance).Assembly.Location,Program,StringComparison.OrdinalIgnoreCase) &&
               (File.GetAttributes(Root)&FileAttributes.ReparsePoint)==0;
    }
    volatile bool stopping;
    readonly object gate=new object();
    NamedPipeServerStream listener;
    int busy, cancelling, clients;

    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeClientProcessId(SafePipeHandle handle,out uint pid);
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetNamedPipeServerProcessId(SafePipeHandle handle,out uint pid);

    static NamedPipeServerStream Listen(string name,SecurityIdentifier allowed)
    {
        var acl=new PipeSecurity();
        acl.SetAccessRuleProtection(true,false);
        acl.AddAccessRule(new PipeAccessRule(Network,PipeAccessRights.FullControl,AccessControlType.Deny));
        acl.AddAccessRule(new PipeAccessRule(SystemSid,PipeAccessRights.FullControl,AccessControlType.Allow));
        acl.AddAccessRule(new PipeAccessRule(allowed,PipeAccessRights.ReadData|PipeAccessRights.WriteData|PipeAccessRights.Synchronize|PipeAccessRights.ReadAttributes,AccessControlType.Allow));
        return new NamedPipeServerStream(name,PipeDirection.InOut,12,PipeTransmissionMode.Byte,PipeOptions.Asynchronous,4096,4096,acl);
    }
    // Reject a substituted server, including on the private worker channel.
    static NamedPipeClientStream Connect(string name)
    {
        var p=new NamedPipeClientStream(".",name,PipeAccessRights.ReadData|PipeAccessRights.WriteData|PipeAccessRights.Synchronize,
            PipeOptions.None,TokenImpersonationLevel.Identification,HandleInheritability.None);
        try
        {
            p.Connect(2200);
            uint pid;
            if (!GetNamedPipeServerProcessId(p.SafePipeHandle,out pid) || pid==0) throw new UnauthorizedAccessException();
            using (var svc=new ManagementObject("Win32_Service.Name='"+NameId+"'"))
                if ((uint)svc["ProcessId"]!=pid || (string)svc["State"]!="Running") throw new UnauthorizedAccessException();
            return p;
        }
        catch { p.Dispose(); throw; }
    }
    static void Send(Stream p,string s)
    {
        byte[] body=Utf8.GetBytes(s);
        if(body.Length>16384) throw new InvalidDataException();
        var frame=new byte[body.Length+4];
        Buffer.BlockCopy(BitConverter.GetBytes(body.Length),0,frame,0,4);
        Buffer.BlockCopy(body,0,frame,4,body.Length);
        p.Write(frame,0,frame.Length);
        p.Flush();
    }
    static byte[] Take(Stream p,int n)
    {
        if (n<=0 || n>16384) throw new InvalidDataException();
        var b=new byte[n];
        for (int i=0;i<n;)
        {
            int count=p.Read(b,i,n-i);
            if (count==0) throw new EndOfStreamException();
            i+=count;
        }
        return b;
    }
    static string Receive(Stream p) { return Utf8.GetString(Take(p,BitConverter.ToInt32(Take(p,4),0))); }
    static string Hello(Stream p)
    {
        var read=Task.Run(()=>Receive(p));
        if (!read.Wait(10000)) throw new System.TimeoutException();
        return read.Result;
    }
    int Peer(NamedPipeServerStream p)
    {
        SecurityIdentifier sid=null;
        p.RunAsClient(delegate { using(var who=WindowsIdentity.GetCurrent(true)) sid=who.User; });
        uint pid;
        if (sid!=owner || !GetNamedPipeClientProcessId(p.SafePipeHandle,out pid)) throw new UnauthorizedAccessException();
        using (var proc=Process.GetProcessById((int)pid))
        {
            int session=proc.SessionId;
            if (session<=0 || !String.Equals(proc.MainModule.FileName,Program,StringComparison.OrdinalIgnoreCase))
                throw new UnauthorizedAccessException();
            return session;
        }
    }
    protected override void OnStart(string[] args)
    {
        // Tell SCM the service has connected before loading identity and pipe dependencies.
        RequestAdditionalTime(60000);
        string step="location";
        try {
            if (!ValidLocation() || Environment.UserInteractive) throw new UnauthorizedAccessException();
            step="identity";
            owner=new SecurityIdentifier(installingOwner);
            if (owner==SystemSid || !owner.IsAccountSid() || !WindowsIdentity.GetCurrent().IsSystem) throw new UnauthorizedAccessException();
            step="listener";
            listener=Listen(Endpoint,owner);
            Task.Run((Action)Accept);
        } catch(Exception ex) {
            ExitCode=1064;
            try { EventLog.WriteEntry("Reparo startup failed at "+step+": "+ex.GetType().Name+" 0x"+ex.HResult.ToString("X8"),EventLogEntryType.Error); } catch { }
            throw;
        }
    }
    protected override void OnStop()
    {
        lock(gate) { stopping=true; if (listener!=null) listener.Dispose(); }
    }
    void Accept()
    {
        while(!stopping)
        {
            try
            {
                var p=listener;
                p.WaitForConnection();
                lock(gate)
                {
                    if(stopping) { p.Dispose();return; }
                    listener=null;
                }
                if(Interlocked.Increment(ref clients)>8) { Interlocked.Decrement(ref clients);p.Dispose(); }
                else Task.Run(()=>Handle(p));
            }
            catch(Exception) { if(stopping) return; Thread.Sleep(250); }
            lock(gate)
            {
                if(stopping) return;
                if(listener!=null) listener.Dispose();
                listener=Listen(Endpoint,owner);
            }
        }
    }
    void Audit(string message)
    {
        try { EventLog.WriteEntry(message,EventLogEntryType.Information); } catch { }
    }
    void Handle(NamedPipeServerStream p)
    {
        using(p)
        try
        {
            string request=Hello(p);
            int session=Peer(p);
            if(request=="PING") { Send(p,"READY");return; }
            if(!MaintenancePlan.Valid(request)) { Send(p,"REJECTED");return; }
            #if VALIDATION
            if(request!="-Version") { Send(p,"REJECTED");return; }
            #endif
            bool cancel=request=="-CancelCatchUp";
            if((cancel ? Interlocked.Exchange(ref cancelling,1):Interlocked.Exchange(ref busy,1))!=0)
            { Send(p,"BUSY");return; }
            try
            {
                string action=request.Split(' ')[0];
                Audit("Accepted "+action+" in session "+session);
                string receipt;
                // A Desktop worker takes the controller's exclusive update.lock
                // before checking for active work. Other service jobs hold a
                // shared handle through completion, including worker startup.
                using (var lease=Lease(request))
                {
                    if (lease==null && !request.StartsWith("-DesktopUpdate ",StringComparison.Ordinal))
                    { Send(p,"BUSY");return; }
                    receipt=RunInSession(request,session);
                }
                Audit(action+" completed: "+receipt);
                Send(p,receipt);
            }
            finally { if(cancel) Interlocked.Exchange(ref cancelling,0);else Interlocked.Exchange(ref busy,0); }
        }
        catch(Exception error)
        {
            try { EventLog.WriteEntry("Reparo request stopped: "+error.GetType().Name+" "+error.HResult.ToString("X8"),EventLogEntryType.Warning); } catch { }
            try { Send(p,"UNKNOWN "+error.HResult.ToString("X8")); } catch { }
        }
        finally { Interlocked.Decrement(ref clients); }
    }

    static FileStream Lease(string request)
    {
        if (request.StartsWith("-DesktopUpdate ",StringComparison.Ordinal)) return null;
        #if VALIDATION
        string directory=Root;
        #else
        string directory=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"Reparo Preview Updates");
        #endif
        Directory.CreateDirectory(directory);
        string file=Path.Combine(directory,"update.lock");
        if ((File.GetAttributes(directory)&FileAttributes.ReparsePoint)!=0 ||
            (File.Exists(file) && (File.GetAttributes(file)&FileAttributes.ReparsePoint)!=0)) throw new UnauthorizedAccessException();
        try {
            return new FileStream(file,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.ReadWrite);
        } catch (IOException) { return null; }
    }

    // The service does not run package managers, scripts or installers as SYSTEM.
    // Task Scheduler supplies the already signed-in account, its profile and
    // user session. The task contains only the protected worker and a nonce.
    string RunInSession(string request,int session)
    {
        string id=Guid.NewGuid().ToString("N");
        string name=NameId+"-"+id;
        using(var job=Listen(Endpoint+"-"+id,Admins))
        {
            dynamic scheduler=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
            scheduler.Connect();
            dynamic root=scheduler.GetFolder("\\");
            dynamic spec=scheduler.NewTask(0);
            spec.Principal.UserId=owner.Value;
            spec.Principal.LogonType=3; // TASK_LOGON_INTERACTIVE_TOKEN
            spec.Principal.RunLevel=1;
            spec.Settings.DisallowStartIfOnBatteries=false;
            spec.Settings.StopIfGoingOnBatteries=false;
            spec.Settings.ExecutionTimeLimit="PT0S";
            spec.Settings.AllowDemandStart=true;
            dynamic action=spec.Actions.Create(0);
            action.Path=Program;
            action.Arguments="--job "+id;
            action.WorkingDirectory=Root;
            // CREATE only, no triggers, no stored credentials. Deny edits from the desktop.
            dynamic task=root.RegisterTaskDefinition(name,spec,2|16,owner.Value,null,3,"D:P(A;;GA;;;SY)(A;;GA;;;BA)");
            try
            {
                task.RunEx(null,4,session,null); // TASK_RUN_USE_SESSION_ID
                if(!job.WaitForConnectionAsync().Wait(30000)) throw new System.TimeoutException();
                if(Hello(job)!="WORKER" || Peer(job)!=session) throw new UnauthorizedAccessException();
                Send(job,request);
                string result=Receive(job);
                if(request.StartsWith("-DesktopUpdate ",StringComparison.Ordinal))
                {
                    if(!Regex.IsMatch(result,@"\ASTARTED [1-9][0-9]{0,9}\z")) throw new InvalidDataException();
                    return result;
                }
                if(!Regex.IsMatch(result,@"\ARESULT [1-9][0-9]{0,9} -?[0-9]{1,10}\z")) throw new InvalidDataException();
                return result;
            }
            finally { root.DeleteTask(name,0); }
        }
    }

    static int Worker(string id)
    {
        if(!Regex.IsMatch(id,@"\A[a-f0-9]{32}\z") || !Environment.UserInteractive || Process.GetCurrentProcess().SessionId==0) return 11;
        using(var who=WindowsIdentity.GetCurrent())
        using(var p=Connect(Endpoint+"-"+id))
        {
            if(who.IsSystem || !new WindowsPrincipal(who).IsInRole(WindowsBuiltInRole.Administrator)) return 12;
            Send(p,"WORKER");
            string plan=Hello(p);
            if(!MaintenancePlan.Valid(plan)) return 13;
            bool schedule=plan.StartsWith("-Mode ",StringComparison.Ordinal);
            bool desktop=plan.StartsWith("-DesktopUpdate ",StringComparison.Ordinal);
            if(desktop)
            {
                var parts=plan.Split(' ');
                plan="-Mode Desktop -Approval "+parts[1]+" -Ticket "+parts[2]+" -Owner "+who.User.Value;
            }
            string file=Path.Combine(Root,desktop?"Update-ReparoPreview.ps1":schedule?"CatchUp.ps1":"Reparo.ps1");
            if((File.GetAttributes(file)&FileAttributes.ReparsePoint)!=0) return 14;
            var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")) {
                WorkingDirectory=Environment.SystemDirectory, UseShellExecute=false, CreateNoWindow=true,
                Arguments="-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \""+file+"\" "+plan+
                    (schedule?" -Owner "+who.User.Value:"")
            };
            start.EnvironmentVariables["REPARO_SERVICE_JOB"]="1";
            // Do not resolve inherited profile modules or environment overrides for the engine.
            start.EnvironmentVariables["PSModulePath"]=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\Modules")+";"+
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),@"WindowsPowerShell\Modules");
            using(var child=Process.Start(start))
            {
                // The MSI replaces this broker. Release the temporary task and
                // the caller before the independent updater is allowed to install.
                if(desktop) { Send(p,"STARTED "+child.Id); return 0; }
                child.WaitForExit();
                Send(p,"RESULT "+child.Id+" "+child.ExitCode);
            }
        }
        return 0;
    }

    static int Client(string request)
    {
        bool sent=false;
        try
        {
            using(var p=Connect(Endpoint))
            {
                sent=true;
                Send(p,request);
                string reply=request=="PING"?Hello(p):Receive(p);
                Console.WriteLine(reply);
                return reply=="READY" || (request.StartsWith("-DesktopUpdate ",StringComparison.Ordinal) && Regex.IsMatch(reply,@"\ASTARTED [1-9][0-9]{0,9}\z")) || Regex.IsMatch(reply,@"\ARESULT [0-9]+ 0\z")?0:21;
            }
        }
        catch(Exception) { Console.WriteLine(sent?"UNKNOWN":"UNAVAILABLE"); return sent?22:20; }
    }
    static int Main(string[] args)
    {
        try
        {
            if(args.Length==2 && args[0]=="--service")
            {
                using(var service=new Maintenance {ServiceName=NameId,installingOwner=args[1]})
                    ServiceBase.Run(service);
                return 0;
            }
            if(args.Length>1 && args[0]=="--validate") return MaintenancePlan.Valid(String.Join(" ",args.Skip(1)))?0:2;
            if(!ValidLocation()) return 3;
            if(args.Length==2 && args[0]=="--job") return Worker(args[1]);
            if(args.Length==1 && args[0]=="--ping") return Client("PING");
            string request=String.Join(" ",args.Skip(1));
            if(args.Length>1 && args[0]=="--request" && MaintenancePlan.Valid(request)) return Client(request);
            return 2;
        }
        catch(Exception) { return 23; }
    }
}
