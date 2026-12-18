# Windows desktop adapters. The two owners below must never enter the
# generic WinGet queue, deferred host worker or force-close list.
function Test-ReparoManagedShellActive {
    param([Parameter(Mandatory)][string]$Executable)
    $entries = (Get-ReparoPowerShell7MachinePath) -split ';'
    $directory = [IO.Path]::GetDirectoryName($Executable)
    if (!$directory) { return $false }
    if ($entries[0].TrimEnd('\') -eq $directory) { return $true }
    # A major upgrade puts Reparo's CLI before the already active shell.
    # Accept only that known directory, with no other command named pwsh.
    $bin = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo\bin'
    if ($entries.Count -lt 2 -or $entries[0].TrimEnd('\') -ne $bin -or
        $entries[1].TrimEnd('\') -ne $directory) { return $false }
    try {
        $folder = Get-Item -LiteralPath $bin -Force -ErrorAction Stop
        if (!$folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
        return !(Get-ChildItem -LiteralPath $bin -Force -ErrorAction Stop |
            Where-Object { $_.BaseName -eq 'pwsh' -or $_.Name -eq 'pwsh' })
    } catch { return $false }
}

function Invoke-ReparoManagedShell {
    param($Row)
    $ErrorActionPreference='Stop'
    if ($Row.Version -notmatch '\A(7\.\d+\.\d+)(?:\.0)?\z') { throw 'Unrecognized PowerShell offer. Check the release channel.' }
    $wanted=$Matches[1]
    if ($Row.CurrentVersion -notmatch '\A(7\.\d+\.\d+)(?:\.0)?\z') { throw 'Cannot verify the installed PowerShell version.' }
    $old=$Matches[1]
    $architecture=switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' {'x64'}
        'ARM64' {'arm64'}
        default { throw 'Unsupported PowerShell architecture.' }
    }
    $path=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'PowerShell\7\pwsh.exe'
    $registered=@(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { $_.WindowsInstaller -eq 1 -and $_.DisplayName -eq "PowerShell 7-$architecture" })
    if ($registered.Count -ne 1 -or $registered[0].DisplayVersion -notin @($old,"$old.0") -or
        !(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-ReparoPowerShell7ProductVersion $path) -ne [version]$old) {
        throw 'PowerShell owner/channel is unverified. Check the machine MSI and Store registrations. No conversion attempted.'
    }
    $active=Get-ReparoManagedPowerShell7Path
    if ($active) {
        $existing=Get-ReparoPowerShell7ProductVersion $active
        if ($existing -ge [version]$wanted -and (Test-ReparoManagedShellActive $active)) {
            return "PowerShell $existing already active on the machine PATH. The original $old MSI remains installed."
        }
    }
    $target=Get-ReparoPowerShell7Target -Architecture $architecture
    if ($target.Channel -ne 'Stable' -or $target.PackageType -ne 'zip' -or
        $target.VersionText -cne $wanted -or $target.Version -le [version]$old) {
        throw 'WinGet and the stable PowerShell ZIP release disagree. Refresh the offer or check the channel with reparo -7.'
    }
    $exe=Install-ReparoPowerShell7Zip -Target $target
    if ($exe -ne (Get-ReparoManagedPowerShell7Path) -or
        (Get-ReparoPowerShell7ProductVersion $exe) -ne $target.Version -or
        !(Test-ReparoManagedShellActive $exe)) {
        throw 'PowerShell activation could not be verified. Check the managed install and machine PATH.'
    }
}

function Invoke-ReparoManagedRow {
    param($Row,[string[]]$Locks)
    $record=@{Software=$Row.Software;PackageId=$Row.Id;CurrentVersion=$Row.CurrentVersion;Version=$Row.Version;Method=$Row.Method}
    $state='Skipped'
    $reason=''
    $shell=$Row.Id -eq 'Microsoft.PowerShell'
    try {
        if ($Row.Id -in $Locks) { $reason='Version locked.' }
        elseif ($Preview) { $reason='Preview only. No application or service changes.' }
        elseif ($script:ReparoUserRun -or !(Test-ReparoCurrentProcessElevated)) { $reason='Administrator privileges required. Check the Reparo maintenance service.' }
        elseif ($shell) {
            Write-ReparoActivity 'Applications' 'Verifying the PowerShell 7 runtime'
            $reason=Invoke-ReparoManagedShell $Row
            if ($reason -like 'PowerShell * already active on the machine PATH.*') {
                Write-ReparoLog "[MANAGED] Current Microsoft.PowerShell $reason"
                Add-ReparoSummaryNote $reason
                return
            }
            if (!$reason) {
                $state='Updated'
                $reason='Verified stable PowerShell ZIP on the machine PATH. Start a fresh session to use it. Existing MSI, open shells and explicit paths are unchanged.'
            }
        } elseif (!$Force -and !$script:ReparoTargets) {
            $reason='Select Beszel individually or use Force to authorize a brief monitoring service restart.'
        } else {
            Write-ReparoActivity 'Applications' 'Verifying the Beszel agent and service'
            Invoke-ReparoAgentUpdate $Row
            $state='Updated'
            $reason='Verified the package version, agent executable and running monitoring service.'
        }
    } catch {
        $state='Failed'
        $reason=$_.Exception.Message
    }
    Write-ReparoLog ("[MANAGED] {0} {1} {2} -> {3} {4}" -f $state,$Row.Id,$Row.CurrentVersion,$Row.Version,$reason)
    Add-ReparoSummaryRecord @record -Bucket $state -Reason $reason
}

function Select-ReparoManagedUpdates {
    param([object[]]$Rows,[string[]]$Locks)
    $seen=@{}
    foreach ($row in $Rows) {
        if ($row.Id -notin @('Microsoft.PowerShell','henrygd.beszel-agent')) { $row; continue }
        if ($row.Id -eq 'Microsoft.PowerShell') { $script:ReparoManagedShellHandled=$true }
        if ($seen[$row.Id]) { continue }
        $seen[$row.Id]=$true
        if ($row.Source -ne 'winget' -or @($Rows | Where-Object Id -eq $row.Id).Count -ne 1) {
            Add-ReparoSummaryRecord -Bucket Skipped -Software $row.Software -Method 'winget' -PackageId $row.Id -Reason 'No unique matching update in this source.'
            continue
        }
        Invoke-ReparoManagedRow $row $Locks
    }
}

function Invoke-ReparoScoopAgent {
    param([string[]]$Locks)
    $explicit=$script:ReparoTargets -contains 'scoop:beszel-agent'
    $root=Join-Path ([Environment]::GetFolderPath('UserProfile')) 'scoop'
    $app=Join-Path $root 'apps\beszel-agent\current'
    if (!$explicit -and !(Test-Path -LiteralPath $app)) { return $false }
    try {
        $install=Read-ReparoAgentJson "$app\install.json"
        $old=(Read-ReparoAgentJson "$app\manifest.json").version
        $offer=Read-ReparoAgentJson "$root\buckets\beszel\beszel-agent.json"
        if ($install.bucket -cne 'beszel' -or $install.architecture -ne '64bit' -or $install.hold -or
            ($env:SCOOP -and $env:SCOOP.TrimEnd('\') -ne $root) -or $old -notmatch '^\d+\.\d+\.\d+$' -or
            $offer.version -notmatch '^\d+\.\d+\.\d+$') { throw 'Check the Beszel bucket, architecture, hold or custom Scoop location.' }
        if ([version]$old -ge [version]$offer.version) {
            if ($explicit) { throw 'No newer Beszel release in the installed bucket.' }
            return $true
        }
        $row=[pscustomobject]@{Software='beszel-agent';Id='beszel-agent';Method='scoop';CurrentVersion=$old;Version=$offer.version}
        Invoke-ReparoManagedRow $row $Locks
    } catch {
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'beszel-agent' -Method 'scoop' -PackageId 'beszel-agent' -Reason $_.Exception.Message
    }
    return $true
}

function Read-ReparoAgentJson([string]$Path) {
    # Scoop changed both metadata filenames. Use the same precedence as
    # Scoop and never fall back when an existing new record is malformed.
    $leaf=[IO.Path]::GetFileName($Path)
    if ($leaf -in 'install.json','manifest.json') {
        $preferred=Join-Path ([IO.Path]::GetDirectoryName($Path)) ('scoop-'+$leaf)
        if ([IO.File]::Exists($preferred)) { $Path=$preferred }
    }
    $file=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($file.Length -gt 65536 -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected Beszel metadata file.' }
    return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop)
}

# These are hashes of the executable inside each reviewed amd64 publisher
# archive. No generic portable ZIP, arbitrary service name or installer URL.
function Get-ReparoAgentDigest([string]$Version) {
    switch -Exact ($Version) {
        '0.18.7' { '0318A4F7062CB1BF8BDCEC534E5A6E0187EE90F341D351C2000A3DDC3D01C40F' }
        '0.21.0' { '49F5D9A977A445531D24EF673CE0E30F4846587B7D42ABE91C51CFAF27361953' }
        '0.21.2' { '7F1BC04EB05669E9ECB07C3CF8282C1951C3A904246F7B9549E957EF23F67B84' }
        default { throw 'Beszel binary is outside the reviewed release list. Check the publisher archive before enabling this version.' }
    }
}

function Get-ReparoAgentRegistration([string]$Owner) {
    $local=[Environment]::GetFolderPath('LocalApplicationData')
    if ($Owner -eq 'winget') {
        $key='henrygd.beszel-agent_Microsoft.Winget.Source_8wekyb3d8bbwe'
        $folder="$local\Microsoft\WinGet\Packages\$key"
        $reg=Get-ItemProperty -LiteralPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$key" -ErrorAction Stop
        if ($reg.InstallLocation.TrimEnd('\') -ne $folder) { throw 'Unexpected WinGet Beszel location.' }
        return [pscustomobject]@{Version=$reg.DisplayVersion; File="$folder\beszel-agent.exe"; Application="$local\Microsoft\WinGet\Links\beszel-agent.exe"}
    }
    $app=Join-Path ([Environment]::GetFolderPath('UserProfile')) 'scoop\apps\beszel-agent'
    $v=(Read-ReparoAgentJson "$app\current\manifest.json").version
    if ($v -notmatch '\A\d+\.\d+\.\d+\z') { throw 'Unexpected Beszel package version.' }
    return [pscustomobject]@{Version=$v; File="$app\$v\beszel-agent.exe"; Application="$app\current\beszel-agent.exe"}
}

function Get-ReparoAgentService($Registration) {
    $service=Get-CimInstance Win32_Service -Filter "Name='beszel-agent'" -ErrorAction Stop
    $key='HKLM:\SYSTEM\CurrentControlSet\Services\beszel-agent\Parameters'
    $config=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
    $winget=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\WinGet'
    $wrapper=$service.PathName.Trim('"')
    if ($service.StartName -ne 'LocalSystem' -or $service.StartMode -ne 'Auto' -or
        $wrapper -notin @("$winget\Links\nssm.exe","$winget\Packages\NSSM.NSSM_Microsoft.Winget.Source_8wekyb3d8bbwe\nssm-2.24-101-g897c7ad\win64\nssm.exe") -or
        $config.Application -ne $Registration.Application -or $config.AppParameters -or
        $config.AppDirectory -ne [IO.Path]::GetDirectoryName($Registration.Application) -or
        (Test-Path -LiteralPath "$key\AppEvents")) {
        throw 'Beszel service binding is not the reviewed NSSM installation for this account. Check service ownership and paths.'
    }
    return $service
}

function Test-ReparoAgentChild([string]$Application) {
    $service=Get-CimInstance Win32_Service -Filter "Name='beszel-agent'" -ErrorAction Stop
    $child=@(Get-CimInstance Win32_Process -Filter "Name='beszel-agent.exe'" -ErrorAction Stop |
        Where-Object { $_.ParentProcessId -eq $service.ProcessId -and $_.ExecutablePath -eq $Application })
    return ($service.State -eq 'Running' -and $child.Count -eq 1 -and $child[0].ProcessId -gt 0)
}

function Open-ReparoReviewedFile([string]$Path,[string]$Hash) {
    $guard=[IO.File]::Open($Path,'Open','Read','Read')
    try {
        if ((Get-FileHash -InputStream $guard -Algorithm SHA256 -ErrorAction Stop).Hash -cne $Hash) {
            throw 'Unexpected Beszel or service wrapper hash. Verify the installed publisher package.'
        }
        $guard.Position=0
        return $guard
    } catch { $guard.Dispose(); throw }
}

function Invoke-ReparoAgentClient {
    param([ValidateSet('winget','scoop')][string]$Owner,[ValidateSet('Check','Upgrade','Recover')][string]$Mode)
    $shell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $file=Join-Path $PSScriptRoot 'BeszelUser.ps1'
    $process=Start-ReparoProcessWithExplorerToken -ApplicationPath $shell -Arguments ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$file+'" -Owner '+$Owner+' -Mode '+$Mode) -ObserveStartup
    $code=$process.StartupExit
    if ($null -eq $code) {
        $child=Get-Process -Id $process.Id -ErrorAction Stop
        if ($child.StartTime.ToUniversalTime().Ticks -ne ([datetime]$process.CreatedUtc).ToUniversalTime().Ticks) { throw 'Beszel worker identity changed.' }
        # Never terminate an in-flight package manager or start a duplicate.
        [void]$child.Handle
        if (!$child.WaitForExit(300000)) { throw 'Beszel package manager still running. Check its result before retrying.' }
        $code=$child.ExitCode
    }
    if ($null -eq $code -or $code -ne 0) {
        $detail=switch ($code) {
            10 {'Standard user token required.'}
            21 {'WinGet ZIP type, URL or checksum did not match the reviewed manifest.'}
            22 {'Expected a single user-scope WinGet upgrade.'}
            23 {'Installed WinGet binary no longer matches the reviewed publisher file.'}
            24 {'Verified prior executable unavailable for recovery.'}
            31 {'Custom Scoop root is unsupported.'}
            32 {'Inspect the Scoop bucket, hold, architecture or hash.'}
            33 {'Scoop entry point is missing.'}
            default {'Check the per-user package manager log.'}
        }
        throw "Beszel $Owner $Mode failed (exit $code). $detail"
    }
}

function Start-ReparoReviewedAgent([string]$Application,[string]$Hash) {
    $handle=Open-ReparoReviewedFile $Application $Hash
    try {
        Start-Service -Name beszel-agent -ErrorAction Stop
        $healthy=0
        for ($i=0;$i -lt 20;$i++) {
            Start-Sleep -Milliseconds 750
            if (Test-ReparoAgentChild $Application) { $healthy++ } else { $healthy=0 }
            if ($healthy -ge 4) { return }
        }
        throw 'Beszel did not retain a running child process after restart.'
    } finally { $handle.Dispose() }
}

function Test-ReparoAgentRecovery($Before,$Now,$Wrapper,[int]$Children,[int]$Owners,[bool]$Forced) {
    return ($Forced -and $Before.ProcessId -gt 0 -and $Now.ProcessId -eq $Before.ProcessId -and
        $Now.Name -eq 'beszel-agent' -and $Now.State -eq 'Stop Pending' -and $Now.ServiceType -eq 'Own Process' -and
        $Owners -eq 1 -and $Children -eq 0 -and $Wrapper.SessionId -eq 0 -and $Wrapper.Id -eq $Before.ProcessId -and
        $Wrapper.Name -eq 'nssm' -and $Wrapper.Path -eq $Before.ExecutablePath -and !$Wrapper.HasExited)
}

function Stop-ReparoAgentService($Registration,$Service) {
    # The Windows PowerShell Stop-Service cmdlet can wait indefinitely when
    # NSSM stops its child but stalls while closing its log rotation worker.
    $controller=Get-Service -Name beszel-agent -ErrorAction Stop
    $process=Get-Process -Id $Service.ProcessId -ErrorAction Stop
    try {
        [void]$process.Handle
        $before=[pscustomobject]@{ProcessId=$Service.ProcessId;ExecutablePath=$process.Path}
        if ($controller.DependentServices.Count -or $process.Name -ne 'nssm' -or $process.SessionId -ne 0 -or
            (Get-ReparoAgentService $Registration).ProcessId -ne $before.ProcessId) { throw 'Beszel owner changed before stop.' }
        $controller.Stop()
        $limit=[TimeSpan]::FromSeconds(45)
        try { $controller.WaitForStatus('Stopped',$limit); return }
        catch {
            $now=Get-ReparoAgentService $Registration
            if ($now.State -eq 'Stopped') { return }
            $children=@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($before.ProcessId) OR Name='beszel-agent.exe'" -ErrorAction Stop)
            $owners=@(Get-CimInstance Win32_Service -Filter "ProcessId=$($before.ProcessId)" -ErrorAction Stop)
            if (!(Test-ReparoAgentRecovery $before $now $process $children.Count $owners.Count ([bool]$Force))) {
                throw 'Beszel stop timed out. Verify service state before retrying. No package changes attempted.'
            }
            # The existing wrapper hash is held open during this operation.
            # Also verify the running image path in case the alias changed.
            $guard=Open-ReparoReviewedFile $process.Path 'EEE9C44C29C2BE011F1F1E43BB8C3FCA888CB81053022EC5A0060035DE16D848'
            try {
                Write-ReparoLog '[MANAGED] Force recovering the stalled dedicated Beszel wrapper after the agent exited.'
                Stop-Process -InputObject $process -Force -ErrorAction Stop
                $controller.WaitForStatus('Stopped',[TimeSpan]::FromSeconds(10))
            } finally { $guard.Dispose() }
        }
    } finally { $controller.Dispose();$process.Dispose() }
}

function Invoke-ReparoAgentUpdate($Row) {
    $ErrorActionPreference='Stop'
    if ($Row.Version -cne '0.21.2' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or
        $Row.CurrentVersion -notin '0.18.7','0.21.0' -or
        "$($Row.Method):$($Row.Id)" -notin 'winget:henrygd.beszel-agent','scoop:beszel-agent') {
        throw 'Beszel requires a reviewed Windows x64 publisher version and package owner.'
    }
    $oldHash=Get-ReparoAgentDigest $Row.CurrentVersion
    $newHash=Get-ReparoAgentDigest $Row.Version
    $reg=Get-ReparoAgentRegistration $Row.Method
    $service=Get-ReparoAgentService $reg
    if ($reg.Version -ne $Row.CurrentVersion -or $service.State -ne 'Running' -or
        !(Test-ReparoAgentChild $reg.Application) -or (Get-Service beszel-agent).DependentServices.Count) {
        throw 'Beszel version, dependent services or running service changed. Refresh the selection.'
    }
    $wrapper=Open-ReparoReviewedFile ($service.PathName.Trim('"')) 'EEE9C44C29C2BE011F1F1E43BB8C3FCA888CB81053022EC5A0060035DE16D848'
    try {
        Invoke-ReparoAgentClient $Row.Method Check
        (Open-ReparoReviewedFile $reg.File $oldHash).Dispose()
        if ([IO.File]::Exists($reg.Application)) { (Open-ReparoReviewedFile $reg.Application $oldHash).Dispose() }
        elseif ($Row.Method -ne 'winget' -or $Row.CurrentVersion -ne '0.21.0') { throw 'Beszel service file is missing.' }
        else { Write-ReparoLog '[MANAGED] Beszel WinGet alias missing. Verified package file and recovery copy before restart.' }
        if ((Get-ReparoAgentService $reg).ProcessId -ne $service.ProcessId) { throw 'Beszel changed during preflight.' }
        Write-ReparoActivity 'Applications' 'Restarting the Beszel monitoring service'
        $restore=$true
        try {
            Stop-ReparoAgentService $reg $service
            if ((Get-Service beszel-agent).Status -ne 'Stopped') { throw 'Beszel did not stop cleanly.' }
            Invoke-ReparoAgentClient $Row.Method Upgrade
            $after=Get-ReparoAgentRegistration $Row.Method
            if ($after.Version -ne $Row.Version -or $after.Application -ne $reg.Application -or
                (Get-ReparoAgentService $after).State -ne 'Stopped') { throw 'Beszel package or service verification failed.' }
            (Open-ReparoReviewedFile $after.File $newHash).Dispose()
            if ($Row.Method -eq 'winget' -and ![IO.File]::Exists($reg.Application)) {
                Invoke-ReparoAgentClient winget Recover
                Write-ReparoLog '[MANAGED] Restored missing per-user Beszel command from verified WinGet package.'
            }
            Start-ReparoReviewedAgent $after.Application $newHash
            $restore=$false
        } finally {
            if ($restore) {
                $state=Get-ReparoAgentService $reg
                if ($state.State -eq 'Stopped') {
                    if ($Row.Method -eq 'winget' -and ![IO.File]::Exists($reg.Application)) { Invoke-ReparoAgentClient winget Recover }
                    $actual=if ([IO.File]::Exists($reg.Application)) { (Get-FileHash -LiteralPath $reg.Application -ErrorAction SilentlyContinue).Hash }
                    if ($actual -in $oldHash,$newHash) {
                        Start-ReparoReviewedAgent $reg.Application $actual
                        Write-ReparoLog '[MANAGED] Beszel restarted from a verified package after an incomplete upgrade.'
                    } else {
                        throw "Beszel could not restart safely. Restore the verified $($Row.Method) agent and start beszel-agent. Service settings are unchanged."
                    }
                }
            }
        }
    } finally { $wrapper.Dispose() }
}

# WinGet and npm can independently own different opencode binaries. Never
# replace the active WinGet path with a global npm shim.
function Get-ReparoNpmOpenCode {
    $prefix=Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'npm'
    $manifest=Join-Path $prefix 'node_modules\@opencode\cli\package.json'
    if (!(Test-Path -LiteralPath $manifest)) { return }
    foreach($leaf in 'node_modules','node_modules\@opencode','node_modules\@opencode\cli','node_modules\@opencode\cli\bin',
        'node_modules\@opencode\cli\package.json','node_modules\@opencode\cli\bin\opencode.exe','opencode.cmd') {
        if ((Get-Item -LiteralPath (Join-Path $prefix $leaf) -Force -ErrorAction Stop).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Redirected npm OpenCode installation.'
        }
    }
    $package=Get-Content -LiteralPath $manifest -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($package.name -cne '@opencode/cli' -or $package.version -notmatch '^\d+\.\d+\.\d+$' -or
        $package.bin.opencode -notmatch '^(\./)?bin/opencode\.exe$' -or
        (Get-Content -LiteralPath "$prefix\opencode.cmd" -Raw -ErrorAction Stop) -notmatch 'node_modules[\\/]@opencode[\\/]cli[\\/]bin[\\/]opencode\.exe') {
        throw 'Unknown npm OpenCode shim. Verify the owning package before repair.'
    }
    return @{Prefix=$prefix;Version=$package.version;Exe=(Join-Path $prefix 'node_modules\@opencode\cli\bin\opencode.exe')}
}

function Invoke-ReparoNpmOpenCodeUser {
    $ErrorActionPreference='Stop'
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    if ([Security.Principal.WindowsPrincipal]::new($who).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        [Diagnostics.Process]::GetCurrentProcess().SessionId -le 0) { return 30 }
    if (Get-Process opencode,opencode2 -ErrorAction SilentlyContinue) { return 31 }
    $owner=Get-ReparoNpmOpenCode
    if (!$owner) { return 32 }
    $npm=(Get-Command npm.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $ErrorActionPreference='Continue'
    $path=(& $npm config get prefix 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -or $path.TrimEnd('\') -ine $owner.Prefix) {return 32}
    $version=(& $npm view '@opencode/cli@latest' version 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -or $version -notmatch '^\d+\.\d+\.\d+$') { return 33 }
    if ([version]$version -gt [version]$owner.Version) {
        if (Get-Process opencode,opencode2 -ErrorAction SilentlyContinue) { return 31 }
        # Same narrow package-script policy as the dedicated npm owner.
        & $npm install --global --prefix $path "@opencode/cli@$version" '--allow-scripts=@opencode/cli' '--ignore-scripts=false' 2>&1 | Out-Null
        if ($LASTEXITCODE) { return 34 }
    } else { $version=$owner.Version }
    $ErrorActionPreference='Stop'
    $after=Get-ReparoNpmOpenCode
    if (!$after -or $after.Version -cne $version) {return 35}
    $ErrorActionPreference='Continue'
    $actual=(& $after.Exe --version 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -or $actual -notmatch ('^(?:opencode\s+)?v?'+[regex]::Escape($version)+'(\s|$)')) {return 36}
    return 0
}

function Update-ReparoNpmOpenCode([string[]]$Locks) {
    $record=@{Software='OpenCode CLI (npm)';Method='npm';PackageId='@opencode/cli'}
    try {
        $before=Get-ReparoNpmOpenCode
        if (!$before) { return }
        $record.CurrentVersion=$before.Version
        if ($Locks -contains '@opencode/cli') { Add-ReparoSummaryRecord @record -Bucket Skipped -Reason 'Version locked.';return }
        Write-ReparoActivity 'Applications' 'Checking the separate npm copy of OpenCode'
        if (Test-ReparoCurrentProcessElevated) {
            $shell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
            $file=Join-Path $PSScriptRoot 'ManagedApps.ps1'
            $argsText='-NoProfile -NonInteractive -Command ". '''+$file.Replace("'","''")+'''; exit (Invoke-ReparoNpmOpenCodeUser)"'
            $proc=Start-ReparoProcessWithExplorerToken -ApplicationPath $shell -Arguments $argsText
            $child=Get-Process -Id $proc.Id -ErrorAction Stop
            try {
                [void]$child.Handle
                if ($child.StartTime.ToUniversalTime().Ticks -ne ([datetime]$proc.CreatedUtc).ToUniversalTime().Ticks) { throw 'OpenCode user worker changed.' }
                if (!$child.WaitForExit(300000)) { throw 'npm still running. Check the user receipt before retrying.' }
                $code=$child.ExitCode
            } finally { $child.Dispose() }
        } else { $code=Invoke-ReparoNpmOpenCodeUser }
        if ($code -eq 31) { Add-ReparoSummaryRecord @record -Bucket Skipped -Reason 'OpenCode is in use. Close its clients before retrying.';return }
        if ($code -ne 0) {
            $reason=switch ($code) {
                30 {'Standard signed-in session required.'}
                32 {'Global npm prefix and registered shim differ.'}
                33 {'npm could not resolve an exact published version.'}
                34 {'npm install failed. Check the npm debug log in the user cache.'}
                35 {'npm version verification failed.'}
                36 {'The installed OpenCode binary did not report its expected version.'}
                default {'Check the user worker and npm debug log.'}
            }
            throw "OpenCode npm worker exit $code. $reason"
        }
        $after=Get-ReparoNpmOpenCode
        if (!$after -or [version]$after.Version -lt [version]$before.Version) {throw 'OpenCode npm verification failed.'}
        if ($after.Version -eq $before.Version) { Add-ReparoSummaryNote "OpenCode npm binary already current at $($after.Version).";return }
        Add-ReparoOutcome -Backend npm -Package $record.Software -Identity $record.PackageId -Outcome changed -Reason 'Manifest and binary verified.' -OldVersion $before.Version -NewVersion $after.Version -Effect version-change
        Add-ReparoSummaryRecord @record -Version $after.Version -Bucket Updated -Reason 'Manifest and binary verified.' -OutcomeAlreadyRecorded
    } catch {
        Add-ReparoSummaryRecord @record -Bucket Failed -Reason $_.Exception.Message
    }
}
