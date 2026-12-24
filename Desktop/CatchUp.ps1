#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('CatchUp','ResumeCatchUp','CatchUpStatus','CancelCatchUp','Scheduled','SetSchedule','RemoveSchedule','ArmOnce','RemoveOnce')][string]$Mode,
    [switch]$AutoRestart,[switch]$Aggressive,[switch]$Plan,
    [ValidateRange(1,10)][int]$Limit=5,[string]$RunId,
    [ValidateRange(0,1439)][int]$Minute=120,[ValidateRange(30,360)][int]$Minutes=120,
    [long]$Due,[string]$Ticket,[ValidateRange(0,1)][int]$Wake=1,
    [string]$Owner
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$programs=[Environment]::GetFolderPath('ProgramFiles')
$root=Join-Path $programs 'Reparo Maintenance'
$stateFile=Join-Path $root 'catchup.json'
$engine=Join-Path $PSScriptRoot 'Reparo.ps1'
$shell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$jobScript=$PSCommandPath
$launcher=Join-Path $PSScriptRoot 'Reparo.Background.exe'
$active=@('Running','Waiting','Countdown','Restarting')

function Write-MaintenanceJson($Path,$Data) {
    $temporary=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try {
        $bytes=[Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Depth 8))
        $stream=[IO.File]::Open($temporary,'CreateNew','Write','None')
        try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary,$Path,[NullString]::Value) }
        else { [IO.File]::Move($temporary,$Path) }
    } finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
}

function Read-MaintenanceJson($Path) {
    if ([IO.File]::Exists($Path)) { return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop) }
}

function Get-MaintenanceTask($Name) {
    # Enumerate the root to distinguish a missing task from a failed query.
    $task=Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object TaskName -EQ $Name
    if ($task) {
        $principal=$task.Principal.UserId
        if ($principal -and $principal -notlike 'S-1-*') {
            $principal=([Security.Principal.NTAccount]$principal).Translate([Security.Principal.SecurityIdentifier]).Value
        }
        if ($principal -ne $sid -or $task.Description -ne "Reparo Desktop Preview / $Name / $sid" -or
            @($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -ne $launcher -or
            $task.Actions[0].Arguments -ne (Get-MaintenanceArguments $Name)) {
            throw 'A different task already uses this name. No action taken.'
        }
    }
    return $task
}

function Get-MaintenanceArguments($Name) {
    if ($Name -eq "Reparo-Daily-$sid") { return 'Scheduled' }
    if ($Name -cnotmatch '\AReparo-CatchUp-([a-f0-9]{32})\z') { throw 'Invalid continuation ID.' }
    return 'Resume '+$Matches[1]
}

function Set-MaintenanceTask($Name,$At=$null) {
    $old=Get-MaintenanceTask $Name
    if ($null -eq $At -and $old) { return }
    $trigger=if ($null -eq $At) { New-ScheduledTaskTrigger -AtLogOn -User $sid }
             else { New-ScheduledTaskTrigger -Daily -At ([datetime]::Today.AddMinutes($At)) }
    if (![IO.File]::Exists($launcher)) { throw 'The Reparo background launcher is missing. Repair Reparo.' }
    $action=New-ScheduledTaskAction -Execute $launcher -Argument (Get-MaintenanceArguments $Name) -WorkingDirectory ([Environment]::SystemDirectory)
    $principal=New-ScheduledTaskPrincipal -UserId $sid -LogonType Interactive -RunLevel Highest
    $settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName $Name -TaskPath '\' -Description "Reparo Desktop Preview / $Name / $sid" -Trigger $trigger -Action $action -Principal $principal -Settings $settings -Force:([bool]$old) -ErrorAction Stop | Out-Null
    $check=Get-MaintenanceTask $Name
    if (-not $check -or $check.State -eq 'Disabled' -or $check.Principal.LogonType -ne 'Interactive' -or
        $check.Principal.RunLevel -ne 'Highest' -or @($check.Triggers).Count -ne 1) { throw 'Could not verify the maintenance task.' }
    if ($null -ne $At) {
        $start=[datetime]$check.Triggers[0].StartBoundary
        if ($start.Hour*60+$start.Minute -ne $At) { throw 'The saved schedule time did not match.' }
    }
}

function Remove-MaintenanceTask($Name) {
    if (Get-MaintenanceTask $Name) {
        Unregister-ScheduledTask -TaskName $Name -TaskPath '\' -Confirm:$false -ErrorAction Stop
        if (Get-MaintenanceTask $Name) { throw "Remove the remaining task $Name before retrying." }
    }
}

function Test-ReparoWorkstation {
    return ([Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\ProductOptions','ProductType','') -eq 'WinNT')
}

function Get-ReparoOnceTask($Name,$Exe) {
    $task=Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object TaskName -EQ $Name
    if ($task) {
        $user=$task.Principal.UserId
        if ($user -notlike 'S-1-*') { $user=([Security.Principal.NTAccount]$user).Translate([Security.Principal.SecurityIdentifier]).Value }
        if ($user -ne $sid -or $task.Description -cne "Reparo one-time update / $sid" -or
            $task.Principal.LogonType -ne 'Interactive' -or $task.Principal.RunLevel -ne 'Limited' -or
            @($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -ne $Exe -or
            $task.Actions[0].Arguments -cnotmatch '^--scheduled [a-f0-9]{32}$') {
            throw 'A different task is using this name. No action taken.'
        }
    }
    return $task
}

function Set-ReparoOnce {
    if ($Ticket -cnotmatch '^[a-f0-9]{32}$' -or $Owner -ne $sid) { throw 'Invalid one-time request.' }
    $name="Reparo-Once-$sid"
    $exe=Join-Path $PSScriptRoot 'Reparo.Desktop.exe'
    $old=Get-ReparoOnceTask $name $exe
    if ($Mode -eq 'RemoveOnce') {
        if ($old -and $old.Actions[0].Arguments -ceq "--scheduled $Ticket") {
            Unregister-ScheduledTask -TaskName $name -TaskPath '\' -Confirm:$false -ErrorAction Stop
            if (Get-ReparoOnceTask $name $exe) { throw 'Wake trigger remains registered.' }
        }
        return
    }
    $at=[DateTimeOffset]::FromUnixTimeSeconds($Due)
    $now=[DateTimeOffset]::UtcNow
    if ($at -le $now -or $at -gt $now.AddDays(31)) { throw 'Invalid scheduled time.' }
    $trigger=New-ScheduledTaskTrigger -Once -At $at.LocalDateTime
    $trigger.StartBoundary=$at.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture)
    $trigger.EndBoundary=$at.AddMinutes(30).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture)
    $action=New-ScheduledTaskAction -Execute $exe -Argument "--scheduled $Ticket" -WorkingDirectory ([Environment]::SystemDirectory)
    $principal=New-ScheduledTaskPrincipal -UserId $sid -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -WakeToRun:([bool]$Wake) -ExecutionTimeLimit ([TimeSpan]::Zero) -DeleteExpiredTaskAfter ([TimeSpan]::FromMinutes(5))
    Register-ScheduledTask -TaskName $name -TaskPath '\' -Description "Reparo one-time update / $sid" -Trigger $trigger -Action $action -Principal $principal -Settings $settings -Force:([bool]$old) -ErrorAction Stop | Out-Null
    $check=Get-ReparoOnceTask $name $exe
    if (-not $check -or $check.State -eq 'Disabled' -or @($check.Triggers).Count -ne 1 -or
        $check.Actions[0].Arguments -cne "--scheduled $Ticket" -or $check.Settings.WakeToRun -ne [bool]$Wake -or
        [DateTimeOffset]::Parse($check.Triggers[0].StartBoundary).ToUnixTimeSeconds() -ne $Due) { throw 'One-time task verification failed.' }
}

function Get-WindowEnd($Schedule,[datetime]$Now) {
    if (-not $Schedule.Enabled) { return }
    $start=$Now.Date.AddMinutes($Schedule.Minute)
    if ($start -gt $Now) { $start=$start.AddDays(-1) }
    $end=$start.AddMinutes($Schedule.Minutes)
    if ($Now -lt $end) { return $end }
}

function Save-DailyPlan {
    $name="Reparo-Daily-$sid"
    $prior=Read-MaintenanceJson $scheduleFile
    if ($Mode -eq 'RemoveSchedule') {
        Remove-MaintenanceTask $name
        if ([IO.File]::Exists($scheduleFile)) { [IO.File]::Delete($scheduleFile) }
        return
    }
    if ($Minute%30 -or $Minutes -notin @(30,60,90,120,180,240,360)) { throw 'Invalid window.' }
    $next=[ordered]@{Enabled=$true;Minute=$Minute;Minutes=$Minutes;Force=[bool]$Aggressive;Reboot=[bool]$AutoRestart;Owner=$sid}
    try {
        Set-MaintenanceTask $name $Minute
        Write-MaintenanceJson $scheduleFile $next
    } catch {
        if ($prior) { Set-MaintenanceTask $name $prior.Minute } else { Remove-MaintenanceTask $name }
        throw
    }
}

function Test-RebootNeeded {
    $pending=(New-Object -ComObject Microsoft.Update.SystemInfo).RebootRequired
    if ($null -eq $pending) { throw 'Cannot verify reboot status.' }
    return ($pending -or
        (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
        (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'))
}

function Get-BootTime {
    $boot=(Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
    if (-not $boot) { throw 'Cannot verify the Windows boot time.' }
    return [DateTimeOffset]::new($boot).ToUnixTimeSeconds()
}

function Read-PassResult($View,$Hash,$ExitCode) {
    $counts=$View.counts
    if ($null -eq $ExitCode -or $ExitCode -ne 0 -or $View.schema -ne 'reparo-repair/1' -or
        $View.source.sha256 -ne $Hash -or $View.host -ne $env:COMPUTERNAME -or
        $View.parent.execution_finished -ne $true -or $View.parent.reported_status -ne 'COMPLETE' -or
        $View.evidence_health -ne 'complete' -or $View.finality.settled -ne $true -or
        $counts.failed -ne 0 -or $counts.blocked -ne 0 -or $counts.pending_unknown -ne 0 -or $counts.evidence_gaps -ne 0 -or
        $View.consequences.os_reboot -notin @('new','pre-existing','not-observed') -or -not $View.desktop_report) {
        throw 'Failed, blocked, incomplete or unverified pass. Review maintenance history before retrying.'
    }
    foreach ($source in 'windows','winget','msstore') {
        if ($source -notin $View.desktop_sources) { throw "Incomplete $source scan. Review maintenance history." }
    }
    $changed=@(foreach ($row in $View.desktop_report.Updated) {
        "$($row.Method)|$($row.Software)|$($row.CurrentVersion)|$($row.Version)"
    })
    $changed+=@(foreach ($item in $View.records.PSObject.Properties) {
        $r=$item.Value
        if ($r.delta.effect -eq 'version-change') { "$($r.backend)|$($r.package)|$($r.delta.old)|$($r.delta.new)" }
    })
    if ($counts.confirmed_changes -gt 0 -and -not $changed) { throw 'Change details missing.' }
    $fingerprint=''
    if ($changed.Count) {
        $sha=[Security.Cryptography.SHA256]::Create()
        try { $fingerprint=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((($changed|Sort-Object) -join [char]10)))) }
        finally { $sha.Dispose() }
    }
    return [pscustomobject]@{
        Fingerprint=$fingerprint;Count=$changed.Count;Skipped=@($View.desktop_report.Skipped).Count
        Reboot=($View.consequences.os_reboot -in @('new','pre-existing') -or $View.consequences.installer_restart -eq 'required')
        Receipt=$View.run_id;SkippedOnce=@($View.desktop_consumed | Where-Object { $_ })
    }
}

function Start-MaintenanceWorker([Diagnostics.ProcessStartInfo]$Start) {
    return [Diagnostics.Process]::Start($Start)
}

function Invoke-FullPass([bool]$ForcePass,$Hash) {
    $flag=if ($ForcePass) { '-Force' } else { '-Update' }
    $logs=Join-Path $root 'Logs'
    # Never pass automatic restart permission to the child. Save a checkpoint
    # only after the entire pass and its terminal receipt have been verified.
    $argsText='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$engine+'" '+$flag+' -LogRoot "'+$logs+'"'
    $began=[datetime]::UtcNow.AddSeconds(-2)
    $previousController=$env:REPARO_DIAGNOSTIC_CONTROLLER
    try {
        $env:REPARO_DIAGNOSTIC_CONTROLLER=if ($Mode -eq 'Scheduled') {'scheduled'} else {'catch-up'}
        $start=[Diagnostics.ProcessStartInfo]::new($shell,$argsText)
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        $start.WindowStyle='Hidden'
        $start.WorkingDirectory=[Environment]::SystemDirectory
        $worker=Start-MaintenanceWorker $start
    } finally { $env:REPARO_DIAGNOSTIC_CONTROLLER=$previousController }
    try {
        $worker.WaitForExit()
        $files=@(Get-ChildItem -LiteralPath $logs -File -Filter "reparo_$($env:COMPUTERNAME)_$($worker.Id)_*_repair.json" |
            Where-Object LastWriteTimeUtc -GE $began)
        if ($files.Count -ne 1) { throw 'Missing or ambiguous final receipt. Inspect the logs before retrying.' }
        $view=Read-MaintenanceJson $files[0].FullName
        if ($view.run_id+'_repair.json' -ne $files[0].Name) { throw 'Run ID mismatch.' }
        return Read-PassResult $view $Hash $worker.ExitCode
    } finally { $worker.Dispose() }
}

function New-CatchUpJob {
    [pscustomobject][ordered]@{
        Id=[guid]::NewGuid().ToString('N');Owner=$sid;State='Running';Message='Starting'
        Passes=0;Restarts=0;Limit=$Limit;Aggressive=[bool]$Aggressive;AutoRestart=[bool]$AutoRestart
        Engine=$engineHash;Controller=$runnerHash;Created=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        Boot=0;History=@();LastRestartPass=-1;ResumeTask=$false
    }
}

function Set-JobState($Job,$State,$Message) {
    $Job.State=$State
    $Job.Message=$Message
    # Keep transitions with the checkpoint even when there is no running tray.
    try {
        $step=[ordered]@{utc=[DateTime]::UtcNow.ToString('o'); state=$State; pass=$Job.Passes; restarts=$Job.Restarts}
        $prior=@($Job.Timeline | Where-Object { $_ } | Select-Object -Last 63)
        $Job | Add-Member -NotePropertyName Timeline -NotePropertyValue ($prior+@($step)) -Force
    } catch {}
    Write-MaintenanceJson $stateFile $Job
    Write-Host ("Catch Up | {0} | Pass {1} | Restarts {2}/{3} | {4}" -f $State,$Job.Passes,$Job.Restarts,$Job.Limit,$Message)
}

function Stop-CatchUp($Job,$State,$Reason) {
    Set-JobState $Job $State $Reason
    if ($Job.ResumeTask) {
        Remove-MaintenanceTask ("Reparo-CatchUp-"+$Job.Id)
        $Job.ResumeTask=$false
        Write-MaintenanceJson $stateFile $Job
    }
}

function Test-JobCancelled($Job) {
    return [IO.File]::Exists((Join-Path $root ('cancel-'+$Job.Id)))
}

function Request-MaintenanceRestart {
    if (-not (Test-ReparoWorkstation)) { throw 'Automatic restart disabled for this computer role.' }
    if ((Get-Process -Name 'winget','setup','TiWorker','UpdateAssistant','Windows10UpgraderApp' -ErrorAction SilentlyContinue) -or
        (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress' -ErrorAction Stop)) {
        throw 'Automatic restart deferred because an installer is active. Check maintenance history.'
    }
    # Nonzero shutdown.exe timeouts imply forced closure. Count down in the
    # controller and request a non-forced restart only after the final check.
    & (Join-Path ([Environment]::SystemDirectory) 'shutdown.exe') /r /t 0
    if ($LASTEXITCODE -ne 0) { throw 'Windows declined the restart. Review pending work.' }
}

function Wait-RestartConsent($Job,$End) {
    if (-not (Test-ReparoWorkstation)) { return $false }
    Add-Type -AssemblyName System.Windows.Forms
    $notice=[Windows.Forms.Form]::new()
    try {
        $notice.Text='Reparo'
        $notice.StartPosition='CenterScreen'
        $notice.FormBorderStyle='FixedDialog'
        $notice.MinimizeBox=$false
        $notice.MaximizeBox=$false
        $notice.TopMost=$true
        $notice.ClientSize=[Drawing.Size]::new(400,100)
        $notice.BackColor=[Drawing.Color]::FromArgb(86,22,36)
        $label=[Windows.Forms.Label]::new()
        $label.ForeColor=[Drawing.Color]::Cornsilk
        $label.SetBounds(16,16,368,24)
        $cancel=[Windows.Forms.Button]::new()
        $cancel.Text='Cancel restart'
        $cancel.BackColor=[Drawing.Color]::Cornsilk
        $cancel.SetBounds(238,52,144,32)
        $cancel.add_Click({$notice.Close()})
        $notice.Controls.AddRange(@($label,$cancel))
        $notice.Show()
        $clock=[Diagnostics.Stopwatch]::StartNew()
        while ($clock.Elapsed.TotalSeconds -lt 30) {
            $label.Text="Windows will restart in $([Math]::Ceiling(30-$clock.Elapsed.TotalSeconds)) seconds. Save your work."
            [Windows.Forms.Application]::DoEvents()
            if (-not $notice.Visible -or ($Job -and (Test-JobCancelled $Job)) -or ($End -and (Get-Date) -ge $End)) { return $false }
            Start-Sleep -Milliseconds 200
        }
        [Windows.Forms.Application]::DoEvents()
        if (-not $notice.Visible) { return $false }
    } finally { $notice.Dispose() }
    if ($Job -and (Test-JobCancelled $Job)) { return $false }
    if ($End -and (Get-Date) -ge $End) { return $false }
    return $true
}

function Wait-ForBoot($Job) {
    if ($Job.Restarts -ge $Job.Limit) { throw 'Restart limit reached. Review the remaining updates.' }
    if ($Job.LastRestartPass -eq $Job.Passes) { throw 'A restart is still pending after reboot. Review Windows Update.' }
    $Job.LastRestartPass=$Job.Passes
    $Job.Boot=Get-BootTime
    $Job.ResumeTask=$true
    Set-JobState $Job Running 'Registering a temporary sign-in task.'
    Set-MaintenanceTask ("Reparo-CatchUp-"+$Job.Id)
    if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Cancelled before restart.'; return }
    if (-not $Job.AutoRestart -or -not (Test-ReparoWorkstation)) {
        Set-JobState $Job Waiting 'Restart manually, then sign back in with this account to continue.'
        return
    }
    Set-JobState $Job Countdown 'Restart pending. Cancel now to stop Catch Up.'
    $allow=Wait-RestartConsent $Job $null
    if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Cancelled before restart.'; return }
    if (-not $allow) { Set-JobState $Job Waiting 'Restart deferred. Sign back in after a manual restart.'; return }
    Set-JobState $Job Restarting 'Sign back in to continue. If Windows blocks the restart, restart manually.'
    if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Cancelled before restart.'; return }
    Request-MaintenanceRestart
}

function Invoke-CatchUpLoop($Job,[bool]$Resume) {
    try {
        if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Cancelled.'; return }
        if ($Job.Owner -ne $sid -or $Job.Engine -ne $engineHash -or $Job.Controller -ne $runnerHash) { throw 'Account or installed version changed. Start a new run.' }
        if ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-$Job.Created -gt 86400) { throw 'Catch Up expired after 24 hours.' }
        if ($Resume) {
            if ($Job.State -notin @('Waiting','Restarting')) { throw 'Unexpected interruption. Review history before starting a new job.' }
            if ((Get-BootTime) -le ($Job.Boot+10)) { Write-Host 'Still waiting for a new Windows boot.'; return }
            $Job.Restarts++
            if ($Job.Restarts -gt $Job.Limit) { throw 'Restart limit exceeded.' }
        }
        Set-JobState $Job Running 'Checking for an existing Windows restart request.'
        if (Test-RebootNeeded) { Wait-ForBoot $Job; return }
        while ($Job.Passes -lt 10) {
            if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Cancelled between passes.'; return }
            if ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-$Job.Created -gt 86400) { throw 'Catch Up expired after 24 hours.' }
            $Job.Passes++
            Set-JobState $Job Running 'Updating Windows and applications. Current installers will finish before cancellation.'
            $pass=Invoke-FullPass $Job.Aggressive $Job.Engine
            $repeated=$pass.Fingerprint -and @($Job.History | Where-Object Fingerprint -EQ $pass.Fingerprint).Count
            $Job.History+=@($pass)
            if (Test-JobCancelled $Job) { Stop-CatchUp $Job Cancelled 'Current pass finished. No further work scheduled.'; return }
            if ($repeated) { throw 'Same updates reported again. Stopped to avoid a loop.' }
            if ($pass.Reboot -or (Test-RebootNeeded)) { Wait-ForBoot $Job; return }
            if (-not $pass.Count) {
                Stop-CatchUp $Job Complete "No further changes reported. Last pass skipped $($pass.Skipped). See History for details."
                return
            }
        }
        throw 'Ten passes reached. Inspect history before starting another run.'
    } catch {
        Stop-CatchUp $Job Stopped $_.Exception.Message
        throw
    }
}

function Invoke-DailyMaintenance {
    $schedule=Read-MaintenanceJson $scheduleFile
    $end=Get-WindowEnd $schedule (Get-Date)
    if (-not $end -or $schedule.Owner -ne $sid) { return }
    $result=Invoke-FullPass $schedule.Force $engineHash
    if ($schedule.Reboot -and ($result.Reboot -or (Test-RebootNeeded)) -and (Get-Date).AddMinutes(1) -lt $end) {
        if (Wait-RestartConsent $null $end) { Request-MaintenanceRestart }
    }
}

# Dispatch. Preview and status never write a checkpoint or register a task.
if ($Plan) {
    if ($Mode -ne 'CatchUp') { throw 'Preview requires CatchUp.' }
    Write-Output "Preview only. Repeat Windows and app updates together. Force=$([bool]$Aggressive). Automatic restarts=$([bool]$AutoRestart)."
    Write-Output "Resume at your next sign-in after reboot. Limit $Limit restarts, 10 passes and 24 hours. Stop on failure or stalled progress."
    return
}
if ($Mode -eq 'CatchUpStatus') {
    $job=Read-MaintenanceJson $stateFile
    if ($job) { $job | Format-List Id,State,Message,Passes,Restarts,Limit,Aggressive,AutoRestart,History }
    else { Write-Output 'No Catch Up job recorded.' }
    return
}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$sid=$identity.User.Value
if (-not [Environment]::Is64BitProcess -or $PSScriptRoot -ne (Join-Path $programs 'Reparo') -or
    -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Reparo.Desktop.exe') -PathType Leaf) -or
    ((Get-Item -LiteralPath $PSScriptRoot).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Use the installed x64 Reparo app.'
}
if ((Get-Process -Id $PID).SessionId -eq 0 -or -not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run reparo in an administrator terminal in your signed-in Windows session.'
}
if ($Owner -and $Owner -ne $sid) { throw 'Elevation switched accounts. Use the same signed-in administrator account.' }
[void][IO.Directory]::CreateDirectory($root)
if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected maintenance folder.' }
if (-not (Test-ReparoWorkstation)) { $AutoRestart=$false }
$scheduleFile=Join-Path $root "schedule-$sid.json"
if ($Mode -eq 'CancelCatchUp') {
    $job=Read-MaintenanceJson $stateFile
    if (-not $job -or $job.State -notin $active) { Write-Output 'No active Catch Up job.'; return }
    if ($job.Owner -ne $sid) { throw 'Only the initiating account can cancel this job.' }
    [IO.File]::WriteAllText((Join-Path $root ('cancel-'+$job.Id)),'cancel')
}
try { $lock=[IO.File]::Open((Join-Path $root 'controller.lock'),'OpenOrCreate','ReadWrite','None') }
catch [IO.IOException] {
    if ($Mode -eq 'CancelCatchUp') { Write-Output 'Cancellation requested. Current installers will finish.'; return }
    throw 'Another maintenance controller is busy.'
}
try {
    $job=Read-MaintenanceJson $stateFile
    if ($Mode -in @('ArmOnce','RemoveOnce')) { Set-ReparoOnce; return }
    if ($Mode -in @('SetSchedule','RemoveSchedule')) { Save-DailyPlan; return }
    if ($Mode -eq 'CancelCatchUp') {
        if ($job.State -in $active -and $job.Owner -eq $sid -and (Test-JobCancelled $job)) { Stop-CatchUp $job Cancelled 'Cancelled. Check any interrupted installers before retrying.' }
        return
    }
    if ($Mode -eq 'ResumeCatchUp') {
        if (-not $job -or $job.Id -ne $RunId -or $job.Owner -ne $sid -or $job.State -notin $active) { throw 'This continuation is no longer active.' }
    } elseif ($job -and $job.State -in $active) { throw 'Catch Up already active. Check reparo -CatchUpStatus or use -CancelCatchUp.' }
    $engineHash=(Get-FileHash -LiteralPath $engine).Hash
    $runnerHash=(Get-FileHash -LiteralPath $jobScript).Hash
    if ($Mode -eq 'Scheduled') { Invoke-DailyMaintenance; return }
    if ($Mode -eq 'CatchUp') { $job=New-CatchUpJob }
    Invoke-CatchUpLoop $job ($Mode -eq 'ResumeCatchUp')
} finally { $lock.Dispose() }
