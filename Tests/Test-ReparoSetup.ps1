#Requires -RunAsAdministrator
# Uses only packages compiled with -Validation. Real Windows Installer transactions
# temporarily register a dedicated product, shortcut and PATH entry on a test PC.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Previous,
    [Parameter(Mandatory)][string]$Current,
    [Parameter(Mandatory)][string]$Receipt,
    [string]$PilotArchive,
    [string]$PilotShim
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$legacy='Reparo Validation 01a26ec3'
$title='Reparo Validation RC2 01a26ec3'
$programs=[Environment]::GetFolderPath('ProgramFiles')
$dir=Join-Path $programs $title
$priorDir=Join-Path $programs $legacy
$priorMenu=Join-Path ([Environment]::GetFolderPath('CommonPrograms')) ($legacy+'.lnk')
$menu=Join-Path ([Environment]::GetFolderPath('CommonPrograms')) ($title+'.lnk')
$fixture=Join-Path $programs 'Reparo Fixture 01a26ec3'
$key='HKLM:\Software\Reparo\'+$legacy
$cmd='reparo-validation-01a26ec3.cmd'
$shim=Join-Path "$dir\bin" $cmd
$original=[Environment]::GetEnvironmentVariable('Path','Machine')
if ((Test-Path $dir) -or (Test-Path $priorDir) -or (Test-Path $priorMenu) -or (Test-Path $fixture) -or (Test-Path $menu) -or (Test-Path $key) -or (Test-Path $Receipt) -or (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw 'Validation target occupied.' }
$service='ReparoMaintenanceValidation01a26ec3'
if (Get-Service -Name $service -ErrorAction SilentlyContinue) { throw 'Validation service already exists.' }
$checks=[Collections.Generic.List[string]]::new()
function Assert-SetupResult($Pass,[string]$Label) {
    if (-not $Pass) { throw "FAILED $Label" }
    [void]$checks.Add($Label)
    Write-Output "PASS $Label"
}
function Read-TestPackage([string]$Path,[string]$Version) {
    $manifest=Get-Content -LiteralPath (Join-Path $Path 'build.json') -Raw|ConvertFrom-Json
    $file=Join-Path $Path 'ValidationOnly.exe'
    if (-not $manifest.validation -or $manifest.name -ne $(if($Version -eq '2.0.1'){$legacy}else{$title}) -or $manifest.upgrade -ne '{301608CB-C16E-48F3-80FE-E476BCF02F17}' -or
        $manifest.product -notmatch '^\{[0-9A-F-]{36}\}$' -or $manifest.msiVersion -ne $Version -or (Get-FileHash $file).Hash -ne $manifest.setupHash) {
        throw 'Only verified ValidationOnly packages are permitted.'
    }
    $manifest.setup=(Resolve-Path -LiteralPath $file).Path
    return $manifest
}
$first=Read-TestPackage $Previous '2.0.1'
$last=Read-TestPackage $Current '2.0.1.1'
function Invoke-SetupProcess($File,$Arguments,$Label,$Expected=0) {
    $process=Start-Process -FilePath $File -ArgumentList $Arguments -WindowStyle Hidden -PassThru
    if(-not $process.WaitForExit(300000)){throw 'Installer still active. Review before proceeding.'}
    Assert-SetupResult ($process.ExitCode -eq $Expected) "$Label (exit $($process.ExitCode))"
}
function Remove-TestInstallation {
    $id=Get-ItemPropertyValue -LiteralPath $key -Name Product
    if ($id -ne $last.product) { throw 'Refusing to remove a different product.' }
    Invoke-SetupProcess "$env:SystemRoot\System32\msiexec.exe" ("/x $id /qn /norestart REBOOT=ReallySuppress") 'Remove validation MSI'
    Assert-SetupResult (-not (Test-Path $dir) -and -not (Test-Path $menu) -and -not (Test-Path $key)) 'Product, files and shortcut removed'
    Assert-SetupResult (-not (Get-Service -Name $service -ErrorAction SilentlyContinue)) 'Validation service removed'
    Assert-SetupResult ($original -ceq [Environment]::GetEnvironmentVariable('Path','Machine')) 'Original machine PATH restored'
}
# Inspect the reviewed validation assembly in memory. Never lock the fixture.
$setupType=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($last.setup)).GetType('Setup',$true)
$guard=$setupType.GetMethod('Controller',[Reflection.BindingFlags]'NonPublic,Static')
$shell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$launcher='"'+$shell+'" -NoProfile -NoLogo -NonInteractive -ExecutionPolicy Bypass -File "'+$dir+'\Update-ReparoPreview.ps1" -Mode Desktop -Approval '+('A'*64)+' -Ticket '+('b'*32)+' -Owner S-1-5-21-1111111111-2222222222-3333333333-1001'
$manual='"'+$shell+'" -NoProfile -ExecutionPolicy Bypass -File "'+$dir+'\Route.ps1" -n'
foreach($command in $launcher,$launcher.Replace('-NoLogo -NonInteractive','-NonInteractive -NoLogo'),$manual,$manual.Replace('Route','bin\..\Reparo')) {
    Assert-SetupResult ($guard.Invoke($null,@([uint32]10,[uint32]10,[string]$shell,[string]$command))) 'Direct self-update parent allowed'
}
foreach($command in ($launcher+' -Extra'),$manual.Replace('-n','-Update'),$launcher.Replace('Desktop -Approval','Other -Approval')) {
    Assert-SetupResult (!$guard.Invoke($null,@([uint32]10,[uint32]10,[string]$shell,[string]$command))) 'Unrelated CLI blocks setup'
}
Assert-SetupResult (!$guard.Invoke($null,@([uint32]10,[uint32]11,[string]$shell,[string]$launcher))) 'Concurrent controller blocks setup'
Assert-SetupResult (!$guard.Invoke($null,@([uint32]10,[uint32]10,'other.exe',$launcher))) 'Unrelated process blocks setup'
Invoke-SetupProcess $first.setup '--verify' 'Verify embedded MSI'
Invoke-SetupProcess $first.setup '--quiet' 'Clean install'
Assert-SetupResult ((Test-Path $priorMenu) -and (Test-Path "$priorDir\bin\$cmd") -and (Get-ItemPropertyValue $key Product) -eq $first.product) 'Start menu, command and product present'
# An in-use owner lock must keep the legacy file names valid through post-MSI readback.
$gate=Join-Path $programs 'Reparo Validation Updates 01a26ec3'
if(Test-Path $gate){throw 'Existing validation gate'}
[void][IO.Directory]::CreateDirectory($gate)
$held=[IO.File]::Open("$gate\update.lock",'CreateNew','ReadWrite','None')
try {
    Invoke-SetupProcess $last.setup '--quiet' 'Major upgrade'
    $before=@(Get-ChildItem -LiteralPath $priorDir -File)
    $after=@(Get-ChildItem -LiteralPath $dir -File)
    Assert-SetupResult ($before.Count -eq $last.fileCount -and $before.Count -eq $after.Count) 'Old updater can verify every file'
    foreach($item in $before){if((Get-FileHash -LiteralPath $item.FullName).Hash -ne (Get-FileHash -LiteralPath (Join-Path $dir $item.Name)).Hash){throw 'Legacy readback differs'}}
    Assert-SetupResult ((Get-FileHash "$priorDir\bin\$cmd").Hash -eq (Get-FileHash $shim).Hash) 'Old command readback'
} finally { $held.Dispose() }
for($i=0;$i -lt 60 -and (Test-Path $priorDir);$i++){Start-Sleep -Milliseconds 250}
Assert-SetupResult (!(Test-Path $priorDir) -and !(Test-Path $priorMenu) -and (Test-Path $menu) -and (Test-Path $shim)) 'Old folder and shortcut removed after lock release'
[IO.File]::Delete("$gate\update.lock")
[IO.Directory]::Delete($gate,$false)
Assert-SetupResult ((Get-ItemPropertyValue $key Product) -eq $last.product) 'New product registered'
Assert-SetupResult (@([Environment]::GetEnvironmentVariable('Path','Machine').Split(';') |Where-Object { $_.TrimEnd('\') -eq "$dir\bin" }).Count -eq 1) 'Unique CLI entry'
$serviceInfo=Get-CimInstance Win32_Service -Filter "Name='$service'"
Assert-SetupResult ($serviceInfo.State -eq 'Running' -and $serviceInfo.StartMode -eq 'Auto' -and
    $serviceInfo.PathName.EndsWith(('--service '+[Security.Principal.WindowsIdentity]::GetCurrent().User.Value))) 'Service running and scoped to installation owner'
$broker=Join-Path $dir 'Reparo.Maintenance.exe'
Invoke-SetupProcess $broker '--validate -WindowsUpdate -Force' 'Direct Windows-only job accepted'
Invoke-SetupProcess $broker '--validate -WindowsUpdate -Force -AllowReboot' 'Windows-only automatic restart rejected' 2
Invoke-SetupProcess $broker '--validate -WindowsUpdate -Force -ThirdParty' 'Windows and app scope mixing rejected' 2
Invoke-SetupProcess $broker '--validate -App winget:Parsec.Parsec -Force' 'Exact publisher job accepted'
Invoke-SetupProcess $broker '--validate -App winget:Parsec.Parsec;invalid' 'Shell input rejected' 2
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$interactive=@(Get-Process explorer -IncludeUserName | Where-Object UserName -eq $identity.Name | Select-Object -ExpandProperty SessionId -Unique)
if ($interactive.Count -ne 1) { throw 'A single signed-in session is required to test this service.' }
function Test-ValidationClient([string]$options,[int]$expected) {
    $name='Reparo-Validation-'+[guid]::NewGuid().ToString('N')
    $action=New-ScheduledTaskAction -Execute $broker -Argument $options -WorkingDirectory $dir
    $principal=New-ScheduledTaskPrincipal -UserId $identity.User.Value -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -Hidden -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::FromMinutes(2))
    Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings | Out-Null
    try {
        $begin=(Get-Date).AddSeconds(-3)
        Start-ScheduledTask $name
        do {
            Start-Sleep -Milliseconds 500
            # The client can finish between two scheduler reads. A transient
            # running result from the first read is not the client's exit code.
            if ((Get-ScheduledTask $name).State -ne 'Ready') { continue }
            $info=Get-ScheduledTaskInfo $name
            if ($info.LastRunTime -ge $begin -and $info.LastTaskResult -notin 0x41301,0x41303) {
                Assert-SetupResult ($info.LastTaskResult -eq $expected) "Standard client $options exit $($info.LastTaskResult) expected $expected"
                return
            }
        } while ((Get-Date) -lt $begin.AddSeconds(85))
        throw 'Validation client timed out.'
    } finally { Unregister-ScheduledTask $name -Confirm:$false }
}
Test-ValidationClient '--ping' 0
Test-ValidationClient '--request -Version' 0
$metadata='-DesktopUpdate '+('A'*64)+' '+('b'*32)
Invoke-SetupProcess $broker ('--validate '+$metadata) 'Exact offer digest and ticket accepted'
Invoke-SetupProcess $broker ('--validate '+$metadata+' -Owner arbitrary') 'Caller-supplied owner rejected' 2
Invoke-SetupProcess $broker ('--validate '+$metadata.Replace('A','z')) 'Malformed digest rejected' 2
Test-ValidationClient ('--request '+$metadata) 21
$leasePath=Join-Path $dir 'update.lock'
$lease=Get-Item -LiteralPath $leasePath -Force
if ($lease.Length -ne 0 -or $lease.Attributes -band [IO.FileAttributes]::ReparsePoint -or
    (Get-Item $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unexpected validation lock.'}
$held=[IO.File]::Open($leasePath,'Open','ReadWrite','None')
try {Test-ValidationClient '--request -Version' 21} finally {$held.Dispose()}
Remove-Item -LiteralPath $leasePath
Test-ValidationClient '--request -WindowsUpdate' 21
Assert-SetupResult (-not (Get-ScheduledTask -TaskName "$service-*" -ErrorAction SilentlyContinue)) 'One-time worker removed'
$version=@(& $shim -Version)
Assert-SetupResult ($LASTEXITCODE -eq 0 -and $version[0] -eq 'Reparo 2.0.1.1' -and $version[1] -eq 'Release candidate 2') 'Installed CLI version'
$primary=Join-Path "$dir\bin" 'reparo-route-validation-01a26ec3.cmd'
Assert-SetupResult ((Get-FileHash $primary).Hash -eq (Get-FileHash $shim).Hash) 'Both installed shims contain the same launcher'
$primaryVersion=@(& $primary -v)
Assert-SetupResult ($LASTEXITCODE -eq 0 -and ($primaryVersion -join '|') -ceq ($version -join '|') -and
    $primaryVersion[2] -eq "Source: $dir\Reparo.ps1") 'Primary -v and compatibility -Version resolve the same installed engine'
# Run from the actual self-contained payload. The old launch directory caused
# Add-Type to resolve a CoreLib facade instead of the Framework System.dll.
$checkFile=Join-Path $Current 'CompilerProbe.ps1'
$probe=@'
$ErrorActionPreference='Stop'
$p=Join-Path $args[0] 'Reparo.ps1'
$tree=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$null,[ref]$null)
$f=$tree.Find({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Start-ReparoProcessWithExplorerToken'},$true)
$definition=$f.Find({param($x) $x -is [Management.Automation.Language.StringConstantExpressionAst] -and $x.Value -like '*public static class ReparoExplorerTokenLauncherV1448*'},$true)
$code=[IO.File]::ReadAllText($p)
$begin=$code.IndexOf('$script:ReparoDesktopPreview = $PSScriptRoot')
$end=$code.IndexOf("if ("+'$PSBoundParameters.ContainsKey(''N'')) {',$begin)
if(!$definition -or $begin -lt 0 -or $end -le $begin){throw 'Launcher source missing'}
& ([scriptblock]::Create('param($PSScriptRoot)'+[Environment]::NewLine+$code.Substring($begin,$end-$begin))) $args[0]
Add-Type -TypeDefinition $definition.Value
'@
[IO.File]::WriteAllText($checkFile,$probe)
$compiler=Start-Process -FilePath $shell -ArgumentList ('-NoProfile -NonInteractive -File "'+$checkFile+'" "'+$dir+'"') -WorkingDirectory $dir -WindowStyle Hidden -PassThru -Wait
Assert-SetupResult ($compiler.ExitCode -eq 0) 'Framework launcher compiles from desktop program directory'
$plan=@(& $shim -CatchUp -Force -AllowReboot -MaxReboots 3 -Preview)
Assert-SetupResult ($LASTEXITCODE -eq 0 -and $plan[0] -like 'Preview only*Force=True*restarts=True*' -and $plan[1] -like '*Limit 3*') 'Installed CLI previews repeated full passes without maintenance'
$testFile=Join-Path $dir 'Reparo.ps1'
if ((Get-FileHash $testFile).Hash -ne $last.cliHash -or (Get-Item $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Expected validation script was not found.' }
Move-Item -LiteralPath $testFile -Destination (Join-Path $Current 'repair-fixture.ps1')
Invoke-SetupProcess $last.setup '--quiet' 'Repair'
Assert-SetupResult ((Get-FileHash $testFile).Hash -eq $last.cliHash) 'Missing file restored exactly'
Remove-TestInstallation
if ($PilotArchive -and $PilotShim) {
    if ((Get-FileHash $PilotArchive).Hash -ne 'F17CC941D55ABAA9E24F7C935FB8047168AF11C81481D48792363A20074FA754' -or
        (Get-FileHash $PilotShim).Hash -ne '50F3F9408775E38877066924E710C03DC87272B80580A7EF82DB1C15D5B00932') { throw 'Unrecognized test fixture.' }
    [void](New-Item -ItemType Directory -Path $priorDir)
    [void](New-Item -ItemType Directory -Path "$fixture\bin")
    Expand-Archive -LiteralPath $PilotArchive -DestinationPath $priorDir
    Copy-Item -LiteralPath $PilotShim -Destination "$fixture\bin\$cmd"
    [void](New-Item -ItemType File -Path "$priorDir\unmanaged.txt")
    Invoke-SetupProcess $last.setup '--quiet' 'Reject extra files' 1603
    Move-Item -LiteralPath "$priorDir\unmanaged.txt" -Destination "$fixture\simulate-failure"
    Invoke-SetupProcess $last.setup '--quiet' 'Inject failure after moving old files' 1603
    Assert-SetupResult (((Get-FileHash "$priorDir\Reparo.ps1").Hash -eq '02B45627C8817885E2BC6B828C8DFD2196EAA049256273A25177BA747A4698E3') -and (Test-Path "$fixture\bin\$cmd")) 'Pilot and shim restored'
    Move-Item -LiteralPath "$fixture\simulate-failure" -Destination (Join-Path $Current 'rollback-fixture.txt')
    Invoke-SetupProcess $last.setup '--quiet' 'Migrate verified pilot'
    Assert-SetupResult ((Get-FileHash $testFile).Hash -eq $last.cliHash -and (Test-Path $shim)) 'Migrated CLI verified'
    [IO.Directory]::Delete("$fixture\bin",$false)
    [IO.Directory]::Delete($fixture,$false)
    Remove-TestInstallation
}
[pscustomobject]@{host=$env:COMPUTERNAME;finished=(Get-Date).ToString('o');product=$last.product;setupHash=$last.setupHash;tests=$checks.ToArray()} |
    ConvertTo-Json -Depth 4|Set-Content -LiteralPath $Receipt -Encoding UTF8
