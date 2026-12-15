# Offline client projection. No engine dispatch, device inventory or transport.
[CmdletBinding()]
param([string]$FixtureOutput)
$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot -Parent
foreach ($file in @('Reparo.ps1','deploy\DesktopPreview\Update-ReparoPreview.ps1')) {
    $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $base $file),[ref]$null,[ref]$errors)
    if ($errors) {throw $errors[0]}
    foreach ($node in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @(
         'Get-ReparoDiagnosticSnapshot','Test-ReparoShareDiagnostics','Get-ReparoChannelDiagnostic',
         'Save-PreviewDiagnostic','Write-LocalJson','Assert-LocalPath')},$true)) {
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
function Expect($ok,$label) { if (-not $ok) { throw $label }; "PASS $label" }
$prev=$env:REPARO_DIAGNOSTICS_DISABLE
$programs=[IO.Path]::GetTempPath().TrimEnd('\')
$root=Join-Path $programs ('reparo-diagnostic-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try {
    $script:ReparoDesktopPreview=$false
    $env:REPARO_DIAGNOSTICS_DISABLE=$null
    Expect (Test-ReparoShareDiagnostics) 'Default extra reporting'
    $env:REPARO_DIAGNOSTICS_DISABLE='1'
    Expect (-not (Test-ReparoShareDiagnostics)) 'Opt-out for future reports'
    $records=@{}
    foreach ($n in 1..2) {
        $records["private-$n"]=@{backend='winget';phase='package';outcome='failed';package='private-app';reason='timed out private-user';code=@{unsigned=4294967295L}}
    }
    $records.secret=@{backend='private-tool';phase='private-phase';outcome='coverage';reason='not found private-file';code=$null}
    $records.ok=@{backend='other';phase='command';outcome='command-success';reason='private-output'}
    function View {
        return (@{records=$records;commands=@{abc=1};workers=@{};evidence_health='complete';counts=@{evidence_gaps=0}
            consequences=@{os_reboot='pre-existing'}} | ConvertTo-Json -Depth 10 | ConvertFrom-Json)
    }
    $d=Get-ReparoDiagnosticSnapshot (View) FORCE $true 'catch-up' ''
    Expect ($d.mode -eq 'all' -and $d.force -and $d.commands -eq 1 -and $d.workers -eq 0 -and $d.records -eq 4) 'Correct CLI mode and counts'
    Expect ($d.issues.Count -eq 2 -and $d.issues[0].count -eq 2 -and $d.issues[0].reason -eq 'timeout' -and $d.issues[0].code -eq 4294967295L) 'Deduplicate equivalent error codes'
    Expect ($d.issues[1].manager -eq 'other' -and $d.issues[1].reason -eq 'missing') 'Closed manager and reason vocabulary'
    $now=[datetime]::UtcNow
    $last=@{checkedUtc=$now.AddHours(-2.1).ToString('o');phase='Verify installer';state='Failed';mode='Update';durationMs=211;url='private-url'}
    $path=Join-Path $root 'last-check.json'
    Write-LocalJson $path $last
    $d.channel=Get-ReparoChannelDiagnostic $root $now
    Expect ($d.channel.phase -eq 'verify' -and $d.channel.age_hours -eq 2 -and $d.channel.duration_ms -eq 211) 'Fresh channel failure without raw metadata'
    Expect ($null -eq (Get-ReparoChannelDiagnostic $root $now.AddDays(8))) 'Stale update result ignored'
    foreach ($i in 1..66) { $last.durationMs=$i; Save-PreviewDiagnostic $last }
    $history=Get-Content -LiteralPath (Join-Path $root 'diagnostics.json') -Raw | ConvertFrom-Json
    Expect ($history.events.Count -eq 64 -and $history.events[0].durationMs -eq 3 -and $history.events[-1].durationMs -eq 66) 'Keep latest 64 channel actions'
    $json=$d|ConvertTo-Json -Depth 10 -Compress
    Expect ($json -notmatch 'private' -and $json -notmatch 'package_id|reason_text|endpoint|command_line') 'No private strings in projection'
    if ($FixtureOutput) { [IO.File]::WriteAllText($FixtureOutput,$json,[Text.UTF8Encoding]::new($false)) }
    $last.state='private-state'
    Write-LocalJson $path $last
    Expect ($null -eq (Get-ReparoChannelDiagnostic $root $now)) 'Corrupt state ignored'
    $records=@{
        wua=@{backend='PSWindowsUpdate';phase='discovery';outcome='failed';reason='HRESULT 0x80244022 private-user';code=$null}
        policy=@{backend='WindowsUpdate';phase='discovery';outcome='blocked';reason='Policy blocks private-url';code=$null}
        lock=@{backend='winget';phase='package';outcome='skipped';reason='Version locked to private-version';code=$null}
        misc=@{backend='winget';phase='command';outcome='blocked';reason='blocked by private-tool';code=$null}
    }
    $checks=Get-ReparoDiagnosticSnapshot (View) WINDOWSUPDATE $true
    Expect ($checks.mode -eq 'windows' -and $checks.force -and $checks.issues[0].manager -eq 'windowsupdate' -and $checks.issues[0].reason -eq 'network' -and $checks.issues[0].code -eq 2149859362L) 'Windows scan source, HRESULT and category'
    Expect (@($checks.issues|Where-Object reason -eq 'permission').Count -eq 1 -and @($checks.issues|Where-Object reason -eq 'excluded').Count -eq 1 -and @($checks.issues|Where-Object reason -eq 'unknown').Count -eq 1) 'Blocked and version-locked are distinct'
    Expect (($checks | ConvertTo-Json -Depth 12) -notmatch 'private-') 'Raw diagnostic content stays local'
    $records=@{
        channel=@{backend='winget';phase='worker';outcome='blocked';reason='PowerShell owner/channel/technology requires refreshed registration evidence; private-guid'}
        selected=@{backend='winget';phase='package';outcome='blocked';reason='Runtime host protected during a selected run.'}
        archive=@{backend='winget';phase='package';outcome='skipped';reason='No verified prompt-free user installer. Portable ZIP requires separate validation. private-name'}
        lookup=@{backend='winget';phase='package';outcome='skipped';reason='No verified prompt-free user installer. User inventory did not return exactly one matching upgrade.'}
        failed=@{backend='msstore';phase='package';outcome='skipped';reason='No verified prompt-free user installer. User manifest did not return a single readable installer type.'}
        user=@{backend='winget';phase='package';outcome='skipped';reason='No verified prompt-free user installer. Review private-publisher.'}
        scripts=@{backend='npm';phase='warning';outcome='warning';reason='npm warn install-scripts 4 packages had install scripts blocked because they are not covered by allowScripts:'}
        active=@{backend='npm';phase='warning';outcome='blocked';reason='[SKIP] Npm: blocked active consumer for private-app'}
        other=@{backend='choco';phase='package';outcome='blocked';reason='Runtime host protected during a selected run.'}
    }
    $guards=Get-ReparoDiagnosticSnapshot (View) UPDATE $false
    foreach ($tag in 'runtime-channel','runtime-guard','user-installer','user-inventory','user-manifest','portable-zip','script-policy','active-consumer','excluded') {
        Expect (@($guards.issues|Where-Object reason -eq $tag).Count -eq 1) "Specific diagnostic $tag"
    }
    Expect (($guards|ConvertTo-Json -Depth 10) -notmatch 'private-|PowerShell|allowScripts') 'Guard reports carry only bounded reason tags'
    $records=@{}
    $empty=Get-ReparoDiagnosticSnapshot (View) UPDATE $false
    Expect ($empty.records -eq 0 -and $empty.issues.Count -eq 0) 'Empty view'
    foreach ($i in 1..32) { $records["$i"]=@{backend='apt';phase='command';outcome='failed';reason='private';code=@{unsigned=$i}} }
    $bounded=Get-ReparoDiagnosticSnapshot (View) UPDATE $false
    Expect ($bounded.issues.Count -eq 16 -and $bounded.omitted -eq 16) 'Bounded groups with exact overflow'
} finally {
    $env:REPARO_DIAGNOSTICS_DISABLE=$prev
    foreach ($name in 'last-check.json','diagnostics.json') { [IO.File]::Delete((Join-Path $root $name)) }
    [IO.Directory]::Delete($root)
}
