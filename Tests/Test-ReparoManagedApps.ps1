# Offline contract tests. Replace every package manager and service entry point.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$root\Desktop\ManagedApps.ps1"
function Assert-Result($Value,$Name) { if (!$Value) { throw "FAILED $Name" }; Write-Host "PASS $Name" }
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
$originalArchitecture=$env:PROCESSOR_ARCHITECTURE
try {
    $env:PROCESSOR_ARCHITECTURE='AMD64'
    function Get-ReparoAgentRegistration { [pscustomobject]@{Version=$script:installed;Application=$PSCommandPath;File=$PSCommandPath} }
    function Get-ReparoAgentService { [pscustomobject]@{StartName='LocalSystem';State=$script:state;PathName='mock-nssm.exe';ProcessId=123} }
    function Test-ReparoAgentChild { $true }
    function Get-Service { [pscustomobject]@{DependentServices=@();Status=$script:state} }
    function Stop-Service { $script:state='Stopped';$script:stops++ }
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
