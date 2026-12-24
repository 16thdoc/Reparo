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
        $start=[Diagnostics.ProcessStartInfo]::new($setup,'/silent /programfiles /norun /nodrivers /nocleanuser')
        $start.WorkingDirectory=$root
        $start.CreateNoWindow=$true
        $start.UseShellExecute=$false
        $start.WindowStyle='Hidden'
        $p=[Diagnostics.Process]::Start($start)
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

# Only registered app identities may use an interactive update. The provider
# owns discovery, closure, installation and verification as one operation.
function Assert-ReparoAppFile([string]$Path,[string]$Publisher) {
    $file=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected application redirect.' }
    $sig=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.GetNameInfo('SimpleName',$false) -cne $Publisher) {
        throw "Expected a valid $Publisher signature."
    }
}

function Get-ReparoInteractiveState([string]$Id) {
    $ErrorActionPreference='Stop'
    $programs=[Environment]::GetFolderPath('ProgramFiles')
    switch ($Id) {
        'Microsoft.Edge' {
            $client=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{56EB18F8-B008-4CBD-B6D2-8C97FE7E9062}'
            $path=Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft\Edge\Application\msedge.exe'
            if ($client.name -ne 'Microsoft Edge' -or $client.pv -notmatch '^\d+(\.\d+){3}$') { throw 'Edge Stable registration missing.' }
            Assert-ReparoAppFile $path 'Microsoft Corporation'
            if ([Diagnostics.FileVersionInfo]::GetVersionInfo($path).ProductVersion -ne $client.pv) {
                throw 'Edge registration and executable differ. Finish the current Edge restart and check again.'
            }
            return @{Version=$client.pv;Image=$path;Launch=$path;Arguments='--restore-last-session'}
        }
        'Spotify.Spotify' {
            $client=Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Spotify'
            $dir=Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Spotify'
            $path=Join-Path $dir 'Spotify.exe'
            if ($client.Publisher -ne 'Spotify AB' -or $client.InstallLocation.TrimEnd('\') -ine $dir -or
                $client.DisplayVersion -notmatch '^(\d+(?:\.\d+){3})(?:\.g[a-f0-9]{7,40})?$') { throw 'Unrecognized Spotify user registration.' }
            $number=$Matches[1]
            Assert-ReparoAppFile $path 'Spotify AB'
            if ([Diagnostics.FileVersionInfo]::GetVersionInfo($path).ProductVersion -ne $number) { throw 'Spotify file and user registration disagree.' }
            return @{Version=$client.DisplayVersion;Image=$path;Launch=$path;Arguments=' '}
        }
        'Plex.Plexamp' {
            $client=Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Plexamp'
            $dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Plexamp'
            $path=Join-Path $dir 'Plexamp.exe'
            if ($client.Publisher -ne 'plex' -or $client.InstallLocation.Trim('"').TrimEnd('\') -ine $dir -or
                $client.DisplayVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'Plexamp user registration does not match.' }
            Assert-ReparoAppFile $path 'Plex, Inc.'
            if ([Diagnostics.FileVersionInfo]::GetVersionInfo($path).ProductVersion -ne $client.DisplayVersion) { throw 'Plexamp file and registration disagree.' }
            return @{Version=$client.DisplayVersion;Image=$path;Launch=$path;Arguments=' '}
        }
        'OpenAI.ChatGPT' {
            $name='OpenAI.Codex'; $family='OpenAI.Codex_2p2nqsd0c76g0'; $appId='App'; $exe='app\ChatGPT.exe'
        }
        'Microsoft.Teams' {
            $name='MSTeams'; $family='MSTeams_8wekyb3d8bbwe'; $appId='MSTeams'; $exe='ms-teams.exe'
        }
        default { throw 'Unsupported interactive application.' }
    }
    $app=@(Get-AppxPackage -Name $name | Where-Object {
        $_.PackageFamilyName -ceq $family -and $_.Status -eq 'Ok' -and
        $_.InstallLocation -ieq (Join-Path $programs "WindowsApps\$($_.PackageFullName)")
    })
    if ($app.Count -ne 1) { throw "Missing or ambiguous signed-in $Id package." }
    $applications=(Get-AppxPackageManifest -Package $app[0].PackageFullName).Package.Applications.Application
    $helper=$null
    if ($Id -eq 'OpenAI.ChatGPT') {
        # The native messaging host has its own app ID. It can remain open
        # and block registration after the main window exits (AppX event 638).
        $hostExe='app\resources\plugins\openai-bundled\plugins\chrome\extension-host\windows\x64\extension-host.exe'
        $entry=@($applications | Where-Object { $_.Id -ceq 'CodexChromeNativeHost' -and $_.Executable.Replace('/','\') -ieq $hostExe })
        if ($entry.Count -eq 1) { $helper=Join-Path $app[0].InstallLocation $hostExe }
    }
    $target=@($applications |
        Where-Object { $_.Id -ceq $appId -and $_.Executable.Replace('/','\') -ieq $exe })
    $path=Join-Path $app[0].InstallLocation $exe
    if ($target.Count -ne 1 -or !(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Could not verify $Id app identity." }
    return @{Version=[string]$app[0].Version;Name=$name;Family=$family;SignatureKind=$app[0].SignatureKind;Architecture=$app[0].Architecture
        Image=$path;Helper=$helper;Launch="$env:windir\explorer.exe";Arguments="shell:AppsFolder\$family!$appId"}
}

function Test-ReparoInteractiveManifest($Id,$Type,$Version,[string]$Manifest) {
    if ($Version -cnotmatch '\A\d+(?:\.\d+){2,3}(?:\.g[a-f0-9]{7,40})?\z') { return $false }
    if ($Id -eq 'Spotify.Spotify') {
        if ($Type -ne 'exe') { return $false }
        $publisher='Spotify AB'
        $url='https://download.scdn.co/SpotifyFullSetupX64.exe'
    } elseif ($Id -eq 'Plex.Plexamp') {
        if ($Type -ne 'nullsoft' -or $Version -notmatch '^\d+\.\d+\.\d+$') { return $false }
        $publisher='Plex, Inc.'
        $url="https://plexamp.plex.tv/desktop/Plexamp-$Version-x86_64-setup.exe"
    } elseif ($Id -eq 'OpenAI.ChatGPT') {
        if ($Type -ne 'msix') { return $false }
        $publisher='OpenAI'
        $url="https://persistent.oaistatic.com/codex-app-prod/releases/$Version/ChatGPT-x64.msix"
    } elseif ($Id -eq 'Microsoft.Teams') {
        if ($Type -ne 'msix') { return $false }
        $publisher='Microsoft Corporation'
        $url="https://teamsinstaller.public.onecdn.static.microsoft/production-windows-x64/$Version/MSTeams-x64.msix"
    } else { return $false }
    foreach ($key in 'Version','Publisher','Installer Type','Installer Url','Installer SHA256') {
        $fields=[regex]::Matches($Manifest,"(?im)^[ \t]*$key\:\s*([^\r\n]+)\r?$")
        if ($fields.Count -ne 1) { return $false }
        $value=$fields[0].Groups[1].Value.Trim()
        switch ($key) {
            'Version'          { if ($value -cne $Version) {return $false} }
            'Publisher'        { if ($value -cne $publisher) {return $false} }
            'Installer Type'   { if ($value -ine $Type) {return $false} }
            'Installer Url'    { if ($value -cne $url) {return $false} }
            'Installer SHA256' { if ($value -notmatch '^[a-f0-9]{64}$') {return $false} }
        }
    }
    $current=Get-ReparoInteractiveState $Id
    return [bool]$current.Version
}

function Assert-ReparoPinClear([string]$Id) {
    if ($Id -notin 'Microsoft.Edge','OpenAI.ChatGPT','Microsoft.Teams') { throw 'Unknown package pin query.' }
    # Some clients return the whole pin table even with --id and --exact.
    # Only a parsed, complete Id column can rule out a matching pin.
    $text=Invoke-ReparoPackageProbe "pin list --id $Id --exact --source winget"
    if (!$text) { throw "WinGet pin inventory unavailable for $Id." }
    $rows=@($text -split '\r?\n' | Where-Object { $_.Trim() })
    if ($rows.Count -eq 1 -and $rows[0].Trim() -match '^(?:There are no pins configured|No pins (?:configured|found)|No (?:installed )?package found(?: matching input criteria)?)\.?$') { return }
    if ($rows.Count -lt 3 -or $rows[0] -notmatch '^Name\s+(?<id>Id)\s+(?<ver>Version)\s+Source\s+Pin type(?:\s+Pinned version)?\s*$' -or
        $rows[1] -notmatch '^-+\s*$') { throw "Unverified WinGet pin table for $Id." }
    $start=$rows[0].IndexOf('Id',[StringComparison]::Ordinal)
    $end=$rows[0].IndexOf('Version',[StringComparison]::Ordinal)
    foreach ($line in $rows[2..($rows.Count-1)]) {
        if ($line.Length -le $end -or $line[$start-1] -ne ' ' -or $line[$end-1] -ne ' ' -or
            $line.Substring($end) -notmatch '^\S+\s+winget\s+(?:Gating|Blocking|Pinning|Pinned|Pin)(?:\s|$)') {
            throw "Unverified WinGet pin row for $Id."
        }
        $key=$line.Substring($start,$end-$start).TrimEnd()
        if ($key -like '*...*' -or $key -notmatch '^[a-z0-9][a-z0-9._+-]*$') { throw "Incomplete WinGet pin identity for $Id." }
        if ($key -ieq $Id) { throw "$Id is pinned in WinGet. No update attempted." }
    }
}

function Assert-ReparoEdgePolicy {
    if (![Environment]::Is64BitProcess -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'Edge Stable requires the x64 adapter.' }
    $guid='{56EB18F8-B008-4CBD-B6D2-8C97FE7E9062}'
    foreach ($key in 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate','HKLM:\SOFTWARE\WOW6432Node\Policies\Microsoft\EdgeUpdate') {
        if (!(Test-Path -LiteralPath $key -ErrorAction Stop)) { continue }
        $policy=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
        foreach ($item in $policy.PSObject.Properties) {
            if (($item.Name -in 'UpdateDefault',"Update$guid" -and $item.Value -ne 1) -or
                ($item.Name -in "TargetVersionPrefix$guid","TargetChannel$guid","RollbackToTargetVersion$guid" -and $item.Value) -or
                $item.Name -like 'UpdatesSuppressed*') { throw 'Managed Edge Update policy controls this installation.' }
        }
    }
    Assert-ReparoPinClear 'Microsoft.Edge'
}

function Get-ReparoEdgeArtifact([string]$Version,[string]$Manifest,$Products) {
    if ($Version -notmatch '^\d+(\.\d+){3}$' -or $Manifest -notmatch '(?im)^Version:\s*(\S+)\s*$' -or $Matches[1] -cne $Version -or
        $Manifest -notmatch '(?im)^Publisher:\s*Microsoft Corporation\s*$' -or $Manifest -notmatch '(?im)^\s*Installer Type:\s*msi\s*$') {
        throw 'WinGet Edge Stable MSI offer changed.'
    }
    $hashes=[regex]::Matches($Manifest,'(?im)^\s*Installer SHA256:\s*([a-f0-9]{64})\s*$')
    $stable=@($Products | Where-Object Product -ceq Stable)
    if ($hashes.Count -ne 1 -or $stable.Count -ne 1) { throw 'Ambiguous Edge release metadata.' }
    $release=@($stable[0].Releases | Where-Object { $_.Platform -eq 'Windows' -and $_.Architecture -eq 'x64' -and $_.ProductVersion -ceq $Version })
    if ($release.Count -ne 1) { throw 'No matching Windows x64 Edge Stable release.' }
    $assets=@($release[0].Artifacts | Where-Object ArtifactName -eq 'msi')
    if ($assets.Count -ne 1 -or $assets[0].HashAlgorithm -ne 'SHA256' -or
        $assets[0].Hash -ine $hashes[0].Groups[1].Value -or
        ([long]$assets[0].SizeInBytes -le 0 -or [long]$assets[0].SizeInBytes -gt 1GB) -or
        $assets[0].Location -cnotmatch '\Ahttps://msedge\.sf\.dl\.delivery\.mp\.microsoft\.com/filestreamingservice/files/[a-fA-F0-9-]{36}/MicrosoftEdgeEnterpriseX64\.msi\z') {
        throw 'Edge URL, architecture, size or SHA-256 disagrees with the trusted release.'
    }
    return $assets[0]
}

function Save-ReparoEdgeMsi([string]$Version,[string]$File) {
    $ErrorActionPreference='Stop'
    $ProgressPreference='SilentlyContinue'
    Assert-ReparoEdgePolicy
    $manifest=Invoke-ReparoPackageProbe "show --id Microsoft.Edge --exact --source winget --architecture x64 --version $Version"
    $products=Invoke-RestMethod -UseBasicParsing -Uri 'https://edgeupdates.microsoft.com/api/products?view=enterprise' -TimeoutSec 30 -MaximumRedirection 0
    $asset=Get-ReparoEdgeArtifact $Version $manifest $products
    Invoke-WebRequest -UseBasicParsing -Uri $asset.Location -TimeoutSec 300 -MaximumRedirection 0 -OutFile $File
    if ((Get-Item -LiteralPath $File).Length -ne $asset.SizeInBytes -or (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ine $asset.Hash) {
        throw 'Edge installer size or SHA-256 mismatch.'
    }
    Assert-ReparoAppFile $File 'Microsoft Corporation'
    Write-ReparoLog "[EDGE] Microsoft and WinGet agree on Edge $Version SHA-256 $($asset.Hash). Microsoft signature valid."
}

function Test-ReparoImageRunning([string]$Image,[switch]$AnySession) {
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $name=[IO.Path]::GetFileNameWithoutExtension($Image)
    foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
        try {
            if (!$p.HasExited -and ($AnySession -or $p.SessionId -eq $session) -and $p.Path -ieq $Image) { return $true }
        } finally { $p.Dispose() }
    }
    return $false
}

function Restart-ReparoInteractiveApp($Id,$Before) {
    $state=try { Get-ReparoInteractiveState $Id } catch { $Before }
    if (!(Test-ReparoImageRunning $state.Image)) {
        if ($Id -eq 'Plex.Plexamp') { Assert-ReparoAppFile $state.Image 'Plex, Inc.' }
        if ($Id -eq 'Spotify.Spotify') { Assert-ReparoAppFile $state.Image 'Spotify AB' }
        if ($Id -eq 'Microsoft.Edge') { Assert-ReparoAppFile $state.Image 'Microsoft Corporation' }
        if (Test-ReparoCurrentProcessElevated) {
            $null=Start-ReparoProcessWithExplorerToken -ApplicationPath $state.Launch -Arguments $state.Arguments
        } else {
            $start=New-Object Diagnostics.ProcessStartInfo
            $start.CreateNoWindow=$true
            $start.FileName=$state.Launch
            $start.Arguments=$state.Arguments
            $start.UseShellExecute=$false
            $proc=[Diagnostics.Process]::Start($start)
            if ($proc) { $proc.Dispose() }
        }
    }
    for ($i=0;$i -lt 30;$i++) {
        Start-Sleep -Milliseconds 500
        if ((Test-ReparoImageRunning $state.Image)) {
            Write-ReparoLog "[APP-REOPEN] $Id running in the original session. Version $($state.Version)."
            return
        }
    }
    throw 'Could not confirm the original application reopened in the signed-in session.'
}

function Invoke-ReparoInteractiveWorker($Row,[string]$Installer) {
    if (Test-ReparoCurrentProcessElevated) {
        return Invoke-ReparoNonElevatedWingetUpdate -Id $Row.Id -Source winget -ExpectedVersion $Row.Version -TimeoutSeconds $WingetTimeoutSeconds
    }
    $flags=Get-ReparoUserInstallerFlags -Type $Installer
    $command='& winget upgrade --id '+(ConvertTo-ReparoPowerShellLiteral $Row.Id)+' --exact --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --silent'+$flags+'; exit $LASTEXITCODE'
    return Invoke-ReparoTimedCommand -ShellPath (Resolve-ReparoShell) -Command $command -Section WingetUser -TimeoutSeconds $WingetTimeoutSeconds
}

# WinGet can be behind the Store. Register only the existing trusted family,
# never a manifest extracted from a download or a user-writable file.
function Find-ReparoStagedPackage($Packages,$Before,[string]$Target) {
    if (!$Before.Family -or $Before.SignatureKind -ne 'Store' -or $Target -notmatch '^\d+(\.\d+){3}$') { return }
    $qualified=@($Packages | Where-Object {
        $_.PackageFamilyName -ceq $Before.Family -and $_.SignatureKind -eq 'Store' -and
        $_.Architecture -eq $Before.Architecture -and $_.Status -in 'Ok','Servicing' -and
        $_.PackageUserInformation.InstallState -contains 'Staged' -and
        [version]$_.Version -ge [version]$Target -and [version]$_.Version -gt [version]$Before.Version -and
        $_.PackageFullName -ceq ('{0}_{1}_{2}__{3}' -f $Before.Name,$_.Version,([string]$Before.Architecture).ToLowerInvariant(),$Before.Family.Split('_')[-1]) -and
        $_.InstallLocation -ieq (Join-Path ([Environment]::GetFolderPath('ProgramFiles')) "WindowsApps\$($_.PackageFullName)")
    })
    if ($qualified.Count -gt 1) { throw 'Multiple staged Store builds. Wait for Windows to finish registration.' }
    if ($qualified.Count -eq 1) { return $qualified[0] }
}

function Complete-ReparoStagedPackage($Before,[string]$Target,[string]$Id) {
    if ($Id -notin 'OpenAI.ChatGPT','Microsoft.Teams' -or !(Test-ReparoCurrentProcessElevated)) { return }
    $candidate=Find-ReparoStagedPackage @(Get-AppxPackage -AllUsers -Name $Before.Name -ErrorAction Stop) $Before $Target
    if (!$candidate) { return }
    Assert-ReparoPinClear $Id
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    if ($session -le 0 -or @(Get-Process explorer -ErrorAction Stop | Where-Object SessionId -ne $session).Count) {
        throw 'Another desktop is signed in. Store activation deferred.'
    }
    $root=[IO.Path]::GetDirectoryName($Before.Image)
    if ($Id -eq 'OpenAI.ChatGPT') { $root=[IO.Path]::GetDirectoryName($root) }
    $root+='\'
    $protected=@(Get-ReparoProtectedProcessIds)
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {
        $_.ExecutablePath -and $_.ExecutablePath.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -and $_.SessionId -gt 0
    })) {
        $owner=Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid -ErrorAction Stop
        if ($p.ProcessId -in $protected -or $p.SessionId -ne $session -or $owner.ReturnValue -ne 0 -or $owner.Sid -ne $sid) {
            throw 'Protected or different user process still holds this package.'
        }
    }
    $live=Get-ReparoInteractiveState $Id
    if ($live.Version -cne $Before.Version) { return }
    Write-ReparoLog "[ACTIVATE] $Id registering signed Store build $($candidate.Version) for this account. WinGet offered $Target."
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage $candidate.PackageFullName -ForceTargetApplicationShutdown -ErrorAction Stop
    } catch {
        $code=[regex]::Match($_.Exception.Message,'(?i)0x[0-9a-f]{8}').Value
        throw "Store activation failed $code. Review Windows AppXDeploymentServer events for $Id."
    }
    return [string]$candidate.Version
}

function Test-ReparoInteractiveVersion($Id,[string]$Actual,[string]$Target) {
    if ($Actual -ceq $Target) { return $true }
    return ($Id -in 'OpenAI.ChatGPT','Microsoft.Teams' -and $Actual -match '^\d+(\.\d+){3}$' -and [version]$Actual -gt [version]$Target)
}

function Invoke-ReparoInteractiveUpdate($Row,[switch]$ForceUpdate) {
    $ErrorActionPreference='Stop'
    $id=$Row.Id
    $version=$Row.Version
    $wasOpen=$false
    $before=$stage=$msi=$guard=$lock=$null
    $step='ownership'
    $edge=$id -eq 'Microsoft.Edge'
    $result=@{Bucket='Skipped';Reason='Update preflight did not complete.';Code=$null;Changed=$false}
    try {
        if ($Row.Source -ne 'winget' -or $version -cnotmatch '\A\d+(?:\.\d+){2,3}(?:\.g[a-f0-9]{7,40})?\z') { throw 'Expected an exact WinGet version.' }
        if ([Diagnostics.Process]::GetCurrentProcess().SessionId -le 0) { throw 'A signed-in user session is required.' }
        $before=Get-ReparoInteractiveState $id
        if ($before.Version -ceq $version) {
            $result.Bucket='Current'; $result.Reason='Already current at verification.'
            return $result
        }
        if ($before.Version -cne $Row.CurrentVersion -or [version]($before.Version -replace '\.g.*$','') -ge [version]($version -replace '\.g.*$','')) {
            throw "Inventory changed. Registered $($before.Version), offered $version. Refresh the app list."
        }
        if (!$ForceUpdate -and ((Test-ReparoImageRunning $before.Image -AnySession:$edge) -or
            ($before.Helper -and (Test-ReparoImageRunning $before.Helper)))) {
            $result.Reason='App open. Quit it or select Force to close and reopen it.'
            return $result
        }
        $step='installer verification'
        Write-ReparoActivity 'Applications' "Verifying $($Row.Software) $version"
        if ($edge) {
            if (!(Test-ReparoCurrentProcessElevated)) { throw 'Administrator privileges required. Check the maintenance service.' }
            $stage=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) ('Reparo-Edge-'+[guid]::NewGuid().ToString('N'))
            $null=New-Item -ItemType Directory -Path $stage
            $msi=Join-Path $stage 'MicrosoftEdgeEnterpriseX64.msi'
            Save-ReparoEdgeMsi $version $msi
            $lock=[IO.File]::Open($msi,'Open','Read','Read')
            Assert-ReparoEdgePolicy
        } else {
            $installer=Get-ReparoUserInstaller -Id $id -Source winget -Check ([ref]$guard) -ExpectedVersion $version
            if (!$installer -or $installer -cnotlike 'interactive-*') { throw "User installer rejected. $guard" }
        }
        $step='app closure'
        $current=Get-ReparoInteractiveState $id
        if ($current.Version -cne $before.Version -or $current.Image -ine $before.Image) { throw 'App changed during preflight. Refresh inventory.' }
        if ($ForceUpdate) {
            if (Test-ReparoCurrentProcessElevated) {
                $null=Start-ReparoProcessWithExplorerToken -ApplicationPath $before.Launch -Arguments $before.Arguments -CheckWorker
            }
            Close-ReparoDesktopPackage -PackageId $id -Software $Row.Software -VerifiedImages @($before.Image) -WasOpen ([ref]$wasOpen)
            if ($before.Helper -and (Test-ReparoImageRunning $before.Helper)) {
                Close-ReparoDesktopPackage -PackageId $id -Software $Row.Software -VerifiedImages @($before.Helper)
                if (Test-ReparoImageRunning $before.Helper) { throw 'Chrome native host still in use by the signed-in app.' }
            }
        }
        if (Test-ReparoImageRunning $before.Image -AnySession:$edge) { throw 'App is still in use. Check other sessions and retry.' }
        $step='install'
        Write-ReparoActivity 'Applications' "Installing $($Row.Software) $version"
        # AppX can commit a staged update on the final process exit.
        if ($wasOpen -and !$edge) { Start-Sleep -Seconds 2 }
        $current=Get-ReparoInteractiveState $id
        $store=$id -in 'OpenAI.ChatGPT','Microsoft.Teams'
        $registered=$null
        if ($store -and $ForceUpdate -and $current.Version -ceq $before.Version) {
            $registered=Complete-ReparoStagedPackage $before $version $id
            $current=Get-ReparoInteractiveState $id
        }
        if ($registered -or (Test-ReparoInteractiveVersion $id $current.Version $version)) {
            Write-ReparoLog "[ACTIVATE] $id staged update activated on close."
        } elseif ($current.Version -cne $before.Version) {
            throw 'App changed after closure. Refresh inventory.'
        } elseif ($edge) {
            $log=Join-Path $stage 'edge-msi.log'
            Write-ReparoLog "[EDGE] In-place update, automatic restart suppressed. MSI log $log"
            $start=[Diagnostics.ProcessStartInfo]::new("$env:windir\System32\msiexec.exe",('/i "'+$msi+'" /qn /norestart REBOOT=ReallySuppress /L*v "'+$log+'"'))
            $start.UseShellExecute=$false
            $start.CreateNoWindow=$true
            $start.WindowStyle='Hidden'
            $proc=[Diagnostics.Process]::Start($start)
            try { $proc.WaitForExit(); $result.Code=$proc.ExitCode } finally { $proc.Dispose() }
            if ($result.Code -notin 0,3010) { throw "Microsoft Edge MSI exited $($result.Code). See the local MSI log." }
            if ($result.Code -eq 3010) { Add-ReparoSummaryNote 'Edge MSI requested a Windows restart (3010). No reboot was initiated.' }
        } else {
            Write-ReparoLog "[USER] $id installing $version with signed-in WinGet ($installer)."
            $worker=Invoke-ReparoInteractiveWorker $Row $installer
            $result.Code=$worker.ExitCode
            # The Store can stage a newer version while WinGet waits for
            # AppX registration. Never reinstall, downgrade or use an arbitrary path.
            if ($store -and $ForceUpdate) {
                for ($probe=0;$probe -lt 4;$probe++) {
                    if ($probe) { Start-Sleep -Milliseconds 800 }
                    $live=Get-ReparoInteractiveState $id
                    if (Test-ReparoInteractiveVersion $id $live.Version $version) { $registered=$live.Version; break }
                    $registered=Complete-ReparoStagedPackage $before $version $id
                    if ($registered) { break }
                }
                if ($registered -and $worker.ExitCode -ne 0) {
                    Write-ReparoLog "[ACTIVATE] $id WinGet exit $($worker.ExitCode). Verifying superseding Store registration $registered."
                    $result.Code=0
                }
            }
            if (!$registered -and ($null -eq $worker.ExitCode -or $worker.ExitCode -ne 0)) {
                $reason=if ($null -eq $worker.ExitCode) { 'no verified exit' } else { '0x{0:X8}' -f ([long]$worker.ExitCode -band 4294967295L) }
                if ($worker.Output -match '0x8a150011|hash does not match|SHA-256 mismatch') { $reason+=' installer SHA-256 mismatch' }
                if ($worker.Output -match '0x80073D02|used by another process') { $reason+=' app files still in use' }
                if ($worker.PSObject.Properties['SkippedBeforeLaunch']) { $reason+=' '+$worker.Output[0] }
                throw "Signed-in WinGet returned $reason. Check the local worker receipt."
            }
        }
        $step='installed version verification'
        $observed='unavailable'
        for ($attempt=0;$attempt -lt 16;$attempt++) {
            if ($attempt) { Start-Sleep -Seconds 1 }
            try { $observed=(Get-ReparoInteractiveState $id).Version } catch { $observed=$_.Exception.Message }
            if (Test-ReparoInteractiveVersion $id $observed $version) { break }
        }
        if (!(Test-ReparoInteractiveVersion $id $observed $version)) { throw "Expected $version, observed $observed. Installer success unconfirmed." }
        $result.Version=$observed
        $result.Bucket='Updated'
        $result.Changed=$true
        $result.Reason="Verified installed version $observed."
    } catch {
        $result.Bucket='Failed'
        $result.Reason="$step failed. $($_.Exception.Message)"
        Write-ReparoLog ("[APP-ERROR] {0} {1} at line {2}. {3}" -f $id,$step,$_.InvocationInfo.ScriptLineNumber,$_.Exception.Message)
    } finally {
        if ($lock) { $lock.Dispose() }
        if ($msi) {
            Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue
            if ($result.Changed) { Remove-Item -LiteralPath (Join-Path $stage 'edge-msi.log') -Force -ErrorAction SilentlyContinue }
            try { [IO.Directory]::Delete($stage,$false) } catch { Write-ReparoLog "[EDGE] Retained diagnostic directory $stage" }
        }
        if ($wasOpen) {
            try {
                Restart-ReparoInteractiveApp $id $before
                $result.Reason+=' Reopened in the signed-in session.'
            } catch {
                $result.Reason+=" Reopen failed. $($_.Exception.Message)"
                if ($result.Changed) { $result.Bucket='Pending' }
            }
        }
    }
    return $result
}

function Select-ReparoInteractiveUpdates {
    param([object[]]$Rows,[string[]]$ExcludedIds,[switch]$ForceUpdate,[switch]$PreviewOnly)
    $handled=@{}
    foreach ($row in $Rows) {
        $id=$row.Id
        if ($id -notin 'Microsoft.Edge','Spotify.Spotify','Plex.Plexamp','OpenAI.ChatGPT','Microsoft.Teams') { $row; continue }
        if ($handled[$id]) { continue }
        $handled[$id]=$true
        $record=@{Software=$row.Software;PackageId=$id;CurrentVersion=$row.CurrentVersion;Version=$row.Version;Method=$row.Method}
        if ($id -in $ExcludedIds) { $why='Version locked.' }
        elseif (@($Rows | Where-Object Id -eq $id).Count -ne 1) { $why='Ambiguous WinGet offer. Refresh inventory.' }
        elseif ($PreviewOnly) { $why='Preview only. No app or package changes.' }
        else { $why=Get-ReparoProtectedPackageExclusion -Id $id -Software $row.Software }
        if ($why) { Add-ReparoSummaryRecord @record -Bucket Skipped -Reason $why; continue }
        $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate:$ForceUpdate
        if ($result.Changed) { $record.Version=$result.Version }
        Write-ReparoLog ("[APP] {0} {1} {2} -> {3} exit={4} {5}" -f $result.Bucket,$id,$row.CurrentVersion,$record.Version,$result.Code,$result.Reason)
        if ($result.Bucket -eq 'Current') { Add-ReparoSummaryNote "$id already current at $($row.Version)."; continue }
        $recorded=$result.Changed -or $result.Bucket -eq 'Failed'
        if ($recorded) {
            $outcome=if ($result.Changed) { 'changed' } else { 'failed' }
            $effect=if ($result.Changed) { 'version-change' } else { 'unknown' }
            Add-ReparoOutcome -Backend $row.Method -Package $row.Software -Identity $id -Outcome $outcome -Reason $result.Reason -OldVersion $row.CurrentVersion -NewVersion $record.Version -Effect $effect -ExitCode $result.Code
        }
        Add-ReparoSummaryRecord @record -Bucket $result.Bucket -Reason $result.Reason -OutcomeAlreadyRecorded:$recorded
    }
}
