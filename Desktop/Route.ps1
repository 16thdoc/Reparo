# Both Windows command names invoke the packaged engine, even if a standalone
# copy is installed. The weekly -New target remains the separate stable payload.
$ErrorActionPreference='Stop'
if ($args -icontains '-n') {
    if ($args[0] -ine '-N' -or $args.Count -gt 2 -or ($args.Count -eq 2 -and $args[1] -ine '-Json')) {
        throw 'Use reparo -N with optional -Json only.'
    }
    & (Join-Path $PSScriptRoot 'Reparo.ps1') -N -Json:($args.Count -eq 2)
    return
}
function Get-ReparoCommandTarget([string[]]$Tokens) {
    # Preserve the narrow manual Windows-only Force contract across aliases.
    if ($Tokens -icontains '-Force' -and ($Tokens -icontains '-WindowsUpdate' -or $Tokens -icontains '-WU')) {
        if (@($Tokens | Where-Object { $_ -notin '-Force','-WindowsUpdate','-WU','-Preview','-P' }).Count) {
            throw 'Use reparo -WindowsUpdate -Force by itself or with -Preview. Windows-only Force cannot expand scope or enable restarts.'
        }
    }
    if (@($Tokens | Where-Object { $_ -ieq '-Force' }).Count -gt 1) { throw 'Specify -Force once.' }
    return Join-Path $PSScriptRoot 'Reparo.ps1'
}
$target=Get-ReparoCommandTarget $args
if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {throw 'The installed Reparo engine is missing. Repair the installation with Reparo Setup.'}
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
