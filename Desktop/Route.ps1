# Invoked by the MSI-owned reparo.cmd in a fresh terminal. Only the explicit
# -n action belongs to this preview. All other commands keep the installed CLI.
$ErrorActionPreference='Stop'
if ($args -icontains '-n') {
    if ($args.Count -ne 1) { throw 'Use reparo -n by itself for the development build.' }
    & (Join-Path $PSScriptRoot 'Update-ReparoPreview.ps1') -Mode Edge
    return
}
$stable=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo\Reparo.ps1'
if (-not (Test-Path -LiteralPath $stable -PathType Leaf)) {throw 'Stable CLI missing. Install Reparo or use reparo2 for the desktop CLI.'}
# Reuse the exact Windows command-line tail. Do not evaluate or rebuild it as
# PowerShell, and do not reinterpret quoted arguments through a second cmd.exe.
$command=[Environment]::CommandLine
$marker='-File "'+$PSCommandPath+'"'
$index=$command.IndexOf($marker,[StringComparison]::OrdinalIgnoreCase)
if ($index -lt 0) {throw 'Run this launcher through reparo.cmd.'}
$info=New-Object Diagnostics.ProcessStartInfo
$info.FileName=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$info.UseShellExecute=$false
$info.Arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$stable+'"'+$command.Substring($index+$marker.Length)
$child=[Diagnostics.Process]::Start($info)
try { $child.WaitForExit(); $code=$child.ExitCode } finally { $child.Dispose() }
exit $code
