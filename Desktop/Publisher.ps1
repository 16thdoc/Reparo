# Publisher adapters are reviewed code, never instructions from an inventory row.
# The WinGet manifest for Parsec.Parsec 150.104.1.0 denies WinGet upgrades.
# Only an explicit app selection can use the publisher's own Windows installer.
function Get-ReparoPublisherPlan {
    param([string]$Source,[string]$Id,[string]$Version)
    if ($Source -ne 'winget' -or $Id -ne 'Parsec.Parsec') { return }
    [pscustomobject]@{
        Name='Parsec'
        Supported=($Version -ceq '150.104.1.0')
        Version='150.104.1.0'
        Display='150-104a'
        Url='https://builds.parsec.app/package/parsec-windows.exe'
        Bytes=4403720
        Sha256='B8A9CD519010666DEF0EF6E119EB42B33B5B811216F34E4F6C8E2E25AC290FBC'
        Signer='F83EAE671EDFDE1E819B41FF6F6A2ED611A651DF'
    }
}

function Test-ReparoParsecIdle {
    # The background Windows service stays up. A client or hosting process in
    # ANY session may be our only way back in. Force never evicts Parsec.
    $active=@([Diagnostics.Process]::GetProcessesByName('parsecd')) + @([Diagnostics.Process]::GetProcessesByName('parsec'))
    try { return $active.Count -eq 0 } finally { foreach($p in $active){$p.Dispose()} }
}

function Get-ReparoParsecState {
    $program=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Parsec'
    $data=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Parsec'
    $hive=[Microsoft.Win32.Registry]::LocalMachine
    $key=$hive.OpenSubKey('SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Parsec')
    $config=$hive.OpenSubKey('SOFTWARE\Parsec')
    try {
        if (!$config -or !$key -or $config.GetValue('MLU_APPDATA') -ne $data -or
            $key.GetValue('InstallLocation') -ne $program -or $key.GetValue('Publisher') -notin @('Parsec Cloud Inc.','Unity Technologies SF')) { return }
        foreach ($path in $program,$data,"$program\skel","$program\parsecd.exe","$program\pservice.exe","$data\appdata.json") {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { return }
        }
        $app=([IO.File]::ReadAllText("$data\appdata.json")|ConvertFrom-Json -ErrorAction Stop).so_name
        if($app -cnotmatch '\Aparsecd-(150-[0-9]{2,4}[a-z]?)\.dll\z'){ return }
        $build=$Matches[1]
        $version=[string]$key.GetValue('DisplayVersion')
        if($version -cnotmatch '\A150-[0-9]{2,4}[a-z]?\z'){return}
        [pscustomobject]@{ Registered=$version; Runtime=$build; Seed=[IO.File]::Exists("$program\skel\parsecd-150-104a.dll")
            HasRuntime=[IO.File]::Exists((Join-Path $data $app)); Service=(Get-Service -Name Parsec -ErrorAction Stop).Status.ToString() }
    } finally { if ($key){$key.Dispose()}; if ($config){$config.Dispose()} }
}

function Save-ReparoParsecInstaller {
    param($Plan,[string]$Path)
    Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false
    $http=[Net.Http.HttpClient]::new($handler)
    try {
        $http.Timeout=[TimeSpan]::FromSeconds(90)
        $http.MaxResponseContentBufferSize=$Plan.Bytes
        $bytes=$http.GetByteArrayAsync($Plan.Url).GetAwaiter().GetResult()
        if ($bytes.Length -ne $Plan.Bytes) { throw 'Unexpected installer length' }
        $file=[IO.File]::Open($Path,'CreateNew','Write','None')
        try { $file.Write($bytes,0,$bytes.Length) } finally { $file.Dispose() }
    } finally { $http.Dispose() }
}

function Assert-ReparoParsecInstaller {
    param($Plan,[string]$Path)
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Path -ErrorAction Stop).Hash -ne $Plan.Sha256) { throw 'Installer digest changed' }
    $check=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($check.Status -ne 'Valid' -or $check.SignerCertificate.Thumbprint -ne $Plan.Signer -or
        [Diagnostics.FileVersionInfo]::GetVersionInfo($Path).FileVersion -ne $Plan.Version) { throw 'Installer signature or version changed' }
}

function Get-ReparoParsecOutcome {
    param($Plan,$After,[int]$ExitCode)
    if ($ExitCode -ne 0) { return @('Failed',"Parsec installer returned $ExitCode. Review the publisher installation log.") }
    if (!$After -or !$After.HasRuntime -or $After.Service -ne 'Running') {
        return @('Failed','Parsec service or runtime could not be verified after setup. Check local access before retrying.')
    }
    if ($After.Registered -eq $Plan.Display -and $After.Runtime -eq $Plan.Display -and $After.Seed) {
        return @('Updated','Verified the installed Parsec build, app files and running service.')
    }
    if ($After.Seed) {
        return @('Skipped',"Parsec setup finished. Registered $($After.Registered), app $($After.Runtime). Open Parsec locally to finish and verify the update.")
    }
    return @('Failed','Parsec setup exited without the expected app files. Review the publisher installation log.')
}

function Invoke-ReparoParsecUpdate {
    param($Plan,[switch]$PreviewOnly)
    if (!$Plan.Supported) { return @('Skipped','New Parsec installer requires a publisher signature and hash review.') }
    if ($PreviewOnly) { return @('Pending','Would verify the official Parsec installer and update only while Parsec is idle.') }
    if (!(Test-ReparoCurrentProcessElevated)) { return @('Skipped','Parsec needs the maintenance service or administrator privileges. No installer started.') }
    $phase='checking the existing installation'
    $work=$null
    $mutex=[Threading.Mutex]::new($false,'Global\Reparo-Parsec-Publisher-v1')
    $held=$false
    try {
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if(!$held){return @('Skipped','Another Parsec update is running.')}
        $before=Get-ReparoParsecState
        if (!$before -or !$before.HasRuntime -or $before.Service -ne 'Running') {
            return @('Skipped','Unrecognized or inactive Parsec machine installation. Review it locally.')
        }
        if ($before.Registered -ne '150-103a' -or $before.Runtime -ne '150-103a' -or $before.Seed) {
            return @('Skipped','Parsec installation has changed. Open Parsec locally to verify the build before retrying.')
        }
        if (!(Test-ReparoParsecIdle)) { return @('Skipped','Parsec is running. Remote access protected even with Force. Retry from the local console once idle.') }
        $phase='checking WinGet pins'
        $pins=@(& winget.exe pin list --id Parsec.Parsec --exact --disable-interactivity 2>&1)
        if ($LASTEXITCODE -ne 0 -or ($pins -match '(?i)\bParsec\.Parsec\b')) { return @('Skipped','Parsec pin or unavailable pin inventory. Review WinGet pins.') }
        $phase='downloading the approved Parsec installer'
        $base=[Environment]::GetFolderPath('ProgramFiles')
        $work=Join-Path $base ('Reparo-Parsec-'+[Guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $work -ErrorAction Stop)
        $file=Join-Path $work 'parsec-windows.exe'
        Save-ReparoParsecInstaller $Plan $file
        $phase='verifying the installer hash, version and publisher signature'
        $handle=[IO.File]::Open($file,'Open','Read','Read')
        try {
            Assert-ReparoParsecInstaller $Plan $file
            if (!(Test-ReparoParsecIdle)) { return @('Skipped','Parsec started during download. Remote access protected.') }
            $phase='running the Parsec publisher installer'
            Write-ReparoLog "[PUBLISHER] Parsec $($Plan.Version) verified. Preserve per-computer settings and do not launch a session."
            $start=[Diagnostics.ProcessStartInfo]::new($file,'/silent /norun /nocleanuser /percomputer')
            $start.UseShellExecute=$false
            $start.WorkingDirectory=$work
            $start.CreateNoWindow=$true
            $setup=[Diagnostics.Process]::Start($start)
            try { $setup.WaitForExit(); $code=$setup.ExitCode } finally { $setup.Dispose() }
        } finally { $handle.Dispose() }
        $phase='verifying the installed build'
        Write-ReparoLog "[PUBLISHER] Parsec installer exit=$code"
        $after=Get-ReparoParsecState
        return Get-ReparoParsecOutcome $Plan $after $code
    } catch {
        Write-ReparoLog ("[PUBLISHER] Parsec stopped while {0}. {1} {2:X8}" -f $phase,$_.Exception.GetType().Name,$_.Exception.HResult)
        return @('Failed',"Parsec stopped while $phase. Review the local log before retrying.")
    } finally {
        if ($work -and [IO.Directory]::Exists($work)) {
            try { [IO.File]::Delete((Join-Path $work 'parsec-windows.exe')); [IO.Directory]::Delete($work,$false) }
            catch { Write-ReparoLog '[PUBLISHER] Installer staging cleanup incomplete.' }
        }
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
        elseif (!$Explicit) { $outcome=@('Skipped','Select Parsec individually for its publisher update. WinGet upgrades are disabled for this app.') }
        else { $outcome=Invoke-ReparoParsecUpdate -Plan $plan -PreviewOnly:$PreviewOnly }
        Write-ReparoLog ("[PUBLISHER] {0} {1}: {2}" -f $plan.Name,$outcome[0],$outcome[1])
        Add-ReparoSummaryRecord -Bucket $outcome[0] -Software $plan.Name -CurrentVersion $row.CurrentVersion -Version $row.Version -Method 'publisher' -PackageId $row.Id -Reason $outcome[1]
    }
}
