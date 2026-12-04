# Exercise production ZIP helpers with real temporary archives and activation
# records. Network, executable/signature probes, protected ACLs and machine PATH
# are mocked so the fixture cannot install packages or change host integration.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'Reparo.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in @(
    'Get-ReparoPowerShell7ManagedRoot',
    'Install-ReparoPowerShell7ManagedRoot',
    'Test-ReparoPowerShell7SafePath',
    'Test-ReparoPowerShell7ManagedRootAccess',
    'Get-ReparoPowerShell7Record',
    'Get-ReparoPowerShell7ProductVersion',
    'Get-ReparoPowerShell7ProbeVersion',
    'Test-ReparoPowerShell7RuntimeTree',
    'Get-ReparoManagedPowerShell7Path',
    'Get-ReparoPowerShell7MachinePath',
    'Set-ReparoPowerShell7MachinePath',
    'Test-ReparoPowerShell7RecordBytes',
    'Set-ReparoPowerShell7Record',
    'Install-ReparoPowerShell7Archive',
    'Test-ReparoPowerShell7ZipExecutable',
    'Install-ReparoPowerShell7Zip'
)) {
    $node = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    if (-not $node) { throw "Missing PowerShell ZIP helper: $name" }
    Invoke-Expression $node.Extent.Text
}

function Assert-True { param([bool]$Condition,[string]$Message) if (-not $Condition) { throw $Message } }
function Assert-Rejected {
    param([scriptblock]$Action,[string]$Name)
    $rejected = $false
    try { & $Action | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw "Accepted unsafe/failing case: $Name" }
    $script:checks++
}
function New-ZipFixture {
    param([string]$Version,[string[]]$ExtraEntries=@())
    $archive = Join-Path $script:fixture ('package-' + [guid]::NewGuid().ToString('N') + '.zip')
    $zip = [IO.Compression.ZipFile]::Open($archive,[IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($entryName in (@('pwsh.exe','Modules/fixture.dll') + $ExtraEntries)) {
            $entry = $zip.CreateEntry($entryName)
            $writer = New-Object IO.StreamWriter($entry.Open())
            try { $writer.Write($Version) } finally { $writer.Dispose() }
        }
    } finally { $zip.Dispose() }
    $script:archive = $archive
    return [pscustomobject]@{
        PackageType='zip'; Version=[version]$Version; VersionText=$Version
        AssetName="PowerShell-$Version-win-x64.zip"
        Asset=[pscustomobject]@{browser_download_url="https://github.com/PowerShell/PowerShell/releases/download/v$Version/PowerShell-$Version-win-x64.zip"}
        Sha256=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    }
}

# Only host-specific/network boundaries are mocked. Extraction, ownership records,
# immutable directories, atomic record replacement and path validation are real.
function Invoke-WebRequest {
    param($Uri,$OutFile,[switch]$UseBasicParsing,$ErrorAction)
    $script:downloads++
    [IO.File]::Copy($script:archive,$OutFile)
}
function Get-AuthenticodeSignature {
    param($FilePath,$ErrorAction)
    [pscustomobject]@{Status=$script:signatureStatus; SignerCertificate=[pscustomobject]@{Subject=$script:signer}}
}
function Get-ReparoPowerShell7ProductVersion {
    param([string]$Path)
    if ($script:productOverride) { return [version]$script:productOverride }
    return [version]([IO.File]::ReadAllText($Path))
}
function Get-ReparoPowerShell7ProbeVersion {
    param([string]$Path)
    if ($script:probeOverride) { return [version]$script:probeOverride }
    return [version]([IO.File]::ReadAllText($Path))
}
function Get-ReparoPowerShell7MachinePath {
    $script:pathReads++
    if ($script:concurrentPathAtRead -and $script:pathReads -eq $script:concurrentPathAtRead) { $script:machinePath+=';C:\Concurrent'; $script:concurrentPathAtRead=0 }
    return $script:machinePath
}
$script:realTestManagedRootAccess = (Get-Command Test-ReparoPowerShell7ManagedRootAccess).ScriptBlock
function Test-ReparoPowerShell7ManagedRootAccess { param([string]$Path) }
$script:realInstallManagedRoot = ${function:Install-ReparoPowerShell7ManagedRoot}
function Install-ReparoPowerShell7ManagedRoot {
    param([string]$ManagedRoot)
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        # ACL creation is a mocked host boundary. Precreate only this fixture's
        # owned temporary directory, then exercise the real existing-root checks.
        # The protected Windows fresh-root DACL is not validated by this suite.
        $resolved = Get-ReparoPowerShell7ManagedRoot -ManagedRoot $ManagedRoot
        if (-not $resolved.StartsWith(($script:fixture + [IO.Path]::DirectorySeparatorChar), [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Fixture root initialization escaped the owned temporary directory.'
        }
        if (-not (Test-Path -LiteralPath $resolved)) { [void][IO.Directory]::CreateDirectory($resolved) }
    }
    return (& $script:realInstallManagedRoot -ManagedRoot $ManagedRoot)
}
function Set-ReparoPowerShell7MachinePath {
    param([AllowNull()][string]$Value)
    if ($script:failPathBefore) { $script:failPathBefore=$false; throw 'Fixture machine PATH write denied.' }
    $script:machinePath=$Value
    if ($script:concurrentRecord) {
        [IO.File]::WriteAllText($script:concurrentRecord.Path,$script:concurrentRecord.Text)
        $script:concurrentRecord=$null
        throw 'Fixture external current record changed during failed PATH write.'
    }
    if ($script:failPathAfter) { $script:failPathAfter=$false; throw 'Fixture machine PATH write reported failure after applying.' }
}
$script:realSetRecord = ${function:Set-ReparoPowerShell7Record}
function Set-ReparoPowerShell7Record {
    param([string]$Path,[AllowNull()][byte[]]$Bytes)
    & $script:realSetRecord -Path $Path -Bytes $Bytes
    if ($script:failRecordAfter) { $script:failRecordAfter=$false; throw 'Fixture active record write reported failure after applying.' }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression
$script:fixture = Join-Path ([IO.Path]::GetTempPath()) ('reparo-zip-tests-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($script:fixture)
$root = Join-Path $script:fixture 'managed'
$script:machinePath='C:\Windows;;%ProgramFiles%\Tools;C:\Program Files\PowerShell\7;'
$originalMachinePath=$script:machinePath
$script:downloads=0; $script:checks=0
$script:signatureStatus='Valid'; $script:signer='CN=Microsoft Corporation, O=Microsoft Corporation'
$script:productOverride=$null; $script:probeOverride=$null
$script:failPathBefore=$false; $script:failPathAfter=$false; $script:failRecordAfter=$false
$script:pathReads=0; $script:concurrentPathAtRead=0; $script:concurrentRecord=$null
try {
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        & {
            function Get-Acl { param($LiteralPath) $fixtureAcl }
            $fixtureAcl = New-Object Security.AccessControl.DirectorySecurity
            $fixtureAcl.SetSecurityDescriptorSddlForm('O:SYD:(A;;FA;;;SY)(A;;GR;;;S-1-15-2-1)(A;;GR;;;S-1-15-3-999999)')
            & $script:realTestManagedRootAccess -Path $root
            $script:checks++
            foreach ($access in 'GW','GA') {
                $fixtureAcl.SetSecurityDescriptorSddlForm("O:SYD:(A;;$access;;;S-1-15-3-999999)")
                Assert-Rejected { & $script:realTestManagedRootAccess -Path $root } "untrusted SID with $access"
            }
        }
    }
    Assert-Rejected { Get-ReparoPowerShell7ManagedRoot -ManagedRoot ([IO.Path]::GetPathRoot($root)) } 'volume root managed directory'
    Assert-True ($null -eq (Get-ReparoManagedPowerShell7Path -ManagedRoot $root)) 'Absent managed install should return null.'
    Assert-True ((Install-ReparoPowerShell7ManagedRoot -ManagedRoot $root) -ceq $root) 'Managed-root initialization returned the wrong path.'
    $rootSentinel=Join-Path $root 'existing-root-sentinel'
    [IO.File]::WriteAllText($rootSentinel,'retain existing root contents')
    Assert-True ((Install-ReparoPowerShell7ManagedRoot -ManagedRoot $root) -ceq $root) 'Existing managed-root validation returned the wrong path.'
    Assert-True ([IO.File]::ReadAllText($rootSentinel) -ceq 'retain existing root contents') 'Root initialization altered existing contents.'
    Assert-Rejected { Install-ReparoPowerShell7ManagedRoot -ManagedRoot $rootSentinel } 'file used as managed root'
    $script:checks++
    $target=New-ZipFixture '7.7.0'
    $target.Asset.browser_download_url='https://example.invalid/package.zip'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'foreign download URL'
    Assert-True ($script:downloads -eq 0) 'Invalid target caused a download.'
    $target=New-ZipFixture '7.7.0'; $target.Sha256='0'*64
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'archive digest mismatch'
    foreach ($entry in @('../escaped.txt','/absolute.txt','C:/drive.txt','Modules/payload:stream','Modules/unsafe.','PWSH.EXE','reparo-package.json')) {
        $target=New-ZipFixture '7.7.0' @($entry)
        Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } "unsafe/reserved ZIP entry $entry"
    }
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $script:fixture 'escaped.txt'))) 'Archive traversal wrote outside staging.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root 'current.json'))) 'Rejected archives created an active record.'
    Assert-True ($script:machinePath -ceq $originalMachinePath) 'Rejected archives changed machine PATH.'
    Assert-True (@(Get-ChildItem -LiteralPath $root -Force -Filter '.stage-*').Count -eq 0) 'Failed staging directories were not cleaned.'

    $target=New-ZipFixture '7.7.0'
    $script:signatureStatus='NotSigned'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'unsigned runtime'
    $script:signatureStatus='Valid'; $script:signer='CN=Other Publisher'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'wrong signer'
    $script:signer='CN=Microsoft Corporation, O=Microsoft Corporation'; $script:productOverride='7.6.0'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'wrong product version'
    $script:productOverride=$null; $script:probeOverride='7.6.0'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root } 'wrong startup version'
    $script:probeOverride=$null

    $legacy = Join-Path $script:fixture 'legacy-msi-pwsh.exe'
    [IO.File]::WriteAllText($legacy,'existing MSI bytes')
    $installed=Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root
    $firstDirectory=Join-Path $root '7.7.0-x64'
    Assert-True ($installed -ceq (Join-Path $firstDirectory 'pwsh.exe')) 'Installer returned unexpected executable or extra success output.'
    Assert-True ((Get-ReparoManagedPowerShell7Path -ManagedRoot $root) -ceq $installed) 'Managed resolver did not return installed runtime.'
    Assert-True ($script:machinePath -ceq ($firstDirectory+';'+$originalMachinePath)) 'Initial machine PATH did not preserve unrelated entries.'
    Assert-True ([IO.File]::ReadAllText($legacy) -ceq 'existing MSI bytes') 'Legacy MSI bytes changed.'
    $beforeDownloads=$script:downloads
    $again=Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root
    Assert-True ($again -ceq $installed -and $script:downloads -eq $beforeDownloads) 'Current managed runtime was downloaded or changed again.'
    $script:checks+=3

    $unrelatedManagedLike=Join-Path $root 'user-owned-folder'
    $script:machinePath+=';'+$unrelatedManagedLike
    $target1=New-ZipFixture '7.7.1'
    $installed1=Install-ReparoPowerShell7Zip -Target $target1 -ManagedRoot $root
    Assert-True ([IO.File]::Exists($installed)) 'Upgrade deleted files used by existing sessions.'
    Assert-True ($script:machinePath -ceq ((Join-Path $root '7.7.1-x64')+';'+$originalMachinePath+';'+$unrelatedManagedLike)) 'Upgrade removed unrelated PATH or retained old managed runtime PATH.'
    $beforePath=$script:machinePath; $beforeDownloads=$script:downloads
    $preserved=Install-ReparoPowerShell7Zip -Target $target -ManagedRoot $root
    Assert-True ($preserved -ceq $installed1 -and $script:machinePath -ceq $beforePath -and $script:downloads -eq $beforeDownloads) 'Older target downgraded a newer managed runtime.'
    $script:checks+=2

    $unknownDirectory=Join-Path $root '7.7.2-x64'
    [void][IO.Directory]::CreateDirectory($unknownDirectory)
    [IO.File]::WriteAllText((Join-Path $unknownDirectory 'pwsh.exe'),'unmanaged bytes')
    $target2=New-ZipFixture '7.7.2'
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $target2 -ManagedRoot $root } 'unfamiliar version folder'
    Assert-True ([IO.File]::ReadAllText((Join-Path $unknownDirectory 'pwsh.exe')) -ceq 'unmanaged bytes') 'Unmanaged folder was overwritten.'

    $currentPath=Join-Path $root 'current.json'
    $priorRecord=[IO.File]::ReadAllText($currentPath)
    $newTarget=New-ZipFixture '7.7.3'
    foreach ($failure in @('failPathBefore','failPathAfter','failRecordAfter')) {
        Set-Variable -Name $failure -Scope Script -Value $true
        Assert-Rejected { Install-ReparoPowerShell7Zip -Target $newTarget -ManagedRoot $root } $failure
        Assert-True (-not (Get-Variable -Name $failure -Scope Script -ValueOnly)) "$failure was not exercised."
        Assert-True ([IO.File]::ReadAllText($currentPath) -ceq $priorRecord) "$failure did not restore previous active record."
        Assert-True ($script:machinePath -ceq $beforePath) "$failure did not restore previous machine PATH."
        Assert-True ((Get-ReparoManagedPowerShell7Path -ManagedRoot $root) -ceq $installed1) "$failure changed the resolved current runtime."
    }

    $script:pathReads=0; $script:concurrentPathAtRead=2
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $newTarget -ManagedRoot $root } 'concurrent PATH change before activation'
    Assert-True ($script:concurrentPathAtRead -eq 0) 'Concurrent PATH mutation was not exercised.'
    Assert-True ($script:machinePath -ceq ($beforePath+';C:\Concurrent')) 'Activation overwrote concurrent PATH change.'
    Assert-True ([IO.File]::ReadAllText($currentPath) -ceq $priorRecord) 'Concurrent PATH preflight failure modified active record.'
    $script:machinePath=$beforePath
    $externalRecord=$priorRecord+' '
    $script:concurrentRecord=[pscustomobject]@{Path=$currentPath;Text=$externalRecord}
    Assert-Rejected { Install-ReparoPowerShell7Zip -Target $newTarget -ManagedRoot $root } 'concurrent active record change during rollback'
    Assert-True ($null -eq $script:concurrentRecord) 'Concurrent record mutation was not exercised.'
    Assert-True ([IO.File]::ReadAllText($currentPath) -ceq $externalRecord) 'Rollback overwrote concurrent active record change.'
    Assert-True ($script:machinePath -ceq $beforePath) 'Concurrent record failure did not restore own PATH change.'
    [IO.File]::WriteAllText($currentPath,$priorRecord)

    foreach ($field in @('Version','Architecture','Url','Sha256','schema')) {
        $record=$priorRecord | ConvertFrom-Json
        $record.$field='../untrusted'
        [IO.File]::WriteAllText($currentPath,($record|ConvertTo-Json -Compress))
        Assert-Rejected { Get-ReparoManagedPowerShell7Path -ManagedRoot $root } "invalid active record $field"
        [IO.File]::WriteAllText($currentPath,$priorRecord)
    }
    $ownerPath=Join-Path ([IO.Path]::GetDirectoryName($installed1)) 'reparo-package.json'
    $ownerBytes=[IO.File]::ReadAllBytes($ownerPath)
    $owner=[IO.File]::ReadAllText($ownerPath)|ConvertFrom-Json; $owner.Sha256='0'*64
    [IO.File]::WriteAllText($ownerPath,($owner|ConvertTo-Json -Compress))
    Assert-Rejected { Get-ReparoManagedPowerShell7Path -ManagedRoot $root } 'active/owned record mismatch'
    [IO.File]::WriteAllBytes($ownerPath,$ownerBytes)
    $script:productOverride='7.7.9'
    Assert-Rejected { Get-ReparoManagedPowerShell7Path -ManagedRoot $root } 'installed executable version mismatch'
    $script:productOverride=$null

    $link=Join-Path $script:fixture 'linked-root'
    $isWindowsFixture = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
    # Directory junctions cover the Windows reparse boundary without requiring
    # Developer Mode or the symlink privilege in an ordinary local test run.
    $linkType = if ($isWindowsFixture) { 'Junction' } else { 'SymbolicLink' }
    New-Item -ItemType $linkType -Path $link -Target $root | Out-Null
    Assert-Rejected { Get-ReparoManagedPowerShell7Path -ManagedRoot $link } 'reparse-point managed root'
    [IO.Directory]::Delete($link)
    if ($isWindowsFixture) {
        $dependencyTarget = Join-Path $script:fixture 'external-dependency'
        [void][IO.Directory]::CreateDirectory($dependencyTarget)
        $dllLink=Join-Path ([IO.Path]::GetDirectoryName($installed1)) 'linked-dependency'
        New-Item -ItemType Junction -Path $dllLink -Target $dependencyTarget | Out-Null
    } else {
        $dllLink=Join-Path ([IO.Path]::GetDirectoryName($installed1)) 'linked.dll'
        New-Item -ItemType SymbolicLink -Path $dllLink -Target $legacy | Out-Null
    }
    Assert-Rejected { Get-ReparoManagedPowerShell7Path -ManagedRoot $root } 'reparse-point runtime dependency'
    if ($isWindowsFixture) { [IO.Directory]::Delete($dllLink) } else { [IO.File]::Delete($dllLink) }
    Write-Host "PowerShell ZIP support: $script:checks focused checks passed; network, signatures, process execution, protected-root ACLs and machine PATH were mocked."
} finally {
    Remove-Item -LiteralPath $script:fixture -Recurse -Force
}
