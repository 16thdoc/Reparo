# Invoked by the MSI-owned reparo.cmd. Keep scheduled, install and lifecycle
# commands on the original CLI. Only direct manual actions use the new engine.
$ErrorActionPreference='Stop'
if ($args -icontains '-n') {
    if ($args.Count -ne 1) { throw 'Use reparo -N by itself for the manual update.' }
    & (Join-Path $PSScriptRoot 'Update-ReparoPreview.ps1') -Mode Edge
    return
}
function Get-ReparoCommandTarget([string[]]$Tokens) {
    # Standalone help describes the desktop router even with an older stable CLI.
    if ($Tokens.Count -eq 1 -and $Tokens[0] -in '-Help','-H') { return Join-Path $PSScriptRoot 'Reparo.ps1' }
    $manual = $Tokens -icontains '-Force' -and
        !@($Tokens | Where-Object { $_ -notin '-Force','-WindowsUpdate','-Preview','-AllowReboot' }).Count
    if ($manual) {
        if (($Tokens -icontains '-WindowsUpdate' -and $Tokens -icontains '-AllowReboot') -or
            @($Tokens | Sort-Object -Unique).Count -ne $Tokens.Count) {
            throw 'Specify each switch once. Windows-only Force does not request a restart.'
        }
        return Join-Path $PSScriptRoot 'Reparo.ps1'
    }
    if ($Tokens -icontains '-Force' -and $Tokens -icontains '-WindowsUpdate' -and
        !@($Tokens | Where-Object { $_ -in '-Task','-Time','-At','-Headless','-Ninja','-Install','-New','-Latest' }).Count) {
        throw 'Use reparo -WindowsUpdate -Force by itself or with -Preview. For advanced options use reparo2.'
    }
    return Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo\Reparo.ps1'
}
$target=Get-ReparoCommandTarget $args
if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {throw 'Requested CLI missing. Install Reparo or use reparo2 for the desktop CLI.'}
# Reuse the exact Windows command-line tail. Do not evaluate or rebuild it as
# PowerShell, and do not reinterpret quoted arguments through a second cmd.exe.
$command=[Environment]::CommandLine
$marker='-File "'+$PSCommandPath+'"'
$index=$command.IndexOf($marker,[StringComparison]::OrdinalIgnoreCase)
if ($index -lt 0) {throw 'Run this launcher through reparo.cmd.'}
$info=New-Object Diagnostics.ProcessStartInfo
$info.FileName=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$info.UseShellExecute=$false
$info.Arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$target+'"'+$command.Substring($index+$marker.Length)
$child=[Diagnostics.Process]::Start($info)
try { $child.WaitForExit(); $code=$child.ExitCode } finally { $child.Dispose() }
exit $code
