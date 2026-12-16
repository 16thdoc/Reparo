# Offline contract tests. Replace every package manager and service entry point.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$root\Desktop\ManagedApps.ps1"
function Assert-Result($Value,$Name) { if (!$Value) { throw "FAILED $Name" }; Write-Host "PASS $Name" }
& {
    $bin=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo Desktop Preview\bin'
    $dir='C:\managed\7.7.1'
    $exe="$dir\pwsh.exe"
    function Get-ReparoPowerShell7MachinePath { return $pathValue }
    function Get-Item { [pscustomobject]@{PSIsContainer=$true; Attributes=[IO.FileAttributes]::Directory} }
    function Get-ChildItem { $commands }
    $commands=@([IO.FileInfo]::new('reparo.cmd'))
    $pathValue="$dir;C:\older"
    Assert-Result (Test-ReparoManagedShellActive $exe) 'managed shell first'
    $pathValue="$bin\;$dir;C:\older"
    Assert-Result (Test-ReparoManagedShellActive $exe) 'Reparo CLI prepended by MSI preserves active shell'
    $commands=@([IO.FileInfo]::new('pwsh.cmd'))
    Assert-Result (!(Test-ReparoManagedShellActive $exe)) 'a shadowed shell is never accepted'
    $commands=@()
    $pathValue="C:\other;$dir;$bin"
    Assert-Result (!(Test-ReparoManagedShellActive $exe)) 'unrelated PATH prefix is never trusted'
    $pathValue="$bin;C:\other;$dir"
    Assert-Result (!(Test-ReparoManagedShellActive $exe)) 'intervening PATH entry is never trusted'
}
$script:records=@()
function Add-ReparoSummaryRecord { param($Bucket,$Software,$CurrentVersion,$Version,$Method,$PackageId,$Reason) $script:records+=@("$Bucket $PackageId $Reason") }
function Test-ReparoCurrentProcessElevated { return $true }
function Write-ReparoLog {}
function Write-ReparoActivity {}
$agent=[pscustomobject]@{Id='henrygd.beszel-agent';Method='winget';Source='winget';Software='beszel-agent';CurrentVersion='0.21.0';Version='0.21.2'}
$shellRow=[pscustomobject]@{Id='Microsoft.PowerShell';Method='winget';Source='winget';Software='PowerShell 7';CurrentVersion='7.6.11.0';Version='7.7.1.0'}
$other=[pscustomobject]@{Id='Other.Tool';Method='winget';Source='winget'}
$script:ReparoTargets=@()
$script:ReparoUserRun=$false
$Force=$false
$Preview=$true
$result=@(Select-ReparoManagedUpdates @($shellRow,$agent,$other))
Assert-Result ($result.Count -eq 1 -and $result[0].Id -eq $other.Id -and $script:ReparoManagedShellHandled -and $script:records.Count -eq 2) 'preview excludes managed rows from generic queue'
$Preview=$false
Invoke-ReparoManagedRow $agent
Assert-Result ($script:records[-1] -like 'Skipped *Select Beszel*') 'normal automatic pass leaves monitoring running'
$Force=$true
Invoke-ReparoManagedRow $shellRow @('Microsoft.PowerShell')
Assert-Result ($script:records[-1] -like 'Skipped *locked*') 'Force respects runtime lock'
Invoke-ReparoManagedRow $agent @('henrygd.beszel-agent')
Assert-Result ($script:records[-1] -like 'Skipped *locked*') 'Force respects agent lock'
$script:ReparoUserRun=$true
Invoke-ReparoManagedRow $agent
Assert-Result ($script:records[-1] -like 'Skipped *Administrator*') 'standard fallback never stops a service'
$script:ReparoUserRun=$false
$result=@(Select-ReparoManagedUpdates @($agent,$agent))
Assert-Result (!$result.Count -and $script:records[-1] -like 'Skipped *unique*') 'ambiguous selection is never installed'
$agent.Version='0.22.0'
Invoke-ReparoManagedRow $agent
Assert-Result ($script:records[-1] -like 'Failed *reviewed*') 'unreviewed ZIP fails before service access'
$agent.Version='0.21.2'
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('reparo-scoop-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    foreach ($file in 'install.json','manifest.json') {
        [IO.File]::WriteAllText("$fixture\$file",'{"format":"old"}')
        Assert-Result ((Read-ReparoAgentJson "$fixture\$file").format -eq 'old') "legacy $file"
        [IO.File]::WriteAllText("$fixture\scoop-$file",'{"format":"new"}')
        Assert-Result ((Read-ReparoAgentJson "$fixture\$file").format -eq 'new') "updated Scoop $file takes priority"
    }
} finally {
    foreach($name in 'install.json','manifest.json','scoop-install.json','scoop-manifest.json') {
        [IO.File]::Delete((Join-Path $fixture $name))
    }
    [IO.Directory]::Delete($fixture)
}
$before=[pscustomobject]@{ProcessId=1024;ExecutablePath='test\nssm.exe'}
$now=[pscustomobject]@{ProcessId=1024;State='Stop Pending';ServiceType='Own Process';Name='beszel-agent'}
$wrapper=[pscustomobject]@{Id=1024;SessionId=0;Name='nssm';Path=$before.ExecutablePath;HasExited=$false}
Assert-Result (Test-ReparoAgentRecovery $before $now $wrapper 0 1 $true) 'Force can recover an idle stuck wrapper'
Assert-Result (!(Test-ReparoAgentRecovery $before $now $wrapper 0 1 $false)) 'normal mode never forces a service to stop'
Assert-Result (!(Test-ReparoAgentRecovery $before $now $wrapper 1 1 $true)) 'active children block forced recovery'
Assert-Result (!(Test-ReparoAgentRecovery $before $now $wrapper 0 2 $true)) 'shared wrapper blocks recovery'
$now.ProcessId=1000
Assert-Result (!(Test-ReparoAgentRecovery $before $now $wrapper 0 1 $true)) 'changed wrapper blocks recovery'
$originalArchitecture=$env:PROCESSOR_ARCHITECTURE
try {
    $env:PROCESSOR_ARCHITECTURE='AMD64'
    function Get-ReparoAgentRegistration { [pscustomobject]@{Version=$script:installed;Application=$PSCommandPath;File=$PSCommandPath} }
    function Get-ReparoAgentService { [pscustomobject]@{StartName='LocalSystem';State=$script:state;PathName='mock-nssm.exe';ProcessId=123} }
    function Test-ReparoAgentChild { $true }
    function Get-Service { [pscustomobject]@{DependentServices=@();Status=$script:state} }
    function Stop-ReparoAgentService { $script:state='Stopped';$script:stops++ }
    function Start-Service { throw 'unexpected live service API' }
    function Start-ReparoReviewedAgent { $script:state='Running';$script:starts++ }
    function Get-FileHash { @{Hash=(Get-ReparoAgentDigest $script:installed)} }
    function Open-ReparoReviewedFile { [IO.MemoryStream]::new() }
    function Invoke-ReparoAgentClient($Owner,$Mode) {
        if ($Mode -eq $script:fail) { throw "simulated $Mode failure" }
        if ($Mode -eq 'Upgrade') { $script:installed='0.21.2' }
    }
    $script:state='Running';$script:starts=0;$script:stops=0;$script:installed='0.21.0'
    $script:fail='Check'
    Invoke-ReparoManagedRow $agent
    Assert-Result ($script:records[-1] -like 'Failed *simulated Check*' -and $script:stops -eq 0) 'failed verification never pauses monitoring'
    $script:fail='Upgrade'
    Invoke-ReparoManagedRow $agent
    Assert-Result ($script:records[-1] -like 'Failed *simulated Upgrade*' -and $script:state -eq 'Running' -and $script:starts -eq 1) 'package failure restores verified agent'
    $script:fail=''
    Invoke-ReparoManagedRow $agent
    Assert-Result ($script:records[-1] -like 'Updated *Verified*' -and $script:state -eq 'Running' -and $script:starts -eq 2 -and $script:stops -eq 2) 'successful update restarts exactly once'
} finally { $env:PROCESSOR_ARCHITECTURE=$originalArchitecture }
