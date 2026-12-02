# Exercise real resolver decisions with mocked records, versions and discovery.
# No executable, registry, PATH or installation state on the machine is changed.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'Reparo.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in @('Resolve-ReparoPowerShell7Path', 'Resolve-ReparoShell')) {
    $node = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    if (-not $node) { throw "Missing resolver: $name" }
    Invoke-Expression $node.Extent.Text
}

$previousProgramFiles = $env:ProgramFiles
$previousProgramW6432 = $env:ProgramW6432
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('reparo-resolver-' + [guid]::NewGuid().ToString('N'))
$script:nativeProgramFiles = Join-Path $fixtureRoot 'native-program-files'
$script:otherProgramFiles = Join-Path $fixtureRoot 'other-program-files'
$script:managedPath = Join-Path $script:nativeProgramFiles 'PowerShell\Reparo\7.7.0-x64\pwsh.exe'
$script:legacyPath = Join-Path $script:nativeProgramFiles 'PowerShell\7\pwsh.exe'
$script:discoveredPath = Join-Path $fixtureRoot 'path-discovery\pwsh.exe'
$script:messages = New-Object 'System.Collections.Generic.List[string]'
$script:versionReads = New-Object 'System.Collections.Generic.List[string]'
$script:probeNames = New-Object 'System.Collections.Generic.List[string]'
$script:fixture = @{}
$script:caseCount = 0
$script:ReparoIsWindows = $true
$script:LASTEXITCODE = 0

function Get-ReparoManagedPowerShell7Path {
    if ($script:fixture.InvalidManaged) { throw 'Fixture managed activation record is invalid.' }
    return $script:fixture.Managed
}
function Get-ReparoPowerShell7ProductVersion {
    param([string]$Path)
    $script:versionReads.Add($Path)
    if ($Path -eq $script:legacyPath) {
        if ($null -eq $script:fixture.LegacyVersion) { throw 'Fixture legacy product version is unreadable.' }
        return $script:fixture.LegacyVersion
    }
    if ($Path -eq $script:managedPath) { return $script:fixture.ManagedVersion }
    throw "Fixture: unexpected version lookup: $Path"
}
function Test-Path {
    [CmdletBinding()]
    param([Alias('Path')][string]$LiteralPath, [string]$PathType)
    if ($LiteralPath -eq $script:legacyPath) { return $script:fixture.LegacyExists }
    if ($LiteralPath -eq $script:managedPath) { return $null -ne $script:fixture.Managed }
    return $false
}
function Get-Command {
    [CmdletBinding()]
    param([string]$Name, $CommandType)
    if ($Name -eq 'pwsh' -and $script:fixture.Discovered) {
        return [pscustomobject]@{ Source = $script:fixture.Discovered }
    }
    return $null
}
function Write-ReparoLog {
    param([string]$Message)
    $script:messages.Add($Message)
}
function Write-ReparoDebug { param([string]$Message) }
function Resolve-ReparoCommand {
    param([string]$Name)
    if ($Name -eq 'powershell') { return [pscustomobject]@{ Source = 'Invoke-FixtureInboxPowerShell' } }
    if ($Name -eq 'pwsh') { return [pscustomobject]@{ Source = 'Invoke-FixturePathPowerShell' } }
    throw "Fixture: unexpected shell discovery: $Name"
}
function Invoke-FixtureInboxPowerShell {
    param([switch]$NoProfile, [string]$ExecutionPolicy, [string]$Command)
    $script:probeNames.Add('inbox')
    $script:LASTEXITCODE = 0
    '5.1.22621.0'
}
function Invoke-FixturePathPowerShell {
    param([switch]$NoProfile, [string]$ExecutionPolicy, [string]$Command)
    $script:probeNames.Add('path')
    throw 'Fixture: PATH fallback was probed before the healthy inbox host.'
}
function Reset-Fixture {
    $script:messages.Clear()
    $script:versionReads.Clear()
    $script:probeNames.Clear()
    $script:fixture = @{
        Managed = $script:managedPath
        InvalidManaged = $false
        ManagedVersion = [version]'7.7.0'
        LegacyExists = $true
        LegacyVersion = [version]'7.6.10'
        Discovered = $script:discoveredPath
    }
}
function Assert-Path {
    param([AllowNull()][string]$Expected, [string]$Name)
    $actual = Resolve-ReparoPowerShell7Path
    if ($actual -ne $Expected -and -not ([string]::IsNullOrEmpty($actual) -and [string]::IsNullOrEmpty($Expected))) {
        throw ("Resolver {0}: expected '{1}', got '{2}'." -f $Name, $Expected, $actual)
    }
    $script:caseCount++
}

try {
    # Process-only fixture values; no persistent environment APIs are called.
    $env:ProgramFiles = $script:otherProgramFiles
    $env:ProgramW6432 = $script:nativeProgramFiles
    Reset-Fixture
    Assert-Path $script:managedPath 'managed 7.7 beats legacy MSI 7.6'
    Reset-Fixture
    $script:fixture.LegacyVersion = [version]'7.8.0'
    Assert-Path $script:legacyPath 'newer legacy MSI is preserved'
    Reset-Fixture
    $script:fixture.LegacyVersion = [version]'7.7.0'
    Assert-Path $script:managedPath 'equal versions retain the active managed path'
    Reset-Fixture
    $script:fixture.LegacyExists = $false
    Assert-Path $script:managedPath 'managed installation without legacy MSI'
    Reset-Fixture
    $script:fixture.LegacyVersion = $null
    Assert-Path $script:managedPath 'unreadable legacy version retains verified managed path'
    if (($script:messages | Out-String) -notmatch '\[WARN\]') { throw 'Unknown legacy version was not reported as a warning.' }

    Reset-Fixture
    $script:fixture.Managed = $null
    Assert-Path $script:legacyPath 'legacy MSI fallback without a managed record'
    if ($script:versionReads.Count) { throw 'Legacy-only fallback unexpectedly required a version comparison.' }
    Reset-Fixture
    $script:fixture.Managed = $null
    $script:fixture.LegacyExists = $false
    Assert-Path $script:discoveredPath 'PATH fallback without either machine installation'
    Reset-Fixture
    $script:fixture.Managed = $null
    $script:fixture.LegacyExists = $false
    $script:fixture.Discovered = $null
    Assert-Path $null 'no PowerShell 7 installation'

    Reset-Fixture
    $script:fixture.InvalidManaged = $true
    $failure = $null
    try { Resolve-ReparoPowerShell7Path | Out-Null } catch { $failure = $_ }
    if (-not $failure -or $failure.Exception.Message -notmatch 'activation record is invalid') {
        throw 'An invalid managed activation record did not fail closed.'
    }
    $script:caseCount++

    # Resolver additions must not redirect maintenance away from inbox 5.1 or
    # make a corrupt managed record prevent that independent host from running.
    foreach ($invalidManaged in @($false, $true)) {
        Reset-Fixture
        $script:fixture.InvalidManaged = $invalidManaged
        $selected = Resolve-ReparoShell
        if ($selected -ne 'Invoke-FixtureInboxPowerShell' -or $script:probeNames.Count -ne 1 -or $script:probeNames[0] -ne 'inbox') {
            throw 'The healthy inbox Windows PowerShell host was not selected first.'
        }
        $script:caseCount++
    }

    Reset-Fixture
    $env:ProgramW6432 = $null
    $script:legacyPath = Join-Path $script:otherProgramFiles 'PowerShell\7\pwsh.exe'
    $script:fixture.Managed = $null
    Assert-Path $script:legacyPath 'ProgramFiles fallback without ProgramW6432'

    Write-Host "PowerShell resolver regression passed: $script:caseCount cases; records, versions, discovery and shell probes mocked." -ForegroundColor Green
} finally {
    $env:ProgramFiles = $previousProgramFiles
    $env:ProgramW6432 = $previousProgramW6432
}
