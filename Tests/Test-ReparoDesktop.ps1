# Isolated dispatch and presentation checks. Never call a live package manager.
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Reparo.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$errors)
if ($errors) { throw ($errors | Out-String) }
foreach ($name in 'Get-ReparoRunReport','Select-ReparoTargetUpdates','Test-ReparoSectionSelected',
                  'New-ReparoWingetUpgradeQueueCommand','Get-ReparoShortcutOption','ConvertTo-ReparoPowerShellLiteral','ConvertFrom-ReparoWingetTable',
                  'Get-ReparoWingetNonElevatedSessionReason','Get-ReparoUserInstaller','Get-ReparoUserInstallerFlags',
                  'Select-ReparoUserUpdates','Get-ReparoWingetWorkerFailureReason','Invoke-ReparoCommandStep') {
    $def = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
    if (-not $def) { throw "Missing $name" }
    . ([scriptblock]::Create($def.Extent.Text))
}
function Assert-PreviewCheck($Pass, $Label) {
    if (-not $Pass) { throw "FAILED $Label" }
    Write-Output "PASS $Label"
}
function Write-ReparoDebug { }
function Get-ReparoProtectedPackageExclusion { param($Id,$Software) if ($Id -eq 'Hold.App') { @{ Reason='Excluded' } } }
$script:skipped = @()
function Add-ReparoSummaryRecord { param($Bucket,$Software,$Version,$Method,$PackageId,$Reason) $script:skipped += $PackageId }
$rows = @(ConvertFrom-ReparoWingetTable -Output @('My Tool  My.Tool  1.0  2.0 winget','Other App  Vendor.Other  1.2  1.3 winget','Hold App  Hold.App  1.0  2.0 winget') -Method winget)
$store = @(ConvertFrom-ReparoWingetTable -Output @('Store App  9N0DX20HK701  1.0  2.0 msstore') -Method 'winget/msstore')
Assert-PreviewCheck ($rows.Count -eq 3 -and $store[0].Id -eq '9N0DX20HK701') 'parse both sources'
$targets = @('winget:My.Tool','winget:Absent.App','winget:Hold.App','msstore:9N0DX20HK701')
$selected = @(Select-ReparoTargetUpdates -Source winget -Rows $rows -Targets $targets)
Assert-PreviewCheck ($selected.Count -eq 1 -and $selected[0].Id -eq 'My.Tool' -and $skipped.Count -eq 2) 'exact source-qualified targets only'
Assert-PreviewCheck (@(Select-ReparoTargetUpdates -Source winget -Rows ($rows+$rows) -Targets $targets).Count -eq 0) 'ambiguous matches fail closed'
Assert-PreviewCheck (@(Select-ReparoTargetUpdates -Source winget -Rows $rows -Targets $targets -ExcludedIds 'My.Tool').Count -eq 0) 'version locks preserved'
$extra = @(ConvertFrom-ReparoWingetTable -Method winget -Output @('Test  My.Tool  1  2','2 upgrades available.','Tool  Example.Tool  < 150.1 150.1'))
$bulk = @(Select-ReparoTargetUpdates -Source winget -Rows $extra -Targets @())
$single = @(Select-ReparoTargetUpdates -Source winget -Rows $extra -Targets @('winget:Example.Tool'))
Assert-PreviewCheck ($bulk.Count -eq 1 -and $bulk[0].Id -eq 'My.Tool' -and $skipped[-1] -eq 'Example.Tool') 'bulk update excludes explicit-only entries'
Assert-PreviewCheck ($single.Count -eq 1 -and $single[0].CurrentVersion -eq '< 150.1' -and $single[0].Version -eq '150.1' -and $single[0].Source -eq 'winget') 'comparison versions keep their actual source'
$Include = @('Winget')
$Force = $true
Assert-PreviewCheck ((Test-ReparoSectionSelected Winget) -and -not (Test-ReparoSectionSelected WindowsUpdate) -and -not (Test-ReparoSectionSelected Steam) -and -not (Test-ReparoSectionSelected WslApt)) 'Force keeps selection'
$normalization = $ast.Find({ param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$App' -and $n.Extent.Text.Contains('$windowsForceSections') },$true)
$App = 'msstore:9N0DX20HK701'
$script:ReparoTargets = @($App)
. ([scriptblock]::Create($normalization.Extent.Text))
Assert-PreviewCheck (($Include -join ',') -eq 'Winget(msstore)') 'Force only includes requested Store source'
$App = ''
$ThirdParty = $true
. ([scriptblock]::Create($normalization.Extent.Text))
Assert-PreviewCheck (($Include -join ',') -eq 'Winget,Winget(msstore),Choco,Scoop') 'third-party group stays inside app managers'
foreach ($Force in $false,$true) {
    $command = New-ReparoWingetUpgradeQueueCommand -Section Winget -PendingUpdates $selected
    Assert-PreviewCheck ($command -match 'My.Tool' -and $command -notmatch '--all|Vendor.Other|Hold.App' -and ($command -match '--force') -eq $Force) "no expansion or implied force ($Force)"
}
$records = [pscustomobject]@{
    command = @{backend='Winget:Example.Tool';package='Winget:Example.Tool';phase='command';outcome='failed';reason='command error'}
    pkg = @{backend='winget';package='Example';package_id='Example.Tool';phase='package';outcome='failed';reason='needs publisher updater'}
    ok = @{backend='pip';package='Example';phase='package';outcome='command-success'}
    skip = @{backend='scoop';package='Agent';phase='package';outcome='blocked';reason='instances still running'}
    dep1 = @{backend='WslApt:Ubuntu';package='liba';phase='package';outcome='changed';delta=@{effect='version-change'}}
    dep2 = @{backend='WslApt:Ubuntu';package='libb';phase='package';outcome='changed';delta=@{effect='version-change'}}
    dep3 = @{backend='WslApt:Kali';package='libc';phase='package';outcome='changed';delta=@{effect='version-change'}}
}
$report = @(Get-ReparoRunReport -View @{records=$records;consequences=@{os_reboot='pre-existing'}})
Assert-PreviewCheck ($report -match 'Ubuntu  -  2 dependency' -and $report -match 'Kali  -  1 dependency') 'group observed changes by distro'
Assert-PreviewCheck ($report -match 'Example \[winget\].*publisher' -and $report -match 'Example \[pip\].*reported' -and -not ($report -match 'command error')) 'one final outcome per source and package'
Assert-PreviewCheck ($report -match 'Agent.*still running' -and $report -match 'Pending reboot.*Yes' -and $report -match 'Save work and close') 'actionable skipped and restart information'
Assert-PreviewCheck (Get-ReparoWingetNonElevatedSessionReason -Output 'This operation is not permitted from an administrator context on packages installed within the user scope.') 'user-scope rejection recognized'
# No live installer, task, UAC or package manager in these tests.
& {
    $saved=$script:ReparoDesktopPreview
    $script:ReparoDesktopPreview=$true
    $preview=$false
    $counter=@{count=0}
    function Invoke-ReparoPackageProbe($Arguments) {
        $counter.count++
        if ($Arguments -ne "show --id $($row.Id) --exact --source winget") { throw 'Unexpected probe' }
        return $mock
    }
    try {
        foreach($item in @(
            @('Mozilla.Firefox','nullsoft','/DesktopShortcut=false'),
            @('Mozilla.Firefox.ESR','msi','DESKTOP_SHORTCUT=false'),
            @('Microsoft.VisualStudioCode','inno','/MERGETASKS=!desktopicon'),
            @('Microsoft.VisualStudioCode.Insiders','inno','/MERGETASKS=!desktopicon'),
            @('Zoom.Zoom','msi','zNoDesktopShortCut=True'))) {
            $row=[pscustomobject]@{Id=$item[0];Software='Test'}
            $mock='  Installer Type: '+$item[1]
            foreach($Force in $false,$true) {
                $cmd=New-ReparoWingetUpgradeQueueCommand Winget -PendingUpdates @($row)
                Assert-PreviewCheck ($cmd.Contains("--custom '$($item[2])'") -and $cmd.Contains('--silent') -and
                    $cmd.Contains('--force') -eq $Force -and $cmd -notmatch '--override|Remove-Item') "preserve defaults and suppress $($row.Id) shortcut, force=$Force"
            }
        }
        foreach($mock in @('  Installer Type: inno',"  Installer Type: msi`n  Installer Type: exe",'')) {
            $cmd=New-ReparoWingetUpgradeQueueCommand Winget -PendingUpdates @($row)
            Assert-PreviewCheck ($cmd -notmatch '--custom') 'unknown or ambiguous installer uses original flags'
        }
        $was=$counter.count
        $mock='  Installer Type: msi'
        $null=New-ReparoWingetUpgradeQueueCommand 'Winget(msstore)' -PendingUpdates @($row)
        $null=New-ReparoWingetUpgradeQueueCommand Winget -ExcludedIds $row.Id -PendingUpdates @($row)
        $null=New-ReparoWingetUpgradeQueueCommand Winget -PendingUpdates @([pscustomobject]@{Id='Zoom.Zoom.Other';Software='Zoom'})
        $preview=$true
        $null=New-ReparoWingetUpgradeQueueCommand Winget -PendingUpdates @($row)
        $preview=$false
        $row|Add-Member -MemberType NoteProperty -Name UserInstaller -Value 'msix'
        $cmd=New-ReparoWingetUpgradeQueueCommand Winget -PendingUpdates @($row)
        Assert-PreviewCheck ($counter.count -eq $was -and $cmd -notmatch '--custom' -and $cmd.Contains('--scope user')) 'no cross-package, Store, locked, preview or user installer overrides'
    } finally { $script:ReparoDesktopPreview=$saved }
}
function Invoke-ReparoUserPackageProbe {
    param($Arguments)
    if ($Arguments -like 'list *') { return $script:inventory }
    if ($Arguments -like 'show *') { return $script:manifest }
    throw 'Unexpected mutating command in preflight'
}
$inventory='My Tool  My.Tool  1.0  2.0 winget'
$manifest='  Installer Type: exe'
$blockedRows=@(Select-ReparoUserUpdates -Rows $rows -Source winget)
Assert-PreviewCheck ($blockedRows.Count -eq 1 -and $blockedRows[0].Id -eq 'Hold.App' -and
    $skipped -contains 'My.Tool' -and $skipped -contains 'Vendor.Other') 'skip Win32 and missing user matches before Force, preserve protected reasons'
$manifest='  Installer Type: msix'
$approved=@(Select-ReparoUserUpdates -Rows $rows -Source winget)
$command=New-ReparoWingetUpgradeQueueCommand -Section Winget -PendingUpdates $approved
Assert-PreviewCheck ($command.Contains('--scope user --installer-type msix --skip-dependencies --authentication-mode silent') -and
    $command.Contains('--disable-interactivity --silent') -and !$command.Contains('Vendor.Other')) 'only verified user upgrades reach the queue with constrained installer flags'
$manifest='  Installer Type: portable (zip)'
$check=$null
Assert-PreviewCheck (!(Get-ReparoUserInstaller My.Tool winget -Check ([ref]$check)) -and $check -like 'Portable ZIP*') 'portable archive is explained without relaxing the unattended installer guard'
$manifest+=[Environment]::NewLine+'  Installer Type: portable'
Assert-PreviewCheck (!(Get-ReparoUserInstaller My.Tool winget -Check ([ref]$check)) -and $check -like 'User manifest*') 'ambiguous archive and portable installer stays blocked'
$manifest='  Installer Type: portable'
Assert-PreviewCheck ((Get-ReparoUserInstaller My.Tool winget) -eq 'portable') 'plain portable retains existing eligibility'
$inventory=$inventory+[Environment]::NewLine+$inventory
Assert-PreviewCheck (!(Get-ReparoUserInstaller My.Tool winget -Check ([ref]$check)) -and $check -like 'User inventory*') 'inventory mismatch distinguished from installer metadata'
Assert-PreviewCheck (!(Get-ReparoUserInstaller My.Tool winget)) 'ambiguous scope does not grant permission'
$inventory='Store App  9N0DX20HK701  1.0  2.0 msstore'
$manifest='  Installer Type: msstore'
Assert-PreviewCheck ((Get-ReparoUserInstaller 9N0DX20HK701 msstore) -eq 'msstore') 'verified Store user package'
$manifest=$manifest+[Environment]::NewLine+'  Installer Type: exe'
Assert-PreviewCheck (!(Get-ReparoUserInstaller 9N0DX20HK701 msstore)) 'conflicting manifest fails closed'
$manifest=$null
Assert-PreviewCheck (!(Get-ReparoUserInstaller 9N0DX20HK701 msstore)) 'unavailable user manifest fails closed'
$failure=[pscustomobject]@{SkippedBeforeLaunch=$true;ExitCode=$null;Output=@('No verified prompt-free user installer.')}
Assert-PreviewCheck ((Get-ReparoWingetWorkerFailureReason $failure) -like '*prompt-free*') 'blocked fallback keeps skip reason without manufacturing an exit'
function Write-Skip { }
$script:ReparoUserRun=$true
foreach($lane in 'PowerShell7','Choco','7Zip','Wsl','Scoop') {
    $Include=@($lane)
    $was=$skipped.Count
    Invoke-ReparoCommandStep -Section $lane -Command 'throw "No worker should launch"'
    Assert-PreviewCheck ($skipped.Count -eq ($was+1)) "standard account skips $lane before execution"
}
$script:ReparoUserRun=$false
$Include=@()
# Stop at the argument boundary even if a future regression accepts bad input.
$prefix = $ast.Extent.Text.Split([string[]]@('# Restrict the target first.'),[StringSplitOptions]::None)
if ($prefix.Count -ne 2) { throw 'Argument guard not found.' }
$end = $prefix[1].IndexOf('if ($SignOut) {')
if ($end -le 0) { throw 'Unexpected argument guard boundary.' }
$guard = [scriptblock]::Create($prefix[0]+'#'+$prefix[1].Substring(0,$end))
foreach ($bad in @(@{App='winget:*'},@{App='winget:A';Update=$true},@{ThirdParty=$true;WindowsUpdate=$true},@{Tray='Status';Force=$true})) {
    $failed=$false
    try { & $guard @bad } catch { $failed=$_.Exception.Message -match 'Use a comma|Scoped updates|separately' }
    Assert-PreviewCheck $failed 'reject mixed or malformed scope before any action'
}

# Exercise the actual preference, targeted and summary code with no package commands.
& {
    foreach ($name in 'Add-ReparoSummaryRecord','Add-ReparoLegacyOutcome','Select-ReparoDesktopRows','Get-ReparoProtectedPackageExclusion') {
        $node = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
        . ([scriptblock]::Create($node.Extent.Text))
    }
    function Add-ReparoOutcome {param($Backend,$Package,$Identity,$Outcome,$Reason) $script:outcomes+=$Outcome}
    $script:ReparoSummary=@{Skipped=New-Object 'System.Collections.Generic.List[object]'}
    $script:ReparoDesktopSkipped=@()
    $script:ReparoConsumedRules=@()
    $script:ReparoTargets=@()
    $script:ReparoLockedSelections=@()
    $script:outcomes=@()
    $Preview=$false
    $appRow=[pscustomobject]@{Id='Example.App';Software='Example';Source='winget';Method='winget';CurrentVersion='1';Version='2'}
    foreach($mode in 'Always','Once','Version','Lock'){
        $rule=[pscustomobject]@{Key='winget:Example.App';Mode=$mode;Version='2'}
        $selected=@(Select-ReparoDesktopRows -Source winget -Rules @($rule) -Rows @($appRow))
        Assert-PreviewCheck (!$selected.Count -and $script:ReparoSummary.Skipped[-1].Excluded -and $script:outcomes[-1] -eq 'skipped') "Neutral $mode exclusion"
    }
    $hytale=[pscustomobject]@{Id='HypixelStudios.Hytale';Software='Hytale Launcher';Source='winget'}
    $null=Select-ReparoTargetUpdates -Source winget -Rows @($hytale,$appRow) -Targets @('winget:HypixelStudios.Hytale','winget:Missing.App','winget:Example.App') -ExcludedIds @('Example.App')
    $records=$script:ReparoSummary.Skipped
    Assert-PreviewCheck ($records.Count -eq 7 -and $records[4].Excluded -and !$records[5].Excluded -and $records[6].Excluded) 'Targeted protected and locked apps do not mask a missing offer'
    Add-ReparoSummaryRecord -Bucket Skipped -Software Held -Method winget -Reason 'Reparo version lock configured' -Excluded
    Add-ReparoSummaryRecord -Bucket Skipped -Software Protected -Method winget -Reason 'protected from Reparo-managed updates' -Excluded
    Add-ReparoSummaryRecord -Bucket Skipped -Software Busy -Method winget -Reason 'installed files are in use or access was denied'
    Assert-PreviewCheck (($script:outcomes[-3..-1] -join ',') -eq 'skipped,skipped,blocked' -and !$records[-1].Excluded) 'Real blockers survive alongside exclusions'
    $saved=($records|ConvertTo-Json -Depth 4|ConvertFrom-Json)
    Assert-PreviewCheck ($saved[6].Excluded -eq $true -and $saved[6].Reason -eq 'Version locked.' -and $saved[-1].Excluded -eq $false) 'Skip disposition survives the desktop report'
}

& "$PSScriptRoot\Test-ReparoInteractiveUpdates.ps1"
