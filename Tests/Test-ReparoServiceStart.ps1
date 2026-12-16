# Pure state-machine tests. No requests are sent to Service Control Manager.
$ErrorActionPreference='Stop'
$base=Join-Path (Split-Path $PSScriptRoot -Parent) 'deploy\DesktopSetup'
$builder=[IO.File]::ReadAllText("$base\Build.ps1")
if($builder -match 'ServiceControl [^\r\n]+Start="install"' -or $builder -notmatch 'Start="auto"' -or
    $builder -notmatch 'Stop="both" Remove="uninstall"'){throw 'MSI service start or lifecycle regression'}
if(-not ('ReparoServiceReadiness' -as [type])){
    $refs=if ($PSVersionTable.PSEdition -eq 'Core') {
        (Get-ChildItem "$PSHOME\ref\*.dll").FullName
        [System.ServiceProcess.ServiceController].Assembly.Location
    } else { 'System','System.ServiceProcess' }
    Add-Type -Path "$base\Readiness.cs" -ReferencedAssemblies $refs
}
$path='C:\Program Files\Reparo\Reparo.Maintenance.exe'
$owner='S-1-5-21-1111111111-2222222222-3333333333-1001'
$img='"'+$path+'" --service '+$owner
if(![ReparoServiceReadiness]::Matches($path,$owner,$img,'LocalSystem','A','A') -or
    [ReparoServiceReadiness]::Matches($path,$owner,$img,'LocalSystem','A','B') -or
    [ReparoServiceReadiness]::Matches($path,$owner,$img+' --request','LocalSystem','A','A') -or
    [ReparoServiceReadiness]::Matches($path,$owner+'2',$img,'LocalSystem','A','A') -or
    [ReparoServiceReadiness]::Matches($path,$owner,$img,'User','A','A')){throw 'Registration preflight'}
foreach($test in @(
    @{States='Running','Running';Starts=0;Exit=0}
    @{States='Stopped','StartPending','StartPending','StartPending','Running','Running';Starts=1;Exit=0}
    @{States='Stopped','Stopped';Starts=1;Exit=1062}
    @{States='StartPending';Starts=0;Exit=1053}
    @{States='Stopped','StartPending','Running','Stopped';Starts=1;Exit=1067}
    @{States='Paused';Starts=0;Exit=1062}
)){
    $ctx=@{i=0;attempts=0;time=0L}
    $result=[ReparoServiceReadiness]::Confirm({
        $name=@($test.States)[[Math]::Min($ctx.i++,@($test.States).Count-1)]
        [ServiceProcess.ServiceControllerStatus]$name
    },{$ctx.attempts++},{$ctx.time},{$ctx.time+=15000L},{param($message)})
    if($result -ne $test.Exit -or $ctx.attempts -ne $test.Starts){throw "Unexpected state $($test.States) exit $result attempts $($ctx.attempts)"}
}
'PASS post-commit service readiness, registration and image checks, simulated slow startup, timeouts and stopped states'
