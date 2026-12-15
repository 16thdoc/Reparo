#Requires -Version 5.1
# No downloads, installer runs, session closure or machine changes.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\Desktop\Publisher.ps1"
function Confirm-Adapter($value,$label) {
    if(!$value){throw "FAIL $label"}
    "PASS $label"
}
$parsec=[pscustomobject]@{ Id='Parsec.Parsec'; Source='winget'; Version='150.104.1.0'; CurrentVersion='< 150.104.1.0' }
$other=[pscustomobject]@{ Id='Other.App'; Source='winget'; Version='1.0' }
$plan=Get-ReparoPublisherPlan winget Parsec.Parsec '150.104.1.0'
Confirm-Adapter ($plan.Supported -and $plan.Signer.Length -eq 40) 'reviewed build'
Confirm-Adapter (!(Get-ReparoPublisherPlan msstore Parsec.Parsec $plan.Version)) 'source required'
Confirm-Adapter (!(Get-ReparoPublisherPlan winget Parsec.ParsecX $plan.Version)) 'exact publisher identity'
function Test-ReparoCurrentProcessElevated { return $false }
$srcPath=$PSCommandPath
function Add-ReparoSummaryRecord { param($Bucket,$Software,$CurrentVersion,$Version,$Method,$PackageId,$Reason)
    $script:result="$Bucket/$Method/$PackageId/$Reason"
}
function Write-ReparoLog {}
$unknown=Get-ReparoPublisherPlan winget Parsec.Parsec '150.999'
Confirm-Adapter ((Invoke-ReparoParsecUpdate $unknown)[1] -match 'review') 'reject unknown build'
$pass=@(Select-ReparoPublisherUpdates -Rows @($other,$parsec))
Confirm-Adapter ($pass.Count -eq 1 -and $pass[0].Id -eq 'Other.App' -and $result -like 'Skipped/publisher/Parsec.Parsec/Select*') 'no silent enrollment'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit -ExcludedIds 'Parsec.Parsec')
Confirm-Adapter (!$pass.Count -and $result -like 'Skipped/*locked*') 'locks honored'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit -PreviewOnly)
Confirm-Adapter (!$pass.Count -and $result -like 'Pending/*') 'preview is read-only'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit)
Confirm-Adapter (!$pass.Count -and $result -like 'Skipped/*maintenance service*') 'unprivileged fallback never reaches WinGet'
function Write-ReparoLog {}
function Test-ReparoCurrentProcessElevated {return $true}
function New-HostFixture([string]$Build='150-103a') {
    [pscustomobject]@{Runtime=$Build;Registered=$Build;Loaded=$false;Service='Running';Drivers='display|0.45;usb|0.3.11';Profile='settings';Launcher='fixture'}
}
function Get-ReparoParsecState {return $script:hostState}
function Test-ReparoParsecIdle {return $script:idle}
function Test-ReparoParsecPinned {return $script:pinned}
function Start-ReparoProcessWithExplorerToken {throw 'Unexpected client launch'}
$script:hostState=New-HostFixture
$script:idle=$false
$script:pinned=$false
$Force=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*Remote access protected*') 'Force protects remote access'
$script:idle=$true
$hostState.Registered='150-104a'
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*Registered 150-104a, selected 150-103a*') 'Registered version alone cannot prove runtime selection'
$script:hostState=New-HostFixture '150-105c'
$hostState.Loaded=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*running build 150-105c*No downgrade*') 'newer Endor runtime protected'
Confirm-Adapter ((Get-ReparoParsecNumber '150-104b') -gt (Get-ReparoParsecNumber '150-104a')) 'letter suffix ordering'
Confirm-Adapter ((Get-ReparoParsecNumber '150-105') -gt (Get-ReparoParsecNumber '150-104z')) 'number ordering'
$bad=$false
try {Get-ReparoParsecNumber '150-103a.dll'} catch {$bad=$true}
Confirm-Adapter $bad 'malformed build refused'
$before=New-HostFixture
$script:hostState=$before
$script:pinned=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*pin*') 'pin or unavailable pin list'
$script:pinned=$false
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*launch is on hold*') 'no unreviewed client launches'
$after=New-HostFixture '150-104a'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $after)[0] -eq 'Skipped') 'selected DLL alone cannot prove success'
$after.Loaded=$true
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $after)[0] -eq 'Updated') 'loaded newer build and matching host state'
foreach($prop in 'Profile','Drivers','Service') {
    $change=$after.PSObject.Copy()
    $change.$prop='different'
    Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $change)[0] -eq 'Failed') "fail on changed $prop"
}
& {
    function Get-AuthenticodeSignature { [pscustomobject]@{Status='Valid';SignerCertificate=@{Thumbprint='wrong'}} }
    $rejected=$false
    try { Assert-ReparoParsecFile $srcPath $plan.Signer } catch { $rejected=$_.Exception.Message -eq 'Unknown Parsec signer' }
    Confirm-Adapter $rejected 'wrong signing identity'
}
& {
    function Get-CimInstance {
        param($ClassName,$Filter,$ErrorAction)
        foreach($type in 'Display','USB') {
            if ($type -eq 'USB' -and $script:missing) {continue}
            [pscustomobject]@{DeviceName="Parsec Virtual $type Adapter";DeviceID=$type;DriverVersion='1';IsSigned=$true;Present=$true;Status=$script:health;ConfigManagerErrorCode=0}
        }
    }
    $script:health='OK';$script:missing=$false
    Confirm-Adapter ((Get-ReparoParsecDriverStamp) -eq 'Display|1;USB|1') 'two healthy drivers'
    foreach($case in 'missing','disabled') {
        $script:missing=$case -eq 'missing'
        if (!$script:missing) {$script:health='Error'}
        $rejected=$false
        try {Get-ReparoParsecDriverStamp} catch {$rejected=$true}
        Confirm-Adapter $rejected "refuse $case driver"
    }
}
& {
    # Synthetic launch only. No process, profile or service is touched.
    function Test-ReparoParsecLaunchApproved {return $true}
    function Test-ReparoParsecSession {return $script:sessionOk}
    function Start-Sleep {}
    function Start-ReparoProcessWithExplorerToken {
        param($ApplicationPath,$Arguments)
        if ($ApplicationPath -ne 'fixture' -or $Arguments.Trim()) {throw 'wrong launcher'}
        $script:started++
        $script:hostState=$after
    }
    $script:started=0;$script:sessionOk=$false
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[0] -eq 'Skipped' -and !$started) 'session zero blocked'
    $script:sessionOk=$true
    $script:idleChecks=0
    function Test-ReparoParsecIdle {$script:idleChecks++;return $script:idleChecks -eq 1}
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[0] -eq 'Skipped' -and !$started) 'process arrived before launch'
    function Test-ReparoParsecIdle {return $true}
    $pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit)
    Confirm-Adapter ($started -eq 1 -and !$pass.Count -and $script:result -like 'Updated/publisher/Parsec.Parsec/*') 'isolated native completion verified'
}
& {
    function Get-ReparoParsecState {throw 'Fixture access denied'}
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[0] -eq 'Failed') 'inaccessible inventory stops work'
}
