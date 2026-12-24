#Requires -Version 5.1
# Standalone update client for the Windows x64 desktop preview only.
[CmdletBinding()]
param(
    [ValidateSet('Enroll','Disable','Status','Check','VerifyPackage','Update','Automatic','Edge','Inspect','Desktop')]
    [string]$Mode='Status',
    [ValidatePattern('\A[A-F0-9]{64}\z')][string]$Approval,
    [ValidatePattern('\A[a-f0-9]{32}\z')][string]$Ticket,
    [ValidatePattern('\AS-1-5-21-[0-9-]{7,80}\z')][string]$Owner
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$taskName='Reparo-Desktop-Preview-Update'
$programs=[Environment]::GetFolderPath('ProgramFiles')
$root=Join-Path $programs 'Reparo Preview Updates'
$app=Join-Path $programs 'Reparo'
$desktop=Join-Path $app 'Reparo.Desktop.exe'
$client=Join-Path $root 'Update-ReparoPreview.ps1'
$systemShell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$background=Join-Path $app 'Reparo.Background.exe'
$command='Automatic'
$description='Update the Reparo desktop preview from the reviewed preview channel for this signed-in account.'
$channel='https://file.thetechnologist.io/reparo-preview'
$authority='https://raw.githubusercontent.com/16thdoc/Reparo/refs/heads/desktop-preview/deploy/DesktopPreview/channel.json'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$sid=$identity.User.Value
$session=(Get-Process -Id $PID).SessionId
$statePath=Join-Path $root 'last-check.json'
$recovery=Join-Path $root 'resume-tray.json'
$edgeAuthority='https://raw.githubusercontent.com/16thdoc/Reparo/refs/heads/desktop-edge/deploy/DesktopPreview/edge.json'
$desktopResult=Join-Path $root 'desktop-action.json'
$script:resumeDashboard=$false
$script:priorPayload=$null
$script:approvedPayload=$null
$floor=4
$script:phase='Preflight'

function Assert-LocalPath([string]$Path) {
    $item=[IO.Path]::GetFullPath($Path)
    if (-not $item.StartsWith($programs+'\',[StringComparison]::OrdinalIgnoreCase)) {throw 'Only managed Program Files paths are accepted.'}
    while ($item -and $item -ne $programs) {
        if ((Test-Path -LiteralPath $item) -and ((Get-Item -LiteralPath $item -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Redirected paths are not allowed.'
        }
        $item=[IO.Path]::GetDirectoryName($item)
    }
}

function Write-LocalJson([string]$Path,$Data) {
    Assert-LocalPath $Path
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try {
        $buffer=[Text.Encoding]::UTF8.GetBytes(($Data|ConvertTo-Json -Compress -Depth 5))
        $stream=[IO.File]::Open($temp,'CreateNew','Write','None')
        try {$stream.Write($buffer,0,$buffer.Length);$stream.Flush($true)} finally {$stream.Dispose()}
        if ([IO.File]::Exists($Path)) {[IO.File]::Replace($temp,$Path,[NullString]::Value)}
        else {[IO.File]::Move($temp,$Path)}
    } finally {if ([IO.File]::Exists($temp)) {[IO.File]::Delete($temp)}}
}

function Save-PreviewDiagnostic($Record) {
    # last-check.json is still the only scheduling input. Keep the timeline
    # bounded under the same Program Files lock without touching the task.
    try {
        $path=Join-Path $root 'diagnostics.json'
        Assert-LocalPath $path
        $events=@()
        if ([IO.File]::Exists($path) -and [IO.FileInfo]::new($path).Length -le 32768) {
            $prior=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path))
            $events=@($prior.events | Where-Object {$_} | Select-Object -Last 63)
        }
        $step=[ordered]@{checkedUtc=$Record.checkedUtc;mode=$Record.mode;state=$Record.state;phase=$Record.phase;durationMs=$Record.durationMs}
        Write-LocalJson $path @{events=($events+@($step))}
    } catch {}
}

function Read-PreviewPin([string]$Trusted,[string]$Published) {
    # A mirror compromise or a stray edit to the development branch alone cannot
    # introduce an elevated download. Both independent copies must match exactly.
    if (-not [string]::Equals($Trusted,$Published,[StringComparison]::Ordinal)) {throw 'Preview channel disagrees with the reviewed GitHub pin.'}
    $p=ConvertFrom-Json -InputObject $Trusted
    $names='schema,channel,platform,version,commit,installer,bytes,sha256,product,files,payloadSha256'
    if (($p.PSObject.Properties.Name -join ',') -cne $names -or
        ($p|ConvertTo-Json -Compress) -cne $Trusted.TrimEnd([char]10,[char]13) -or
        $p.schema -cne 'reparo-desktop-preview/1' -or $p.channel -cne 'preview' -or $p.platform -cne 'windows-x64' -or
        $p.commit -cnotmatch '\A[0-9a-f]{40}\z' -or $p.sha256 -cnotmatch '\A[A-F0-9]{64}\z' -or
        $p.payloadSha256 -cnotmatch '\A[A-F0-9]{64}\z' -or
        $p.product -cnotmatch '\A\{[A-F0-9]{8}(-[A-F0-9]{4}){3}-[A-F0-9]{12}\}\z' -or
        ($p.bytes -isnot [int] -and $p.bytes -isnot [long]) -or $p.bytes -lt 1MB -or $p.bytes -gt 250MB -or
        ($p.files -isnot [int] -and $p.files -isnot [long]) -or $p.files -lt 1 -or $p.files -gt 1500) {
        throw 'Malformed or out-of-scope preview metadata.'
    }
    $number=Get-PreviewNumber $p.version
    $expected="$channel/$($p.commit)/Reparo-$($p.version)-Setup-x64.exe"
    if ($p.installer -cne $expected) {throw 'Unapproved installer path.'}
    return $p
}

function Read-DevelopmentBuild {
    $script:phase='Independent review pin'
    $raw=Get-ChannelText $edgeAuthority
    $candidate=ConvertFrom-Json -InputObject $raw
    if ($candidate.commit -isnot [string]) {throw 'Invalid development source.'}
    if ($candidate.commit -cnotmatch '\A[0-9a-f]{40}\z') {throw 'Invalid development commit.'}
    $script:phase='Preview channel'
    return Read-PreviewPin $raw (Get-ChannelText "$channel/$($candidate.commit)/edge.json")
}

# Only the signed-in GUI may request an install of the exact offer it showed.
# The broker receives a digest and correlation ID, never a URI or a path.
function Get-OfferDigest($Pin) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try {return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($Pin|ConvertTo-Json -Compress)))).Replace('-','')}
    finally {$sha.Dispose()}
}

function Get-DesktopOffer($Installed,$Pin) {
    if (!$Installed) {throw 'The managed desktop is missing.'}
    $state=if ($Installed.Number -gt (Get-PreviewNumber $Pin.version)) {'Ahead'}
        elseif ((Get-UpdateDecision $Installed $Pin) -eq 'Upgrade') {'Available'} else {'Current'}
    return [ordered]@{channel='desktop-edge';state=$state;installed=$Installed.Version;available=$Pin.version;approval=(Get-OfferDigest $Pin)}
}

function Confirm-DesktopOffer($Installed,$Pin,[string]$Digest) {
    $offer=Get-DesktopOffer $Installed $Pin
    if ($offer.state -ne 'Available' -or $offer.approval -cne $Digest) {
        throw 'The approved offer changed. Check for updates again.'
    }
}

function Write-DesktopState([string]$State) {
    $record=[ordered]@{ticket=$Ticket;pid=$PID;state=$State;phase=$script:phase;checkedUtc=[datetime]::UtcNow.ToString('o')}
    Write-LocalJson $desktopResult $record
}

function Wait-DesktopExit {
    $items=@(Get-PreviewProcesses)
    if ($items.Count -ne 1 -or $items[0].SessionId -ne $session -or $items[0].UserName -ne $identity.Name) {return $false}
    # The original dashboard closes itself only after download and verification.
    # All other processes, active jobs and accounts block the install.
    # A disappearing process is not consent. Open the caller's unique local
    # event before publishing Ready and require an explicit acknowledgement.
    $release=[Threading.EventWaitHandle]::OpenExisting(('Local\ReparoDesktopRelease-'+$Ticket))
    try {
        Write-DesktopState 'Ready'
        if (!$release.WaitOne(20000) -or !$items[0].WaitForExit(30000)) {return $false}
    } finally { $release.Dispose() }
    $script:resumeDashboard=$true
    return (@(Get-PreviewProcesses).Count -eq 0)
}

function Get-PreviewNumber([string]$Version) {
    if ($Version -cnotmatch '\A2\.0\.0-preview\.([1-9][0-9]{0,4})\z') {throw 'Expected a numbered Reparo 2.0.0 preview.'}
    $n=[int]$Matches[1]
    if ($n -lt $floor -or $n -gt 65535) {throw 'Invalid preview number.'}
    return $n
}

function Receive-PreviewFile([uri]$Uri,[IO.Stream]$Output,[long]$MaxBytes) {
    if ($Uri.Scheme -cne 'https' -or $Uri.Port -ne 443 -or $Uri.Host -notin @('file.thetechnologist.io','raw.githubusercontent.com') -or
        $Uri.UserInfo -or $Uri.Fragment) {throw 'Unexpected download address.'}
    $request=[Net.HttpWebRequest]::Create($Uri)
    $request.AllowAutoRedirect=$false
    $request.UseDefaultCredentials=$false
    $request.Timeout=30000
    $request.ReadWriteTimeout=30000
    $request.UserAgent=if ($Mode -eq 'VerifyPackage') {'Reparo-Artifact-Verification/1.0'} else {'Reparo-Download/Windows/Preview'}
    $request.Headers['Cache-Control']='no-cache'
    $response=$request.GetResponse()
    try {
        if ([int]$response.StatusCode -ne 200 -or $response.ContentLength -gt $MaxBytes) {throw 'Unexpected HTTP response.'}
        $stream=$response.GetResponseStream()
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $bytes=New-Object byte[] 65536
        $total=0L
        while (($read=$stream.Read($bytes,0,$bytes.Length)) -gt 0) {
            $total+=$read
            if ($total -gt $MaxBytes -or $clock.Elapsed.TotalMinutes -gt 5) {throw 'Download exceeded its bounds.'}
            $Output.Write($bytes,0,$read)
        }
        if ($total -eq 0 -or ($response.ContentLength -ge 0 -and $response.ContentLength -ne $total)) {throw 'Empty or truncated response.'}
    } finally {$response.Dispose()}
}

function Get-ChannelText([string]$Address) {
    $mem=[IO.MemoryStream]::new()
    try {
        $request=$Address+'?check='+[datetime]::UtcNow.ToString('yyyyMMddHHmm')
        Receive-PreviewFile $request $mem 8192
        return [Text.UTF8Encoding]::new($false,$true).GetString($mem.ToArray())
    } finally {$mem.Dispose()}
}

function Get-InstalledPreview {
    if ($Mode -eq 'Edge' -and -not (Test-Path -LiteralPath $app) -and
        -not [Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\Software\Reparo\Reparo Desktop Preview','Product',$null)) { return }
    Assert-LocalPath $desktop
    Assert-LocalPath (Join-Path $app 'Reparo.ps1')
    $product=[Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\Software\Reparo\Reparo Desktop Preview','Product',$null)
    if (-not $product -or -not [IO.File]::Exists($desktop)) {throw 'Managed preview missing. An uninstalled app is never reinstalled automatically.'}
    $version=(Get-Item -LiteralPath $desktop).VersionInfo.ProductVersion
    if ($version -cnotmatch '\A(2\.0\.0-preview\.[0-9]+)\+([a-f0-9]{40})\z') {throw 'Installed application is outside the preview channel.'}
    $label=$Matches[1];$source=$Matches[2]
    return [pscustomobject]@{Version=$label;Commit=$source;Product=$product;Number=(Get-PreviewNumber $label)}
}

function Get-UpdateDecision($Installed,$Pin) {
    if ($null -eq $Installed -and $Mode -eq 'Edge') {return 'Upgrade'}
    $target=Get-PreviewNumber $Pin.version
    if ($target -lt $Installed.Number) {throw 'Preview rollback refused.'}
    if ($target -eq $Installed.Number) {
        if ($Installed.Commit -cne $Pin.commit -or $Installed.Product -ne $Pin.product) {throw 'Conflicting identity for installed version.'}
        return 'Current'
    }
    if ($Installed.Product -eq $Pin.product) {throw 'An upgrade requires a new MSI product.'}
    return 'Upgrade'
}

function Get-ReparoPayloadDigest([string]$Path) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        $stream=[IO.File]::OpenRead($Path)
        try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
        finally { $stream.Dispose() }
    } finally { $sha.Dispose() }
}

function Get-PayloadDigest($Pin) {
    # Ordinal order is independent of PowerShell generation and Windows culture.
    [string[]]$payload=(Get-ChildItem -LiteralPath $app -File -Force).Name
    [array]::Sort($payload,[StringComparer]::Ordinal)
    if ($payload.Count -ne $Pin.files) {throw 'Unexpected preview payload count.'}
    $lines=@(foreach($name in $payload){
        $file=Get-Item -LiteralPath (Join-Path $app $name) -Force
        if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected preview component.'}
        $file.Name+'='+(Get-ReparoPayloadDigest $file.FullName)
    })
    $shim=Join-Path $app 'bin\reparo2.cmd'
    Assert-LocalPath $shim
    $lines+=('bin\reparo2.cmd='+(Get-ReparoPayloadDigest $shim))
    if ((Get-PreviewNumber $Pin.version) -ge 5) {
        $route=Join-Path $app 'bin\reparo.cmd'
        Assert-LocalPath $route
        $lines+=('bin\reparo.cmd='+(Get-ReparoPayloadDigest $route))
    }
    $sha=[Security.Cryptography.SHA256]::Create()
    try {$digest=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($lines -join [char]10)))).Replace('-','')}
    finally {$sha.Dispose()}
    return $digest
}

function Confirm-Payload($Pin) {
    if ((Get-PayloadDigest $Pin) -cne $Pin.payloadSha256) {throw 'Installed payload verification failed.'}
}

function Save-DesktopBaseline($Installed) {
    # The installed machine MSI may predate enrollment. Record its protected
    # files before closing, so failed setup can only reopen the original bytes.
    $prior=[ordered]@{version=$Installed.Version;commit=$Installed.Commit;product=$Installed.Product;
        files=@(Get-ChildItem -LiteralPath $app -File -Force).Count}
    $prior.payloadSha256=Get-PayloadDigest $prior
    $script:priorPayload=$prior
}

function Confirm-DesktopRelaunch {
    $live=Get-InstalledPreview
    if (!$live) {throw 'Desktop missing after update.'}
    foreach ($known in @($script:approvedPayload,$script:priorPayload)) {
        if (!$known -or $live.Version -cne $known.version) {continue}
        if ((Get-UpdateDecision $live $known) -ne 'Current') {throw 'Unverified desktop identity.'}
        Confirm-Payload $known
        return
    }
    throw 'Unverified desktop after setup. Repair locally.'
}

function Lock-DesktopMaintenance {
    $folder=Join-Path $programs 'Reparo Maintenance'
    $path=Join-Path $folder 'controller.lock'
    Assert-LocalPath $path
    [void][IO.Directory]::CreateDirectory($folder)
    return [IO.File]::Open($path,'OpenOrCreate','ReadWrite','None')
}

function Invoke-PreviewSetup([string]$File,[ValidateSet('--verify','--quiet')][string]$Option) {
    $start=[Diagnostics.ProcessStartInfo]::new($File,$Option)
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.WindowStyle='Hidden'
    $start.WorkingDirectory=$root
    $proc=[Diagnostics.Process]::Start($start)
    try {
        # Windows Installer owns its transaction. Never terminate it on a timer.
        $proc.WaitForExit()
        $code=$proc.ExitCode
        if ($code -ne 0 -and ($Option -ne '--quiet' -or $code -ne 3010)) {throw "Preview setup returned $code."}
        return $code
    } finally {$proc.Dispose()}
}

function Confirm-PreviewDownload([string]$File,$Pin) {
    $item=Get-Item -LiteralPath $File
    if ($item.Length -ne $Pin.bytes -or (Get-ReparoPayloadDigest $File) -cne $Pin.sha256) {
        throw 'Preview size or SHA-256 mismatch.'
    }
    if ($item.VersionInfo.ProductVersion -cne $Pin.version) {throw 'Unexpected setup version.'}
    [void](Invoke-PreviewSetup $File '--verify')
}


function Get-OwnedTask {
    $t=Get-ScheduledTask -TaskPath '\' | Where-Object TaskName -EQ $taskName
    if ($t) {
        $owner=$t.Principal.UserId
        if ($owner -and $owner -notlike 'S-1-*') {$owner=([Security.Principal.NTAccount]$owner).Translate([Security.Principal.SecurityIdentifier]).Value}
        if ($owner -ne $sid -or $t.Description -cne $description -or $t.Principal.LogonType -ne 'Interactive' -or
            $t.Principal.RunLevel -ne 'Highest' -or @($t.Actions).Count -ne 1 -or $t.Actions[0].Execute -ne $background -or
            $t.Actions[0].Arguments -cne $command -or $t.Actions[0].WorkingDirectory -ne $root) {
            throw 'A different task has this name. Left it intact.'
        }
    }
    return $t
}

function Confirm-Trigger($Task) {
    $daily=@($Task.Triggers | Where-Object {$_.CimClass.CimClassName -eq 'MSFT_TaskDailyTrigger'})
    $login=@($Task.Triggers | Where-Object {$_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger'})
    if (-not $Task -or $Task.State -eq 'Disabled' -or @($Task.Triggers).Count -ne 2 -or
        $daily.Count -ne 1 -or $login.Count -ne 1 -or -not $daily[0].Enabled -or -not $login[0].Enabled -or
        $daily[0].DaysInterval -ne 1 -or ([datetime]$daily[0].StartBoundary).TimeOfDay -ne ([TimeSpan]::FromMinutes(630)) -or
        -not $Task.Settings.StartWhenAvailable -or $Task.Settings.MultipleInstances -ne 'IgnoreNew') {
        throw 'Review preview task triggers and settings.'
    }
}

function Register-PreviewCheck {
    $existing=Get-OwnedTask
    if ($existing) {Confirm-Trigger $existing;return}
    Assert-LocalPath $background
    if (![IO.File]::Exists($background)) {throw 'Install Reparo with its background launcher before enrolling.'}
    $run=New-ScheduledTaskAction -Execute $background -Argument $command -WorkingDirectory $root
    $account=New-ScheduledTaskPrincipal -UserId $sid -LogonType Interactive -RunLevel Highest
    $daily=New-ScheduledTaskTrigger -Daily -At ([datetime]::Today.AddMinutes(630))
    $login=New-ScheduledTaskTrigger -AtLogOn -User $sid
    $login.Delay='PT2M'
    $options=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskPath '\' -TaskName $taskName -Description $description -Action $run -Principal $account -Trigger @($daily,$login) -Settings $options | Out-Null
    try {Confirm-Trigger (Get-OwnedTask)} catch {
        if (Get-OwnedTask) {Unregister-ScheduledTask -TaskPath '\' -TaskName $taskName -Confirm:$false}
        throw
    }
}

function Test-CheckDue($Last,[DateTimeOffset]$Now) {
    if (-not $Last -or $Last.state -notin @('Current','Updated','RestartPending')) {return $true}
    $today=$Now.LocalDateTime.Date.AddMinutes(630)
    if ($today -gt $Now.LocalDateTime) {$today=$today.AddDays(-1)}
    return ([DateTimeOffset]$Last.checkedUtc -lt [DateTimeOffset]$today)
}

function Test-InUse {
    $jobPath=Join-Path $programs 'Reparo Maintenance\catchup.json'
    if ([IO.File]::Exists($jobPath)) {
        $job=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($jobPath))
        if ($job.State -in @('Running','Waiting','Restarting','Countdown')) {return $true}
    }
    $other=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
        Where-Object {$_.ProcessId -ne $PID -and $_.CommandLine -match '\\Reparo(?: Desktop Preview)?\\(?:CatchUp|Reparo|Publisher|ManagedApps|BeszelUser)\.ps1\b|\\Reparo\.ps1\b'})
    return ($other.Count -gt 0)
}

# A direct EXE upgrade does not pass through the old -N controller, so an
# enrolled machine can have an older (or absent) manual receipt. Restore it
# only for an exact match against both live authorities and the installed files.
function Get-ManualBaseline($Installed) {
    $manual=Join-Path $root 'manual-build.json'
    Assert-LocalPath $manual
    if ([IO.File]::Exists($manual)) {
        $saved=[IO.File]::ReadAllText($manual)
        $known=Read-PreviewPin $saved $saved
        if ((Get-PreviewNumber $known.version) -ge $Installed.Number) {
            if ((Get-UpdateDecision $Installed $known) -ne 'Current') {throw 'Manual receipt mismatch.'}
            return $known
        }
    }
    $candidate=Read-DevelopmentBuild
    if ((Get-UpdateDecision $Installed $candidate) -ne 'Current') {throw 'Installed build was not verified manually.'}
    Confirm-Payload $candidate
    Write-LocalJson $manual $candidate
    return $candidate
}

function Get-PreviewProcesses {
    Get-Process -Name 'Reparo.Desktop' -IncludeUserName -ErrorAction SilentlyContinue | Where-Object {$_.Path -eq $desktop}
}

function Set-PreviewTray([ValidateSet('Enable','Disable')][string]$Choice) {
    if ($session -le 0) {throw 'A signed-in interactive session is required.'}
    $cli=Join-Path $app 'Reparo.ps1'
    Assert-LocalPath $cli
    # The installed CLI delegates this operation to the same user's Explorer.
    $start=[Diagnostics.ProcessStartInfo]::new($systemShell,('-NoProfile -NonInteractive -File "'+$cli+'" -Tray '+$Choice))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $start.WorkingDirectory=[Environment]::SystemDirectory
    $child=[Diagnostics.Process]::Start($start)
    try {
        $stdout=$child.StandardOutput.ReadToEndAsync()
        $stderr=$child.StandardError.ReadToEndAsync()
        $child.WaitForExit()
        $code=$child.ExitCode
        $result=@($stdout.GetAwaiter().GetResult(),$stderr.GetAwaiter().GetResult())
    } finally { $child.Dispose() }
    if ($code -eq 0) {return}
    # Preview 4/5 lost ExitCode after waiting on an unattached Process.
    # Only accept that specific false negative with positive independent
    # evidence from the preference and this user's actual desktop session.
    if ($code -ne 1 -or ($result -join ' ') -notmatch 'Tray change could not be confirmed' -or
        (Get-InstalledPreview).Number -notin @(4,5)) {throw "Tray control failed ($Choice)."}
    for ($i=0;$i -lt 50;$i++) {
        if (Test-TrayTransition $Choice) {return}
        Start-Sleep -Milliseconds 200
    }
    throw "Tray state could not be verified ($Choice)."
}

function Test-TrayTransition($Choice) {
    $enabled=Test-PreviewTrayEnabled
    $items=@(Get-PreviewProcesses)
    if ($Choice -eq 'Disable') {return (-not $enabled -and $items.Count -eq 0)}
    if (-not $enabled -or $items.Count -ne 1 -or $items[0].SessionId -ne $session -or $items[0].UserName -ne $identity.Name) {return $false}
    try {
        $live=[Threading.EventWaitHandle]::OpenExisting(('Local\ReparoDesktop2-'+$sid+'-visible'))
        try {return $live.WaitOne(0)} finally {$live.Dispose()}
    } catch {return $false}
}

function Resume-PreviewTray {
    if (-not [IO.File]::Exists($recovery)) {return}
    $owner=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($recovery))
    if ($owner.owner -ne $sid) {throw 'The tray belongs to another account.'}
    Set-PreviewTray Enable
    [IO.File]::Delete($recovery)
}

function Test-PreviewTrayEnabled {
    $key='HKEY_CURRENT_USER\Software\Reparo\Desktop'
    $tray=[Microsoft.Win32.Registry]::GetValue($key,'Tray',$null)
    $login=[Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run','Reparo Desktop','')
    if ($tray -is [int]) {return $tray -eq 1}
    return $login -eq ('"'+$desktop+'" --tray')
}

function Install-PreviewUpgrade($File,$Pin) {
    $script:phase='Preflight'
    if ($session -le 0 -or (Test-InUse)) {return 'Deferred'}
    if ($Mode -eq 'Desktop') {
        $script:phase='Recheck approved offer'
        $live=Get-InstalledPreview
        Confirm-DesktopOffer $live (Read-DevelopmentBuild) $Approval
        Confirm-DesktopOffer $live $Pin $Approval
        Save-DesktopBaseline $live
        $script:approvedPayload=$Pin
        $script:phase='Close dashboard'
        if (!(Wait-DesktopExit)) {return 'Deferred'}
    }
    $processes=@(Get-PreviewProcesses)
    if ($Mode -eq 'Desktop' -and $processes.Count) {return 'Deferred'}
    if ($processes.Count -gt 1) {return 'Deferred'}
    $running=$processes.Count -eq 1
    if ($running) {
        $p=$processes[0]
        $visible=Test-PreviewTrayEnabled
        if ($p.SessionId -ne $session -or $p.UserName -ne $identity.Name -or $p.MainWindowHandle -ne [IntPtr]::Zero -or -not $visible) {
            return 'Deferred'
        }
    }
    try {
        if ($running) {
            Write-LocalJson $recovery @{owner=$sid}
            Set-PreviewTray Disable
            if (@(Get-PreviewProcesses).Count -and -not $p.WaitForExit(12000)) {return 'Deferred'}
        }
        if ((Test-InUse) -or @(Get-PreviewProcesses).Count) {return 'Deferred'}
        if ((Get-UpdateDecision (Get-InstalledPreview) $Pin) -ne 'Upgrade') {return 'Current'}
        $script:phase='Install'
        $exitCode=Invoke-PreviewSetup $File '--quiet'
        $script:phase='Verify installation'
        if ((Get-UpdateDecision (Get-InstalledPreview) $Pin) -ne 'Current') {throw 'MSI did not reach the expected build.'}
        Confirm-Payload $Pin
        if ($exitCode -eq 3010) {return 'RestartPending'}
        return 'Updated'
    } finally {
        if ($running) {Resume-PreviewTray}
    }
}

function Invoke-PreviewCheck($Installed,$Pin,[string]$Action) {
    $decision=Get-UpdateDecision $Installed $Pin
    if ($decision -eq 'Current') {
        $script:phase='Installed files'
        Confirm-Payload $Pin
        if ($Action -ne 'VerifyPackage') {return 'Current'}
    }
    if ($Action -eq 'Check') {return 'Available'}
    if ($Action -ne 'VerifyPackage' -and (Test-InUse)) {return 'Deferred'}
    $file=Join-Path $root ('package-'+[guid]::NewGuid().ToString('N')+'.exe')
    try {
        $script:phase='Download'
        $out=[IO.File]::Open($file,'CreateNew','Write','None')
        try {Receive-PreviewFile $Pin.installer $out $Pin.bytes; $out.Flush($true)} finally {$out.Dispose()}
        # Keep the verified file locked against replacement until setup exits.
        $guard=[IO.File]::Open($file,'Open','Read','Read')
        try {
            $script:phase='Verify installer'
            Confirm-PreviewDownload $file $Pin
            if ($Action -eq 'VerifyPackage') {return 'Verified'}
            if ($Action -notin @('Update','Automatic','Edge','Desktop')) {throw 'Unexpected operation.'}
            return Install-PreviewUpgrade $file $Pin
        } finally {$guard.Dispose()}
    } finally {
        if ([IO.File]::Exists($file)) {[IO.File]::Delete($file)}
    }
}


# Dispatcher. The execution path, working directory, host and switches are
# constants in a machine-protected folder outside the MSI-owned app directory.
if (-not [Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne 'Win32NT') {throw 'Requires Windows x64.'}
if ($Mode -in @('Inspect','Desktop')) {
    if ($session -le 0 -or $PSCommandPath -ne (Join-Path $app 'Update-ReparoPreview.ps1')) {throw 'Use the installed desktop.'}
    Assert-LocalPath $PSCommandPath
    if ($Mode -eq 'Inspect') {
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Get-DesktopOffer (Get-InstalledPreview) (Read-DevelopmentBuild) | ConvertTo-Json -Compress
        return
    }
    if ($Owner -cne $sid -or $Approval -cnotmatch '\A[A-F0-9]{64}\z' -or $Ticket -cnotmatch '\A[a-f0-9]{32}\z') {throw 'Missing desktop approval.'}
    Assert-LocalPath $desktopResult
} elseif ($Mode -eq 'Edge') {
    if ($PSCommandPath -notin @((Join-Path $app 'Update-ReparoPreview.ps1'),(Join-Path $root 'Manual.ps1'),$client)) {throw 'Use reparo -n from the managed installation.'}
    Assert-LocalPath $PSCommandPath
} elseif ($PSCommandPath -ne $client) {throw 'Run the enrolled client from Program Files.'}
Assert-LocalPath $client
Assert-LocalPath $recovery
Assert-LocalPath $statePath
if ($Mode -eq 'Status') {
    if ([IO.File]::Exists($statePath)) {[IO.File]::ReadAllText($statePath)}
    else {Write-Output 'No automatic check recorded yet.'}
    return
}
if (-not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $sid -eq 'S-1-5-18') {
    throw 'Use the signed-in administrator account.'
}
if ($Mode -in @('Edge','Desktop')) {
    if ($session -le 0) {throw 'Use reparo -n in an elevated interactive terminal.'}
    Assert-LocalPath $root
    [void][IO.Directory]::CreateDirectory($root)
}
$lockPath=Join-Path $root 'update.lock'
Assert-LocalPath $lockPath
$clock=[Diagnostics.Stopwatch]::StartNew()
$maintenance=$null
$lock=[IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')
try {
    if ($Mode -eq 'Desktop') {
        $script:phase='Maintenance lock'
        $maintenance=Lock-DesktopMaintenance
    }
    if ($Mode -eq 'Disable') {
        if (Get-OwnedTask) {Unregister-ScheduledTask -TaskPath '\' -TaskName $taskName -Confirm:$false}
        if (Get-OwnedTask) {throw 'Preview check task is still registered.'}
        Write-Output 'Automatic preview updates disabled.'
        return
    }
    $installed=Get-InstalledPreview
    if ($Mode -in @('Automatic','Update','Edge')) {
        if ($session -le 0) {throw 'Run updates from the signed-in session.'}
        if ($Mode -eq 'Automatic') {Confirm-Trigger (Get-OwnedTask)}
        Resume-PreviewTray
        if ($Mode -eq 'Automatic' -and [IO.File]::Exists($statePath)) {
            $last=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($statePath))
            if (-not (Test-CheckDue $last ([DateTimeOffset]::Now))) {return}
        }
    }
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    if ($Mode -in @('Edge','Desktop')) {
        $pin=Read-DevelopmentBuild
        if ($Mode -eq 'Desktop') {
            $script:phase='Verify approval'
            Confirm-DesktopOffer $installed $pin $Approval
            if ([IO.File]::Exists($recovery)) {throw 'Tray recovery is pending.'}
        }
    } else {
        $script:phase='Independent review pin'
        $trusted=Get-ChannelText $authority
        $script:phase='Preview channel'
        $pin=Read-PreviewPin $trusted (Get-ChannelText "$channel/channel.json")
        # A manually installed build can lead the shared channel. Only accept
        # that exact recorded product. Never roll back or auto-follow edge.
        if ($installed.Number -gt (Get-PreviewNumber $pin.version)) {
            $pin=Get-ManualBaseline $installed
        }
    }
    if ($Mode -eq 'Enroll') {
        $script:phase='Enrollment'
        [void](Get-UpdateDecision $installed $pin)
        Register-PreviewCheck
        Write-Output 'Enrolled in daily preview updates.'
        return
    }
    $script:phase='Version policy'
    $outcome=Invoke-PreviewCheck $installed $pin $Mode
    if ($Mode -in @('Edge','Desktop') -and $outcome -in @('Current','Updated','RestartPending')) {
        Write-LocalJson (Join-Path $root 'manual-build.json') $pin
    }
    $observed=Get-InstalledPreview
    $record=[ordered]@{
        checkedUtc=[DateTime]::UtcNow.ToString('o');state=$outcome
        installed=$observed.Version;available=$pin.version;commit=$pin.commit
        sha256=$pin.sha256;session=$session;mode=$Mode;phase=$script:phase;durationMs=$clock.ElapsedMilliseconds
    }
    if ($Mode -in @('Automatic','Update','Edge')) {Write-LocalJson $statePath $record}
    if ($Mode -eq 'Desktop') {Write-DesktopState $outcome}
    Save-PreviewDiagnostic $record
    $record|ConvertTo-Json -Compress
} catch {
    $failed=[ordered]@{checkedUtc=[DateTime]::UtcNow.ToString('o');state='Failed';phase=$script:phase;session=$session;mode=$Mode;durationMs=$clock.ElapsedMilliseconds}
    if ($Mode -eq 'Desktop') {Write-DesktopState 'Failed'}
    Save-PreviewDiagnostic $failed
    if ($Mode -in @('Automatic','Update','Edge')) {Write-LocalJson $statePath $failed}
    throw
} finally {
    try {
        if ($script:resumeDashboard) {
            $script:phase='Verify desktop before relaunch'
            try {
                Confirm-DesktopRelaunch
                $script:phase='Reopen dashboard'
                # Reparo.ps1 -Gui relaunches at standard integrity in this session.
                & (Join-Path $app 'Reparo.ps1') -Gui
            } catch {
                Write-DesktopState 'Failed'
                throw
            }
        }
    } finally {
        if ($maintenance) { $maintenance.Dispose() }
        $lock.Dispose()
    }
}
