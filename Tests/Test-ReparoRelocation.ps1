# Offline checks for installer migration rules. No task, service or registry writes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference='Stop'
$dll=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Setup).Path))
$type=$dll.GetType('Relocation',$true)
$method=$type.GetMethod('PlanTask',[Reflection.BindingFlags]'NonPublic,Static')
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
    foreach($line in $service,$manual,($manual+" -Json"),($exe+' -NoProfile -NoLogo -NonInteractive'+$desktop),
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
$job="Reparo-Daily-$sid"
$winexe=Join-Path $target 'Reparo.Background.exe'
foreach($cwd in $legacy,$target,[Environment]::SystemDirectory){
    $original=$xml.Replace(">$legacy<",">$cwd<")
    $planned=$method.Invoke($null,@($original,$sid,$job))
    $expected=[xml]$original.Replace(">$legacy<",">$target<")
    $expected.Task.Actions.Exec.Command=[string]$winexe
    $expected.Task.Actions.Exec.Arguments='Scheduled'
    if(!$planned -or $planned -cne $expected.OuterXml){throw 'Schedule fields changed'}
    if($method.Invoke($null,@($planned,$sid,$job))){throw 'Already moved task rewritten'}
    "PASS Schedule, trigger, user and disabled state retained for $cwd"
}
foreach($other in @($xml.Replace('Scheduled','Scheduled -Force'),$xml.Replace($shell,'other.exe'),
    $xml.Replace('</Actions>','<Exec /></Actions>'),$xml.Replace($sid,'S-1-5-18'),
    $xml.Replace('InteractiveToken','Password'),$xml.Replace(">$legacy<",'>C:\Other<'))){
    if($method.Invoke($null,@($other,$sid,$job))){throw 'Accepted an unrelated task'}
}
'PASS Reject other actions, owners, logon types, arguments and working directories'

$updates=Join-Path (Split-Path $target) 'Reparo Preview Updates'
foreach($mode in 'Heartbeat','Update','CatchUp','Automatic','Resume','Scheduled'){
    $probe=[xml]$xml
    $action=$probe.Task.Actions.Exec
    $task=$job
    $expected=$mode
    if ($mode -in 'Heartbeat','Update','CatchUp'){
        $task='Reparo-Managed-'+$mode
        $probe.Task.RegistrationInfo.Description='Reparo pilot. Only Heartbeat runs on a timer. No forced updates or automatic restarts.'
        $null=$action.RemoveChild($action.SelectSingleNode("*[local-name()='WorkingDirectory']"))
        $user=$probe.Task.Principals.Principal
        $null=$user.RemoveChild($user.SelectSingleNode("*[local-name()='RunLevel']"))
        $action.Arguments='-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -File "'+$updates+'\Managed\Pilot.ps1" -Mode '+$mode
    } elseif($mode -eq 'Automatic') {
        $task='Reparo-Desktop-Preview-Update'
        $probe.Task.RegistrationInfo.Description='Update the Reparo desktop preview from the reviewed preview channel for this signed-in account.'
        $action.WorkingDirectory=[string]$updates
        $action.Arguments='-NoProfile -NonInteractive -WindowStyle Hidden -File "'+$updates+'\Update-ReparoPreview.ps1" -Mode Automatic'
    } else {
        $action.WorkingDirectory=[string]$target
        $action.Arguments=$action.Arguments.Replace($legacy,$target)
        if ($mode -eq 'Resume') {
            $ticket=[Guid]::NewGuid().ToString('N')
            $task="Reparo-CatchUp-$ticket"
            $probe.Task.RegistrationInfo.Description="Reparo Desktop Preview / $task / $sid"
            $action.Arguments=$action.Arguments.Replace('CatchUp.ps1" -Mode Scheduled','Reparo.ps1" -ResumeCatchUp '+$ticket)
            $expected+=' '+$ticket
        }
    }
    $before=$probe.OuterXml
    $result=$method.Invoke($null,@($before,$sid,$task))
    $action.Command=[string]$winexe
    $action.Arguments=$expected
    if ($result -cne $probe.OuterXml -or $method.Invoke($null,@($result,$sid,$task))) {throw "Migration $mode"}
    foreach($bad in $before.Replace('</Arguments>',' -Force</Arguments>'),$before.Replace($sid,'S-1-5-18'),$before.Replace('</Actions>','<Exec/></Actions>')){
        if ($method.Invoke($null,@($bad,$sid,$task))) {throw "Unsafe migration $mode"}
    }
    "PASS $mode preserves exact account and settings"
}
