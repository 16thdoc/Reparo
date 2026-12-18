# Offline checks for installer migration rules. No task, service or registry writes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference='Stop'
$dll=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Setup).Path))
$type=$dll.GetType('Relocation',$true)
$method=$type.GetMethod('Daily',[Reflection.BindingFlags]'NonPublic,Static')
$login=$type.GetMethod('NewStartup',[Reflection.BindingFlags]'NonPublic,Static')
$legacy=$type.GetField('Legacy',[Reflection.BindingFlags]'NonPublic,Static').GetValue($null)
$target=$dll.GetType('Setup',$true).GetField('Target',[Reflection.BindingFlags]'NonPublic,Static').GetValue($null)
if($target -eq $legacy){throw 'Use the relocating package'}
$old='"'+$legacy+'\Reparo.Desktop.exe" --tray'
$fresh='"'+$target+'\Reparo.Desktop.exe" --tray'
if($login.Invoke($null,@($old)) -cne $fresh -or $login.Invoke($null,@($fresh)) -or $login.Invoke($null,@($old+' -x'))){throw 'Startup preference migration'}
'PASS Only an exact previous sign-in entry moves'
$sid='S-1-5-21-1111111111-2222222222-3333333333-1001'
$shell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
# Test the installer entry points before and after moving Program Files.
# These are the raw command lines Setup sees, including cmd.exe's extra space.
$controller=$dll.GetType('Setup',$true).GetMethod('Controller',[Reflection.BindingFlags]'NonPublic,Static')
function Test-ReparoSetupParent([string]$Line,[uint32]$Worker=10,[string]$Image=$shell) {
    return $controller.Invoke($null,@([uint32]10,$Worker,$Image,$Line))
}
foreach($folder in $legacy,$target) {
    $exe='"'+$shell+'"'
    $desktop=' -ExecutionPolicy Bypass -File "'+$folder+'\Update-ReparoPreview.ps1" -Mode Desktop -Approval '+('A'*64)+' -Ticket '+('b'*32)+' -Owner '+$sid
    $service=$exe+' -NoLogo -NoProfile -NonInteractive'+$desktop
    $manual=$exe+'  -NoProfile -ExecutionPolicy Bypass -File "'+$folder+'\Route.ps1" -N'
    foreach($line in $service,$manual,($exe+' -NoProfile -NoLogo -NonInteractive'+$desktop),
            ($exe+' -NoProfile -NonInteractive -NoLogo'+$desktop),$manual.Replace('  -NoProfile',' -NoProfile')) {
        if(!(Test-ReparoSetupParent $line)){throw "Rejected self-update in $folder with command $line"}
        if((Test-ReparoSetupParent $line 11) -or (Test-ReparoSetupParent $line 10 'other.exe') -or
            (Test-ReparoSetupParent ($line+' -Extra'))){
            throw 'Accepted another process, image or extra argument'
        }
    }
    foreach($line in $manual.Replace('  -NoProfile','   -NoProfile'),$manual.Replace('" -N','" -New'),
            $manual.Replace('Route.ps1','CatchUp.ps1'),$service.Replace('-NonInteractive ',''),
            $service.Replace('-Mode Desktop','-Mode Edge'),$service.Replace($folder,'Other')) {
        if(Test-ReparoSetupParent $line){throw 'Accepted an unrelated updater command'}
    }
    "PASS Only the expected CLI and desktop self-update parents may run from $folder"
}
$xml=@"
<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
<RegistrationInfo><Description>Reparo Desktop Preview / Reparo-Daily-$sid / $sid</Description></RegistrationInfo>
<Triggers><CalendarTrigger><StartBoundary>2026-12-18T09:13:00</StartBoundary></CalendarTrigger></Triggers>
<Principals><Principal><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
<Settings><Enabled>false</Enabled></Settings>
<Actions><Exec><Command>$shell</Command><Arguments>-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$legacy\CatchUp.ps1" -Mode Scheduled</Arguments><WorkingDirectory>$legacy</WorkingDirectory></Exec></Actions>
</Task>
"@
foreach($cwd in $legacy,[Environment]::SystemDirectory){
    $original=$xml.Replace(">$legacy<",">$cwd<")
    $planned=$method.Invoke($null,@($original,$sid))
    if(!$planned -or $planned -cne ([xml]$original.Replace($legacy+'\',$target+'\').Replace(">$legacy<",">$target<")).OuterXml){throw 'Schedule fields changed'}
    if($method.Invoke($null,@($planned,$sid))){throw 'Already moved task rewritten'}
    "PASS Schedule, trigger, user and disabled state retained for $cwd"
}
foreach($other in @($xml.Replace('Scheduled','Scheduled -Force'),$xml.Replace($shell,'other.exe'),
    $xml.Replace('</Actions>','<Exec /></Actions>'),$xml.Replace($sid,'S-1-5-18'),
    $xml.Replace('InteractiveToken','Password'),$xml.Replace(">$legacy<",'>C:\Other<'))){
    if($method.Invoke($null,@($other,$sid))){throw 'Accepted an unrelated task'}
}
'PASS Reject other actions, owners, logon types, arguments and working directories'
