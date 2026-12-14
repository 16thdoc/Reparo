#Requires -RunAsAdministrator
# Uses only packages compiled with -Validation. Real Windows Installer transactions
# temporarily register a dedicated product, shortcut and PATH entry on a test PC.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Previous,
    [Parameter(Mandatory)][string]$Current,
    [Parameter(Mandatory)][string]$Receipt,
    [string]$PilotArchive,
    [string]$PilotShim
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$title='Reparo Validation 01a26ec3'
$programs=[Environment]::GetFolderPath('ProgramFiles')
$dir=Join-Path $programs $title
$menu=Join-Path ([Environment]::GetFolderPath('CommonPrograms')) ($title+'.lnk')
$fixture=Join-Path $programs 'Reparo Fixture 01a26ec3'
$key='HKLM:\Software\Reparo\'+$title
$cmd='reparo-validation-01a26ec3.cmd'
$shim=Join-Path "$dir\bin" $cmd
$original=[Environment]::GetEnvironmentVariable('Path','Machine')
if ((Test-Path $dir) -or (Test-Path $fixture) -or (Test-Path $menu) -or (Test-Path $key) -or (Test-Path $Receipt) -or (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw 'Validation target occupied.' }
$checks=[Collections.Generic.List[string]]::new()
function Assert-SetupResult($Pass,[string]$Label) {
    if (-not $Pass) { throw "FAILED $Label" }
    [void]$checks.Add($Label)
    Write-Output "PASS $Label"
}
function Read-TestPackage([string]$Path,[string]$Version) {
    $manifest=Get-Content -LiteralPath (Join-Path $Path 'build.json') -Raw|ConvertFrom-Json
    $file=Join-Path $Path 'ValidationOnly.exe'
    if (-not $manifest.validation -or $manifest.name -ne $title -or $manifest.upgrade -ne '{301608CB-C16E-48F3-80FE-E476BCF02F17}' -or
        $manifest.product -notmatch '^\{[0-9A-F-]{36}\}$' -or $manifest.msiVersion -ne $Version -or (Get-FileHash $file).Hash -ne $manifest.setupHash) {
        throw 'Only verified ValidationOnly packages are permitted.'
    }
    $manifest.setup=(Resolve-Path -LiteralPath $file).Path
    return $manifest
}
$first=Read-TestPackage $Previous '1.99.4'
$last=Read-TestPackage $Current '1.99.5'
function Invoke-SetupProcess($File,$Arguments,$Label,$Expected=0) {
    $process=Start-Process -FilePath $File -ArgumentList $Arguments -WindowStyle Hidden -PassThru
    if(-not $process.WaitForExit(120000)){throw 'Installer still active. Review before proceeding.'}
    Assert-SetupResult ($process.ExitCode -eq $Expected) "$Label (exit $($process.ExitCode))"
}
function Remove-TestInstallation {
    $id=Get-ItemPropertyValue -LiteralPath $key -Name Product
    if ($id -ne $last.product) { throw 'Refusing to remove a different product.' }
    Invoke-SetupProcess "$env:SystemRoot\System32\msiexec.exe" ("/x $id /qn /norestart REBOOT=ReallySuppress") 'Remove validation MSI'
    Assert-SetupResult (-not (Test-Path $dir) -and -not (Test-Path $menu) -and -not (Test-Path $key)) 'Product, files and shortcut removed'
    Assert-SetupResult ($original -ceq [Environment]::GetEnvironmentVariable('Path','Machine')) 'Original machine PATH restored'
}
Invoke-SetupProcess $first.setup '--verify' 'Verify embedded MSI'
Invoke-SetupProcess $first.setup '--quiet' 'Clean install'
Assert-SetupResult ((Test-Path $menu) -and (Test-Path $shim) -and (Get-ItemPropertyValue $key Product) -eq $first.product) 'Start menu, command and product present'
Invoke-SetupProcess $last.setup '--quiet' 'Major upgrade'
Assert-SetupResult ((Get-ItemPropertyValue $key Product) -eq $last.product) 'New product registered'
Assert-SetupResult (@([Environment]::GetEnvironmentVariable('Path','Machine').Split(';') |Where-Object { $_.TrimEnd('\') -eq "$dir\bin" }).Count -eq 1) 'Unique CLI entry'
$version=@(& $shim -Version)
Assert-SetupResult ($LASTEXITCODE -eq 0 -and $version[0] -like '*2.0.0-preview.5*') 'Installed CLI version'
$plan=@(& $shim -CatchUp -Force -AllowReboot -MaxReboots 3 -Preview)
Assert-SetupResult ($LASTEXITCODE -eq 0 -and $plan[0] -like 'Preview only*Force=True*restarts=True*' -and $plan[1] -like '*Limit 3*') 'Installed CLI previews repeated full passes without maintenance'
$testFile=Join-Path $dir 'Reparo.ps1'
if ((Get-FileHash $testFile).Hash -ne $last.cliHash -or (Get-Item $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Expected validation script was not found.' }
Move-Item -LiteralPath $testFile -Destination (Join-Path $Current 'repair-fixture.ps1')
Invoke-SetupProcess $last.setup '--quiet' 'Repair'
Assert-SetupResult ((Get-FileHash $testFile).Hash -eq $last.cliHash) 'Missing file restored exactly'
Remove-TestInstallation
if ($PilotArchive -and $PilotShim) {
    if ((Get-FileHash $PilotArchive).Hash -ne 'F17CC941D55ABAA9E24F7C935FB8047168AF11C81481D48792363A20074FA754' -or
        (Get-FileHash $PilotShim).Hash -ne '50F3F9408775E38877066924E710C03DC87272B80580A7EF82DB1C15D5B00932') { throw 'Unrecognized test fixture.' }
    [void](New-Item -ItemType Directory -Path $dir)
    [void](New-Item -ItemType Directory -Path "$fixture\bin")
    Expand-Archive -LiteralPath $PilotArchive -DestinationPath $dir
    Copy-Item -LiteralPath $PilotShim -Destination "$fixture\bin\$cmd"
    [void](New-Item -ItemType File -Path "$dir\unmanaged.txt")
    Invoke-SetupProcess $last.setup '--quiet' 'Reject extra files' 1603
    Move-Item -LiteralPath "$dir\unmanaged.txt" -Destination "$fixture\simulate-failure"
    Invoke-SetupProcess $last.setup '--quiet' 'Inject failure after moving old files' 1603
    Assert-SetupResult (((Get-FileHash $testFile).Hash -eq '02B45627C8817885E2BC6B828C8DFD2196EAA049256273A25177BA747A4698E3') -and (Test-Path "$fixture\bin\$cmd")) 'Pilot and shim restored'
    Move-Item -LiteralPath "$fixture\simulate-failure" -Destination (Join-Path $Current 'rollback-fixture.txt')
    Invoke-SetupProcess $last.setup '--quiet' 'Migrate verified pilot'
    Assert-SetupResult ((Get-FileHash $testFile).Hash -eq $last.cliHash -and (Test-Path $shim)) 'Migrated CLI verified'
    [IO.Directory]::Delete("$fixture\bin",$false)
    [IO.Directory]::Delete($fixture,$false)
    Remove-TestInstallation
}
[pscustomobject]@{host=$env:COMPUTERNAME;finished=(Get-Date).ToString('o');product=$last.product;setupHash=$last.setupHash;tests=$checks.ToArray()} |
    ConvertTo-Json -Depth 4|Set-Content -LiteralPath $Receipt -Encoding UTF8
