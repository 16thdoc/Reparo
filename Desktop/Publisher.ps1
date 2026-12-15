# WinGet disallows upgrades of Parsec.Parsec. A reinstall can change the
# display/USB drivers without updating the DLL that is actually running.
# Let the existing signed client check for updates in its normal user session.
function Get-ReparoPublisherPlan {
    param([string]$Source,[string]$Id,[string]$Version)
    if ($Source -ne 'winget' -or $Id -ne 'Parsec.Parsec') { return }
    [pscustomobject]@{
        Name='Parsec'
        Supported=($Version -ceq '150.104.1.0')
        Version='150.104.1.0'
        Display='150-104a'
        Signer='F83EAE671EDFDE1E819B41FF6F6A2ED611A651DF'
    }
}

function Get-ReparoParsecNumber([string]$Build) {
    if ($Build -cnotmatch '\A150-([1-9][0-9]{1,3})([a-z]?)\z') {throw 'Unknown Parsec build'}
    $rank=[int]$Matches[1]*27
    if ($Matches[2]) {$rank+=[int][char]$Matches[2]-96}
    return $rank
}

function Test-ReparoParsecIdle {
    $active=@([Diagnostics.Process]::GetProcessesByName('parsecd')) + @([Diagnostics.Process]::GetProcessesByName('parsec'))
    try { return $active.Count -eq 0 } finally { foreach($p in $active){$p.Dispose()} }
}

function Assert-ReparoParsecFile([string]$Path,[string]$Signer) {
    if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected Parsec file'}
    $sig=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Thumbprint -ne $Signer) {throw 'Unknown Parsec signer'}
}

function Get-ReparoParsecDriverStamp {
    # Only the reviewed two-adapter host configuration is eligible. A failed
    # inventory must not be mistaken for a machine with zero drivers.
    $signed=@(Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceName LIKE '%Parsec%'" -ErrorAction Stop)
    $present=@(Get-CimInstance Win32_PnPEntity -Filter "Name LIKE '%Parsec%'" -ErrorAction Stop)
    $stamp=foreach ($name in 'Parsec Virtual Display Adapter','Parsec Virtual USB Adapter') {
        $found=@($signed | Where-Object { $_.DeviceName -eq $name })
        if ($found.Count -ne 1 -or !$found[0].IsSigned -or !$found[0].DeviceID -or !$found[0].DriverVersion) {
            throw 'Missing or unverified Parsec driver'
        }
        $item=@($present | Where-Object { $_.DeviceID -eq $found[0].DeviceID })
        if ($item.Count -ne 1 -or $item[0].Status -ne 'OK' -or $item[0].ConfigManagerErrorCode -ne 0 -or !$item[0].Present) {
            throw 'Inactive Parsec device'
        }
        "$($found[0].DeviceID)|$($found[0].DriverVersion)"
    }
    return $stamp -join ';'
}

function Get-ReparoParsecState($Plan) {
    $program=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Parsec'
    $data=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Parsec'
    $hive=[Microsoft.Win32.Registry]::LocalMachine
    $key=$hive.OpenSubKey('SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Parsec')
    $config=$hive.OpenSubKey('SOFTWARE\Parsec')
    try {
        if (!$config -or !$key -or $config.GetValue('MLU_APPDATA') -ne $data -or
            $key.GetValue('InstallLocation') -ne $program -or $key.GetValue('Publisher') -notin @('Parsec Cloud Inc.','Unity Technologies SF')) { return }
        foreach ($path in $program,$data,"$data\appdata.json") {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { return }
        }
        $app=([IO.File]::ReadAllText("$data\appdata.json")|ConvertFrom-Json -ErrorAction Stop).so_name
        if($app -cnotmatch '\Aparsecd-(150-[0-9]{2,4}[a-z]?)\.dll\z'){ return }
        $build=$Matches[1]
        $version=[string]$key.GetValue('DisplayVersion')
        [void](Get-ReparoParsecNumber $version)
        $launcher="$program\parsecd.exe"
        foreach ($file in $launcher,"$program\pservice.exe","$data\$app") {Assert-ReparoParsecFile $file $Plan.Signer}
        $loaded=@(foreach ($p in [Diagnostics.Process]::GetProcessesByName('parsecd')) {
            try {
                if ($p.MainModule.FileName -ne $launcher) {throw 'Unexpected Parsec process'}
                foreach ($dll in $p.Modules) {
                    if ($dll.ModuleName -cmatch '\Aparsecd-(150-[0-9]{2,4}[a-z]?)\.dll\z') {
                        if ($dll.FileName -ne "$data\$app") {throw 'Running Parsec module differs from selected build'}
                        $Matches[1]
                    }
                }
            } finally {$p.Dispose()}
        })
        $drivers=Get-ReparoParsecDriverStamp
        $settings=@(foreach($name in 'config.json','config.txt') {
            $file=Join-Path $data $name
            if (Test-Path -LiteralPath $file -PathType Leaf) {
                if ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected Parsec profile'}
                $name+'='+(Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
            }
        })
        if (!$settings.Count) {return}
        [pscustomobject]@{
            Registered=$version;Runtime=$build;Loaded=($loaded -contains $build);Launcher=$launcher
            Service=(Get-Service -Name Parsec -ErrorAction Stop).Status.ToString()
            Drivers=$drivers;Profile=($settings -join ';')
        }
    } finally { if ($key){$key.Dispose()}; if ($config){$config.Dispose()} }
}

function Get-ReparoParsecOutcome($Plan,$Before,$After) {
    if (!$After -or $After.Service -ne 'Running') {
        return @('Failed','Parsec service or runtime unavailable. Check local access before retrying.')
    }
    if (!$Before.Drivers -or !$Before.Profile -or $After.Drivers -cne $Before.Drivers -or $After.Profile -cne $Before.Profile) {
        return @('Failed','Parsec driver or profile state changed. Stop and review locally before retrying.')
    }
    if (!$After.Loaded -or (Get-ReparoParsecNumber $After.Runtime) -lt (Get-ReparoParsecNumber $Plan.Display)) {
        return @('Skipped',"Open Parsec locally to verify its built-in update. Registered $($After.Registered), selected $($After.Runtime). A newer running build was not confirmed.")
    }
    if ((Get-ReparoParsecNumber $After.Runtime) -le (Get-ReparoParsecNumber $Before.Runtime)) {
        return @('Skipped',"Parsec already has $($After.Runtime). No update applied.")
    }
    return @('Updated',"Verified signed Parsec runtime $($After.Runtime), running service, unchanged settings and drivers.",$After.Runtime)
}

function Test-ReparoParsecSession { return [Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0 }

function Test-ReparoParsecLaunchApproved($State) {
    # Intentionally empty allowlist in Preview 9.
    return $false
}

function Test-ReparoParsecPinned {
    $pins=@(& winget.exe pin list --id Parsec.Parsec --exact --disable-interactivity 2>&1)
    return ($LASTEXITCODE -ne 0 -or [bool]($pins -match '(?i)\bParsec\.Parsec\b'))
}

function Invoke-ReparoParsecUpdate {
    param($Plan,[switch]$PreviewOnly)
    if (!$Plan.Supported) { return @('Skipped','New Parsec build requires publisher review.') }
    if ($PreviewOnly) { return @('Pending','Would check the signed Parsec runtime. Use the built-in updater from the local desktop. No reinstall or forced close.') }
    if (!(Test-ReparoCurrentProcessElevated)) { return @('Skipped','Parsec verification needs the maintenance service or administrator privileges. No changes made.') }
    $mutex=[Threading.Mutex]::new($false,'Global\Reparo-Parsec-Publisher-v1')
    $held=$false
    $phase='checking the signed Parsec installation'
    try {
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if(!$held){return @('Skipped','Another Parsec check is running.')}
        $before=Get-ReparoParsecState $Plan
        if (!$before -or $before.Service -ne 'Running') {
            return @('Skipped','Unrecognized or inactive Parsec machine installation. Review it locally.')
        }
        if (!$before.Drivers -or !$before.Profile) {return @('Skipped','Verify the Parsec drivers and settings locally. No action taken.')}
        $target=Get-ReparoParsecNumber $Plan.Display
        if ((Get-ReparoParsecNumber $before.Runtime) -ge $target) {
            $label=if ($before.Loaded) {'running'} else {'selected'}
            return @('Skipped',"Parsec $label build $($before.Runtime) meets or exceeds $($Plan.Display). No downgrade or restart.")
        }
        if (!(Test-ReparoParsecIdle)) { return @('Skipped','Remote access protected. Parsec is running. Use its built-in update from a local session.') }
        if ((Get-ReparoParsecNumber $before.Registered) -ge $target) {
            return @('Skipped',"Open Parsec locally to verify its built-in update. Registered $($before.Registered), selected $($before.Runtime). No reinstall or forced close.")
        }
        $phase='checking WinGet pins'
        if (Test-ReparoParsecPinned) { return @('Skipped','Parsec pin or unavailable pin inventory. Review WinGet pins.') }
        # No reviewed client/loader pair has passed an isolated rollback
        # trial yet. The publisher can update itself at a local launch. Never
        # accept an inventory field, environment switch or Force as approval.
        if (!(Test-ReparoParsecLaunchApproved $before)) {
            return @('Skipped',"Open Parsec locally to run its built-in update. Selected $($before.Runtime). Automatic launch is on hold to protect remote access and drivers.")
        }
        $phase='opening the installed client'
        if (!(Test-ReparoParsecSession) -or !(Test-ReparoParsecIdle)) {
            return @('Skipped','Remote access protected. A signed-in, idle local session is required.')
        }
        Write-ReparoLog '[PUBLISHER] Starting the signed Parsec client as the desktop user. No setup, driver or profile writes by Reparo.'
        [void](Start-ReparoProcessWithExplorerToken -ApplicationPath $before.Launcher -Arguments ' ')
        $phase='verifying the running Parsec build'
        $clock=[Diagnostics.Stopwatch]::StartNew()
        do {
            Start-Sleep -Seconds 4
            $after=Get-ReparoParsecState $Plan
            $outcome=Get-ReparoParsecOutcome $Plan $before $after
            if ($outcome[0] -ne 'Skipped') {return $outcome}
        } while ($clock.Elapsed.TotalSeconds -lt 45)
        return $outcome
    } catch {
        Write-ReparoLog ("[PUBLISHER] Parsec stopped while {0}. {1} {2:X8}" -f $phase,$_.Exception.GetType().Name,$_.Exception.HResult)
        return @('Failed',"Parsec stopped while $phase. Review the local log before retrying.")
    } finally {
        if ($held) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Select-ReparoPublisherUpdates {
    param([object[]]$Rows,[switch]$Explicit,[switch]$PreviewOnly,[string[]]$ExcludedIds)
    foreach($row in $Rows) {
        $plan=Get-ReparoPublisherPlan $row.Source $row.Id $row.Version
        if (!$plan) { $row; continue }
        if ($row.Id -in $ExcludedIds) { $outcome=@('Skipped','Version locked.') }
        elseif (!$Explicit) { $outcome=@('Skipped','Select Parsec individually to verify its built-in updater. WinGet upgrades are disabled for this app.') }
        else { $outcome=Invoke-ReparoParsecUpdate -Plan $plan -PreviewOnly:$PreviewOnly }
        Write-ReparoLog ("[PUBLISHER] {0} {1}: {2}" -f $plan.Name,$outcome[0],$outcome[1])
        $version=if ($outcome.Count -gt 2) {$outcome[2]} else {$row.Version}
        Add-ReparoSummaryRecord -Bucket $outcome[0] -Software $plan.Name -CurrentVersion $row.CurrentVersion -Version $version -Method 'publisher' -PackageId $row.Id -Reason $outcome[1]
    }
}
