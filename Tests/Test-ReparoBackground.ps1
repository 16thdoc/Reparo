# Inspect the Windows-subsystem image and the exact child launch contract.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Launcher)
$ErrorActionPreference='Stop'
$bytes=[IO.File]::ReadAllBytes((Resolve-Path $Launcher).Path)
$offset=[BitConverter]::ToInt32($bytes,60)
if ([BitConverter]::ToUInt16($bytes,$offset+24+68) -ne 2) {throw 'A console program can flash before it initializes'}
$assembly=[Reflection.Assembly]::Load($bytes)
$method=$assembly.GetType('Background',$true).GetMethod('Plan',[Reflection.BindingFlags]'NonPublic,Static')
function Get-TaskLaunch([string]$Command,[bool]$Elevated) {
    $call=[object[]]::new(3)
    $call[0]=[string[]]($Command -split ' ')
    $call[1]=$Elevated
    $method.Invoke($null,$call)
}
$id='a'*32
foreach($name in 'Heartbeat','Update','CatchUp','Automatic','Scheduled',"Resume $id","Steam $id") {
    $admin=$name -in 'Automatic','Scheduled',"Resume $id"
    $start=Get-TaskLaunch $name $admin
    if ($start.UseShellExecute -or !$start.CreateNoWindow -or $start.ErrorDialog -or
        $start.WorkingDirectory -ne [Environment]::SystemDirectory -or
        $start.FileName -ne (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe') -or
        $start.Arguments -match '-WindowStyle|-Force|-AllowReboot|-EncodedCommand' -or
        $start.Arguments -notmatch '-NoProfile -NonInteractive') {throw "Visible launch or expanded scope $name"}
    if ($name -in 'Heartbeat','Update','CatchUp','Automatic' -and ($start.Arguments -match 'Bypass' -or
        !$start.Arguments.EndsWith("-Mode $name"))) {throw 'Unexpected policy or task mode'}
    if ($name -like 'Resume *' -and !$start.Arguments.EndsWith("-ResumeCatchUp $id")) {throw 'Resume ticket lost'}
    $rejected=$false
    try {$null=Get-TaskLaunch $name (!$admin)} catch {$rejected=$true}
    if (!$rejected) {throw 'Accepted wrong token'}
    "PASS $name has no console and requires its original token"
}
foreach($bad in 'Heartbeat -Force','Update -New','Resume 123','Steam ..\file','Scheduled -File x','Automatic -n','-File foo',"Resume $id -AllowReboot","Steam $id/../x") {
    foreach($admin in $true,$false) {
        $failed=$false
        try {$null=Get-TaskLaunch $bad $admin} catch {$failed=$true}
        if (!$failed) {throw "Untrusted arguments $bad"}
    }
}
'PASS reject additional switches, paths and malformed task IDs'
