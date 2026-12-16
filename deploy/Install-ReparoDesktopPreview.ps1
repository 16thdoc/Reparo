#Requires -Version 5.1
#Requires -RunAsAdministrator
# Offline pilot. No registration, network, scheduled task or user preference changes.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$Sha256
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
if (-not [Environment]::Is64BitProcess -or $env:OS -ne 'Windows_NT') { throw 'Use 64-bit Windows PowerShell.' }
$programs=[Environment]::GetFolderPath('ProgramFiles')
$data=[Environment]::GetFolderPath('CommonApplicationData')
# This historical five-file ZIP is for the original unmanaged pilot only.
# Never create a competing legacy install beside the managed distribution.
if (Test-Path -LiteralPath (Join-Path $programs 'Reparo')) {throw 'Use the managed Reparo setup EXE.'}
$root=Join-Path $programs 'Reparo Desktop Preview'
$stable=Join-Path $data 'Reparo'
$bin=Join-Path $stable 'bin'
$aliasPath=Join-Path $bin 'reparo2.cmd'
$runtime=Join-Path $programs 'dotnet\shared\Microsoft.WindowsDesktop.App'
if (-not (Get-ChildItem -LiteralPath $runtime -Directory | Where-Object Name -Match '^10\.0\.\d+$')) {
    throw 'Microsoft Windows Desktop Runtime 10 (x64) is required.'
}
foreach ($parent in @($programs,$data,$stable,$bin)) {
    $folder=Get-Item -LiteralPath $parent -Force
    if (-not $folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Unsafe installation parent $parent"
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $bin 'reparo.cmd') -PathType Leaf)) { throw 'Install the stable CLI first.' }
if ((Test-Path -LiteralPath $root) -or (Test-Path -LiteralPath $aliasPath) -or (Get-Command reparo2 -ErrorAction SilentlyContinue)) {
    throw 'Preview files or command already present. Preserve the prior build and review before replacing it.'
}
$payload=@('Reparo.Desktop.exe','Reparo.Desktop.dll','Reparo.Desktop.runtimeconfig.json','Reparo.Desktop.deps.json','Reparo.ps1')
$temp=Join-Path $programs ('Reparo-Stage-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -Path $temp -ItemType Directory -ErrorAction Stop)
$secured=Join-Path $temp 'preview.zip'
$target=Join-Path $temp 'app'
Copy-Item -LiteralPath $Archive -Destination $secured
if ((Get-FileHash -LiteralPath $secured -Algorithm SHA256).Hash -ne $Sha256) { throw 'Archive integrity check failed.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z=[IO.Compression.ZipFile]::OpenRead($secured)
try {
    $entries=@($z.Entries | ForEach-Object FullName)
    if ($entries.Count -ne $payload.Count -or (Compare-Object $payload $entries -CaseSensitive)) { throw 'Unexpected package contents.' }
    [void](New-Item -Path $target -ItemType Directory)
    foreach ($file in $z.Entries) {
        [IO.Compression.ZipFileExtensions]::ExtractToFile($file,(Join-Path $target $file.FullName))
    }
} finally { $z.Dispose() }
$cli=Join-Path $target 'Reparo.ps1'
$tokens=$null; $errors=$null
[void][Management.Automation.Language.Parser]::ParseFile($cli,[ref]$tokens,[ref]$errors)
if ($errors) { throw 'Invalid bundled CLI.' }
# Use absolute paths and a distinct command. Never shadow the stable shim.
$shim=@(
    '@echo off'
    ('"{0}\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "{1}\Reparo.ps1" %*' -f [Environment]::SystemDirectory,$root)
    'exit /b %ERRORLEVEL%'
) -join [Environment]::NewLine
if ($shim -match '[^\x00-\x7F]') { throw 'This pilot requires ASCII Windows and Program Files paths.' }
[IO.Directory]::Move($target,$root)
try {
    $encoding=[Text.Encoding]::ASCII
    $bytes=$encoding.GetBytes($shim+[Environment]::NewLine)
    $stream=[IO.File]::Open($aliasPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) } finally { $stream.Dispose() }
} catch {
    [IO.Directory]::Move($root,$target)
    throw
}
# Keep a protected, hash-verifiable rollback receipt with the archive.
$installed=@(@(Get-ChildItem -LiteralPath $root -File) + @(Get-Item -LiteralPath $aliasPath) | Get-FileHash | Select-Object Path,Hash)
$receipt=Join-Path $temp 'installed.json'
$installed | ConvertTo-Json | Set-Content -LiteralPath $receipt -Encoding UTF8
[pscustomobject]@{Machine=$env:COMPUTERNAME;Root=$root;Shim=$aliasPath;Receipt=$receipt;Count=$installed.Count;Sha256=$Sha256}
