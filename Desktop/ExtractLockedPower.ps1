# The standalone installer ships one script. Compile the same native session
# checks into the desktop binary without executing or dot-sourcing that script.
param([Parameter(Mandatory)][string]$OutputFile)
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'Reparo.ps1'
$parseErrors=$null
$tree = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$parseErrors)
if ($parseErrors) {throw $parseErrors[0].Message}
$init = $tree.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $n.Name -eq 'Initialize-ReparoLockedPower'},$true)
$sourceCode = $init.Find({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and
    $n.StringConstantType -eq 'SingleQuotedHereString'},$true).Value
if (!$sourceCode -or !$sourceCode.Contains('class LockedSession')) { throw 'Missing Reparo power helper.' }
$path = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot,$OutputFile))
[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
[IO.File]::WriteAllText($path,$sourceCode,[Text.UTF8Encoding]::new($false))
