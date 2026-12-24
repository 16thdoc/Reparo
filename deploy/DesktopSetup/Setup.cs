using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Reparo Setup")]
[assembly: AssemblyProduct("Reparo")]
[assembly: AssemblyFileVersion("2.0.1.7")]
[assembly: AssemblyInformationalVersion("2.0.0-preview.25")]

internal static class Setup
{
    // Only constants from the build and absolute OS known folders are used for
    // elevated paths. No caller-supplied directory, executable, MSI or arguments.
    internal static readonly string Programs=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    internal static readonly string Target=Path.Combine(Programs,Config.Name);
#if VALIDATION
    private static readonly string OldBin=Path.Combine(Programs,"Reparo Fixture 01a26ec3","bin");
#else
    private static readonly string OldBin=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),"Reparo","bin");
#endif
    private static readonly string OldShim=Path.Combine(OldBin,Config.Command+".cmd");
    private static readonly Dictionary<string,string> Known=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
        {"Reparo.Desktop.exe","1A19FDC2526F85CEC3AC78FF7CF777C60E5A8CDD6F1452C3BB7C1D572DFF5126"},
        {"Reparo.Desktop.dll","716190E289022B28A60029D3C677C31560D1D2ED77F78126317BC393144BC0ED"},
        {"Reparo.Desktop.runtimeconfig.json","96BC2946DFF8790400D652EC7F8DE7BB043E954980D59470C112788B68A1FBD3"},
        {"Reparo.Desktop.deps.json","BD1D52976B807BAA7D771724914EEEF0D2468D87ACD7819C9D2F4504328896F2"},
        {"Reparo.ps1","02B45627C8817885E2BC6B828C8DFD2196EAA049256273A25177BA747A4698E3"}
    };
    [DllImport("msi.dll",CharSet=CharSet.Unicode)]
    private static extern int MsiQueryProductState(string product);
    internal static string Receipt="";
    internal static string Schedule="";
    internal static string Problem="";
    internal static bool Repair { get { return MsiQueryProductState(Config.Product)==5; } }

    private static string Hash(Stream stream)
    {
        using (var sha=SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","");
    }
    internal static string HashFile(string path)
    {
        using(var f=File.OpenRead(path)) return Hash(f);
    }
    internal static void CheckPath(string path)
    {
        for (string p=Path.GetFullPath(path);!String.IsNullOrEmpty(p);p=Path.GetDirectoryName(p))
        {
            try {
                if ((File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0)
                    throw new InvalidOperationException("Setup found a redirected installation path. Existing files were preserved.");
            } catch (FileNotFoundException) { }
              catch (DirectoryNotFoundException) { }
        }
    }

    // Setup can be launched by the very script it is about to replace.
    // Permit only that parent with one of our exact, closed command forms.
    // Other sessions, siblings and general CLI actions must still defer.
    internal static bool Controller(uint parent,uint pid,string image,string command)
    {
        string shell=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        if (pid!=parent || !String.Equals(image,shell,StringComparison.OrdinalIgnoreCase)) return false;
        string executable=Regex.Escape(shell);
        string target="(?:"+Regex.Escape(Target+@"\")+"|"+Regex.Escape(Relocation.Legacy+@"\")+")";
        string prefix="\\A(?:\""+executable+"\"|"+executable+")";
        // Maintenance starts with -NoLogo. The direct desktop launchers start with -NoProfile.
        string desktop=" (?:-NoLogo -NoProfile -NonInteractive|-NoProfile (?:-NoLogo -NonInteractive|-NonInteractive -NoLogo))"+
            " -ExecutionPolicy Bypass -File \""+
            target+"Update-ReparoPreview\\.ps1\" -Mode Desktop -Approval [0-9A-F]{64} -Ticket [0-9a-f]{32} -Owner S-1-5-21-[0-9-]{7,80}";
        // cmd.exe can leave two spaces after the executable in the raw command line.
        string edge=" {1,2}-NoProfile -ExecutionPolicy Bypass -File \""+target+@"(?:Route|(?:bin\\\.\.\\)?Reparo)\.ps1"" -n(?: -Json)?";
        return Regex.IsMatch(command,prefix+"(?:"+desktop+"|"+edge+")\\z",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    }

    private static bool Preflight()
    {
        CheckPath(Target);
        CheckPath(OldShim);
        CheckPath(Relocation.Legacy);
        if (Directory.Exists(Target) || Directory.Exists(Relocation.Legacy))
        {
            // No command line is recorded. Wait for an active CLI run as well as the tray.
            uint parent;
            using(var current=new ManagementObject("Win32_Process.Handle='"+Process.GetCurrentProcess().Id+"'"))
                parent=(uint)current["ParentProcessId"];
            using(var query=new ManagementObjectSearcher("SELECT ProcessId,ExecutablePath,CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'"))
            using(var rows=query.Get())
            foreach(ManagementObject worker in rows)
            {
                string command=worker["CommandLine"] as string;
                if (command!=null && (command.IndexOf(Target+@"\",StringComparison.OrdinalIgnoreCase)>=0 ||
                    command.IndexOf(Relocation.Legacy+@"\",StringComparison.OrdinalIgnoreCase)>=0) &&
                    !Controller(parent,(uint)worker["ProcessId"],worker["ExecutablePath"] as string,command))
                    throw new IOException("Reparo is running a command. Wait for it to finish, then try again.");
            }
        }
        foreach(var p in Process.GetProcessesByName("Reparo.Desktop"))
        {
            using (p)
            {
                try {
                    if (!p.HasExited && (String.Equals(p.MainModule.FileName,Path.Combine(Target,"Reparo.Desktop.exe"),StringComparison.OrdinalIgnoreCase) ||
                        String.Equals(p.MainModule.FileName,Path.Combine(Relocation.Legacy,"Reparo.Desktop.exe"),StringComparison.OrdinalIgnoreCase)))
                        throw new IOException("Let any update finish. Close the Reparo window, then right-click its seal and choose “Exit until next sign-in”. Click Install again.");
                }
                catch (InvalidOperationException) { if (!p.HasExited) throw; }
            }
        }
        string owner=(string)Registry.GetValue(@"HKEY_LOCAL_MACHINE\Software\Reparo\"+Config.Registration,"Product",null);
        bool managed=owner!=null && MsiQueryProductState(owner)==5;
        // RC1 and earlier used the registration name as their install directory.
        // A legacy registry entry alone never gives us ownership of the new path.
        string directory=Registry.GetValue(@"HKEY_LOCAL_MACHINE\Software\Reparo\"+Config.Registration,"Directory",null) as string;
        bool targetOwned=managed && String.Equals((directory??"").TrimEnd('\\'),Target,StringComparison.OrdinalIgnoreCase);
        if ((Directory.Exists(Target) || File.Exists(Target)) && !targetOwned && !Repair &&
            !String.Equals(Relocation.Legacy,Target,StringComparison.OrdinalIgnoreCase)) throw Unknown();
        if (managed || Repair)
        {
            if (File.Exists(OldShim)) throw new IOException("An extra Reparo command exists. Resolve the conflicting installation first.");
            return false;
        }
        if (!Directory.Exists(Relocation.Legacy) && !File.Exists(OldShim) && !File.Exists(Relocation.Legacy)) return false;
        if (!Directory.Exists(Relocation.Legacy) || !File.Exists(OldShim) ||
            Directory.GetFileSystemEntries(Relocation.Legacy).Length!=Known.Count ||
            HashFile(OldShim)!="50F3F9408775E38877066924E710C03DC87272B80580A7EF82DB1C15D5B00932")
            throw Unknown();
        foreach (var entry in Known)
        {
            var path=Path.Combine(Relocation.Legacy,entry.Key);
            CheckPath(path);
            if (!File.Exists(path) || HashFile(path)!=entry.Value) throw Unknown();
        }
        return true;
    }
    private static Exception Unknown()
    {
        return new IOException("An unrecognized installation or modified file is present. Setup left it in place. Review the existing files before installing.");
    }
    private static Stream Package()
    {
        var s=Assembly.GetExecutingAssembly().GetManifestResourceStream("Reparo.msi");
        if(s==null || Hash(s)!=Config.Hash) throw new InvalidDataException("The embedded installer failed verification.");
        s.Position=0;
        return s;
    }

    internal static int ServiceResult;
    internal static string ServiceDetail="";
    static int CheckService(string work)
    {
        string step="setup";
        string log=Path.Combine(work,"service-start.log");
        Action<string> record=delegate(string line) {
            File.AppendAllText(log,DateTime.UtcNow.ToString("o")+" "+line+Environment.NewLine);
        };
        try {
            record("Reparo "+FileVersionInfo.GetVersionInfo(Assembly.GetExecutingAssembly().Location).FileVersion+" / "+Config.Service);
            step="service file";
            string path=Path.Combine(Target,"Reparo.Maintenance.exe");
            CheckPath(path);
            string actual=HashFile(path);
            record("Reparo.Maintenance.exe present, hash match="+String.Equals(actual,Config.ServiceHash,StringComparison.OrdinalIgnoreCase));
            step="registration";
            using(var key=Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\"+Config.Service))
            using(var me=System.Security.Principal.WindowsIdentity.GetCurrent()) {
                if(key==null || !ReparoServiceReadiness.Matches(path,me.User.Value,key.GetValue("ImagePath") as string,
                    key.GetValue("ObjectName") as string,Config.ServiceHash,actual)) {
                    record("Registration, installation owner or binary mismatch. No start attempted.");
                    return 13;
                }
            }
            step="Windows service controller";
            int code=ReparoServiceReadiness.Check(Config.Service,record);
            record("Result="+code);
            return code;
        } catch(Exception ex) {
            var cause=ex.GetBaseException();
            var missing=cause as FileNotFoundException;
            string file=missing!=null ? Path.GetFileName(missing.FileName??"") : "";
            if(!Regex.IsMatch(file,@"\A[A-Za-z0-9_.-]{1,128}\z")) file="";
            ServiceDetail=step=="service file" && missing!=null
                ? "Reparo.Maintenance.exe is missing. Check protection history and run Repair."
                : "Maintenance check failed during "+step+".";
            try { record("Service check failed during "+step+" "+cause.GetType().Name+
                " HRESULT=0x"+cause.HResult.ToString("X8")+(file.Length>0?" file="+file:"")); } catch {}
            return missing!=null ? 2 : cause is UnauthorizedAccessException ? 5 : 1062;
        }
    }

    internal static int Run()
    {
        string prior=null,backupShim=null;
        bool moved=false,archived=false,committed=false;
        try
        {
            bool migrate=Preflight();
            var move=new Relocation();
            move.Inspect();
            bool readback=Relocation.FromOldUpdater() && !Directory.Exists(Target);
            string parent=Path.Combine(Programs,Config.Name+" Setup");
            CheckPath(parent);
            string work=Path.Combine(parent,Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(work);
            CheckPath(work);
            Receipt=work;
            string payload=Path.Combine(work,"desktop.msi");
            using (var src=Package())
            using (var dst=new FileStream(payload,FileMode.CreateNew,FileAccess.Write,FileShare.None)) src.CopyTo(dst);
            if (HashFile(payload)!=Config.Hash) throw new InvalidDataException("The staged installer failed verification.");
            string log=Path.Combine(work,"install.log");
            prior=Path.Combine(work,"previous");
            backupShim=Path.Combine(work,"previous.cmd");
            if (migrate)
            {
                if (!Preflight() || !String.Equals(Path.GetPathRoot(OldShim),Path.GetPathRoot(work),StringComparison.OrdinalIgnoreCase))
                    throw Unknown();
                // The exact five-file pilot and its known shim are the only migration targets.
                Directory.Move(Relocation.Legacy,prior);
                moved=true;
                File.Move(OldShim,backupShim);
                archived=true;
            }
#if VALIDATION
            if (File.Exists(Path.Combine(Programs,"Reparo Fixture 01a26ec3","simulate-failure")))
                throw new IOException("Injected migration rollback test.");
#endif
            string options=Repair ? "/fa" : "/i";
            var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"msiexec.exe"),
                options+" \""+payload+"\" /qn /norestart REBOOT=ReallySuppress /L*v \""+log+"\"") {
                UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=work
            };
            int result;
            using(var process=Process.Start(start)) { process.WaitForExit(); result=process.ExitCode; }
            if (result!=0 && result!=3010)
            {
                Problem="Windows Installer returned "+result+". Check the installation log.";
                return result;
            }
            committed=true;
            if (!Repair || !File.Exists(Path.Combine(Target,"Reparo.Desktop.exe")) ||
                !File.Exists(Path.Combine(Target,"Reparo.ps1")) ||
                !File.Exists(Path.Combine(Target,"bin",Config.Command+".cmd")))
                throw new IOException("Windows Installer finished, but installed files could not be verified. Run Repair.");
#if !VALIDATION
            Schedule=ReparoWeekly.Migrate(work);
#endif
            File.WriteAllText(Path.Combine(work,"verified.txt"),Config.Product+Environment.NewLine+Config.Hash+Environment.NewLine+Target+Environment.NewLine+Schedule);
            ServiceResult=CheckService(work);
            move.Apply(work);
            if(readback) Relocation.StartReadback(work);
            // Quiet updates must not claim readiness for an unavailable service.
            return ServiceResult==0 ? result : ServiceResult;
        }
        catch(Exception e) { Problem=e.Message; return 1603; }
        finally
        {
            if (!committed && moved)
            {
                try {
                    CheckPath(Relocation.Legacy); CheckPath(prior); CheckPath(OldShim);
                    if (!Directory.Exists(Relocation.Legacy)) Directory.Move(prior,Relocation.Legacy);
                    else throw new IOException("The target folder is occupied.");
                    if (archived) File.Move(backupShim,OldShim);
                }
                catch(Exception e) { Problem+="\nRestore requires review. Previous files are retained. "+e.Message; }
            }
        }
    }

    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length==1 && args[0]=="--verify")
        {
            try { using(var s=Package()) return 0; } catch { return 13; }
        }
        if (!Environment.Is64BitOperatingSystem || Environment.OSVersion.Version.Major<10) return 1633;
        using(var gate=new System.Threading.Mutex(false,@"Global\"+Config.Command+"-setup"))
        {
            try { if(!gate.WaitOne(0)) return 1618; } catch(System.Threading.AbandonedMutexException) { }
            if (args.Length==1 && args[0]=="--quiet") return Run();
            if (args.Length!=0) return 87;
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            using(var form=new Wizard()) { Application.Run(form); return form.Result; }
        }
    }
}

internal sealed class Wizard : Form
{
    internal int Result=1602;
    private readonly Button go=new Button();
    private readonly Button cancel=new Button();
    private readonly Label description=new Label();
    private readonly Label heading=new Label();
    private bool busy;
    private bool done;
    internal Wizard()
    {
        Text="Reparo Setup";
        FormBorderStyle=FormBorderStyle.FixedDialog;
        MaximizeBox=false; MinimizeBox=false;
        AutoScaleMode=AutoScaleMode.Dpi;
        AutoScaleDimensions=new SizeF(96,96);
        Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font=new Font("Segoe UI",10);
        StartPosition=FormStartPosition.CenterScreen;
        ClientSize=new Size(612,350);
        BackColor=Color.FromArgb(253,246,229);
        ForeColor=Color.FromArgb(63,43,34);
        using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream("Logo.png"))
        using(var source=Image.FromStream(stream))
            Controls.Add(new PictureBox {Image=new Bitmap(source,112,112),SizeMode=PictureBoxSizeMode.Zoom,Bounds=new Rectangle(18,6,112,112)});
        heading.SetBounds(142,23,455,52);
        heading.Font=new Font("Georgia",22);
        heading.ForeColor=Color.FromArgb(106,28,39);
        heading.Text="Reparo";
        Controls.Add(heading);
        Controls.Add(new Label {Text="2.0.1 RC7   ·   Windows x64",Bounds=new Rectangle(145,76,440,24)});
        Controls.Add(new Panel {BackColor=Color.FromArgb(190,150,85),Bounds=new Rectangle(26,120,560,1)});
        description.SetBounds(30,137,553,143);
        description.Text="Includes the desktop app, Start menu shortcut, reparo CLI and .NET runtime. Use reparo -N for manual upgrades. Force on WSUS clients requests public Windows Update. The weekly stable self-update moves to Friday at 11 AM.\n\n"+
            (Directory.Exists(Setup.Target) ? "Let any update finish, close the window and choose “Exit until next sign-in” from the tray menu. Setup backs up a recognized legacy installation." :
             "The tray and both notification settings start off. You can enable the tray later with reparo -Tray Enable.");
        Controls.Add(description);
        go.Text=Setup.Repair ? "Repair" : "Install";
        go.SetBounds(449,289,137,40);
        go.FlatStyle=FlatStyle.Flat; go.BackColor=heading.ForeColor; go.ForeColor=Color.White;
        go.Click+=Install;
        cancel.Text="Cancel";
        cancel.SetBounds(320,289,116,40);
        cancel.Click+=delegate { Close(); };
        Controls.Add(go); Controls.Add(cancel);
        CancelButton=cancel;
        FormClosing+=delegate(object sender,FormClosingEventArgs args) { if(busy) args.Cancel=true; };
    }
    private async void Install(object sender,EventArgs args)
    {
        if (done) { Close(); return; }
        busy=true;
        cancel.Enabled=go.Enabled=false;
        heading.Text="Installing Reparo";
        description.Text="Checking files and installing the desktop application. This may take a minute.";
        Result=await Task.Run(new Func<int>(Setup.Run));
        busy=false;
        cancel.Enabled=go.Enabled=true;
        if (Setup.ServiceResult!=0)
        {
            done=true;
            heading.Text="Service unavailable";
            string detail=Setup.ServiceDetail.Length>0 ? Setup.ServiceDetail : "Maintenance could not start (code "+Setup.ServiceResult+").";
            description.Text="Reparo is installed. "+detail+" No updates were run.\n\n"+
                "Check service-start.log in this folder and Windows System events.\n"+Setup.Receipt;
            go.Text="Finish";
            cancel.Visible=false;
        }
        else if (Result==0 || Result==3010)
        {
            done=true;
            heading.Text="Reparo is installed";
            description.Text="Open Reparo from Start or use reparo -Gui in a new terminal.\n\nExisting tray settings are preserved.\n\n"+Setup.Schedule+
                (Result==3010 ? "\nA restart is pending. Setup will not restart Windows." : "");
            cancel.Visible=false;
            go.Text="Finish";
        }
        else
        {
            heading.Text="Setup paused";
            description.Text=Setup.Problem+(String.IsNullOrEmpty(Setup.Receipt) ? "" : "\n\n"+Setup.Receipt);
        }
    }
}
