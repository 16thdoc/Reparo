# No service, live install, package manager or remote endpoint is used.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$temp=Join-Path ([IO.Path]::GetTempPath()) ('Reparo CLI '+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $temp
function Check-Command($Pass,[string]$Label) {
    if (!$Pass) { throw "FAILED $Label" }
    Write-Output "PASS $Label"
}
try {
    $route=Join-Path $root 'Desktop\Route.ps1'
    $code=[IO.File]::ReadAllText($route) -replace '(?m)^\s*#.*$', ''
    if ($code -match 'ProgramData|CommonApplicationData|[a-zA-Z]:\\') { throw 'Router can touch an external installation. Review its destinations before running.' }
    $null=New-Item -ItemType Directory -Path "$temp\bin"
    Copy-Item -LiteralPath $route -Destination "$temp\Route.ps1"
    $build=Join-Path $root 'deploy\DesktopSetup\Build.ps1'
    $parse=[Management.Automation.Language.Parser]::ParseFile($build,[ref]$null,[ref]$null)
    $statement=$parse.Find({param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and $x.Left.Extent.Text -eq '$dispatch'},$true)
    $data=$statement.Right.Expression.SafeGetValue()
    if (!$data -or $data.Count -lt 3) {throw 'Installer shim not found'}
    $cli=Join-Path $temp 'bin\reparo.cmd'
    $alias=Join-Path $temp 'bin\reparo2.cmd'
    foreach($file in $cli,$alias){[IO.File]::WriteAllLines($file,[string[]]$data,[Text.Encoding]::ASCII)}
    [IO.File]::WriteAllText("$temp\Reparo.ps1", 'Write-Output ("ENGINE|" + ($args -join "|")); exit 23')
    [IO.File]::WriteAllText("$temp\Update-ReparoPreview.ps1", 'param($Mode) "CHANNEL|$Mode"')
    $cases=@(
        @{exe=$cli; tokens=@()},
        @{exe=$cli; tokens=@('-Update')},
        @{exe=$alias; tokens=@('-Force','-Preview')},
        @{exe=$cli; tokens=@('-WindowsUpdate','-Force','-Preview')},
        @{exe=$cli; tokens=@('-New')},
        @{exe=$alias; tokens=@('-Latest')},
        @{exe=$cli; tokens=@('-App','winget:Mozilla.Firefox,winget:Zoom.Zoom','-Preview')},
        @{exe=$cli; tokens=@('-Update','-LogRoot','C:\folder with spaces\logs','-Preview')}
    )
    foreach($case in $cases) {
        $tokens=$case.tokens
        $result=@(& $case.exe @tokens)
        Check-Command ($LASTEXITCODE -eq 23 -and $result.Count -eq 1 -and $result[0] -ceq ('ENGINE|'+($tokens -join '|'))) "arguments and exit status for $tokens"
    }
    Copy-Item -LiteralPath "$root\Reparo.ps1" -Destination "$temp\Reparo.ps1" -Force
    [IO.File]::WriteAllBytes("$temp\Reparo.Desktop.exe",[byte[]]@())
    foreach ($state in 'Current','Updated','RestartPending','Deferred') {
        $receipt='{"state":"'+$state+'","mode":"Edge","installed":"2.0.0-preview.25","durationMs":1598,"sha256":"sentinel"}'
        [IO.File]::WriteAllText("$temp\Update-ReparoPreview.ps1", 'param($Mode) if($Mode -cne "Edge"){throw "wrong channel"}; '+[char]39+$receipt+[char]39)
        foreach($command in $cli,$alias) {
            $edge=if ($command -eq $cli) { '-N' } else { '-n' }
            $result=@(& $command $edge) -join ' '
            $expected=@{Current='up to date';Updated='Update installed';RestartPending='Restart Windows';Deferred='deferred'}
            Check-Command ($LASTEXITCODE -eq 0 -and $result -match $expected[$state] -and $result -match '2.0.1 RC7' -and $result -notmatch 'preview|sentinel|\{') "manual $edge $state"
            $raw=@(& $command $edge -Json)
            Check-Command ($LASTEXITCODE -eq 0 -and $raw.Count -eq 1 -and $raw[0] -ceq $receipt) "JSON $edge $state"
        }
    }
    $ErrorActionPreference='Continue'
    $result=@(& $cli -n -New 2>&1)
    $failed=$LASTEXITCODE
    $ErrorActionPreference='Stop'
    Check-Command ($failed -ne 0 -and ($result -join '|') -notmatch 'ENGINE\||CHANNEL\|') 'mixed manual and stable upgrade rejected'
    # Replace the stub only after all lifecycle calls have finished.
    Copy-Item -LiteralPath "$root\Reparo.ps1" -Destination "$temp\Reparo.ps1" -Force
    [IO.File]::WriteAllBytes("$temp\Reparo.Desktop.exe",[byte[]]@())
    $version=@(& $cli -v)
    $rc=$LASTEXITCODE
    $second=@(& $alias -Version)
    Check-Command ($rc -eq 0 -and $LASTEXITCODE -eq 0 -and $version[0] -eq 'Reparo 2.0.1.7' -and
        $version[1] -eq 'Release candidate 7' -and $version[2] -eq "Source: $temp\Reparo.ps1" -and
        @($version|Where-Object {$_ -match '^Reparo [0-9]'}).Count -eq 1 -and
        ($version -join '|') -ceq ($second -join '|')) 'one version and source for both launcher names'
    $help=@(& $cli -Help)
    Check-Command ($LASTEXITCODE -eq 0 -and ($help -join ' ') -match 'compatibility alias') 'primary help describes compatibility'
} finally {
    # Delete only the files created by the fixture. An unexpected entry prevents directory removal.
    foreach($f in 'bin\reparo.cmd','bin\reparo2.cmd','Reparo.Desktop.exe','Reparo.ps1','Update-ReparoPreview.ps1','Route.ps1') {
        $p=Join-Path $temp $f
        if (Test-Path -LiteralPath $p -PathType Leaf) { Remove-Item -LiteralPath $p -Force }
    }
    if (Test-Path -LiteralPath "$temp\bin") { [IO.Directory]::Delete("$temp\bin") }
    [IO.Directory]::Delete($temp)
}
