param([switch]$FullGrace)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'Reparo.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
foreach ($name in 'Get-ReparoDesktopPackageImages','Close-ReparoDesktopPackage','Close-ReparoDesktopProcesses') {
    $fn = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    Invoke-Expression $fn.Extent.Text
}
$script:log = New-Object 'System.Collections.Generic.List[string]'
function Write-ReparoLog { param($Message) [void]$script:log.Add($Message) }
function Write-Info { param($Message) }
# Verify production gating without selecting any live application.
& {
    function Get-ReparoDesktopPackageImages { throw 'Preview or non-Force touched live applications.' }
    $script:ReparoIsWindows = $true
    $Force=$false; $Preview=$false; Close-ReparoDesktopPackage 'fixture' 'Fixture'
    $Force=$true; $Preview=$true; Close-ReparoDesktopPackage 'fixture' 'Fixture'
}
& {
    function Get-ItemProperty {
        param($Path,$ErrorAction)
        @(
            [pscustomobject]@{PSChildName='epic-id';DisplayName='Epic Games Launcher';InstallLocation='C:\Fixture\Epic Games';DisplayIcon=$null}
            [pscustomobject]@{PSChildName='spotify';DisplayName='Spotify';DisplayIcon='"C:\Fixture\Spotify.exe",0'}
            [pscustomobject]@{PSChildName='unrelated';DisplayName='Other';DisplayIcon='C:\Fixture\other.exe'}
            [pscustomobject]@{PSChildName='pilot';DisplayName='Reparo Desktop';DisplayIcon='C:\Fixture\Reparo.Desktop.exe'}
        )
    }
    if (@(Get-ReparoDesktopPackageImages 'pilot' 'Reparo Desktop').Count) { throw 'Reparo must never target its own desktop.' }
    $epic = @(Get-ReparoDesktopPackageImages 'EpicGames.EpicGamesLauncher' 'Epic Games Launcher')
    if ($epic -notcontains 'C:\Fixture\Epic Games\Launcher\Engine\Binaries\Win64\EpicWebHelper.exe' -or
        $epic -notcontains 'C:\Fixture\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe' -or
        $epic -match 'other|spotify') { throw 'Epic desktop images were not resolved independently of other packages.' }
    $spotify = @(Get-ReparoDesktopPackageImages 'spotify' 'spotify')
    if ($spotify.Count -ne 1 -or $spotify[0] -ne 'C:\Fixture\Spotify.exe') { throw 'Registered executable match failed.' }
}
# Use the actual per-package dispatch with a fake manager.
& {
    $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-ReparoWingetPackageQueue'},$true)
    Invoke-Expression $fn.Extent.Text
    $Force=$true; $Preview=$false; $IgnoreTimeouts=$true
    $closed=New-Object 'System.Collections.Generic.List[string]'
    function Close-ReparoDesktopPackage { param($PackageId,$Software) [void]$closed.Add($PackageId) }
    function Get-ReparoProtectedPackageExclusion { param($Id,$Software) if ($Id -eq 'Protected.Fixture') { return 'protected' } }
    function New-ReparoWingetUpgradeQueueCommand { return 'fixture' }
    function Resolve-ReparoShell { return 'fixture' }
    function Invoke-ReparoTimedCommand { return @{Output=@();TimedOut=$false;ExitCode=0} }
    function Add-ReparoSummaryRecord { throw 'Unexpected fixture dispatch failure.' }
    $updates=@('EpicGames.EpicGamesLauncher','Locked.Fixture','Protected.Fixture','Microsoft.PowerShell') |
        ForEach-Object { [pscustomobject]@{Id=$_;Software=$_;Method='winget'} }
    [void](Invoke-ReparoWingetPackageQueue -Section Winget -PendingUpdates $updates -ExcludedIds @('Locked.Fixture'))
    if (($closed -join ',') -ne 'EpicGames.EpicGamesLauncher') { throw 'Force close ignored a package lock, runtime or protection.' }
}
$shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$natural = Start-Process -FilePath $shell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile -NonInteractive -Command "Start-Sleep -Milliseconds 80"'
$stubborn = Start-Process -FilePath $shell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 210"'
try {
    [void]$natural.Handle; [void]$stubborn.Handle
    $clock=[Diagnostics.Stopwatch]::StartNew()
    if ($FullGrace) {
        Close-ReparoDesktopProcesses -Processes @($natural,$stubborn) -Package fixture
        if ($clock.ElapsedMilliseconds -lt 119950) { throw 'Production grace ended before two minutes.' }
    } else {
        Close-ReparoDesktopProcesses -Processes @($natural,$stubborn) -Package fixture -GraceMilliseconds 2500
        if ($clock.ElapsedMilliseconds -lt 2450) { throw 'Stubborn process was forced before the shared deadline.' }
    }
    if (-not $natural.HasExited -or -not $stubborn.HasExited -or $natural.ExitCode -ne 0 -or
        ($script:log -join ' ') -notlike "*PID $($natural.Id) exited during grace*" -or
        ($script:log -join ' ') -notlike "*force-closed PID $($stubborn.Id)*") { throw 'Unexpected close outcomes for disposable processes.' }
    Write-Host ("Natural exit and confirmed forced exit passed in {0:N2}s." -f $clock.Elapsed.TotalSeconds)
} finally {
    foreach ($owned in $natural,$stubborn) {
        if (-not $owned.HasExited) { $owned.Kill(); [void]$owned.WaitForExit(5000) }
        $owned.Dispose()
    }
}
