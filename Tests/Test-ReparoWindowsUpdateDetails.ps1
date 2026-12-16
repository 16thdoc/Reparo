Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'Reparo.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
foreach ($name in 'New-ReparoWindowsUpdateCommand','Add-ReparoWindowsUpdateReceipts') {
    $node = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    Invoke-Expression $node.Extent.Text
}
# Exercise the actual installed router selection and the engine's section
# selection without executing a maintenance command or connecting to WSUS.
$route = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'Desktop\Route.ps1'),[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$target = $route.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-ReparoCommandTarget'}, $true)
$testRoot=$PSScriptRoot
Invoke-Expression $target.Extent.Text.Replace('$PSScriptRoot','$testRoot')
foreach ($text in '-Help','-h','-Force','-FORCE -WindowsUpdate','-WindowsUpdate -Force -Preview','-Force -AllowReboot') {
    if ((Get-ReparoCommandTarget ($text.Split(' '))) -ne (Join-Path $PSScriptRoot 'Reparo.ps1')) { throw "$text missed the new engine" }
}
foreach ($text in '-v','-VERSION','-Update','-New','-Latest','-Install','-Task -Force','-Force -Headless','-WindowsUpdate','-Time 3pm -Force','-App winget:Mozilla.Firefox -Preview','-ThirdParty','-Tray Status','-Gui','-ReportDiagnostics','-CatchUpStatus','-ListVersionLocks') {
    if ((Get-ReparoCommandTarget ($text.Split(' '))) -ne (Join-Path $PSScriptRoot 'Reparo.ps1')) { throw "$text escaped the packaged engine" }
}
if ((Get-ReparoCommandTarget @()) -ne (Join-Path $PSScriptRoot 'Reparo.ps1')) { throw 'Plain command escaped the packaged engine' }
foreach ($text in '-WindowsUpdate -Force -AllowReboot','-Force -Force','-WindowsUpdate -Force -App test','-WU -Force -U','-WU -Force -AR','-WU -Force -Include Winget','-Force -WU -Reboot') {
    $failed = $false
    try { Get-ReparoCommandTarget ($text.Split(' ')) | Out-Null } catch { $failed = $true }
    if (!$failed) { throw "Ambiguous manual request accepted: $text" }
}
$selection = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text.StartsWith('if ($App)') -and $_.Extent.Text.Contains('$windowsForceSections') }
if (!$selection) { throw 'Missing scope selection' }
& {
    Set-StrictMode -Off
    $script:ReparoIsWindows = $true
    $windowsForceSections = @('Winget','Steam','WindowsUpdate')
    $Force = $true
    $WindowsUpdate = $true
    Invoke-Expression $selection.Extent.Text
    if ($Include.Count -ne 1 -or $Include[0] -ne 'WindowsUpdate') { throw 'Windows-only Force expanded its scope' }
    $WindowsUpdate = $false
    $Include = @()
    Invoke-Expression $selection.Extent.Text
    if ($Include.Count -ne 3 -or !$WindowsUpdate) { throw 'Force All lost Windows' }
    $ThirdParty = $true
    Invoke-Expression $selection.Extent.Text
    if ($Include -contains 'WindowsUpdate') { throw 'Third-party Force expanded its scope' }
}
$root = Join-Path $env:TEMP ('reparo-wu-details-' + [guid]::NewGuid())
$oldFixture = $env:REPARO_WU_FIXTURE
try {
    New-Item -ItemType Directory $root | Out-Null
    foreach ($case in 'empty','success','batched-array','batched-properties','accepted-download','installed-errors','download-failed','install-failed','mixed-install-results','unknown-result','invalid-identity','scan-error','skip-after-scan','skip-after-download','partial-skip','auto-reboot',
        'force-wsus','force-wsus-auto','force-stale','force-unmanaged','force-class','force-blocked','force-access','force-unreadable','force-offline','force-warning','force-empty','force-download-failed','force-skip') {
        $fixture = Join-Path $root $case
        New-Item -ItemType Directory $fixture | Out-Null
        $env:REPARO_WU_FIXTURE = $fixture
        $harness = @'
function Import-Module { param($Name,$ErrorAction) }
function Test-Path {
    param($LiteralPath,$ErrorAction)
    $scenario = Split-Path $env:REPARO_WU_FIXTURE -Leaf
    if ($scenario -notlike 'force-*') { throw 'Ordinary runs must not probe WSUS.' }
    if ($scenario -eq 'force-unreadable') { throw 'Test access error' }
    $scenario -ne 'force-unmanaged'
}
function Get-ItemProperty {
    param($LiteralPath,$ErrorAction)
    $scenario = Split-Path $env:REPARO_WU_FIXTURE -Leaf
    if ($LiteralPath -like '*\AU') { return @{UseWUServer=[int]($scenario -notin 'force-stale','force-class')} }
    if ($scenario -eq 'force-class') { return @{SetPolicyDrivenUpdateSourceForQualityUpdates=1} }
    @{WUServer='http://wsus.invalid:8530'; DisableDualScan=1; DoNotConnectToWindowsUpdateInternetLocations=[int]($scenario -eq 'force-blocked'); DisableWindowsUpdateAccess=[int]($scenario -eq 'force-access')}
}
function Write-ReparoChildOutput { param($Value) Add-Content (Join-Path $env:REPARO_WU_FIXTURE 'output') $Value }
function Stop-ReparoAtSafeBoundary {
    param($Boundary)
    $case = Split-Path $env:REPARO_WU_FIXTURE -Leaf
    if (($case -in 'skip-after-scan','force-skip' -and $Boundary -eq 'after scan, before download/install') -or
        ($case -eq 'skip-after-download' -and $Boundary -eq 'after download, before installation') -or
        ($case -eq 'partial-skip' -and $Boundary -eq 'between Windows updates' -and $script:installs -eq 1)) {
        Write-ReparoChildOutput "REPARO-STEP-SKIPPED safe boundary: $Boundary"
        exit 130
    }
}
$script:installs = 0
function Get-WindowsUpdate {
    [CmdletBinding()]
    param($UpdateID,[switch]$AcceptAll,[switch]$Download,[switch]$Install,[switch]$IgnoreReboot,[switch]$AutoReboot,[switch]$WindowsUpdate,[string]$Criteria)
    $case = Split-Path $env:REPARO_WU_FIXTURE -Leaf
    $phase = if($Install){'install'}elseif($Download){'download'}else{'scan'}
    "$phase | $UpdateID | ignore=$IgnoreReboot auto=$AutoReboot public=$WindowsUpdate criteria=$Criteria" | Add-Content (Join-Path $env:REPARO_WU_FIXTURE 'calls')
    Write-Verbose "backend phase: $phase"
    if($case -eq 'scan-error'){throw 'synthetic scan failure'}
    if($case -eq 'force-offline'){throw 'Direct connection failed 0x80244022'}
    if($case -eq 'force-warning'){Write-Warning 'Scan unavailable';return}
    if($case -in 'empty','force-empty'){return}
    if($case -in 'batched-array','batched-properties' -and $phase -eq 'scan'){
        $batch=@(1..3|ForEach-Object{[pscustomobject]@{Title="Fixture update $_";KB="KB123456$_";Size='10MB';Result='';HResult=0;Identity=[pscustomobject]@{UpdateID=("11111111-1111-1111-1111-11111111111$_")}}})
        if($case -eq 'batched-array'){Write-Output -NoEnumerate $batch}
        else{[pscustomobject]@{Title=@($batch.Title);KB=@($batch.KB);Size=@($batch.Size);Result=@($batch.Result);HResult=@($batch.HResult);Identity=@($batch.Identity)}}
        return
    }

    $result = if($Install){if($case -eq 'installed-errors'){'InstalledWithErrors'}elseif($case -eq 'install-failed'){'Failed'}elseif($case -eq 'unknown-result'){'Accepted'}else{'Installed'}}elseif($Download){if($case -eq 'accepted-download'){'Accepted'}elseif($case -in 'download-failed','force-download-failed'){'Failed'}else{'Downloaded'}}else{''}
    if($Install){$script:installs++}
    if($case -eq 'mixed-install-results' -and $Install){[pscustomobject]@{Title='Fixture security update (KB1234567)';KB='KB1234567';Size='10MB';Result='Failed';HResult=-1}}
    $identity = if($case -eq 'invalid-identity'){'------------------------------------'}else{'11111111-1111-1111-1111-111111111111'}
    [pscustomobject]@{ Title='Fixture security update (KB1234567)'; KB='KB1234567'; Size='10MB'; Result=$result; HResult=0; Identity=[pscustomobject]@{UpdateID=$identity} }
    if($case -eq 'partial-skip' -and $phase -eq 'scan'){
        [pscustomobject]@{Title='Second fixture'; KB='KB1234568'; Size='20MB';Result='';HResult=0;Identity=[pscustomobject]@{UpdateID='22222222-2222-2222-2222-222222222222'}}
    }
}
'@
        $command = New-ReparoWindowsUpdateCommand -AutoReboot:($case -in 'auto-reboot','force-wsus-auto') -DirectOnWsus:($case -like 'force-*')
        if ($command -match '(?i)(Set-ItemProperty|Remove-ItemProperty|Restart-Service|reg\.exe|SetValue\()') { throw 'Update source changes must be scoped to the cmdlet.' }
        New-Item -ItemType File (Join-Path $fixture 'calls') | Out-Null
        $worker = Join-Path $fixture 'worker.ps1'
        Set-Content $worker ($harness + "`r`n" + $command)
        $savedErrorAction=$ErrorActionPreference
        try {
            $ErrorActionPreference='Continue'
            $text = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $worker 2>&1 | Out-String
            $code = $LASTEXITCODE
        } finally {$ErrorActionPreference=$savedErrorAction}
        $lines = @(Get-Content (Join-Path $fixture 'output'))
        $calls = @(Get-Content (Join-Path $fixture 'calls'))
        $expected = if($case -in 'skip-after-scan','skip-after-download','partial-skip','force-skip'){130}elseif($case -in 'force-offline','force-warning','force-blocked','force-access','force-unreadable','force-download-failed','download-failed','installed-errors','install-failed','mixed-install-results','unknown-result','invalid-identity','scan-error'){1}else{0}
        if($code -ne $expected){throw "$case exit $code expected ${expected}: $text"}
        if($case -in 'skip-after-scan','empty','invalid-identity' -and $calls.Count -ne 1){throw 'Cancellation/empty/invalid-identity scan started later work.'}
        if($case -in 'skip-after-download','download-failed' -and @($calls | Where-Object {$_ -match '^install'}).Count){throw 'Install started after canceled/failed download.'}
        if($case -eq 'partial-skip' -and @($lines | Where-Object {$_ -match '"Outcome":"Updated"'}).Count -ne 1){throw 'Partial success receipt lost.'}
        if($case -eq 'success' -and ($lines -join "`n") -notmatch '\[WU-INSTALL\].*KB1234567.*Installed'){throw 'Typed per-update details missing.'}
        if($case -eq 'auto-reboot' -and $calls[-1] -notmatch 'ignore=False auto=True'){throw 'Explicit AutoReboot was lost.'}
        if($case -eq 'success' -and $calls[-1] -notmatch 'ignore=True auto=False'){throw 'Default reboot suppression was lost.'}
        if(($lines -join "`n") -match 'System.__ComObject'){throw 'COM objects were stringified.'}
        if($case -in 'batched-array','batched-properties'){
            if(($lines -join "`n") -notmatch 'Applicable updates: 3' -or @($lines | Where-Object {$_ -match '^\[WU-FOUND\]'}).Count -ne 3 -or ($lines -join "`n") -match 'System.Object\[\]'){throw 'Batched logical updates collapsed into one record.'}
        }
        if($case -eq 'accepted-download' -and @($calls|Where-Object {$_ -match '^install'}).Count){throw 'Install started without a terminal download receipt.'}

        $script:receipts = @()
        function Add-ReparoSummaryRecord { param($Bucket,$Software,$Version,$Method,$Reason) $script:receipts += [pscustomobject]@{Bucket=$Bucket;Software=$Software;Reason=$Reason} }
        $script:notes = @()
        function Add-ReparoSummaryNote { param($Note) $script:notes += $Note }
        Add-ReparoWindowsUpdateReceipts -Output $lines
        $notes = $script:notes -join ' '
        if ($notes -match 'wsus\.invalid') { throw 'WSUS address leaked' }
        if ($case -in 'force-blocked','force-access','force-unreadable') {
            if ($calls.Count -or $notes -notmatch 'policy') { throw "$case started a scan or lost the policy reason" }
        } elseif ($case -like 'force-*' -and $case -ne 'force-unmanaged') {
            $count = if ($case -in 'force-offline','force-warning','force-empty','force-skip') {1} elseif ($case -eq 'force-download-failed') {2} else {3}
            if ($calls.Count -ne $count -or @($calls -notmatch 'public=True').Count -or $notes -notmatch 'public Windows Update') { throw "$case wrong source or extra attempt $calls $notes" }
            if ($calls[0] -notmatch "^scan .*Type='Software'.*IsAssigned=1.*BrowseOnly=0" -or @($calls | Select-Object -Skip 1 | Where-Object { $_ -notmatch '11111111-1111-1111-1111-111111111111 .*criteria=$' }).Count) { throw "$case unscoped update $calls" }
            if ($case -in 'force-offline','force-warning' -and ($notes -notmatch 'scan failed' -or $notes -match 'No applicable')) { throw "Failed scan reported empty" }
            if ($case -eq 'force-offline' -and $notes -notmatch 'scan failed. HRESULT 0x80244022') {throw 'Scan HRESULT lost'}
            if ($case -eq 'force-empty' -and $notes -notmatch 'No applicable.*public Windows Update') {throw 'Missing empty public result'}
            if ($case -eq 'force-wsus-auto' -and $calls[-1] -notmatch 'ignore=False auto=True') {throw 'Lost explicit reboot'}
            if ($case -eq 'force-wsus' -and $calls[-1] -notmatch 'ignore=True auto=False') {throw 'Unexpected reboot'}
        } elseif (@($calls -match 'public=True|criteria=.+').Count -or $notes -match 'public Windows Update') { throw "Unexpected override for $case" }
        if($case -eq 'accepted-download' -and @($script:receipts|Where-Object Bucket -eq Pending).Count -ne 1){throw 'Accepted-only download lost its unresolved state.'}
        if($case -in 'unknown-result','mixed-install-results' -and @($script:receipts | Where-Object Bucket -eq Failed).Count -ne 1){throw 'Missing/mixed terminal results were called success.'}
    }
    Write-Host 'Direct WSUS override, policy guards, Windows Update phases/details, identity scope, empty/error/failure/unknown outcomes, reboot policy, safe cancellation and partial receipts passed (no live updates).'
}
finally { $env:REPARO_WU_FIXTURE = $oldFixture; Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
