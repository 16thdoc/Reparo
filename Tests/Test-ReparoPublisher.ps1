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
Confirm-Adapter ($plan.Supported -and $plan.Sha256.Length -eq 64 -and $plan.Signer.Length -eq 40) 'reviewed build'
Confirm-Adapter (!(Get-ReparoPublisherPlan msstore Parsec.Parsec $plan.Version)) 'source required'
Confirm-Adapter (!(Get-ReparoPublisherPlan winget Parsec.ParsecX $plan.Version)) 'exact publisher identity'
function Test-ReparoCurrentProcessElevated { return $false }
function Save-ReparoParsecInstaller { throw 'Attempted network' }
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
function Test-ReparoCurrentProcessElevated { return $true }
function Get-ReparoParsecState { [pscustomobject]@{HasRuntime=$true;Runtime='150-103a';Registered='150-103a';Seed=$false;Service='Running'} }
function Test-ReparoParsecIdle { return $false }
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -match 'Remote access protected') 'never terminate active Parsec'
$after=Get-ReparoParsecState
$after.Seed=$true
$after.Registered='150-104a'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $after 0)[0] -eq 'Skipped') 'zero exit and changed registry insufficient'
$after.Runtime='150-104a'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $after 0)[0] -eq 'Updated') 'verified runtime and service'
$after.Service='Stopped'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $after 0)[0] -eq 'Failed') 'service must remain available'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $after 1)[0] -eq 'Failed') 'installer exit preserved'
$rejected=$false
try { Assert-ReparoParsecInstaller $plan $PSCommandPath } catch { $rejected=$_.Exception.Message -match 'digest' }
Confirm-Adapter $rejected 'reject wrong installer digest'
