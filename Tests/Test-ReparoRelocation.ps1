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
