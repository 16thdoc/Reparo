#Requires -Version 5.1
# Use parser-extracted functions and simulated boundaries. Never invoke the
# maintenance dispatcher, real package manager, scheduler or restart APIs.
$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot -Parent
function Assert-Case($Condition,[string]$Label) {
    if (-not $Condition) { throw "FAIL $Label" }
    Write-Output "PASS $Label"
}
function Import-FixtureFunctions([string]$File,[string[]]$Names) {
    $errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseFile($File,[ref]$null,[ref]$errors)
    if ($errors) { throw $errors[0] }
    foreach ($name in $Names) {
        $fn=$tree.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
        if (-not $fn) { throw "Missing $name" }
        . ([scriptblock]::Create(($fn.Extent.Text -replace '^function ', 'function script:')))
    }
}
$controller=Join-Path $base 'Desktop\CatchUp.ps1'
$engine=Join-Path $base 'Reparo.ps1'
Import-FixtureFunctions $controller @('Get-WindowEnd','Read-PassResult','Get-MaintenanceArguments','Invoke-CatchUpLoop','Stop-CatchUp','Set-JobState',
    'New-CatchUpJob','Wait-ForBoot','Write-MaintenanceJson','Read-MaintenanceJson','Get-MaintenanceTask','Invoke-DailyMaintenance')
Import-FixtureFunctions $engine @('Select-ReparoDesktopRows','Read-ReparoDesktopDiscovery','ConvertFrom-ReparoWingetTable')
$jobScript=$controller
$sid='S-1-5-21-123'
$shell='fixture.exe'
$engineHash='fixture-source'
$runnerHash='fixture-controller'
$stateFile=Join-Path ([IO.Path]::GetTempPath()) ('reparo-sim-'+[guid]::NewGuid().ToString('N')+'.json')
$active=@('Running','Waiting','Countdown','Restarting')
function Reset-Simulation {
    $script:Aggressive=$false; $script:AutoRestart=$true; $script:Limit=5
    $script:boot=500; $script:restartCount=0; $script:cancel=$false; $script:interrupted=$false
    $script:registered=$false; $script:pending=$false; $script:defer=$false
    $script:queue=New-Object Collections.Queue
    $script:calls=@()
}
function Add-Pass([string]$Fingerprint,[bool]$Reboot=$false) {
    $script:queue.Enqueue([pscustomobject]@{Fingerprint=$Fingerprint;Reboot=$Reboot;Count=[int][bool]$Fingerprint;Skipped=1})
}
function Invoke-FullPass($ForcePass,$Hash) {
    if ($Hash -ne $engineHash) { throw 'wrong engine' }
    $script:calls+=@([bool]$ForcePass)
    if ($interrupted) { throw 'fixture failed' }
    return $script:queue.Dequeue()
}
function Test-JobCancelled($Job) { return $script:cancel }
function Test-RebootNeeded { return $script:pending }
function Get-BootTime { return $script:boot }
function Set-MaintenanceTask($Name) { $script:registered=$true }
function Remove-MaintenanceTask($Name) { $script:registered=$false }
function Test-ReparoWorkstation { return $true }
function Wait-RestartConsent($Job,$End) { return (-not $script:defer) }
function Request-MaintenanceRestart { $script:restartCount++ }
function Get-ScheduledTask { return $script:fakeTask }
function Expect-Stop($Job,$Resume,$Reason) {
    $problem=$null
    try { Invoke-CatchUpLoop $Job $Resume } catch { $problem=$_.Exception.Message }
    Assert-Case ($problem -like "*$Reason*" -and $Job.State -eq 'Stopped' -and -not $script:registered) "Stop on $Reason ($problem)"
}
try {
    Reset-Simulation
    Add-Pass 'KB1+Browser' $true
    Add-Pass 'KB2+Editor' $true
    Add-Pass 'Player'
    Add-Pass ''
    $job=New-CatchUpJob
    Invoke-CatchUpLoop $job $false
    Assert-Case ($registered -and $restartCount -eq 1 -and $job.State -eq 'Restarting') 'Checkpoint before first reboot'
    Invoke-CatchUpLoop $job $true
    Assert-Case ($calls.Count -eq 1 -and $restartCount -eq 1) 'Reject same-boot replay'
    $boot+=1000
    $job=Read-MaintenanceJson $stateFile
    Invoke-CatchUpLoop $job $true
    $boot+=1000
    $job=Read-MaintenanceJson $stateFile
    Invoke-CatchUpLoop $job $true
    Assert-Case ($restartCount -eq 2 -and $calls.Count -eq 4 -and $calls -notcontains $true -and $job.State -eq 'Complete' -and -not $registered -and $job.History.Count -eq 4) 'Two simulated reboots, four full normal passes, cleanup'
    Reset-Simulation
    $AutoRestart=$false; $Aggressive=$true
    Add-Pass 'KB1' $true
    $job=New-CatchUpJob
    Invoke-CatchUpLoop $job $false
    Assert-Case ($job.State -eq 'Waiting' -and $calls[0] -and $restartCount -eq 0) 'Force is independent of restart permission'
    $cancel=$true
    Invoke-CatchUpLoop $job $true
    Assert-Case ($job.State -eq 'Cancelled' -and -not $registered -and $restartCount -eq 0) 'Cancellation before resume'
    Reset-Simulation
    $pending=$true
    $job=New-CatchUpJob
    Invoke-CatchUpLoop $job $false
    $boot+=1000
    Expect-Stop $job $true 'still pending'
    Assert-Case ($restartCount -eq 1 -and $calls.Count -eq 0) 'Existing unsatisfied restart cannot loop'
    Reset-Simulation
    Add-Pass 'Stuck'; Add-Pass 'Stuck'
    Expect-Stop (New-CatchUpJob) $false 'Same updates'
    Reset-Simulation
    $Limit=1
    Add-Pass 'A' $true; Add-Pass 'B' $true
    $job=New-CatchUpJob
    Invoke-CatchUpLoop $job $false
    $boot+=1000
    Expect-Stop $job $true 'Restart limit'
    Assert-Case ($restartCount -eq 1) 'One restart at configured limit'
    Reset-Simulation
    1..10 | ForEach-Object { Add-Pass "pass-$_" }
    Expect-Stop (New-CatchUpJob) $false 'Ten passes'
    Reset-Simulation
    $job=New-CatchUpJob; $job.Controller='new'
    Expect-Stop $job $true 'version changed'
    $job=New-CatchUpJob; $job.Created=1
    Expect-Stop $job $true 'expired'
    $interrupted=$true
    Expect-Stop (New-CatchUpJob) $false 'fixture failed'
    Assert-Case ($restartCount -eq 0) 'Failure cannot request restart'
    Reset-Simulation
    $defer=$true; Add-Pass 'Defer' $true
    $job=New-CatchUpJob
    Invoke-CatchUpLoop $job $false
    Assert-Case ($job.State -eq 'Waiting' -and $restartCount -eq 0) 'Declining countdown pauses for manual restart'
    $id='a'*32
    Assert-Case ((Get-MaintenanceArguments "Reparo-CatchUp-$id") -ceq "Resume $id") 'Bound continuation arguments'
    $fakeTask=[pscustomobject]@{TaskName="Reparo-CatchUp-$id";Principal=@{UserId=$sid};Description='Unrelated';Actions=@()}
    $blocked=$false
    try { Get-MaintenanceTask "Reparo-CatchUp-$id" } catch { $blocked=$_.Exception.Message -like '*different task*' }
    Assert-Case $blocked 'Refuse a foreign task'
    $schedule=@{Enabled=$true;Minute=120;Minutes=90}
    Assert-Case ((Get-WindowEnd $schedule ([datetime]'2026-01-01T03:29')) -eq [datetime]'2026-01-01T03:30') '90-minute pass may start before cutoff'
    Assert-Case (-not (Get-WindowEnd $schedule ([datetime]'2026-01-01T03:30'))) '90-minute cutoff is exclusive'
    $schedule=@{Enabled=$true;Minute=1410;Minutes=60}
    Assert-Case ((Get-WindowEnd $schedule ([datetime]'2026-01-01T00:13')) -eq [datetime]'2026-01-01T00:30') 'Midnight-spanning schedule'
    Assert-Case (-not (Get-WindowEnd $schedule ([datetime]'2026-01-01T00:30'))) 'Exclusive window end'
    $schedule.Enabled=$false
    Assert-Case (-not (Get-WindowEnd $schedule ([datetime]'2026-01-01T00:01'))) 'No maintenance by default'
    $view=[pscustomobject]@{
        schema='reparo-repair/1';host=$env:COMPUTERNAME;source=@{sha256=$engineHash}
        parent=@{execution_finished=$true;reported_status='COMPLETE'};finality=@{settled=$true}
        counts=@{failed=0;blocked=0;pending_unknown=0;evidence_gaps=0;confirmed_changes=0}
        consequences=@{os_reboot='not-observed'};evidence_health='complete';records=[pscustomobject]@{}
        desktop_report=@{Updated=@();Skipped=@()};desktop_sources=@('windows','winget','msstore')
    }
    Assert-Case ((Read-PassResult $view $engineHash 0).Count -eq 0) 'Verified empty pass'
    $view.desktop_report.Updated=@(@{Software='Browser';Version='2';CurrentVersion='1';Method='winget'})
    $view.consequences.installer_restart='required'
    $pass=Read-PassResult $view $engineHash 0
    Assert-Case ($pass.Fingerprint -and $pass.Count -eq 1 -and $pass.Reboot) 'Installer restart and package changes count'
    foreach($fault in 'failed','blocked','pending_unknown','evidence_gaps','source','hash','exit') {
        $v=$view|ConvertTo-Json -Depth 8|ConvertFrom-Json
        $exit=0
        switch ($fault) {
            'source' {$v.desktop_sources=@('winget','windows')}
            'hash' {$v.source.sha256='other'}
            'exit' {$exit=1}
            default {$v.counts.$fault=1}
        }
        $rejected=$false
        try { Read-PassResult $v $engineHash $exit | Out-Null } catch { $rejected=$true }
        Assert-Case $rejected "Reject incomplete pass $fault"
    }
    $script:ReparoConsumedRules=@()
    $script:ReparoDesktopSkipped=@()
    $script:ReparoDesktopSources=@()
    $script:skips=@()
    function Add-ReparoSummaryRecord { param($Bucket,$Software,$CurrentVersion,$Version,$Method,$PackageId,$Reason) $script:skips+=$Reason }
    $rows=@(Read-ReparoDesktopDiscovery winget winget @{Output=@('Test Browser   My.Browser    1.1  1.2 winget','1 upgrade available.');ExitCode=0})
    Assert-Case ($rows.Count -eq 1 -and 'winget' -in $script:ReparoDesktopSources) 'Parsed inventory evidence'
    [void](Read-ReparoDesktopDiscovery msstore msstore @{Output=@('unreadable');ExitCode=0})
    Assert-Case ('msstore' -notin $script:ReparoDesktopSources) 'Unreadable inventory is not empty'
    Assert-Case ($script:skips.Count -eq 1 -and $script:skips[0] -like 'Incomplete source*') 'Incomplete inventory gets an actionable result'
    $one='Demo   Some.App   1.0   2.0 msstore'
    foreach ($case in @(
        @{Output=@($one,$one,'2 upgrades available.');ExitCode=0}
        @{Output=@($one,'1 upgrade available.');ExitCode=1}
        @{Output=@($one.Replace('msstore','winget'),'1 upgrade available.');ExitCode=0}
        @{Output=@($one.Replace('2.0','2.0...'),'1 upgrade available.');ExitCode=0}
    )) {
        $script:skips=@()
        $unsafe=@(Read-ReparoDesktopDiscovery msstore 'winget/msstore' $case)
        Assert-Case (!$unsafe.Count -and $script:skips.Count -eq 1 -and 'msstore' -notin $script:ReparoDesktopSources) 'Duplicate, failed, wrong-source or truncated inventory cannot launch an installer'
    }
    $script:skips=@()
    [void](Read-ReparoDesktopDiscovery msstore 'winget/msstore' @{Output=@('No available upgrade found.');ExitCode=0})
    Assert-Case ('msstore' -in $script:ReparoDesktopSources -and !$script:skips.Count) 'A verified empty inventory remains clean'
    $rule=@{Key='winget:My.Browser';Mode='Once'}
    $Preview=$true
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 0 -and -not $script:ReparoConsumedRules) 'Preview preserves one-shot rule'
    $Preview=$false
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 0 -and $script:ReparoConsumedRules.Count -eq 1) 'Skip once consumed only by a matching pass'
    $rule.Mode='Version';$rule.Version='1.3'
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 1) 'Different version allowed'
    $rule.Version='1.2'
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 0) 'Ignored version skipped'
    $rule.Mode='Always'
    Assert-Case (@(Select-ReparoDesktopRows msstore $rows @($rule)).Count -eq 1) 'No cross-source matching'
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 0 -and $script:skips.Count -eq 4) 'Permanent exclusion and reasons'
    $rule.Mode='Lock'; $rule.Version='1.1'
    $script:ReparoTargets=@('winget:My.Browser')
    $script:ReparoLockedSelections=@()
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule) -Explicit).Count -eq 0 -and $script:skips[-1] -like 'Version locked to 1.1*' -and $script:ReparoLockedSelections -contains 'winget:My.Browser') 'Explicit request cannot defeat an installed-version lock'
    $rule.Version='0.9'
    Assert-Case (@(Select-ReparoDesktopRows winget $rows @($rule)).Count -eq 0 -and $script:skips[-1] -like '*Found 1.1*') 'External changes reported without automatic downgrade or update'
    Assert-Case (@(Select-ReparoDesktopRows msstore $rows @($rule)).Count -eq 1) 'A hold is source-specific'
    $script:ReparoTargets=@()
    Reset-Simulation
    $scheduleFile=$stateFile
    $now=Get-Date
    $schedule=@{Enabled=$true;Minute=$now.Hour*60+$now.Minute;Minutes=60;Force=$true;Reboot=$false;Owner=$sid}
    Write-MaintenanceJson $scheduleFile $schedule
    Add-Pass 'daily' $true
    Invoke-DailyMaintenance
    Assert-Case ($script:calls.Count -eq 1 -and $script:calls[0] -and $restartCount -eq 0) 'Scheduled Force does not imply restart'
    $schedule.Reboot=$true
    Write-MaintenanceJson $scheduleFile $schedule
    Add-Pass 'daily' $true
    Invoke-DailyMaintenance
    Assert-Case ($restartCount -eq 1) 'Scheduled restart needs explicit permission and a valid window'
    $schedule.Minute=($schedule.Minute+300)%1440
    Write-MaintenanceJson $scheduleFile $schedule
    Invoke-DailyMaintenance
    Assert-Case ($script:calls.Count -eq 2) 'Outside window does nothing'
    $schedule.Minute=$now.Hour*60+$now.Minute
    $schedule.Owner='other'
    Write-MaintenanceJson $scheduleFile $schedule
    Invoke-DailyMaintenance
    Assert-Case ($script:calls.Count -eq 2) 'Foreign account cannot inherit daily schedule'
    # Exercise child launch, arguments, PID filtering and actual serialized receipts.
    # This stub is deliberately local to this scope. Never start the real updater.
    & {
        function Start-MaintenanceWorker($Start) {
            if ($Start.FileName -ne 'fixture.exe' -or $Start.Arguments -notlike '* -Update -LogRoot *' -or $Start.Arguments -match 'AllowReboot|Force' -or
                !$Start.CreateNoWindow -or $Start.UseShellExecute -or $Start.WindowStyle -ne 'Hidden') {
                throw "Unexpected launch $($Start.Arguments)"
            }
            $child=[pscustomobject]@{Id=66;ExitCode=0}
            $child|Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {}
            $child|Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
            return $child
        }
        $fnTree=[Management.Automation.Language.Parser]::ParseFile($controller,[ref]$null,[ref]$null)
        $fn=$fnTree.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-FullPass'},$true)
        . ([scriptblock]::Create($fn.Extent.Text))
        $root=$stateFile+'.d'
        $logs=Join-Path $root 'Logs'
        [void][IO.Directory]::CreateDirectory($logs)
        $run="reparo_$($env:COMPUTERNAME)_66_fixture"
        $view|Add-Member -NotePropertyName run_id -NotePropertyValue $run
        $receipt=Join-Path $logs ($run+'_repair.json')
        try {
            Write-MaintenanceJson $receipt $view
            $read=Invoke-FullPass $false $engineHash
            Assert-Case ($read.Receipt -eq $run -and $read.Count -eq 1) 'Normal worker receipt selected by run and process identity'
        } finally {
            if ([IO.File]::Exists($receipt)) { [IO.File]::Delete($receipt) }
            [IO.Directory]::Delete($logs,$false)
            [IO.Directory]::Delete($root,$false)
        }
    }
    # End the script before any maintenance dispatch even if the guard regresses.
    $prefix=[IO.File]::ReadAllText($engine).Split([string[]]@('# Restrict the target first.'),[StringSplitOptions]::None)
    if ($prefix.Count -ne 2) { throw 'Argument guard not found.' }
    $guard=[scriptblock]::Create($prefix[0]+"throw 'fell through'")
    foreach ($bad in @(@{CatchUp=$true;App='x'},@{CatchUp=$true;MaxReboots=2},@{CatchUp=$true;CatchUpStatus=$true},
        @{CatchUp=$false},@{MaxReboots=2},@{CancelCatchUp=$true;AllowReboot=$true},@{StartWithWindows='Status';Force=$true})) {
        $failed=$false
        try { & $guard @bad } catch { $failed=$_.Exception.Message -match 'CatchUp|separately|requires -AllowReboot' }
        Assert-Case $failed 'Reject mixed scope before any work'
    }
} finally {
    if ([IO.File]::Exists($stateFile)) { [IO.File]::Delete($stateFile) }
}
