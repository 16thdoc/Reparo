# Execute only release/install decision helpers and a locked generated worker.
# HTTP responses are fixtures; no installer, registry or scheduler is used.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'Reparo.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$sourceHelperBodies = @{}
$helpers = @($ast.FindAll({ param($n)
    $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $n.Name -match 'Reparo.*PowerShell7'
}, $true))
foreach ($node in $helpers) {
    $sourceHelperBodies[$node.Name] = $node.Body.Extent.Text
    Invoke-Expression $node.Extent.Text
}
foreach ($name in @('Get-ReparoPowerShell7Target', 'Get-ReparoPowerShell7MsiAction', 'Get-ReparoPowerShell7WorkerFunctions')) {
    if (-not $sourceHelperBodies.ContainsKey($name)) { throw "Missing PowerShell helper: $name" }
}

$script:latestUri = 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest'
$script:requestUris = New-Object 'System.Collections.Generic.List[string]'
$script:release = $null
$script:caseCount = 0
$script:zipDigest = '0123456789abcdef' * 4

function Invoke-RestMethod {
    [CmdletBinding()]
    param([string]$Uri, [hashtable]$Headers, [int]$TimeoutSec)
    $script:requestUris.Add($Uri)
    if ($Uri -ceq $script:latestUri) { return $script:release }
    throw "Fixture: unexpected HTTP request: $Uri"
}
function Invoke-WebRequest { throw 'Fixture: an installer download was attempted.' }
function Start-Process { throw 'Fixture: an installer process was attempted.' }

function New-FixtureRelease {
    param([string]$Tag = 'v7.7.0', [string[]]$Architectures = @('x64', 'arm64'), [string[]]$Types = @('zip'))
    $version = $Tag.Substring(1)
    [pscustomobject]@{
        tag_name = $Tag
        prerelease = $false
        draft = $false
        assets = @(foreach ($architecture in $Architectures) {
            foreach ($type in $Types) {
                $name = "PowerShell-$version-win-$architecture.$type"
                [pscustomobject]@{
                    name = $name
                    state = 'uploaded'
                    digest = 'sha256:' + $script:zipDigest
                    browser_download_url = "https://github.com/PowerShell/PowerShell/releases/download/$Tag/$name"
                }
            }
        })
    }
}
function Reset-Fixture {
    param([string]$Tag = 'v7.7.0', [string[]]$Types = @('zip'))
    $script:requestUris.Clear()
    $script:release = New-FixtureRelease -Tag $Tag -Types $Types
}
function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}
function Assert-Rejected {
    param([scriptblock]$Action, [string]$Name)
    $failure = $null
    try { & $Action | Out-Null } catch { $failure = $_ }
    if (-not $failure) { throw "$Name was accepted." }
    if ([string]::IsNullOrWhiteSpace($failure.Exception.Message) -or $failure.Exception.Message -like 'Fixture:*') {
        throw "$Name did not produce an application rejection: $failure"
    }
    $script:caseCount++
}
function Assert-Target {
    param([string]$Architecture, [string]$Version, [string]$PackageType)
    $target = Get-ReparoPowerShell7Target -Architecture $Architecture
    Assert-True ($target.Channel -eq 'Stable') 'The updater did not select the stable release channel.'
    Assert-True ($target.Version -is [version] -and $target.Version -eq [version]$Version) 'The target version was not parsed numerically.'
    Assert-True ($target.VersionText -ceq $Version) 'The target version text did not match the selected tag.'
    Assert-True ($target.PackageType -ceq $PackageType) 'The target package type is wrong.'
    Assert-True ($target.AssetName -ceq "PowerShell-$Version-win-$Architecture.$PackageType") 'The target asset architecture or version is wrong.'
    Assert-True ($target.Asset.name -ceq $target.AssetName -and $target.Release.tag_name -ceq "v$Version") 'The returned release and asset are inconsistent.'
    if ($PackageType -eq 'zip') {
        Assert-True ($target.Sha256 -eq $script:zipDigest -and $target.Sha256 -match '^[a-fA-F0-9]{64}$') 'The ZIP target omitted or changed the official SHA256 digest.'
    }
    Assert-True ($script:requestUris.Count -eq 1 -and $script:requestUris[0] -ceq $script:latestUri) 'The resolver must select only the official latest stable release, without an LTS or older-release fallback.'
    $script:caseCount++
}

# Expand the real command expression into a capture stub. This verifies that
# isolated workers receive complete helper definitions, rather than depending
# on functions available only in the parent Reparo process.
$script:capturedWorker = $null
function Invoke-ReparoCommandStep {
    param([string]$Section, [string]$Command, [int]$TimeoutSeconds)
    if ($Section -ne 'PowerShell7') { throw 'Fixture: wrong command section.' }
    $script:capturedWorker = $Command
}
foreach ($binding in @('$powerShell7WorkerFunctions')) {
    $assignment = $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq $binding }, $true)
    if (-not $assignment) { throw "Missing worker binding: $binding" }
    Invoke-Expression $assignment.Extent.Text
}
$workerCalls = @($ast.FindAll({ param($n)
    $n -is [Management.Automation.Language.CommandAst] -and
    $n.GetCommandName() -eq 'Invoke-ReparoCommandStep' -and
    $n.Extent.Text -match "^Invoke-ReparoCommandStep -Section 'PowerShell7' -Command"
}, $true))
Assert-True ($workerCalls.Count -eq 1) 'Could not locate exactly one PowerShell7 worker expression.'
$powerShell7LockLiteral = '@()'
$WingetTimeoutSeconds = 30
Invoke-Expression $workerCalls[0].Extent.Text
$workerTokens = $null; $workerErrors = $null
$workerAst = [Management.Automation.Language.Parser]::ParseInput($script:capturedWorker, [ref]$workerTokens, [ref]$workerErrors)
if ($workerErrors.Count) { throw ($workerErrors | Out-String) }
$parentOnlyHelpers = @('Get-ReparoPowerShell7WorkerFunctions', 'Resolve-ReparoPowerShell7Path', 'Install-ReparoPowerShell7ForWingetRepair')
$expectedWorkerHelpers = @($sourceHelperBodies.Keys | Where-Object { $_ -notin $parentOnlyHelpers } | Sort-Object)
$workerHelperNames = @($workerAst.FindAll({ param($n)
    $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -match 'Reparo.*PowerShell7'
}, $true) | ForEach-Object { $_.Name })
Assert-True ($workerHelperNames.Count -eq $expectedWorkerHelpers.Count) 'The worker did not serialize the complete PowerShell package helper set.'
foreach ($name in $expectedWorkerHelpers) {
    $definitions = @($workerAst.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))
    Assert-True ($definitions.Count -eq 1) "The generated worker omitted or duplicated $name."
    $generatedBody = $definitions[0].Body.Extent.Text
    $originalBody = $sourceHelperBodies[$name]
    Assert-True ($generatedBody.Substring(1, $generatedBody.Length - 2).Trim() -ceq $originalBody.Substring(1, $originalBody.Length - 2).Trim()) "The generated worker changed $name during interpolation."
    # All behavioral cases below now execute the worker's own helper definitions.
    Invoke-Expression $definitions[0].Extent.Text
}
$workerHelperCalls = @($workerAst.FindAll({ param($n)
    $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -match 'Reparo.*PowerShell7'
}, $true) | ForEach-Object { $_.GetCommandName() } | Sort-Object -Unique)
foreach ($name in $workerHelperCalls) {
    Assert-True ($name -in $workerHelperNames) "The generated worker references an unavailable PowerShell helper: $name"
}
$script:caseCount++

# Exercise the full locked worker in a disposable runspace. The mocks also stop
# any accidental network/download/process attempt if the lock ceases to return.
$powerShell7LockLiteral = "@('Microsoft.PowerShell')"
Invoke-Expression $workerCalls[0].Extent.Text
$deniedOperations = @'
function Invoke-RestMethod { throw 'Fixture: a locked package requested metadata.' }
function Invoke-WebRequest { throw 'Fixture: a locked package downloaded an installer.' }
function Start-Process { throw 'Fixture: a locked package launched an installer.' }
'@
$lockedWorker = [powershell]::Create()
try {
    [void]$lockedWorker.AddScript($deniedOperations + "`n" + $script:capturedWorker)
    $null = $lockedWorker.Invoke()
    Assert-True (-not $lockedWorker.HadErrors) ('The locked worker failed: ' + ($lockedWorker.Streams.Error | Out-String))
    $information = $lockedWorker.Streams.Information | Out-String
    Assert-True ($information -match 'Skipping locked PowerShell 7 package') 'The locked worker did not report its preserved package.'
    $script:caseCount++
} finally { $lockedWorker.Dispose() }

# Latest stable must remain latest stable even after MSI packages disappear.
Reset-Fixture
Assert-Target -Architecture x64 -Version '7.7.0' -PackageType zip
Reset-Fixture
Assert-Target -Architecture arm64 -Version '7.7.0' -PackageType zip
Reset-Fixture -Tag 'v7.6.10' -Types @('msi')
Assert-Target -Architecture x64 -Version '7.6.10' -PackageType msi
Reset-Fixture -Tag 'v7.6.10' -Types @('msi')
Assert-Target -Architecture arm64 -Version '7.6.10' -PackageType msi
Reset-Fixture -Tag 'v7.6.10' -Types @('zip', 'msi')
Assert-Target -Architecture x64 -Version '7.6.10' -PackageType msi
Reset-Fixture -Tag 'v7.10.2'
Assert-Target -Architecture x64 -Version '7.10.2' -PackageType zip
Reset-Fixture -Tag 'v7.6.10' -Types @('msi')
$script:release.assets[0].PSObject.Properties.Remove('digest')
Assert-Target -Architecture x64 -Version '7.6.10' -PackageType msi

foreach ($mutation in @('draft', 'prerelease', 'missing-draft', 'missing-prerelease', 'null-prerelease')) {
    Reset-Fixture
    switch ($mutation) {
        draft { $script:release.draft = $true }
        prerelease { $script:release.prerelease = $true }
        missing-draft { $script:release.PSObject.Properties.Remove('draft') }
        missing-prerelease { $script:release.PSObject.Properties.Remove('prerelease') }
        null-prerelease { $script:release.prerelease = $null }
    }
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } "Invalid release $mutation"
}
foreach ($tag in @('v7.7.0-preview.1', 'v7.7.0-rc.1', 'v8.0.0', 'v7.7.0.1', '7.7.0', 'V7.7.0', '')) {
    Reset-Fixture
    $script:release.tag_name = $tag
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Noncanonical stable PowerShell 7 release tag'
}
Reset-Fixture
$script:release = $null
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Empty release response'

foreach ($missingArchitecture in @('x64', 'arm64')) {
    Reset-Fixture
    $otherArchitecture = if ($missingArchitecture -eq 'x64') { 'arm64' } else { 'x64' }
    $script:release = New-FixtureRelease -Architectures @($otherArchitecture)
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture $missingArchitecture } "Missing $missingArchitecture ZIP"
}
Reset-Fixture
$script:release.assets = @()
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Missing release packages'
Reset-Fixture
$script:release.assets = @([pscustomobject]@{ name = 'PowerShell-7.7.0.msixbundle'; browser_download_url = 'https://github.com/PowerShell/PowerShell/releases/download/v7.7.0/PowerShell-7.7.0.msixbundle' })
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'MSIX-only release for machine installation'
Reset-Fixture
$duplicate = $script:release.assets[0]
$script:release.assets = @($duplicate, $duplicate)
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Ambiguous duplicate ZIP assets'
Reset-Fixture
$script:release.assets[0].name = 'powershell-7.7.0-win-x64.zip'
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Noncanonical ZIP asset name'

foreach ($url in @(
    'http://github.com/PowerShell/PowerShell/releases/download/v7.7.0/PowerShell-7.7.0-win-x64.zip',
    'https://example.invalid/PowerShell-7.7.0-win-x64.zip',
    'https://github.com/other/PowerShell/releases/download/v7.7.0/PowerShell-7.7.0-win-x64.zip',
    'https://github.com/PowerShell/PowerShell/releases/download/v7.6.10/PowerShell-7.6.10-win-x64.zip'
)) {
    Reset-Fixture
    $script:release.assets[0].browser_download_url = $url
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Unexpected ZIP download URL'
}
foreach ($digest in @($null, '', ('sha1:' + ('a' * 40)), 'sha256:abcd', ('sha256:' + ('g' * 64)), ('sha256:' + $script:zipDigest + ' extra'))) {
    Reset-Fixture
    $script:release.assets[0].digest = $digest
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'Missing or malformed ZIP SHA256 digest'
}
Reset-Fixture
$script:release.assets[0].PSObject.Properties.Remove('digest')
Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } 'ZIP asset without an official digest'

# An invalid available MSI must fail closed, not be concealed by a ZIP fallback.
foreach ($mutation in @('url', 'duplicate')) {
    Reset-Fixture -Tag 'v7.6.10' -Types @('msi', 'zip')
    if ($mutation -eq 'url') {
        $script:release.assets[0].browser_download_url = 'https://example.invalid/PowerShell-7.6.10-win-x64.msi'
    } else {
        $script:release.assets = @($script:release.assets[0], $script:release.assets[0], $script:release.assets[1])
    }
    Assert-Rejected { Get-ReparoPowerShell7Target -Architecture x64 } "Invalid MSI $mutation with ZIP available"
    Assert-True ($script:requestUris.Count -eq 1) 'The resolver attempted an older-release fallback.'
}

# Use actual version comparisons, including Windows Installer's four-part form.
foreach ($case in @(
    @{ Name = 'absent'; Present = $false; Current = $null; Registered = @(); Expected = 'Install' },
    @{ Name = 'older'; Present = $true; Current = '7.6.9'; Registered = @('7.6.9'); Expected = 'Install' },
    @{ Name = 'older inconsistent installation'; Present = $true; Current = '7.6.9'; Registered = @('7.6.8'); Expected = 'Install' },
    @{ Name = 'current'; Present = $true; Current = '7.6.10'; Registered = @('7.6.10'); Expected = 'Current' },
    @{ Name = 'four-part MSI'; Present = $true; Current = '7.6.10'; Registered = @('7.6.10.0'); Expected = 'Current' },
    @{ Name = 'four-part executable'; Present = $true; Current = '7.6.10.0'; Registered = @('7.6.10'); Expected = 'Current' },
    @{ Name = 'four-part MSI without executable'; Present = $false; Current = $null; Registered = @('7.6.10.0'); Expected = 'Install' },
    @{ Name = 'four-part MSI with older executable'; Present = $true; Current = '7.6.9'; Registered = @('7.6.10.0'); Expected = 'Install' },
    @{ Name = 'registration missing'; Present = $true; Current = '7.6.10'; Registered = @(); Expected = 'Install' },
    @{ Name = 'current executable with older registration'; Present = $true; Current = '7.6.10'; Registered = @('7.6.9'); Expected = 'Install' },
    @{ Name = 'executable missing'; Present = $false; Current = $null; Registered = @('7.6.10'); Expected = 'Install' },
    @{ Name = 'newer verified MSI'; Present = $true; Current = '7.7.0'; Registered = @('7.6.9', '7.7.0'); Expected = 'Current' }
)) {
    $current = if ($null -ne $case.Current) { [version]$case.Current } else { $null }
    $action = Get-ReparoPowerShell7MsiAction -TargetVersion ([version]'7.6.10') -CurrentVersion $current -RegisteredVersions ([version[]]$case.Registered) -ExecutablePresent $case.Present
    Assert-True ($action -eq $case.Expected) ("Wrong action for {0}: {1}" -f $case.Name, $action)
    $script:caseCount++
}
foreach ($case in @(
    @{ Name = 'newer executable without MSI registration'; Present = $true; Current = '7.7.0'; Registered = @() },
    @{ Name = 'current executable with newer MSI'; Present = $true; Current = '7.6.10'; Registered = @('7.6.11') },
    @{ Name = 'matching older pair conceals newer registration'; Present = $true; Current = '7.6.10'; Registered = @('7.6.10', '7.6.11') },
    @{ Name = 'newer executable with current MSI'; Present = $true; Current = '7.7.0'; Registered = @('7.6.10.0') },
    @{ Name = 'mismatched newer versions'; Present = $true; Current = '7.6.11'; Registered = @('7.6.12') },
    @{ Name = 'higher MSI revision without executable'; Present = $false; Current = $null; Registered = @('7.6.10.1') },
    @{ Name = 'higher executable revision without MSI'; Present = $true; Current = '7.6.10.1'; Registered = @() },
    @{ Name = 'newer MSI with older executable'; Present = $true; Current = '7.6.9'; Registered = @('7.7.0') },
    @{ Name = 'newer MSI without executable'; Present = $false; Current = $null; Registered = @('7.7.0') },
    @{ Name = 'unparseable existing executable'; Present = $true; Current = $null; Registered = @('7.6.10') }
)) {
    $current = if ($null -ne $case.Current) { [version]$case.Current } else { $null }
    Assert-Rejected { Get-ReparoPowerShell7MsiAction -TargetVersion ([version]'7.6.10') -CurrentVersion $current -RegisteredVersions ([version[]]$case.Registered) -ExecutablePresent $case.Present } $case.Name
}

Write-Host "PowerShell stable release and no-downgrade regression passed: $script:caseCount cases; HTTP mocked, no installation attempted." -ForegroundColor Green
