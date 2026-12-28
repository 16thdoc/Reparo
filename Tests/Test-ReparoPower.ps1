# No process launch or shutdown command is executed in this test.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path (Split-Path $PSScriptRoot -Parent) 'Reparo.ps1'
$tree=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
function Assert-Power($Value,$Case) {
    if(!$Value){throw "FAILED $Case"}
    Write-Output "PASS $Case"
}
foreach($f in 'Test-ReparoTerminalReceipt','Invoke-ReparoPowerCountdown') {
    $body=$tree.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $f },$true).Extent.Text
    if($f -eq 'Invoke-ReparoPowerCountdown'){
        $target="& (Join-Path ([Environment]::SystemDirectory) 'shutdown.exe')"
        if(!$body.Contains($target)){throw 'Review countdown fixture isolation'}
        $body=$body.Replace($target,'Invoke-FixtureRequest')
        $target='[Reparo.Power.LockedSession]::Retry($Action,$code)'
        if(!$body.Contains($target)){throw 'Review locked-session fixture isolation'}
        $body=$body.Replace($target,'(Invoke-FixtureRetry $Action $code)')
        if($body -match 'shutdown\.exe|Start-Process|Restart-Computer|Stop-Computer|Reparo\.Power|InitiateShutdown|Add-Type'){throw 'Unsafe countdown fixture'}
    }
    . ([scriptblock]::Create($body))
}
$script:ReparoLogBaseName='test-pilot'
$script:ReparoFinalStatus='FAILED'
$view=[pscustomobject]@{
    schema='reparo-repair/1';run_id='test-pilot';host=$env:COMPUTERNAME
    parent=@{reported_status='FAILED';execution_finished=$true}
    finality=@{parent_finished=$true}
    records=[pscustomobject]@{app=@{id='app';phase='worker';outcome='failed'}}
    workers=[pscustomobject]@{app=@{id='app'}}
}
Assert-Power (Test-ReparoTerminalReceipt $view) 'Completed installer failure permits the requested power action'
$view.records.app.outcome='pending'
Assert-Power (!(Test-ReparoTerminalReceipt $view)) 'Outstanding worker prevents a power action'
$view.records.app.outcome='command-success'
$view.run_id='other'
Assert-Power (!(Test-ReparoTerminalReceipt $view)) 'Receipt must belong to this process'
$view.run_id='test-pilot'
$view.finality.parent_finished=$false
Assert-Power (!(Test-ReparoTerminalReceipt $view)) 'In-progress pass cannot request power'
function Start-Sleep {param($Seconds) $script:elapsed+=$Seconds}
function Test-ReparoInteractiveSkip {return $true}
function Write-Info {}
function Write-ReparoLog { $script:log+=($args -join ' ') }
function Read-ReparoSkipKey {return $script:elapsed -eq $script:cancelAt}
function Test-ReparoPowerAllowed {return !$script:busy}
function Invoke-FixtureRequest {
    $script:requests+=($args -join ' ')
    $script:LASTEXITCODE=$script:normal
}
function Initialize-ReparoLockedPower {
    $script:checks++
    if($case -eq 'activity'){ $script:busy=$true }
    if($case -eq 'cancelRetry'){ $script:cancelAt=30 }
    if($case -eq 'compileError'){ throw 'Helper unavailable' }
}
function Invoke-FixtureRetry($Action,$Code) {
    $script:attempts+="$Action $Code"
    if($case -eq 'shared'){throw 'Another session is present'}
    if($case -eq 'repeat'){return 1271}
    if($case -eq 'retryDenied'){return 5}
    return 0
}
foreach($mode in '/r','/s'){
    foreach($case in 'approved','cancel','lastSecond','busy','denied','locked','shared','repeat','activity','cancelRetry','compileError','retryDenied','pending','disabled','other') {
        $key=if($mode -eq '/r'){'ForceReboot'}else{'ForceShutdown'}
        $script:ReparoBoundParameters=@{}
        if($case -eq 'pending'){ $script:ReparoBoundParameters.AllowReboot=$true }
        elseif($case -eq 'other'){ $script:ReparoBoundParameters=@{ForceReboot=$true;ForceShutdown=$true};$script:ReparoBoundParameters.Remove($key) }
        else{ $script:ReparoBoundParameters[$key]=($case -ne 'disabled') }
        $script:elapsed=0
        $script:requests=@()
        $script:attempts=@()
        $script:checks=0
        $script:log=@()
        $script:ReparoPowerFailed=$false
        $script:normal=switch($case){approved{0} denied{5} default{1271}}
        $script:cancelAt=switch($case){cancel{3} lastSecond{30} default{-1}}
        $script:busy=$case -eq 'busy'
        Invoke-ReparoPowerCountdown -Action $mode -WarningAction SilentlyContinue
        if($case -eq 'approved') {
            Assert-Power ($script:elapsed -eq 30 -and $script:requests.Count -eq 1 -and
                $script:requests[0] -like "$mode /t 0 *" -and $script:requests[0] -notmatch '/f' -and
                !$script:checks -and !$script:attempts.Count -and !$script:ReparoPowerFailed) "Non-forcing $mode after 30 seconds"
        } elseif($case -in 'cancel','lastSecond','busy') {
            Assert-Power (!$script:requests.Count -and !$script:checks -and !$script:attempts.Count) "No $mode request for $case"
        } else {
            $retry=$case -in 'locked','shared','repeat','retryDenied'
            $failed=$case -notin 'locked','cancelRetry'
            Assert-Power ($script:requests.Count -eq 1 -and $script:requests[0] -like "$mode /t 0 *" -and
                $script:requests[0] -notmatch '/f' -and $script:elapsed -eq 30 -and
                $script:checks -eq [int]($case -notin 'denied','pending','disabled','other') -and
                $script:attempts.Count -eq [int]$retry -and (!$retry -or $script:attempts[0] -eq "$mode 1271") -and
                $script:ReparoPowerFailed -eq $failed -and ($script:log -match "$script:normal")) "Guarded $mode handoff for $case"
        }
    }
}
