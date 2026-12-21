# Isolated RC3 regression suite. No live package actions, processes or app closures.
$ErrorActionPreference='Stop'
$tokens=$null; $errors=$null
$path=Join-Path (Split-Path $PSScriptRoot -Parent) 'Reparo.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if ($errors) {throw ($errors|Out-String)}
foreach ($name in 'Test-ReparoPortableManifest','Get-ReparoUserInstaller','Get-ReparoUserInstallerFlags',
    'ConvertFrom-ReparoWingetTable','ConvertFrom-ReparoWingetListTable','Get-ReparoWingetVersionEvidence',
    'Get-ReparoInstallerCode','Complete-ReparoWingetPackage','Invoke-ReparoWingetPackageQueue','Get-ReparoDiagnosticSnapshot',
    'Get-ReparoRunReport','ConvertFrom-ReparoGlobalTools','Get-ReparoWingetWorkerFailureReason','Get-ReparoRepairView') {
    $def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    if(!$def){throw "Missing $name"}
    . ([scriptblock]::Create($def.Extent.Text))
}
function Check($condition,$why){if(!$condition){throw "FAIL $why"};Write-Output "PASS $why"}
function Test-ReparoPortableOwner {param($Id,$Installed) $script:owned -and $Installed -ceq $script:installed}
function Invoke-ReparoUserPackageProbe {
    param($Arguments)
    if($Arguments -like 'list *'){return $script:inventory}
    if($Arguments -like 'show * --version * --installer-type portable'){return $script:exact}
    if($Arguments -like 'show *'){return $script:offer}
    throw 'Unexpected probe'
}
$owned=$true;$installed='1.0';$inventory='Example Tool  Example.Tool  1.0  2.0 winget'
$offer=@"
Version: 2.0
  Installer Type: portable (zip)
  Installer Url: https://example.org/releases/tool.zip
  Installer SHA256: $('a'*64)
"@
$exact=$offer
$approved=Get-ReparoUserInstaller Example.Tool winget -ExpectedVersion '2.0'
Check ($approved -ceq 'portable-zip:2.0') 'owned portable ZIP bound to an exact offer'
$flags=Get-ReparoUserInstallerFlags $approved
Check ($flags -eq ' --scope user --installer-type portable --version 2.0 --skip-dependencies --authentication-mode silent') 'no automatic nested EXE, override or dependency install'
foreach ($bad in $offer.Replace('https:','http:'),$offer.Replace('.zip','.exe'),$offer.Replace('2.0','2.1'),
    $offer.Replace('portable (zip)','exe (zip)'),$offer.Replace(('a'*64),('b'*64)),($offer+[Environment]::NewLine+'Installer Type: portable'),
    $offer.Replace(('a'*64),'x'),$offer.Replace('example.org','user@example.org')) {
    $exact=$bad
    Check (!(Get-ReparoUserInstaller Example.Tool winget)) 'reject ambiguous, changed or unsafe portable metadata'
}
$exact=$offer;$owned=$false
Check (!(Get-ReparoUserInstaller Example.Tool winget)) 'no upgrade without registered user ownership'
$owned=$true
Check (!(Get-ReparoUserInstaller Example.Tool winget -ExpectedVersion '1.9')) 'stale target rejected'
$threw=$false
try {Get-ReparoUserInstallerFlags 'portable-zip:2.0 --override'} catch {$threw=$true}
Check $threw 'unsafe flags blocked'
$tools=ConvertFrom-ReparoGlobalTools ("Welcome to .NET X"+[Environment]::NewLine+"Package Id  Version Commands"+[Environment]::NewLine+'-----------------------------'+[Environment]::NewLine+'example.tool  1.1.2  abc, def')
Check ($tools.Id -eq 'example.tool' -and $tools.Version -eq '1.1.2') 'ignore SDK banners and accept multiple command names'
Check (@(ConvertFrom-ReparoGlobalTools '----------------').Count -eq 0) 'empty inventory is successful'
$threw=$false;try{ConvertFrom-ReparoGlobalTools 'System error occurred'}catch{$threw=$true}
Check $threw 'missing table never treated as successful empty inventory'
function Write-ReparoLog {}
function Start-Sleep {}
function Get-ReparoOutcomeLedger {return $script:ledger}
function Add-ReparoOutcome {param($Outcome,$OldVersion,$NewVersion) $script:delta="$Outcome $OldVersion $NewVersion"}
function Add-ReparoSummaryRecord {param($Bucket,$Reason) $script:bucket=$Bucket;$script:why=$Reason}
function Invoke-ReparoPackageProbe {return $script:versionText}
$ledger=@{consequences=@{}}
$row=@(ConvertFrom-ReparoWingetTable @($inventory) winget)[0]
$versionText="Name          Id           Version"+[Environment]::NewLine+"Example Tool  Example.Tool 1.0"
Complete-ReparoWingetPackage $row
Check ($bucket -eq 'Pending' -and $why -match 'unverified') 'no success for the old version'
Complete-ReparoWingetPackage $row -Activation
Check ($bucket -eq 'Pending' -and $why -match 'Application restart' -and $ledger.consequences.app_activation -eq 'pending') 'staged package needs an app restart'
$versionText=$versionText.Replace('1.0','2.0')
Complete-ReparoWingetPackage $row
Check ($bucket -eq 'Updated' -and $delta -eq 'changed 1.0 2.0') 'fresh version proof'
$installed='2.0';$versionText=''
Complete-ReparoWingetPackage $row -UserScope
Check ($bucket -eq 'Updated') 'verify the per-user registration'
$script:ReparoDesktopPreview=$true; $script:ReparoUserRun=$false; $Force=$true;$Preview=$false
function Resolve-ReparoShell {'test'}
function Get-ReparoProtectedPackageExclusion {}
function New-ReparoWingetUpgradeQueueCommand {'mock'}
function Close-ReparoDesktopPackage { $script:closed=$true }
function Invoke-ReparoTimedCommand {
    $script:called=$true
    [pscustomobject]@{Output=@('Installer hash does not match; this cannot be overridden when running as admin');ExitCode=1;TimedOut=$false}
}
$installed='1.0';$called=$false;$closed=$false
$result=Invoke-ReparoWingetPackageQueue Winget @($row)
Check (!$closed -and !$called -and $result.Output -contains 'REPARO-WINGET-SKIP non-elevated Example.Tool') 'no elevated attempt for a user portable'
$owned=$false
$result=Invoke-ReparoWingetPackageQueue Winget @($row)
Check ($result.Output -contains 'REPARO-WINGET-FAILED hash Example.Tool') 'hash mismatch survives wrapper exit 1'
$reason=Get-ReparoWingetWorkerFailureReason ([pscustomobject]@{Output=@('Installer SHA-256 mismatch');ExitCode=1})
$view=[pscustomobject]@{records=[pscustomobject]@{
    a=@{backend='winget';package='private-app';phase='package';outcome='failed';reason=$reason}
    b=@{backend='winget';package='example';phase='package';outcome='pending';reason='Application restart required.'}
    c=@{backend='composer';package='Composer';phase='package';outcome='coverage';reason='optional executable absent in this context'}
};consequences=@{os_reboot='not-observed'};evidence_health='complete'}
$d=Get-ReparoDiagnosticSnapshot $view 'SELECTED APPS' $true
$wire=$d|ConvertTo-Json -Depth 8 -Compress
Check ($wire -match '"channel":null' -and $wire -notmatch 'private-app' -and $d.issues[0].reason -eq 'verification' -and $d.issues[0].code -eq [Convert]::ToInt64('8A150011',16)) 'actionable Map HRESULT with privacy and explicit null'
Check ($d.issues[1].reason -eq 'busy' -and $d.reboot -eq 'not-observed') 'application activation does not request OS reboot'
$lines=@(Get-ReparoRunReport $view)
Check ($lines -contains 'Unavailable tools' -and $lines -contains 'Restart app' -and $lines -match 'Keep hash verification') 'separate optional tools and app restarts in final report'

$script:ReparoPackageChecks=@{}
function Get-ReparoWingetVersionEvidence {
    param($Row,[switch]$UserScope)
    $script:reads++
    if($script:reads -ge $script:readyAt){return $Row.Version}
    return $script:observed
}
$observed='1.0';$row.Id='Discord.Discord';$reads=0;$readyAt=6
Complete-ReparoWingetPackage $row
Check ($bucket -eq 'Updated' -and $reads -eq 6 -and $why -match 'attempt 6') 'delayed registration verifies without reinstall'
$row.Id='SoftwareFreedomConservancy.QEMU';$reads=0;$readyAt=50;$observed='1.5'
Complete-ReparoWingetPackage $row
Check ($bucket -eq 'Pending' -and $why -match 'Partial update.*2.0.*1.5') 'publisher delivered another version'
$row.Id='Logitech.OptionsPlus';$reads=0;$readyAt=3
$native=Get-ReparoInstallerCode @('Installer failed with exit code: 1008','wrapper exited 1')
Complete-ReparoWingetPackage $row -InstallerCode $native
Check ($bucket -eq 'Updated' -and $native -eq 1008 -and $why -match '1008' -and $ReparoPackageChecks[$row.Id].checks -eq 3) 'installer exit preserved on verified change'
$readyAt=50;$reads=0
Complete-ReparoWingetPackage $row -InstallerCode $native
Check ($bucket -eq 'Failed' -and $why -match '1008' -and $why -match '1.5') 'real installer failure remains a failure'
Check ([IO.File]::ReadAllText($path).Contains('--list-sdks')) 'detect runtime-only computers before probing global tools'

$sample=@{parent=@{execution_finished=$true};as_of='';workers=@{};commands=@{};evidence_health='complete';records=@{
    wrapper=@{id='wrapper';backend='Winget:Example.Tool';phase='command';outcome='failed';code=@{value=1};capture_health='complete';evidence=@()}
    package=@{id='package';backend='winget';package_id='Example.Tool';phase='package';outcome='failed';code=@{value=1008};capture_health='complete';evidence=@()}
}}
$result=Get-ReparoRepairView -Ledger $sample -Root $PSScriptRoot
Check ($result.counts.failed -eq 1 -and $result.records.wrapper.outcome -eq 'attempt' -and
       $result.records.wrapper.code.value -eq 1 -and $result.records.package.code.value -eq 1008 -and
       $sample.records.wrapper.outcome -eq 'failed') 'count a failed app once and keep the original evidence'
$sample.records.package.outcome='changed'
Check ((Get-ReparoRepairView -Ledger $sample -Root $PSScriptRoot).counts.failed -eq 0) 'verified installer result supersedes matching wrapper'
$sample.records.wrapper.backend='Winget(msstore):Example.Tool'
Check ((Get-ReparoRepairView -Ledger $sample -Root $PSScriptRoot).counts.failed -eq 1) 'other source cannot erase a true command failure'
$sample.records.package.backend='winget/msstore'
Check ((Get-ReparoRepairView -Ledger $sample -Root $PSScriptRoot).counts.failed -eq 0) 'Store outcome supersedes only the matching Store wrapper'
