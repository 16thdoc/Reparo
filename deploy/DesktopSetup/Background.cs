using System;
using System.Diagnostics;
using System.IO;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Reflection;

[assembly: AssemblyFileVersion("2.0.1.7")]
[assembly: AssemblyTitle("Reparo background tasks")]

// Windows subsystem. No initial console for the shell to delegate to Terminal.
// A closed command set, not a script runner. Task Scheduler supplies the token.
internal static class Background
{
    static readonly string Programs=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    static readonly string App=Path.Combine(Programs,"Reparo");
    static readonly string Updates=Path.Combine(Programs,"Reparo Preview Updates");
    static readonly string SystemDir=Environment.SystemDirectory;

    static void Check(string path)
    {
        for (string p=Path.GetFullPath(path); !String.IsNullOrEmpty(p); p=Path.GetDirectoryName(p))
            if ((File.GetAttributes(p)&FileAttributes.ReparsePoint)!=0) throw new IOException("Redirected path");
    }

    internal static ProcessStartInfo Plan(string[] args,bool admin, out string file)
    {
        if (args.Length==0) throw new ArgumentException();
        string tail;
        string options="-NoProfile -NonInteractive ";
        switch(args[0]) {
            case "Heartbeat": case "Update": case "CatchUp":
                if (admin || args.Length!=1) throw new ArgumentException();
                file=Path.Combine(Updates,@"Managed\Pilot.ps1");
                options="-NoLogo "+options;
                tail="-Mode "+args[0];
                break;
            case "Automatic":
                if (!admin || args.Length!=1) throw new ArgumentException();
                file=Path.Combine(Updates,"Update-ReparoPreview.ps1");
                tail="-Mode Automatic";
                break;
            case "Scheduled":
                if (!admin || args.Length!=1) throw new ArgumentException();
                options+="-ExecutionPolicy Bypass ";
                file=Path.Combine(App,"CatchUp.ps1");
                tail="-Mode Scheduled";
                break;
            case "Resume": case "Steam":
                if (args.Length!=2 || !Regex.IsMatch(args[1],@"\A[a-f0-9]{32}\z")) throw new ArgumentException();
                if (args[0]=="Resume") {
                    if (!admin) throw new ArgumentException();
                    options+="-ExecutionPolicy Bypass ";
                    file=Path.Combine(App,"Reparo.ps1");
                    tail="-ResumeCatchUp "+args[1];
                } else {
                    if (admin) throw new ArgumentException();
                    options+="-MTA -ExecutionPolicy Bypass ";
                    string dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                        @"Reparo\SteamQueue",args[1]);
                    file=Path.Combine(dir,"worker.ps1");
                    tail="-InputPath \""+Path.Combine(dir,"input.json")+"\" -ResultPath \""+
                        Path.Combine(dir,@"Receipt\result.json")+"\"";
                }
                break;
            default: throw new ArgumentException();
        }
        var start=new ProcessStartInfo(Path.Combine(SystemDir,@"WindowsPowerShell\v1.0\powershell.exe"),
            options+"-File \""+file+"\" "+tail) {
            UseShellExecute=false, CreateNoWindow=true, WindowStyle=ProcessWindowStyle.Hidden,
            WorkingDirectory=SystemDir, ErrorDialog=false
        };
        return start;
    }

    static int Main(string[] args)
    {
        try {
            string exe=Assembly.GetExecutingAssembly().Location;
            if (!String.Equals(exe,Path.Combine(App,"Reparo.Background.exe"),StringComparison.OrdinalIgnoreCase) ||
                Process.GetCurrentProcess().SessionId<=0) return 5;
            Check(exe);
            using(var user=WindowsIdentity.GetCurrent()) {
                string file;
                var start=Plan(args,new WindowsPrincipal(user).IsInRole(WindowsBuiltInRole.Administrator),out file);
                Check(file);
                // Preserve the Windows PowerShell exit code and the scheduler's job
                // lifetime. Worker deadlines and reporting remain owned by Reparo.
                using(var child=Process.Start(start)) {
                    child.WaitForExit();
                    return child.ExitCode;
                }
            }
        } catch (ArgumentException) { return 87; }
          catch (UnauthorizedAccessException) { return 5; }
          catch (FileNotFoundException) { return 2; }
          catch (DirectoryNotFoundException) { return 3; }
          catch (System.ComponentModel.Win32Exception e) { return e.NativeErrorCode==0 ? 1 : e.NativeErrorCode; }
          catch (Exception) { return 1; }
    }
}
