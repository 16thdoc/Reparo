using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Reparo.Desktop;
using Reparo.Power;

internal static class LockedPowerChecks
{
    // Only injected recording delegates can receive power requests here.
    internal static void Run(Action<bool,string> expect)
    {
        Check(Finish.None,1271,"");
        Check((Finish)900,1271,"");
        Check(Finish.IfPending,1271,"/r");
        Check(Finish.IfPending,0,"/r");
        foreach(var action in new[]{Finish.Restart,Finish.Shutdown}){
            var verb=action==Finish.Restart?"/r":"/s";
            Check(action,0,verb);
            Check(action,5,verb);
            Check(action,1190,verb);
            Check(action,1271,verb+" check",allowed:false);
            Check(action,1271,verb+" check "+verb);
            Check(action,1271,verb+" check "+verb,result:1271);
            Check(action,1271,verb+" check "+verb,result:5);
            Check(action,1271,verb+" check "+verb,denied:true);
        }
        void Check(Finish action,int first,string calls,bool allowed=true,int result=0,bool denied=false)
        {
            var sequence=new List<string>();
            var log=new List<string>();
            Host.DispatchPower(action,verb=>{
                sequence.Add(verb);
                return Task.FromResult(first);
            },()=>{
                sequence.Add("check");
                return Task.FromResult(allowed);
            },(verb,code)=>{
                sequence.Add(code==1271?verb:"wrong code");
                if(denied)throw new InvalidOperationException("Another session is present.");
                return result;
            },log.Add).GetAwaiter().GetResult();
            bool logged=calls=="" || first==0 ? log.Count==0 :
                log.Count>0 && log[0].Contains(first.ToString()) &&
                (sequence.Count==1?log.Count==1:log.Count==2 && log[1].Contains(
                    !allowed?"skipped":denied?"Another session":result==0?"accepted":result.ToString()));
            expect(string.Join(" ",sequence)==calls && logged,
                $"{action} first {first}, allowed {allowed}, session denied {denied}, retry {result}");
        }
        expect(LockedSession.SingleSession(3,[0,3,65536],[4,0,6]),"service and listener do not count as signed-in users");
        foreach(int state in new[]{0,1,2,3,4,5,7,8,9,-1}){
            expect(!LockedSession.SingleSession(3,[3,4],[0,state]),$"another session in state {state} prevents force");
        }
        expect(!LockedSession.SingleSession(0,[0],[0]) && !LockedSession.SingleSession(3,[],[]) &&
               !LockedSession.SingleSession(3,[3],[4]) && !LockedSession.SingleSession(3,[3,3],[0,0]) &&
               !LockedSession.SingleSession(3,[3],[]) && !LockedSession.SingleSession(3,[1],[0]),
               "service, missing, disconnected, duplicate and inconsistent sessions cannot authorize power");
        bool Owner(int flags=0,int id=3,int state=0,int level=1,string user="Pilot",string domain="Lab")
            =>LockedSession.LockedOwner(3,level,id,state,flags,@"LAB\pilot",domain,user);
        expect(Owner() && !Owner(1) && !Owner(-1) && !Owner(2) && !Owner(id:4) && !Owner(state:4) &&
            !Owner(level:2) && !Owner(user:"unknown") && !Owner(domain:"") && !Owner(domain:"Other"),
            "only the locked caller's active session with a verified owner qualifies");
        expect(LockedSession.RetryFlags("/r",1271)==6 && LockedSession.RetryFlags("/s",1271)==10,
            "restart and shutdown force self only, never force others");
        foreach(var action in new[]{"/r","/s"}){
            var steps=new List<string>();
            int Submit(uint flags){steps.Add(flags.ToString());return 1191;}
            int result=LockedSession.RetryChecked(action,1271,()=>steps.Add("verify"),Submit);
            expect(result==1191 && string.Join(",",steps)==(action=="/r"?"verify,6":"verify,10"),
                $"native {action} verifies first, then forwards a single refusal");
            steps.Clear();
            bool blocked=false;
            try {LockedSession.RetryChecked(action,1271,()=>throw new InvalidOperationException("Unverified session"),Submit);}
            catch(InvalidOperationException){blocked=true;}
            expect(blocked && steps.Count==0,$"no native {action} after a failed verification");
        }
        foreach(var (action,code) in new[]{("/r",0),("/s",5),("/r",1191),("/invalid",1271)}){
            bool refused=false;
            try {LockedSession.RetryFlags(action,code);}
            catch(Exception e) when(e is InvalidOperationException or ArgumentException){refused=true;}
            expect(refused,$"reject native retry for {action}, result {code}");
        }
    }
}
