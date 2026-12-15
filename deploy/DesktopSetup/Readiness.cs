using System;
using System.ComponentModel;
using System.ServiceProcess;
using System.Diagnostics;
using System.Threading;

// A stopped service is not a failed MSI transaction. Check the registered
// service separately and never re-submit installation work to start it.
public static class ReparoServiceReadiness
{
    public static bool Matches(string path,string owner,string image,string account,string expectedHash,string actualHash)
    {
        if (String.IsNullOrWhiteSpace(owner) || String.IsNullOrEmpty(expectedHash) ||
            !String.Equals(actualHash,expectedHash,StringComparison.OrdinalIgnoreCase) ||
            !String.Equals(account,"LocalSystem",StringComparison.OrdinalIgnoreCase)) return false;
        return String.Equals(image,"\""+path+"\" --service "+owner,StringComparison.OrdinalIgnoreCase);
    }

    public static int Confirm(Func<ServiceControllerStatus> state,Action start,Func<long> elapsed,Action pause,Action<string> record)
    {
        bool requested=false;
        int error=0;
        try {
            ServiceControllerStatus last=0;
            while(elapsed()<90000) {
                var current=state();
                if(current!=last) { record("state="+current); last=current; }
                if(current==ServiceControllerStatus.Running) {
                    pause();
                    if(state()==ServiceControllerStatus.Running) return 0;
                    record("Service stopped immediately after launch.");
                    return 1067;
                }
                if(current==ServiceControllerStatus.Stopped) {
                    if(requested) return error!=0 ? error : 1062;
                    requested=true;
                    record("Requesting service start after MSI commit.");
                    try { start(); }
                    catch(Exception e) {
                        var native=e.GetBaseException() as Win32Exception;
                        if(native==null) throw;
                        error=native.NativeErrorCode;
                        record("Windows service start error="+error);
                        if(error!=1053 && error!=1056) return error;
                    }
                } else if(current!=ServiceControllerStatus.StartPending && current!=ServiceControllerStatus.StopPending) {
                    return 1062;
                }
                pause();
            }
            return 1053;
        } catch(Exception ex) {
            var native=ex.GetBaseException() as Win32Exception;
            record("Readiness error="+ex.GetBaseException().GetType().Name+" HRESULT=0x"+ex.GetBaseException().HResult.ToString("X8"));
            return native==null ? 1062 : native.NativeErrorCode;
        }
    }

    public static int Check(string service,Action<string> record)
    {
        using(var sc=new ServiceController(service)) {
            var clock=Stopwatch.StartNew();
            return Confirm(delegate { sc.Refresh(); return sc.Status; },delegate { sc.Start(); },
                delegate { return clock.ElapsedMilliseconds; },delegate { Thread.Sleep(500); },record);
        }
    }
}
