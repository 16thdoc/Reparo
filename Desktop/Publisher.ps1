# WinGet disallows upgrades of Parsec.Parsec. A reinstall can change the
# display/USB drivers without updating the DLL that is actually running.
# Force uses the reviewed Windows publisher package only when all clients are closed.
function Get-ReparoPublisherPlan {
    param([string]$Source,[string]$Id,[string]$Version)
    if ($Source -ne 'winget' -or $Id -ne 'Parsec.Parsec') { return }
    [pscustomobject]@{
        Name='Parsec'
        Supported=($Version -ceq '150.104.1.0')
        Version='150.104.1.0'
        Display='150-104a'
        Hash='DBD59739CFB84A239860A30480B91281F0EBD316DFB5BF58BD4539E82C92C425'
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

# Keep an exact fingerprint through setup. The running client also caches
# decoder capabilities in config.json and removes that field at shutdown.
function Get-ReparoParsecProfile([string]$Data,[switch]$IgnoreDecoderCache) {
    $hashes=foreach ($name in 'config.txt','config.json','hotkey.json') {
        $file=Join-Path $Data $name
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) {continue}
        $info=Get-Item -LiteralPath $file -Force -ErrorAction Stop
        if ($info.Attributes -band [IO.FileAttributes]::ReparsePoint -or $info.Length -gt 1MB) {throw 'Invalid Parsec settings file'}
        if ($IgnoreDecoderCache -and $name -eq 'config.json') {
            $raw=[IO.File]::ReadAllText($file)
            if (!$raw.TrimStart().StartsWith('[')) {throw 'Unrecognized settings format'}
            $rows=@([object[]]($raw | ConvertFrom-Json -ErrorAction Stop))
            foreach ($entry in $rows) {
                if ($entry -is [pscustomobject]) { $entry.PSObject.Properties.Remove('client_bad_decoders') }
            }
            $canonical=ConvertTo-Json -InputObject $rows -Depth 50 -Compress
            $sha=[Security.Cryptography.SHA256]::Create()
            try { $name+'='+[Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical))) }
            finally { $sha.Dispose() }
        } else {
            $name+'='+(Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
        }
    }
    return $hashes -join ';'
}

function Assert-ReparoParsecModule($Plan,$Program,$Data,$App,$SelectedHash,$Path) {
    if ($Path -eq "$Data\$App") {return}
    # The service can launch a verified twin alongside the per-machine runtime.
    # Never accept an arbitrary duplicate, even one with the right name.
    $verified="$Program\verified"
    if ($Path -ne "$verified\$App" -or $App -cne 'parsecd-150-105c.dll' -or
        $SelectedHash -cne $Plan.Hash -or ([IO.File]::GetAttributes($verified) -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Running Parsec module differs from selected build'
    }
    Assert-ReparoParsecFile $Path $Plan.Signer
    if ((Get-FileHash -LiteralPath $Path -ErrorAction Stop).Hash -cne $SelectedHash) {throw 'Verified module mismatch'}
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
        $manifest=[IO.File]::ReadAllText("$data\appdata.json")|ConvertFrom-Json -ErrorAction Stop
        $app=$manifest.so_name
        if($app -cnotmatch '\Aparsecd-(150-[0-9]{2,4}[a-z]?)\.dll\z'){ return }
        $build=$Matches[1]
        $version=[string]$key.GetValue('DisplayVersion')
        [void](Get-ReparoParsecNumber $version)
        $launcher="$program\parsecd.exe"
        foreach ($file in $launcher,"$program\pservice.exe","$data\$app") {Assert-ReparoParsecFile $file $Plan.Signer}
        $hash=(Get-FileHash -LiteralPath "$data\$app" -ErrorAction Stop).Hash
        if ($manifest.hash -ne $hash -or $manifest.entry_symbol -cne 'wx_main') {return}
        $loaded=@(foreach ($p in [Diagnostics.Process]::GetProcessesByName('parsecd')) {
            try {
                if ($p.MainModule.FileName -ne $launcher) {throw 'Unexpected Parsec process'}
                foreach ($dll in $p.Modules) {
                    if ($dll.ModuleName -cmatch '\Aparsecd-(150-[0-9]{2,4}[a-z]?)\.dll\z') {
                        Assert-ReparoParsecModule $Plan $program $data $app $hash $dll.FileName
                        $build
                    }
                }
            } finally {$p.Dispose()}
        })
        $drivers=Get-ReparoParsecDriverStamp
        $settings=Get-ReparoParsecProfile $data
        if (!$settings -or $settings -notmatch 'config\.(txt|json)=') {return}
        $stable=if ($Plan.Display -eq '150-105c') {Get-ReparoParsecProfile $data -IgnoreDecoderCache}
        [pscustomobject]@{
            Registered=$version;Runtime=$build;Loaded=($loaded -contains $build);Launcher=$launcher
            Service=(Get-Service -Name Parsec -ErrorAction Stop).Status.ToString()
            Drivers=$drivers;Profile=$settings;StableProfile=$stable;Data=$data
            Hash=$hash
        }
    } finally { if ($key){$key.Dispose()}; if ($config){$config.Dispose()} }
}

function Get-ReparoParsecOutcome($Plan,$Before,$After) {
    if (!$After -or $After.Service -ne 'Running') {
        return @('Failed','Parsec service or runtime unavailable. Check local access before retrying.')
    }
    $unchanged=$After.Profile -ceq $Before.Profile
    if (!$unchanged -and $Plan.Display -eq '150-105c' -and $Before.StableProfile) {
        $unchanged=$After.StableProfile -ceq $Before.StableProfile
    }
    if (!$Before.Drivers -or !$Before.Profile -or $After.Drivers -cne $Before.Drivers -or !$unchanged) {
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

function Test-ReparoParsecSource($State) {
    # The tested machine-wide 103a client, 104a loader and service. Never
    # replace a newer loader or trust WinGet's possibly stale registration.
    if ($State.Runtime -cne '150-103a' -or $State.Registered -notin '150-103a','150-104a' -or
        !$State.StableProfile -or $State.Profile -notmatch 'config\.json=' -or $State.Profile -notmatch 'config\.txt=') {return $false}
    $program=Split-Path -Parent $State.Launcher
    return ($State.Hash -ceq 'DD48E931476BB4F9B8FCD59DDC26A02648E10E7E1F0FA2B5C0C6312C048BD259' -and
        (Get-FileHash -LiteralPath $State.Launcher -ErrorAction Stop).Hash -ceq 'E1181C0EE31FB49E19038081C111387FC70BE880FA1E3A783E6EC62004C5B4E0' -and
        (Get-FileHash -LiteralPath "$program\pservice.exe" -ErrorAction Stop).Hash -ceq '566F3DFD079B1C3129AAE68645F0005A869544078AA86B0A14864A36AD7AA9CF')
}

function Get-ReparoParsecPackage {
    Add-Type -AssemblyName System.Net.Http
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false
    $handler.UseCookies=$false
    $client=[Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout=[TimeSpan]::FromSeconds(45)
        $client.MaxResponseContentBufferSize=5MB
        return ,$client.GetByteArrayAsync('https://builds.parsec.app/package/parsec-windows-new.exe').GetAwaiter().GetResult()
    } finally { $client.Dispose() }
}

function Assert-ReparoParsecStage($Plan,$Before) {
    $program=Split-Path -Parent $Before.Launcher
    $seed="$program\skel\parsecd-150-105c.dll"
    foreach($folder in $program,"$program\skel",$Before.Data) {
        if ([IO.File]::GetAttributes($folder) -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected Parsec directory'}
    }
    foreach($file in $Before.Launcher,"$program\pservice.exe",$seed){Assert-ReparoParsecFile $file $Plan.Signer}
    $manifest="$program\skel\appdata.json"
    if (([IO.File]::GetAttributes($manifest) -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-FileHash -LiteralPath $manifest -ErrorAction Stop).Hash -cne '002DD54011D9F1D0D6FBABBB11C94C53AF706DF35EF32D406F14035E91E6FF72' -or
        (Get-FileHash -LiteralPath $seed -ErrorAction Stop).Hash -cne $Plan.Hash -or
        (Get-FileHash -LiteralPath $Before.Launcher -ErrorAction Stop).Hash -cne '9AE7588E68C24C8DFEA187152FCE8CEB8C58817E063770E55E313E1C33F10CC4' -or
        (Get-FileHash -LiteralPath "$program\pservice.exe" -ErrorAction Stop).Hash -cne 'B2418DED32B3DD1DD7456F27B4DFE90BE15317B18F217CA50F260573D2A34ACE' -or
        (Get-Service -Name Parsec -ErrorAction Stop).Status -ne 'Running' -or
        (Get-ReparoParsecProfile $Before.Data) -cne $Before.Profile -or
        (Get-ReparoParsecDriverStamp) -cne $Before.Drivers) {throw 'Parsec stage verification failed'}
}

function Install-ReparoParsecProgram($Plan,$Before) {
    $bytes=Get-ReparoParsecPackage
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $digest=[BitConverter]::ToString($sha.ComputeHash([byte[]]$bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    if ($digest -cne 'C59BF802FE96488E02F9E508BFCD523E7D0C73481EF693BAE8CEB119FF28F2F3') {throw 'Unreviewed Parsec installer'}
    # Never execute a download from a user-writable temp or profile directory.
    $root=[Environment]::GetFolderPath('ProgramFiles')
    $setup=Join-Path $root ('Reparo-Parsec-'+[guid]::NewGuid().ToString('N')+'.exe')
    $held=@()
    $created=$false
    try {
        $stream=[IO.File]::Open($setup,'CreateNew','Write','None')
        $created=$true
        try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
        $held+=[IO.File]::Open($setup,'Open','Read','Read')
        Assert-ReparoParsecFile $setup $Plan.Signer
        if ((Get-FileHash -LiteralPath $setup -ErrorAction Stop).Hash -cne $digest) {throw 'Changed Parsec installer'}
        $now=Get-ReparoParsecState $Plan
        if (!$now -or !(Test-ReparoParsecSource $now) -or $now.Service -ne 'Running' -or $now.Data -ne $Before.Data -or
            $now.Drivers -cne $Before.Drivers -or $now.Profile -cne $Before.Profile) {throw 'Parsec changed during download'}
        # /nocleanuser by itself still rewrites config.txt, changing app_channel.
        # Hold existing settings read-only throughout setup. Never rewrite them.
        foreach ($name in 'config.txt','config.json','hotkey.json') {
            $file=Join-Path $Before.Data $name
            if (Test-Path -LiteralPath $file -PathType Leaf) { $held+=[IO.File]::Open($file,'Open','Read','Read') }
        }
        if ((Get-ReparoParsecProfile $Before.Data) -cne $Before.Profile) {throw 'Profile changed during preparation'}
        if (!(Test-ReparoParsecSession) -or (Test-ReparoParsecPinned)) {return $false}
        [void](Start-ReparoProcessWithExplorerToken -ApplicationPath $Before.Launcher -Arguments ' ' -CheckOnly)
        if (!(Test-ReparoParsecIdle)) {return $false}
        Write-ReparoLog '[PUBLISHER] Parsec Force verified the installer. Updating program files with settings protected and driver installation disabled.'
        $p=Start-Process -FilePath $setup -WorkingDirectory $root -ArgumentList '/silent /programfiles /norun /nodrivers /nocleanuser' -WindowStyle Hidden -PassThru -ErrorAction Stop
        try {
            $p.WaitForExit()
            if ($p.ExitCode -ne 0) {throw "Parsec setup exited $($p.ExitCode)"}
        } finally { $p.Dispose() }
    } finally {
        foreach($stream in $held) { $stream.Dispose() }
        if ($created) { Remove-Item -LiteralPath $setup -ErrorAction Stop }
    }
    Assert-ReparoParsecStage $Plan $Before
    return $true
}

function Test-ReparoParsecPinned {
    $pins=@(& winget.exe pin list --id Parsec.Parsec --exact --disable-interactivity 2>&1)
    return ($LASTEXITCODE -ne 0 -or [bool]($pins -match '(?i)\bParsec\.Parsec\b'))
}

function Invoke-ReparoParsecUpdate {
    param($Plan,[switch]$PreviewOnly,[switch]$ForceUpdate)
    if (!$Plan.Supported) { return @('Skipped','New Parsec build requires publisher review.') }
    if ($ForceUpdate) {
        $Plan=$Plan.PSObject.Copy()
        $Plan.Display='150-105c'
        if ($PreviewOnly) {return @('Pending','Would update a reviewed, closed Parsec client to 150-105c and verify the running build, settings and drivers. No forced close.')}
    }
    if ($PreviewOnly) { return @('Pending','Would check the signed Parsec runtime. Use the built-in updater from the local desktop. No reinstall or forced close.') }
    if (!(Test-ReparoCurrentProcessElevated)) { return @('Skipped','Parsec verification needs the maintenance service or administrator privileges. No changes made.') }
    $mutex=[Threading.Mutex]::new($false,'Global\Reparo-Parsec-Publisher-v1')
    $held=$false
    $phase='checking the signed Parsec installation'
    $setupPhase=$false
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
        if (!(Test-ReparoParsecIdle)) { return @('Skipped','Remote access protected. Parsec is running. Close it locally before using Force.') }
        if (!$ForceUpdate -and (Get-ReparoParsecNumber $before.Registered) -ge $target) {
            return @('Skipped',"Open Parsec locally to verify its built-in update. Registered $($before.Registered), selected $($before.Runtime). No reinstall or forced close.")
        }
        $phase='checking WinGet pins'
        if (Test-ReparoParsecPinned) { return @('Skipped','Parsec pin or unavailable pin inventory. Review WinGet pins.') }
        if (!$ForceUpdate) {
            return @('Skipped',"Open Parsec locally to run its built-in update, or close it and choose Force. Registered $($before.Registered), selected $($before.Runtime).")
        }
        if (!(Test-ReparoParsecSession) -or !(Test-ReparoParsecSource $before)) {
            return @('Skipped','Parsec Force needs a local desktop and a reviewed machine-wide client, loader and service. No changes made.')
        }
        $phase='checking the local desktop'
        [void](Start-ReparoProcessWithExplorerToken -ApplicationPath $before.Launcher -Arguments ' ' -CheckOnly)
        if (!(Test-ReparoParsecIdle)) {return @('Skipped','Remote access protected. Parsec started during verification.')}
        if (Get-Command Write-ReparoActivity -CommandType Function -ErrorAction SilentlyContinue) {
            Write-ReparoActivity 'Running' 'Updating Parsec and checking its virtual drivers'
        }
        $phase='applying the signed Parsec program update'
        $setupPhase=$true
        if (!(Install-ReparoParsecProgram $Plan $before)) {
            return @('Skipped','Parsec activity, session or pin status changed before setup. No update started.')
        }
        $phase='starting the updated client'
        for($attempt=1;$attempt -le 2;$attempt++) {
            if (!(Test-ReparoParsecSession) -or !(Test-ReparoParsecIdle)) {
                return @('Failed','Parsec program files changed, but another session or client appeared. Open Parsec locally to verify the update.')
            }
            $receipt=Start-ReparoProcessWithExplorerToken -ApplicationPath $before.Launcher -Arguments ' ' -ObserveStartup
            if ($null -eq $receipt.StartupExit) {break}
            Write-ReparoLog ("[PUBLISHER] Parsec bootstrap exit {0}. Verifying signed handoff." -f $receipt.StartupExit)
            # Some installs already have a service-launched client at bootstrap
            # exit. Trust only the full verified outcome below, never the code alone.
            $seeded=Get-ReparoParsecState $Plan
            if (!$seeded -or $seeded.Hash -cne $Plan.Hash -or $seeded.Runtime -cne $Plan.Display) {throw 'Unexpected seeded build'}
            if ($seeded.Loaded) {break}
            if ($attempt -ne 1 -or $receipt.StartupExit -ne 2) {throw 'Unexpected Parsec startup exit'}
            # A second launch is restricted to a verified seed and no client.
            Assert-ReparoParsecStage $Plan $before
            Write-ReparoLog '[PUBLISHER] Verified Parsec bootstrap exit 2 and selected 150-105c. Retrying startup once.'
        }
        $phase='verifying the running Parsec build'
        $after=Get-ReparoParsecState $Plan
        if (!$after -or !$after.Loaded -or $after.Hash -cne $Plan.Hash -or $after.Runtime -cne $Plan.Display) {
            return @('Failed','Parsec program files changed. Open Parsec locally to verify the running client before retrying.')
        }
        return Get-ReparoParsecOutcome $Plan $before $after
    } catch {
        Write-ReparoLog ("[PUBLISHER] Parsec stopped while {0}. {1} {2:X8}" -f $phase,$_.Exception.GetType().Name,$_.Exception.HResult)
        if (!$setupPhase -and $phase -eq 'checking the local desktop') {
            if ($_.Exception.GetBaseException().Message -eq 'Local console session required.') {
                return @('Skipped','Remote access protected. Use the local desktop for Parsec Force. No update started.')
            }
            if ($_.FullyQualifiedErrorId -match 'COMPILER_ERRORS|SOURCE_CODE_ERROR') {
                return @('Failed','The local desktop launcher compiler could not resolve its references. Repair Reparo before retrying. No update started.')
            }
        }
        if ($setupPhase) {return @('Failed',"Parsec failed while $phase. Program files may have changed. Check access and open Parsec locally before retrying.")}
        return @('Failed',"Parsec stopped while $phase. Review the local log before retrying.")
    } finally {
        if ($held) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Select-ReparoPublisherUpdates {
    param([object[]]$Rows,[switch]$Explicit,[switch]$PreviewOnly,[string[]]$ExcludedIds,[switch]$ForceUpdate)
    $matchesParsec=@($Rows | Where-Object { $_.Id -eq 'Parsec.Parsec' })
    $handled=$false
    foreach($row in $Rows) {
        if ($row.Id -ne 'Parsec.Parsec') { $row; continue }
        if ($handled) {continue}
        $handled=$true
        $plan=Get-ReparoPublisherPlan $row.Source $row.Id $row.Version
        if (!$plan -or $matchesParsec.Count -ne 1 -or $row.Software -ne 'Parsec') {
            Add-ReparoSummaryRecord -Bucket Skipped -Software 'Parsec' -CurrentVersion $row.CurrentVersion -Version $row.Version -Method 'publisher' -PackageId $row.Id -Reason 'Ambiguous Parsec package. Check the app and virtual drivers locally.'
            continue
        }
        if ($row.Id -in $ExcludedIds) { $outcome=@('Skipped','Version locked.') }
        elseif (!$Explicit -and !$ForceUpdate) { $outcome=@('Skipped','Select Parsec individually to verify its built-in updater. WinGet upgrades are disabled for this app.') }
        else { $outcome=Invoke-ReparoParsecUpdate -Plan $plan -PreviewOnly:$PreviewOnly -ForceUpdate:$ForceUpdate }
        Write-ReparoLog ("[PUBLISHER] {0} {1}: {2}" -f $plan.Name,$outcome[0],$outcome[1])
        $version=if ($outcome.Count -gt 2) {$outcome[2]} else {$row.Version}
        Add-ReparoSummaryRecord -Bucket $outcome[0] -Software $plan.Name -CurrentVersion $row.CurrentVersion -Version $version -Method 'publisher' -PackageId $row.Id -Reason $outcome[1]
    }
}
