using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

// Only used by an already-running pre-move updater. Those releases verify
// every file under the old name after Setup returns, while holding update.lock.
// Keep one physical payload. No persistent helper, junction or old PATH entry.
internal static class Readback
{
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool CreateHardLink(string link,string existing,IntPtr reserved);
    [StructLayout(LayoutKind.Sequential)]
    struct Info {
        public uint Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
        public uint Volume,SizeHigh,SizeLow,Links,High,Low;
    }
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool GetFileInformationByHandle(SafeFileHandle file,out Info info);
    static void Ordinary(string path)
    {
        if ((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)
            throw new IOException("Redirected path.");
    }
    static bool Same(string source,string name)
    {
        Ordinary(source); Ordinary(name);
        using(var a=File.Open(source,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
        using(var b=File.Open(name,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
            Info x,y;
            return GetFileInformationByHandle(a.SafeFileHandle,out x) &&
                GetFileInformationByHandle(b.SafeFileHandle,out y) && x.Volume==y.Volume &&
                x.High==y.High && x.Low==y.Low && x.Links>1;
        }
    }

    // This executable is extracted into the private MSI receipt directory.
    // No input selects the source, destination, lock or files to remove.
    static int Main(string[] args)
    {
        string work=Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        string programs=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        string parent=Path.Combine(programs,Config.Name+" Setup");
        string live=Path.Combine(programs,Config.Name);
        string legacy=Path.Combine(programs,Config.Registration);
        string updates=Path.Combine(programs,Config.Name=="Reparo"?"Reparo Preview Updates":"Reparo Validation Updates 01a26ec3");
        string gate=Path.Combine(updates,"update.lock");
        Guid id;
        if (args.Length!=0 || !Guid.TryParseExact(Path.GetFileName(work),"N",out id) ||
            !String.Equals(Path.GetDirectoryName(work),parent,StringComparison.OrdinalIgnoreCase) ||
            String.Equals(legacy,live,StringComparison.OrdinalIgnoreCase)) return 2;
        string stage=Path.Combine(work,"readback");
        var files=new List<string>();
        bool visible=false;
        try {
            foreach(string p in new[]{programs,parent,work,live,Path.Combine(live,"bin"),updates,gate}) Ordinary(p);
            if (Directory.Exists(legacy) || File.Exists(legacy) || Directory.Exists(stage)) return 3;
            Directory.CreateDirectory(Path.Combine(stage,"bin"));
            Ordinary(stage); Ordinary(Path.Combine(stage,"bin"));
            foreach(string sub in new[]{"","bin"}) {
                foreach(string source in Directory.GetFiles(Path.Combine(live,sub))) {
                    string relative=Path.Combine(sub,Path.GetFileName(source));
                    Ordinary(source);
                    if (!CreateHardLink(Path.Combine(stage,relative),source,IntPtr.Zero))
                        throw new IOException("Could not link installed file.");
                    files.Add(relative);
                }
            }
            Directory.Move(stage,legacy);
            visible=true;
            File.WriteAllText(Path.Combine(work,"readback.ready"),files.Count.ToString());
            Stopwatch elapsed=Stopwatch.StartNew();
            while (elapsed.Elapsed<TimeSpan.FromMinutes(10)) {
                FileStream held;
                try { held=File.Open(gate,FileMode.Open,FileAccess.ReadWrite,FileShare.None); }
                catch(IOException) { Thread.Sleep(300); continue; }
                using(held) {
                    // Allow cmd.exe to finish returning from the old launcher.
                    Thread.Sleep(1500);
                    Ordinary(legacy); Ordinary(Path.Combine(legacy,"bin"));
                    Ordinary(live); Ordinary(Path.Combine(live,"bin"));
                    foreach(string relative in files) {
                        string name=Path.Combine(legacy,relative);
                        if (!Same(Path.Combine(live,relative),name)) throw new IOException("Link changed.");
                    }
                    foreach(string relative in files) File.Delete(Path.Combine(legacy,relative));
                    Directory.Delete(Path.Combine(legacy,"bin"),false);
                    Directory.Delete(legacy,false);
                    File.WriteAllText(Path.Combine(work,"readback.done"),files.Count.ToString());
                }
                return 0;
            }
            throw new TimeoutException("The old updater still holds its lock.");
        } catch(Exception ex) {
            try { File.WriteAllText(Path.Combine(work,"readback.error"),(visible?"published ":"staging ")+ex.GetType().Name+" "+ex.Message); } catch {}
            return 1;
        }
    }
}
