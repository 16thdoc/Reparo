# Isolated dispatch and presentation checks. Never call a live package manager.
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Reparo.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$errors)
if ($errors) { throw ($errors | Out-String) }
foreach ($name in 'Get-ReparoRunReport','Select-ReparoTargetUpdates','Test-ReparoSectionSelected',
                  'New-ReparoWingetUpgradeQueueCommand','ConvertTo-ReparoPowerShellLiteral','ConvertFrom-ReparoWingetTable',
                  'Get-ReparoWingetNonElevatedSessionReason') {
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
