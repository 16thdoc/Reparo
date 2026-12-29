<#
.SYNOPSIS
Client-safe maintenance runner for RMM/Ninja deployment.

.DESCRIPTION
Reparo upgrades common package/tool ecosystems when they are present.
It is intentionally standalone and does not depend on profile modules,
cloud-synced helper paths, editor sync state, or local automation commands.

Default mode runs Windows Update only. Use -Install or -New to install or update the
ProgramData runtime copy from GitHub, -Update for a conservative managed-client
maintenance pass, -Force for the full gauntlet, or -Include for specific
sections.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('H')]
    [switch]$Help,
    [Alias('V')]
    [switch]$Version,
    [switch]$Install,
    [switch]$N,
    [switch]$Json,
    [switch]$New,
    [switch]$Latest,
    [switch]$Ninja,
    [Alias('P')]
    [switch]$Preview,
    [Alias('WU')]
    [switch]$WindowsUpdate,
    [switch]$CatchUp,
    [switch]$CatchUpStatus,
    [switch]$ReportDiagnostics,
    [switch]$CancelCatchUp,
    [ValidateRange(1,10)][int]$MaxReboots = 5,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$ResumeCatchUp,
    [Alias('Win11', 'Windows11', 'UpgradeToWindows11', 'Windows11Upgrade', 'FeatureUpdate', 'FU')]
    [switch]$WindowsFeatureUpdate,
    [Alias('7', 'PowerShell7')]
    [switch]$PowerShell7Only,
    [Alias('7Zip', '7z')]
    [switch]$SevenZip,
    [Alias('WSL')]
    [switch]$WslApt,
    [Alias('U')]
    [switch]$Update,
    [ValidateSet('Enable','Disable','Status')]
    [string]$Tray,
    [ValidateSet('Enable','Disable','Status')]
    [string]$StartWithWindows,
    [string]$DesktopOwner,
    [switch]$Gui,
    [ValidateNotNullOrEmpty()]
    [string]$App,
    [switch]$ThirdParty,
    [switch]$Winget,
    [Alias('WD')]
    [switch]$WingetDiscover,
    [Alias('WG')]
    [switch]$WingetHealth,
    [Alias('List', 'L')]
    [switch]$Search,
    [Alias('VL')]
    [string[]]$VersionLock,
    [Alias('SaveVersionLock', 'AVL')]
    [string[]]$AddVersionLock,
    [Alias('VLP')]
    [string]$VersionLockPath = "$env:ProgramData\Reparo\version-locks.json",
    [Alias('LVL')]
    [switch]$ListVersionLocks,
    [Alias('MCW')]
    [switch]$MigrateChocoToWinget,
    [Alias('CDO')]
    [switch]$ChocoDeregisterOnly,
    [Alias('FWR')]
    [switch]$ForceWingetReinstall,
    [Alias('ARD')]
    [switch]$AllowRuntimeDeregister,
    [Alias('APD')]
    [switch]$AllowPortableDeregister,
    [Alias('FCR')]
    [switch]$FinalizeChocolateyRemoval,
    [switch]$AllowRemainingChocoPackages,
    [switch]$NoChocolateyBackup,
    [string]$MigrationReportPath,
    [Alias('CWM')]
    [string]$ChocoWingetMapPath,
    [Alias('MCE')]
    [string[]]$MigrateChocoExclude,
    [string]$CheckApp,
    [string]$LockApp,
    [string]$LockVersion,
    [ValidateSet('Auto', 'Winget', 'Choco')]
    [string]$PackageManager = 'Auto',
    [Alias('F')]
    [switch]$Force,
    [Alias('K')]
    [switch]$Kill,
    [Alias('KUN')]
    [string[]]$KillUpdaterNames,
    [Alias('MsiCleanup')]
    [switch]$Msi,
    [ValidateRange(1, 10080)]
    [int]$StaleMsiMinutes = 60,
    [switch]$Aggressive,
    [Alias('IT')]
    [switch]$IgnoreTimeouts,
    [ValidateRange(0, [int]::MaxValue)]
    [Alias('WTS')]
    [int]$WingetTimeoutSeconds = 1800,
    [ValidateRange(0, [int]::MaxValue)]
    [Alias('WDTS')]
    [int]$WingetDiscoveryTimeoutSeconds = 0,
    [ValidateRange(0, [int]::MaxValue)]
    [Alias('WUTS')]
    [int]$WindowsUpdateTimeoutSeconds = 0,
    [ValidateRange(0, [int]::MaxValue)]
    [Alias('WATS')]
    [int]$WslAptTimeoutSeconds = 1800,
    [ValidateRange(1, [int]::MaxValue)]
    [Alias('STS')]
    [int]$SnapTimeoutSeconds = 600,
    [Alias('INP')]
    [bool]$InstallNuGetProvider = $true,
    [Alias('AllowRestart', 'AR')]
    [switch]$AllowReboot,
    [Alias('Reboot', 'Restart', 'R', 'ForceRestart', 'FR', 'FS', 'FRST')]
    [switch]$ForceReboot,
    [Alias('Shutdown', 'PowerOff', 'ForcePowerOff', 'FSH', 'S')]
    [switch]$ForceShutdown,
    [switch]$SignOut,
    [Alias('LR')]
    [string]$LogRoot = "$env:ProgramData\Reparo\Logs",
    [string]$Syslog,
    [Alias('IR')]
    [string]$InstallRoot = "$env:ProgramData\Reparo",
    [Alias('SU')]
    [string]$SourceUrl = 'https://api.github.com/repos/16thdoc/Reparo/contents/Reparo.ps1?ref=main',
    [Alias('NB')]
    [switch]$NoBackup,
    # Internal handoff for -Ninja: child installs, parent publishes once.
    [switch]$SkipNinjaPublish,
    [Alias('ST')]
    [switch]$Status,
    [Alias('SweepStale', 'Clean', 'Prune', 'SW')]
    [switch]$Sweep,
    [Alias('DS')]
    [switch]$DeleteStale,
    [Alias('Log', 'T')]
    [switch]$Tail,
    [ValidateRange(1, 10000)]
    [Alias('TL')]
    [int]$TailLines = 400,
    [Alias('At')]
    [string]$Time,
    [switch]$Task,
    [switch]$Headless,
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
    [string]$TaskName = 'default',
    [ValidateSet('Create', 'List', 'Show', 'Enable', 'Disable', 'Remove')]
    [string]$TaskAction = 'Create',
    [string]$TaskStart,
    [switch]$TaskReplace,
    [Alias('I')]
    [string[]]$Include,
    [ValidatePattern('^[0-9]+(?:,[0-9]+)*$')]
    [string[]]$SteamAppId,
    [ValidateRange(0, 180)]
    [int]$SteamWaitSeconds = 15,
    [switch]$ReportLifecycle,
    [ValidateSet('succeeded','failed','unchanged','preview','blocked','unknown')]
    [string]$ReportingOutcome,
    [string]$ReportingPreviousVersion,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingInclude
)

$ErrorActionPreference = 'Stop'
function Initialize-ReparoHostModulePath {
    # A .cmd hop bypasses PowerShell 7's direct-child compatibility environment.
    # Resolve this host's core modules first, preserving all other module paths.
    if ($PSVersionTable.PSEdition -ne 'Desktop') { return }
    $hostModules = [IO.Path]::Combine($PSHOME, 'Modules')
    $otherPaths = @(foreach ($entry in ($env:PSModulePath -split [IO.Path]::PathSeparator)) {
        if ($entry -and $entry.TrimEnd('\') -ne $hostModules.TrimEnd('\')) { $entry }
    })
    $env:PSModulePath = (@($hostModules) + $otherPaths) -join [IO.Path]::PathSeparator
}
Initialize-ReparoHostModulePath

$script:ReparoVersion = '2.0.1.9'
$script:ReparoSourcePath = $PSCommandPath
$script:ReparoBoundParameters = $PSBoundParameters

function Start-ReparoProcessWithExplorerToken {
    param(
        [Parameter(Mandatory)][string]$ApplicationPath,
        [Parameter(Mandatory)][string]$Arguments, [switch]$CheckOnly, [switch]$ObserveStartup, [switch]$CheckWorker
    )

    if (-not ('ReparoExplorerTokenLauncherV1448' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Principal;

public static class ReparoExplorerTokenLauncherV1448
{
    const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
    const uint TOKEN_ASSIGN_PRIMARY = 0x0001;
    const uint TOKEN_DUPLICATE = 0x0002;
    const uint TOKEN_QUERY = 0x0008;
    const uint TOKEN_ALL_ACCESS = 0xF01FF;
    const int SecurityImpersonation = 2;
    const int TokenPrimary = 1;
    const uint LOGON_WITH_PROFILE = 1;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct STARTUPINFO { public int cb; public string lpReserved; public string lpDesktop; public string lpTitle; public int dwX; public int dwY; public int dwXSize; public int dwYSize; public int dwXCountChars; public int dwYCountChars; public int dwFillAttribute; public int dwFlags; public short wShowWindow; public short cbReserved2; public IntPtr lpReserved2; public IntPtr hStdInput; public IntPtr hStdOutput; public IntPtr hStdError; }
    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_INFORMATION { public IntPtr hProcess; public IntPtr hThread; public int dwProcessId; public int dwThreadId; }

    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr processHandle, uint desiredAccess, out IntPtr tokenHandle);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool DuplicateTokenEx(IntPtr existingToken, uint desiredAccess, IntPtr tokenAttributes, int impersonationLevel, int tokenType, out IntPtr duplicateToken);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessWithTokenW(IntPtr token, uint logonFlags, string applicationName, string commandLine, uint creationFlags, IntPtr environment, string currentDirectory, ref STARTUPINFO startupInfo, out PROCESS_INFORMATION processInformation);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, int processId);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] static extern uint WTSGetActiveConsoleSessionId();
    [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    static uint ShellPid() {
        uint pid;
        IntPtr window = GetShellWindow();
        if (window == IntPtr.Zero || GetWindowThreadProcessId(window, out pid) == 0 || pid == 0)
            throw new InvalidOperationException("Unable to verify the signed-in desktop shell.");
        return pid;
    }

    [DllImport("advapi32.dll", SetLastError = true)] static extern bool GetTokenInformation(IntPtr token, int type, IntPtr buffer, int length, out int needed);
    static int TokenInt(IntPtr token, int type) {
        IntPtr buffer = Marshal.AllocHGlobal(4);
        try { int needed; if (!GetTokenInformation(token, type, buffer, 4, out needed)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()); return Marshal.ReadInt32(buffer); }
        finally { Marshal.FreeHGlobal(buffer); }
    }
    static string Integrity(IntPtr token) {
        int needed; GetTokenInformation(token, 25, IntPtr.Zero, 0, out needed);
        IntPtr buffer = Marshal.AllocHGlobal(needed);
        try { if (!GetTokenInformation(token, 25, buffer, needed, out needed)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()); return new SecurityIdentifier(Marshal.ReadIntPtr(buffer)).Value; }
        finally { Marshal.FreeHGlobal(buffer); }
    }
    public static bool IdentityMatches(string expectedSid, int expectedSession, string sid, int session, int elevated, string integrity) {
        return !String.IsNullOrEmpty(expectedSid) && expectedSession > 0 && expectedSid == sid && expectedSession == session && elevated == 0 && integrity == "S-1-16-8192";
    }
    [StructLayout(LayoutKind.Sequential)] struct FILETIME { public uint Low; public uint High; }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetProcessTimes(IntPtr process, out FILETIME created, out FILETIME exited, out FILETIME kernel, out FILETIME user);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr handle, out uint code);
    public sealed class LaunchReceipt { public int Id; public string CreatedUtc; public uint? StartupExit; }
    public static bool CurrentIdentityMatches(string expectedSid, int expectedSession) {
        using (var identity = WindowsIdentity.GetCurrent()) { return identity.User != null && IdentityMatches(expectedSid, expectedSession, identity.User.Value, TokenInt(identity.Token, 12), TokenInt(identity.Token, 20), Integrity(identity.Token)); }
    }
    public static LaunchReceipt Start(string applicationPath, string arguments, int sessionId, bool checkOnly = false, bool observeStartup = false, bool checkWorker = false)
    {
        if (sessionId <= 0) throw new InvalidOperationException("User workers require a verified same-user interactive session; SYSTEM/cross-session launch is unsupported.");
        if ((checkOnly || observeStartup) && WTSGetActiveConsoleSessionId() != (uint)sessionId)
            throw new InvalidOperationException("Local console session required.");
        string expectedSid = WindowsIdentity.GetCurrent().User.Value;
        // Packaged-app activation can start another Explorer. Use only the desktop shell.
        uint shellPid = ShellPid();
        Process explorer = Process.GetProcessById(checked((int)shellPid));
        IntPtr processHandle = IntPtr.Zero, token = IntPtr.Zero, primaryToken = IntPtr.Zero;
        try {
            // Process.Handle retains the exact process instance, preventing PID reuse.
            processHandle = explorer.Handle;
            if (processHandle == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "Unable to open the Explorer process.");
            if (explorer.SessionId != sessionId || shellPid != ShellPid() ||
                !String.Equals(explorer.MainModule.FileName, System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Unexpected shell image or session; worker blocked.");
            if (!OpenProcessToken(processHandle, TOKEN_ASSIGN_PRIMARY | TOKEN_DUPLICATE | TOKEN_QUERY, out token)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "Unable to open the Explorer token.");
            using (var identity = new WindowsIdentity(token)) {
                if (identity.User == null || !IdentityMatches(expectedSid, sessionId, identity.User.Value, TokenInt(token, 12), TokenInt(token, 20), Integrity(token)))
                    throw new InvalidOperationException("Explorer SID/session/integrity/elevation mismatch; worker blocked.");
            }
            if (!DuplicateTokenEx(token, TOKEN_ALL_ACCESS, IntPtr.Zero, SecurityImpersonation, TokenPrimary, out primaryToken)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "Unable to duplicate the Explorer token.");
            // Parsec's CheckOnly and ObserveStartup remain console-only. Ordinary
            // worker preflight validates the exact same identity as worker launch.
            if (checkOnly || checkWorker) return new LaunchReceipt();
            var startupInfo = new STARTUPINFO(); startupInfo.cb = Marshal.SizeOf(startupInfo);
            PROCESS_INFORMATION processInformation;
            var commandLine = "\"" + applicationPath + "\" " + arguments;
            if (!CreateProcessWithTokenW(primaryToken, LOGON_WITH_PROFILE, applicationPath, commandLine, 0x08000000, IntPtr.Zero, null, ref startupInfo, out processInformation)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "Unable to start the Explorer-token worker.");
            var launched = new LaunchReceipt(); launched.Id = processInformation.dwProcessId;
            FILETIME created, exited, kernel, user;
            if (GetProcessTimes(processInformation.hProcess, out created, out exited, out kernel, out user))
                launched.CreatedUtc = DateTime.FromFileTimeUtc(((long)created.High << 32) | created.Low).ToString("o");
            uint code;
            if (observeStartup && WaitForSingleObject(processInformation.hProcess, 5000) == 0 && GetExitCodeProcess(processInformation.hProcess, out code))
                launched.StartupExit = code;
            CloseHandle(processInformation.hThread); CloseHandle(processInformation.hProcess);
            return launched;
        }
        finally { if (primaryToken != IntPtr.Zero) CloseHandle(primaryToken); if (token != IntPtr.Zero) CloseHandle(token); if (explorer != null) explorer.Dispose(); }
    }
}
'@
    }

    $sessionId = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    return [ReparoExplorerTokenLauncherV1448]::Start($ApplicationPath, $Arguments, $sessionId, [bool]$CheckOnly, [bool]$ObserveStartup, [bool]$CheckWorker)
}

# The MSI supplies extra Windows capabilities. Both forms run the same engine.
$script:ReparoDesktopPreview = $PSScriptRoot -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Reparo.Desktop.exe') -PathType Leaf)
# The self-contained GUI ships .NET assemblies sharing names with Framework references.
# Windows PowerShell's C# compiler searches the process working directory first.
if ($script:ReparoDesktopPreview -and [Environment]::CurrentDirectory.TrimEnd('\') -eq $PSScriptRoot.TrimEnd('\')) {
    [Environment]::CurrentDirectory=[Environment]::SystemDirectory
}
# Keep the controller's wire receipt intact for diagnostics and scripts.
function Invoke-ReparoManualCheck([string]$Controller,[bool]$AsJson) {
    $ErrorActionPreference='Stop'
    if (!$AsJson) { Write-Output 'Checking for Reparo updates on the Edge channel...' }
    $reply=@(& $Controller -Mode Edge)
    if ($reply.Count -ne 1) { throw 'Expected one Reparo update receipt. Check the update log.' }
    if ($AsJson) { return $reply[0] }
    $result=$reply[0] | ConvertFrom-Json -ErrorAction Stop
    $label=switch -Exact ($result.installed) {
        '2.0.0-preview.27' {'2.0.1 RC9'}
        '2.0.0-preview.26' {'2.0.1 RC8'}
        '2.0.0-preview.25' {'2.0.1 RC7'}
        '2.0.0-preview.24' {'2.0.1 RC6'}
        '2.0.0-preview.23' {'2.0.1 RC5'}
        '2.0.0-preview.22' {'2.0.1 RC4'}
        '2.0.0-preview.21' {'2.0.1 RC4 (pilot)'}
        '2.0.0-preview.20' {'2.0.1 RC3'}
        '2.0.0-preview.19' {'2.0.1 RC2'}
        '2.0.0-preview.18' {'2.0.1 RC1'}
        default {
            # A newer client may already have replaced this script.
            $exe=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo\Reparo.Desktop.exe'
            if ([IO.File]::Exists($exe) -and $result.installed) {
                $v=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
                if ($v.ProductVersion.Split('+')[0] -ceq $result.installed) { $v.FileVersion }
                else { $result.installed }
            } elseif ($result.installed) { $result.installed } else { '(not installed)' }
        }
    }
    $status=switch -Exact ($result.state) {
        'Current' { 'You are up to date.' }
        'Updated' { 'Update installed.' }
        'RestartPending' { 'Update installed. Restart Windows to finish.' }
        'Deferred' { 'Update deferred. Close Reparo or wait for maintenance to finish, then run reparo -N again.' }
        default { throw 'Unrecognized Reparo update result. Check the update log.' }
    }
    Write-Output "Reparo $label"
    Write-Output $status
    if ($null -ne $result.durationMs) { Write-Output ('Checked in {0:N1} s' -f ($result.durationMs/1000.0)) }
}
if ($PSBoundParameters.ContainsKey('Json') -and !$N) { throw 'Use -Json with reparo -N only.' }
if ($PSBoundParameters.ContainsKey('N')) {
    if (-not $N -or @($PSBoundParameters.Keys | Where-Object { $_ -notin 'N','Json' }).Count) { throw 'Use reparo -N with optional -Json only.' }
    if ($script:ReparoDesktopPreview) {
        Invoke-ReparoManualCheck (Join-Path $PSScriptRoot 'Update-ReparoPreview.ps1') $Json
        return
    }
    # Preserve the hash-bound, standalone bootstrap from the Windows main bridge.
    if ([Environment]::OSVersion.Platform -ne 'Win32NT' -or -not [Environment]::Is64BitProcess) {
        throw 'Desktop development builds require x64 Windows. Use native reparo -n on Linux.'
    }
    $ErrorActionPreference = 'Stop'
    $who = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not [Security.Principal.WindowsPrincipal]::new($who).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        (Get-Process -Id $PID).SessionId -le 0 -or $who.User.Value -eq 'S-1-5-18') {
        throw 'Open a terminal as administrator in your signed-in desktop session and run reparo -n.'
    }
    $programs = [Environment]::GetFolderPath('ProgramFiles')
    $folder = Join-Path $programs 'Reparo Preview Updates'
    $manual = Join-Path $folder 'Manual.ps1'
    $hash = 'AE4A0860CE6FB678018ECBF6D9B2789568A2418B6D78D08F68730C6DACFAA848'
    $address = 'https://raw.githubusercontent.com/16thdoc/Reparo/ea33e8a1b4966f938758d78e214a6b7d9cbe8321/deploy/DesktopPreview/Update-ReparoPreview.ps1'
    foreach ($node in @($programs,$folder,$manual)) {
        if ((Test-Path -LiteralPath $node) -and ([IO.File]::GetAttributes($node) -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Redirected development updater path refused.'
        }
    }
    [void][IO.Directory]::CreateDirectory($folder)
    $created = $false
    if (-not [IO.File]::Exists($manual)) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $request = [Net.HttpWebRequest]::Create($address)
        $request.AllowAutoRedirect = $false
        $request.Timeout = 30000
        $request.ReadWriteTimeout = 30000
        $request.UserAgent = 'Reparo-Manual/1'
        $response = $request.GetResponse()
        try {
            if ([int]$response.StatusCode -ne 200 -or $response.ContentLength -gt 128KB) { throw 'Unexpected bootstrap response.' }
            $stream = $response.GetResponseStream()
            $bytes = New-Object byte[] 131073
            $length = 0
            while ($length -lt $bytes.Length -and ($nread = $stream.Read($bytes,$length,$bytes.Length-$length)) -gt 0) { $length += $nread }
            if ($length -lt 1 -or $length -gt 128KB) { throw 'Invalid bootstrap length.' }
        } finally { $response.Dispose() }
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $received = [BitConverter]::ToString($sha.ComputeHash($bytes,0,$length)).Replace('-','') } finally { $sha.Dispose() }
        if ($received -cne $hash) { throw 'Development updater integrity check failed.' }
        $output = [IO.File]::Open($manual,'CreateNew','Write','None')
        try { $output.Write($bytes,0,$length); $output.Flush($true) } finally { $output.Dispose() }
        $created = $true
    }
    $guard = [IO.File]::Open($manual,'Open','Read','Read')
    try {
        if ((Get-FileHash -LiteralPath $manual -Algorithm SHA256).Hash -cne $hash) { throw 'Unrecognized manual updater. No changes made.' }
        Invoke-ReparoManualCheck $manual $Json
    } finally {
        $guard.Dispose()
        if ($created) { [IO.File]::Delete($manual) }
    }
    return
}
if ($PSBoundParameters.ContainsKey('ReportDiagnostics') -and (-not $ReportDiagnostics -or $PSBoundParameters.Count -ne 1 -or -not $script:ReparoDesktopPreview)) {
    throw 'Use reparo -ReportDiagnostics alone in Reparo.'
}
$script:ReparoUserRun = $false
$script:ReparoDesktopSkipped = @()
$script:ReparoLockedSelections = @()
$script:ReparoConsumedRules = @()
$script:ReparoDesktopSources = @()
# Self-install and the stable and main feeds own the standalone CLI only.
# Keep their targets outside the installed application's verified payload.
if ($Install -or $New -or $Latest -or $Ninja) {
    if (@($Install,$New,$Latest,$Ninja | Where-Object { $_ }).Count -gt 1) {
        throw 'Select one of -Install, -New, -Latest or -Ninja.'
    }
    if ($env:OS -eq 'Windows_NT') {
        $destination=[IO.Path]::GetFullPath($InstallRoot).TrimEnd('\','/')+'\'
        $msiRoot=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo'
        $priorMsiRoot=$msiRoot+' Desktop Preview'
        if ($destination.StartsWith(($priorMsiRoot+'\'),[StringComparison]::OrdinalIgnoreCase) -or
            $destination.StartsWith(($msiRoot+'\'),[StringComparison]::OrdinalIgnoreCase) -or
            ($script:ReparoDesktopPreview -and $destination.StartsWith(($PSScriptRoot.TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase))) {
            throw 'This folder is managed by Reparo Setup. Use reparo -N for a manual app update.'
        }
        if ($script:ReparoDesktopPreview) {
            Write-Host 'Standalone CLI lifecycle. The installed app stays on its current build. Use reparo -N for the newest app.'
        }
    }
}

if ($PSBoundParameters.ContainsKey('DesktopOwner')) {
    if (-not $script:ReparoDesktopPreview -or -not ($CatchUp -or $CancelCatchUp -or $Force -or $WindowsUpdate -or $ThirdParty -or $Update -or $App) -or
        $DesktopOwner -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
        throw 'Use the same signed-in administrator account. No update was started.'
    }
    [void]$PSBoundParameters.Remove('DesktopOwner')
}

# The installed Preview service accepts a closed vocabulary of maintenance
# requests. Unsupported switches and unattended policy overrides stay local.
# Never re-submit after the broker could have accepted a job.
if ($script:ReparoDesktopPreview -and $env:REPARO_USER_ONLY -ne '1' -and $env:REPARO_SERVICE_JOB -ne '1' -and
    $env:REPARO_REPORT_SKIP -ne '1' -and $env:REPARO_REGISTRY_DISABLE -ne '1' -and
    ($Update -or $Force -or $ThirdParty -or $App -or $WindowsUpdate -or $CatchUp -or $CancelCatchUp) -and
    -not @($PSBoundParameters.Keys | Where-Object { $_ -notin @('Update','Force','ThirdParty','App','WindowsUpdate','CatchUp','MaxReboots','CancelCatchUp','AllowReboot') }).Count) {
    $maintenance=Join-Path $PSScriptRoot 'Reparo.Maintenance.exe'
    $me=[Security.Principal.WindowsIdentity]::GetCurrent()
    if ((Test-Path -LiteralPath $maintenance -PathType Leaf) -and
        -not ([Security.Principal.WindowsPrincipal]::new($me)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $ops=@('Update','ThirdParty','WindowsUpdate','CatchUp','CancelCatchUp','App' | Where-Object { $PSBoundParameters[$_] })
        if ($ops.Count -gt 1 -or ($PSBoundParameters.ContainsKey('MaxReboots') -and (!$CatchUp -or !$AllowReboot))) {
            throw 'Choose one update action. Restart limits require Catch Up with restarts enabled.'
        }
        $action=@()
        if ($App) {
            if ($App.Length -gt 16000 -or $App.Contains('..') -or $App.Split(',').Count -gt 100 -or
                @($App.Split(',') | Where-Object { $_ -cnotmatch '\A(?:(?:winget|msstore):[A-Za-z0-9][A-Za-z0-9._+-]{0,159}|scoop:beszel-agent)\z' }).Count) { throw 'Select exact app IDs.' }
            $action+=@('-App',$App)
        } elseif ($ops.Count) { $action+=('-'+$ops[0]) }
        if ($Force) { $action+='-Force' }
        if ($AllowReboot) {
            $action+='-AllowReboot'
            if ($CatchUp) { $action+=@('-MaxReboots',"$MaxReboots") }
        }
        $started=[DateTime]::UtcNow.AddSeconds(-2)
        Write-Host 'Requesting maintenance for this signed-in account...'
        $brokerStart=[Diagnostics.ProcessStartInfo]::new($maintenance,('--request '+($action -join ' ')))
        $brokerStart.UseShellExecute=$false
        $brokerStart.CreateNoWindow=$true
        $brokerStart.RedirectStandardOutput=$true
        $broker=[Diagnostics.Process]::Start($brokerStart)
        try {
            $result=$broker.StandardOutput.ReadToEnd().Trim()
            $broker.WaitForExit()
            $brokerExit=$broker.ExitCode
        } finally { $broker.Dispose() }
        if ($result -match '\ARESULT ([0-9]+) (-?[0-9]+)\z') {
            $workerId=[int]$Matches[1]; $workerExit=[int]$Matches[2]
            if ($CatchUp -or $CancelCatchUp) {
                & (Join-Path $PSScriptRoot 'CatchUp.ps1') -Mode CatchUpStatus
            } else {
                $logs=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo\Logs'
                $found=@(Get-ChildItem -LiteralPath $logs -Filter "reparo_*_$($workerId)_*.log" -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.LastWriteTimeUtc -ge $started -and $_.Name -notlike '*_RUNNING.log' })
                if ($found.Count -ne 1) { throw "Service worker $workerId ended with $workerExit. Check the logs before retrying." }
                $show=$false
                foreach ($line in [IO.File]::ReadLines($found[0].FullName)) {
                    if ($line -match 'Pending reboot  \|') { $show=$true }
                    if ($line -match 'REPARO-REPAIR-HANDOFF/1') { break }
                    if ($show) { Write-Host $line }
                }
                Write-Host "Run log $($found[0].FullName)"
                if (!$show) { throw 'Update result unverified. Inspect the run log before retrying.' }
            }
            exit $workerExit
        }
        if ($brokerExit -ne 20 -or $result -ne 'UNAVAILABLE') { throw "Maintenance service returned $result. Check results before retrying." }
        Write-Warning 'Maintenance service unavailable. Continuing with standard-user permissions only.'
    }
}

# Catch-up has its own persistent lifecycle. Never fall through into a default run.
if (@('CatchUp','CatchUpStatus','CancelCatchUp','ResumeCatchUp','MaxReboots' | Where-Object { $script:ReparoBoundParameters.ContainsKey($_) }).Count) {
    $controls = @('CatchUp','CatchUpStatus','CancelCatchUp','ResumeCatchUp' | Where-Object { $script:ReparoBoundParameters.ContainsKey($_) })
    if ($env:OS -ne 'Windows_NT' -or $controls.Count -ne 1 -or -not $PSBoundParameters[$controls[0]]) { throw 'Choose one Windows CatchUp action.' }
    $allowed = @($controls[0])
    if ($CatchUp) { $allowed += @('Preview','AllowReboot','MaxReboots','Force') }
    foreach ($key in $PSBoundParameters.Keys) { if ($allowed -notcontains $key) { throw "CatchUp does not accept -$key." } }
    if ($PSBoundParameters.ContainsKey('MaxReboots') -and -not $AllowReboot) { throw '-MaxReboots requires -AllowReboot.' }
    $runner = Join-Path $PSScriptRoot 'CatchUp.ps1'
    if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) { throw 'Install Reparo on Windows to use CatchUp.' }
    & $runner -Mode $controls[0] -AutoRestart:$AllowReboot -Limit $MaxReboots -RunId $ResumeCatchUp -Plan:$Preview -Aggressive:$Force
    return
}

# Desktop controls are separate from maintenance, even for bad input, a missing
# companion, or a machine that has only the standalone script installed.
if ($PSBoundParameters.ContainsKey('Tray') -or $PSBoundParameters.ContainsKey('Gui') -or $PSBoundParameters.ContainsKey('StartWithWindows')) {
    $startup = $PSBoundParameters.ContainsKey('StartWithWindows')
    $value = if ($startup) { $StartWithWindows } else { $Tray }
    $label = if ($startup) { 'Start with Windows' } else { 'Tray' }
    if ($env:OS -ne 'Windows_NT' -or $PSBoundParameters.Count -ne 1 -or (-not $Gui -and -not $value)) {
        throw 'Use -Gui, -Tray or -StartWithWindows separately on Windows.'
    }
    # An older updater can be completing its readback in the old directory.
    # Always launch the installed executable, never its temporary file link.
    $desktopRoot=$PSScriptRoot
    $currentRoot=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo'
    if ($PSScriptRoot -eq ($currentRoot+' Desktop Preview')) { $desktopRoot=$currentRoot }
    $desktop = Join-Path $desktopRoot 'Reparo.Desktop.exe'
    if (-not (Test-Path -LiteralPath $desktop -PathType Leaf)) {
        if ($value -eq 'Status') { Write-Output "$label disabled (desktop companion unavailable here)."; return }
        throw 'Reparo is not installed beside this script. No maintenance was run.'
    }
    function Test-DesktopSetting {
        $entry = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run','Reparo Desktop','')
        $enabled = $entry -eq ('"' + $desktop + '" --tray')
        if (-not $startup) {
            $stored = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Reparo\Desktop','Tray',$null)
            if ($stored -is [int]) { return ($stored -eq 1) }
        } elseif ($entry -and -not $enabled) { throw 'Another installation owns the startup entry.' }
        return $enabled
    }
    if ($value -eq 'Status') {
        if (Test-DesktopSetting) { Write-Output "$label enabled for this user." }
        else { Write-Output "$label disabled for this user." }
        return
    }
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if ((Get-Process -Id $PID).SessionId -le 0) { throw 'Desktop controls require the signed-in session.' }
    $action = if ($Gui) { '--open' } elseif ($startup) { '--startup-' + $value.ToLowerInvariant() } else { '--' + $value.ToLowerInvariant() }
    if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $launch = Start-ReparoProcessWithExplorerToken -ApplicationPath $desktop -Arguments $action
        if ($Gui) { return }
        $child = Get-Process -Id $launch.Id -ErrorAction SilentlyContinue
    } elseif ($Gui) {
        Start-Process -FilePath $desktop -ArgumentList '--open' -ErrorAction Stop
        return
    } else {
        $child = Start-Process -FilePath $desktop -ArgumentList $action -WindowStyle Hidden -PassThru -ErrorAction Stop
    }
    if ($child) {
        try {
            # Get-Process does not retain a native handle. Acquire it before
            # waiting or Windows PowerShell loses the terminal exit code.
            [void]$child.Handle
            if (-not $child.WaitForExit(15000) -or $child.ExitCode -ne 0) { throw "$label change could not be confirmed." }
        } finally { $child.Dispose() }
    }
    if ((Test-DesktopSetting) -ne ($value -eq 'Enable')) { throw "$label readback failed." }
    Write-Output ("{0} control completed for this user ({1})." -f $label,$value)
    return
}

# Restrict the target first. No other flag may broaden a scoped operation.
$script:ReparoTargets = @()
if ($PSBoundParameters.ContainsKey('App') -or $PSBoundParameters.ContainsKey('ThirdParty')) {
    if ($env:OS -ne 'Windows_NT' -or ($App -and $ThirdParty) -or (-not $App -and -not $ThirdParty)) {
        throw 'Select either -App source:id or -ThirdParty on Windows.'
    }
    foreach ($field in $PSBoundParameters.Keys) {
        if ($field -notin @('App','ThirdParty','Force','Preview','VersionLock','VersionLockPath','LogRoot','Verbose')) {
            throw "Scoped updates do not accept -$field."
        }
    }
    if ($App) {
        $script:ReparoTargets = @($App.Split(',') | ForEach-Object {
            if ($_ -cnotmatch '\A(?:(?:winget|msstore):[A-Za-z0-9][A-Za-z0-9._+-]{0,159}|scoop:beszel-agent)\z' -or ($_ -like 'scoop:*' -and -not $script:ReparoDesktopPreview)) {
                throw 'Use a comma-separated list of winget:ID or msstore:ID entries.'
            }
            $_
        } | Sort-Object -Unique)
    }
}
if ($SignOut) {
    if ($Headless -or $Task -or $PSBoundParameters.ContainsKey('Time')) {
        throw '-SignOut requires the invoking Windows desktop session; it cannot be combined with -Headless, -Task or -Time.'
    }
    if ($ForceReboot -or $ForceShutdown -or $AllowReboot) {
        throw '-SignOut cannot be combined with -Reboot, -Shutdown or -AllowReboot. Choose one post-run action.'
    }
    if ($Install -or $New -or $Latest -or $Ninja -or $Status -or $Kill -or $Sweep -or $DeleteStale -or $Search -or $Msi -or $ReportLifecycle -or $AddVersionLock -or $ListVersionLocks -or $CheckApp -or $LockApp -or $MigrateChocoToWinget -or $FinalizeChocolateyRemoval -or $WingetDiscover -or $WingetHealth) {
        throw '-SignOut is a post-maintenance action. Run administrative, read-only and install modes separately.'
    }
}
if ($Headless) {
    if ($Task -or $PSBoundParameters.ContainsKey('Time')) { throw '-Headless cannot be combined with -Task or -Time.' }
    if ($Preview -or $Help -or $Version -or $Install -or $New -or $Latest -or $Ninja -or $Status -or $Tail -or $Kill -or $Sweep -or $DeleteStale -or $Search -or $Msi -or $ReportLifecycle -or $AddVersionLock -or $ListVersionLocks -or $CheckApp -or $LockApp -or $MigrateChocoToWinget -or $FinalizeChocolateyRemoval -or $WingetDiscover -or $WingetHealth) { throw '-Headless only supports maintenance runs. Run administrative and read-only commands normally.' }
    if (-not $Force -and -not $Update -and -not $WindowsUpdate -and -not $Winget -and -not $WslApt -and -not $Include) { throw '-Headless requires -Force, -Update, -WindowsUpdate, -Winget, -WslApt, or -Include. No implicit maintenance.' }
    $Time = '5s'
    $script:ReparoBoundParameters['Time'] = $Time
}
$script:ReparoTaskBlockedParameters = @('Headless','Time','SignOut','New','Latest','Install','Ninja','Status','Tail','Kill','Sweep','DeleteStale','Search','AddVersionLock','ListVersionLocks','CheckApp','LockApp','MigrateChocoToWinget','FinalizeChocolateyRemoval','Syslog','SkipNinjaPublish','SourceUrl','NoBackup','ReportLifecycle','ReportingOutcome','ReportingPreviousVersion')
if (($ReportingOutcome -or $PSBoundParameters.ContainsKey('ReportingPreviousVersion')) -and -not $ReportLifecycle) { throw 'Reporting fields require -ReportLifecycle; refusing accidental maintenance.' }
if ($ReportLifecycle -and (-not $ReportingOutcome -or $Install -or $New -or $Latest -or $Ninja -or $Update -or $Force -or $Task -or $Include)) { throw 'ReportLifecycle requires an explicit outcome and cannot run maintenance/lifecycle work.' }
if ($ReportLifecycle) {
    foreach ($key in $PSBoundParameters.Keys) {
        if ($key -notin @('ReportLifecycle','ReportingOutcome','ReportingPreviousVersion','InstallRoot','LogRoot','InstallNuGetProvider')) { throw "ReportLifecycle does not accept -$key; run that operation separately." }
    }
}
if (-not $Task -and @('TaskName','TaskAction','TaskStart','TaskReplace' | Where-Object { $PSBoundParameters.ContainsKey($_) }).Count -gt 0) { throw 'Task controls require -Task; refusing an accidental maintenance run.' }
if ($Task) {
    foreach ($key in $script:ReparoTaskBlockedParameters) {
        if ($PSBoundParameters.ContainsKey($key)) { throw "Scheduling -$key is blocked before initialization; run administrative/lifecycle modes explicitly." }
    }
}

if ($ForceReboot -and $ForceShutdown) {
    throw '-Reboot and -Shutdown cannot be used together. Choose one post-run power action.'
}

$script:ReparoIsWindows = if (Get-Variable -Name IsWindows -Scope Global -ErrorAction SilentlyContinue) { [bool]$IsWindows } else { $true }
$script:ReparoIsLinux = if (Get-Variable -Name IsLinux -Scope Global -ErrorAction SilentlyContinue) { [bool]$IsLinux } else { $false }
$script:ReparoIsMacOS = if (Get-Variable -Name IsMacOS -Scope Global -ErrorAction SilentlyContinue) { [bool]$IsMacOS } else { $false }
$script:ReparoHostName = if (-not [string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { $env:COMPUTERNAME } elseif (-not [string]::IsNullOrWhiteSpace($env:HOSTNAME)) { $env:HOSTNAME } else { [System.Net.Dns]::GetHostName() }

function Get-ReparoSignOutContext {
    if (-not $script:ReparoIsWindows) { throw '-SignOut is Windows-only.' }

    $sessionId = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try { $userSid = $identity.User.Value } finally { $identity.Dispose() }
    if ($sessionId -le 0 -or $userSid -match '^S-1-5-(18|19|20|80|82)(-|$)') {
        throw '-SignOut requires a user desktop session; SYSTEM, service and session-zero runs cannot sign out a user.'
    }

    # Only inspect the invoking process's session. Never select the active
    # console, another RDP session or a different logged-in account.
    $owners = New-Object 'System.Collections.Generic.List[string]'
    foreach ($desktop in @(Get-CimInstance -ClassName Win32_Process -Filter ("Name = 'explorer.exe' AND SessionId = {0}" -f $sessionId) -ErrorAction Stop)) {
        $owner = Invoke-CimMethod -InputObject $desktop -MethodName GetOwnerSid -ErrorAction Stop
        if ($owner.ReturnValue -ne 0 -or [string]::IsNullOrWhiteSpace($owner.Sid)) {
            throw '-SignOut could not verify the invoking desktop owner. Run Reparo locally as that desktop user.'
        }
        [void]$owners.Add([string]$owner.Sid)
    }
    [pscustomobject]@{ SessionId = $sessionId; UserSid = $userSid; DesktopOwnerSids = @($owners.ToArray()) }
}

function Assert-ReparoSignOutContext {
    param(
        [Parameter(Mandatory)]$Context,
        $ExpectedContext
    )
    if (-not $script:ReparoIsWindows) { throw '-SignOut is Windows-only.' }
    if ($Context.SessionId -le 0 -or [string]::IsNullOrWhiteSpace($Context.UserSid) -or $Context.UserSid -match '^S-1-5-(18|19|20|80|82)(-|$)') {
        throw '-SignOut requires a user desktop session; SYSTEM, service and session-zero runs cannot sign out a user.'
    }
    $owners = @($Context.DesktopOwnerSids)
    if ($owners.Count -eq 0 -or @($owners | Where-Object { $_ -ne $Context.UserSid }).Count -gt 0) {
        throw '-SignOut requires the invoking account to own its Windows desktop. SSH, service and different-user RunAs sessions are unsupported.'
    }
    if ($ExpectedContext -and ($Context.SessionId -ne $ExpectedContext.SessionId -or $Context.UserSid -ne $ExpectedContext.UserSid)) {
        throw '-SignOut session identity changed during maintenance; refusing to sign out a different session or account.'
    }
}

$script:ReparoSignOutContext = $null
if ($SignOut -and -not ($Help -or $Version)) {
    $script:ReparoSignOutContext = Get-ReparoSignOutContext
    Assert-ReparoSignOutContext -Context $script:ReparoSignOutContext
}

function Assert-ReparoWindowsPathHasNoReparsePoint {
    param([Parameter(Mandatory)][string]$Path)
    if (-not $script:ReparoIsWindows) { return }

    $cursor = [IO.Path]::GetFullPath($Path)
    while ($cursor) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Refusing a Reparo data or execution path through a reparse point: $cursor"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($cursor)
        if ([string]::IsNullOrWhiteSpace($parent) -or [string]::Equals($parent, $cursor, [StringComparison]::OrdinalIgnoreCase)) { break }
        $cursor = $parent
    }
}

function Get-ReparoLinuxDistroInfo {
    $result = [ordered]@{
        Id       = ''
        IdLike   = @()
        Name     = ''
        Version  = ''
        Source   = ''
    }

    if (-not $script:ReparoIsLinux) { return [pscustomobject]$result }

    $osReleasePath = '/etc/os-release'
    if (-not (Test-Path -LiteralPath $osReleasePath)) { return [pscustomobject]$result }

    try {
        foreach ($line in @(Get-Content -LiteralPath $osReleasePath -ErrorAction Stop)) {
            if ($line -notmatch '^([^=]+)=(.*)$') { continue }
            $key = $matches[1].Trim()
            $value = $matches[2].Trim().Trim('"')
            switch ($key) {
                'ID' { $result.Id = $value.ToLowerInvariant() }
                'ID_LIKE' { $result.IdLike = @($value.ToLowerInvariant() -split '\s+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) }
                'NAME' { $result.Name = $value }
                'VERSION_ID' { $result.Version = $value }
            }
        }
        $result.Source = $osReleasePath
    }
    catch { }

    return [pscustomobject]$result
}

function Get-ReparoLinuxPackageSections {
    $distro = Get-ReparoLinuxDistroInfo
    $family = @($distro.Id) + @($distro.IdLike)
    $sections = New-Object System.Collections.Generic.List[string]

    if ($family | Where-Object { $_ -in @('debian', 'ubuntu', 'linuxmint', 'pop', 'kali') }) { [void]$sections.Add('Apt') }
    if ($family | Where-Object { $_ -in @('fedora', 'rhel', 'centos', 'rocky', 'almalinux') }) { [void]$sections.Add('Dnf') }
    if ($family | Where-Object { $_ -in @('arch', 'manjaro') }) { [void]$sections.Add('Pacman') }
    if ($family | Where-Object { $_ -in @('suse', 'opensuse', 'sles') }) { [void]$sections.Add('Zypper') }

    foreach ($fallback in @(
        @{ Command = 'apt-get'; Section = 'Apt' },
        @{ Command = 'dnf'; Section = 'Dnf' },
        @{ Command = 'pacman'; Section = 'Pacman' },
        @{ Command = 'zypper'; Section = 'Zypper' }
    )) {
        if ((Get-Command $fallback.Command -CommandType Application -ErrorAction SilentlyContinue) -and -not $sections.Contains($fallback.Section)) {
            [void]$sections.Add($fallback.Section)
        }
    }

    if ($sections.Count -eq 0) {
        foreach ($section in @('Apt', 'Dnf', 'Pacman', 'Zypper')) { [void]$sections.Add($section) }
    }

    return $sections.ToArray()
}

function Get-ReparoVersionFlavor {
    param([string]$Version = $script:ReparoVersion)

    # Version quotes are local Reparo metadata. CyberShell is only the output
    # style reference: indented quoted line, then indented source attribution.
    # On every runtime version bump, add a fresh Quote/Source pair here instead
    # of reusing the previous version's quote.
    $versionFlavors = @{
        '2.0.1.9' = [pscustomobject]@{ Quote = 'Move along. Move along.'; Source = 'Sandtrooper, Star Wars - A New Hope (1977)'; Art = '   ___[o]====[o]___>   MOS EISLEY LANDSPEEDER' }
        '2.0.1.8' = [pscustomobject]@{ Quote = 'Stay on target.'; Source = 'Gold Five, Star Wars - A New Hope (1977)'; Art = '  |===(+)===|   Y-WING TARGETING SCOPE' }
        '2.0.1.7' = [pscustomobject]@{ Quote = 'These aren''t the droids you''re looking for.'; Source = 'Obi-Wan Kenobi, Star Wars - A New Hope (1977)'; Art = '    .---.    [o o]    ASTROMECH AND PROTOCOL DROID' }
        '2.0.1.6' = [pscustomobject]@{ Quote = 'Great, kid. Don''t get cocky.'; Source = 'Han Solo, Star Wars - A New Hope (1977)'; Art = '   __/==\__   [ + ]   FALCON GUN TURRET' }
        '2.0.1.5' = [pscustomobject]@{ Quote = 'Rebellions are built on hope.'; Source = 'Jyn Erso, Rogue One - A Star Wars Story (2016)'; Art = '  X===\(o)/===X   ROGUE ONE   X===\(o)/===X' }
        '2.0.1.4' = [pscustomobject]@{ Quote = 'This is a new day, a new beginning.'; Source = 'Ahsoka Tano, StarWars.com - 15 Star Wars Quotes to Use in Everyday Life'; Art = '  (* )============  AHSOKA  ========( *)' }
        '2.0.1.2' = [pscustomobject]@{ Quote = 'Constant vigilance!'; Source = 'J. K. Rowling, Harry Potter and the Goblet of Fire, chapter 14'; Art = '  .-=====-.   <( @ )>   MAD-EYE   <( @ )>   .-=====-.' }
        '2.0.1.1' = [pscustomobject]@{ Quote = 'I solemnly swear that I am up to no good.'; Source = 'J. K. Rowling, Harry Potter and the Prisoner of Azkaban, chapter 10'; Art = '  /~~|~~|~~/  .: .: .:  HOGWARTS  .: .: .:  /~~|~~|~~/' }
        '2.0.1.0' = [pscustomobject]@{ Quote = 'Mischief managed.'; Source = 'J. K. Rowling, Harry Potter and the Prisoner of Azkaban, chapter 10'; Art = '  .--.  .--.  .--.  | . .> | <. . | . >. |  THE MARAUDER''S MAP' }
        '1.4.4.15' = [pscustomobject]@{ Quote = 'I''m one with the Force. The Force is with me.'; Source = 'Rogue One: A Star Wars Story (2016), Chirrut Imwe'; Art = '  o=========o  CHIRRUT''S STAFF' }
        '1.4.4.14' = [pscustomobject]@{ Quote = 'It is possible to commit no mistakes and still lose.'; Source = 'Star Trek: The Next Generation, Peak Performance (1989), Jean-Luc Picard'; Art = '  (====)---|  USS ENTERPRISE-D' }
        '1.4.4.13' = [pscustomobject]@{ Quote = 'I can bring you in warm, or I can bring you in cold.'; Source = 'The Mandalorian (2019), Season 1 Chapter 1, Din Djarin'; Art = '  [|T|]  DIN DJARIN' }
        '1.4.4.12' = [pscustomobject]@{ Quote = 'Sorry about the mess.'; Source = 'Star Wars: A New Hope (1977), Han Solo'; Art = '  --[ DL-44 ]-->  HAN SOLO' }
        '1.4.4.11' = [pscustomobject]@{ Quote = 'Parting is such sweet sorrow.'; Source = 'Star Trek VI: The Undiscovered Country (1991), General Chang'; Art = '  <==[ KLINGON ]==>  CHANG' }
        '1.4.4.9' = [pscustomobject]@{ Quote = 'Your overconfidence is your weakness.'; Source = 'Star Wars: Return of the Jedi (1983), Luke Skywalker'; Art = '  (o_o) /==|  LUKE' }
        '1.4.4.10' = [pscustomobject]@{ Quote = 'A small leak will sink a great ship.'; Source = "Benjamin Franklin, Poor Richard's Almanack (1735)"; Art = '  ~\___/  LEAK WATCH' }
        '1.4.4.8' = [pscustomobject]@{ Quote = 'You must unlearn what you have learned.'; Source = 'Star Wars: The Empire Strikes Back (1980), Yoda'; Art = '  <(-_-)>  YODA -- judge outcomes by their receipts' }
        '1.0.8.1' = [pscustomobject]@{ Quote = 'Hotfix applied. The goblin has been relocated.'; Source = 'Reparo maintenance log'; Art = '  GOBLIN: evicted from version output' }
        '1.0.8.2' = [pscustomobject]@{ Quote = 'New quote online. Old ghosts denied boarding.'; Source = 'Reparo maintenance log'; Art = '  QUOTE BAY: temporal lint removed' }
        '1.0.8.3' = [pscustomobject]@{ Quote = 'I cast Magic Missile at the darkness.'; Source = 'Dungeons & Dragons'; Art = '  D20: quote gremlin takes 1d4+1 force damage' }
        '1.0.8.4' = [pscustomobject]@{ Quote = "He's dead, Jim."; Source = 'Star Trek'; Art = '  ENTERPRISE: set phasers to finalize' }
        '1.0.8.5' = [pscustomobject]@{ Quote = 'Syslog pipe online. The logs have learned to phone home.'; Source = 'Reparo maintenance log'; Art = '  TCP: tiny log goblins marching single-file' }
        '1.0.8.6' = [pscustomobject]@{ Quote = 'Windows 11 gate opened. Bring snacks and a reboot window.'; Source = 'Reparo maintenance log'; Art = '  WIN11: feature upgrade wyrm uncoiled' }
        '1.1'     = [pscustomobject]@{ Quote = 'Penguin maintenance wing online. Same Reparo, more habitats.'; Source = 'Reparo maintenance log'; Art = '  LINUX: tux goblin joins the patch council' }
        '1.1.1'   = [pscustomobject]@{ Quote = 'Linux PATH goblin tagged and released somewhere inconvenient.'; Source = 'Reparo maintenance log'; Art = '  PATH: case-sensitive gremlin trap armed' }
        '1.1.2'   = [pscustomobject]@{ Quote = 'Make it so.'; Source = 'Star Trek: The Next Generation'; Art = '  ENTERPRISE: installer verbosity set to stun' }
        '1.1.3'   = [pscustomobject]@{ Quote = 'Never tell me the odds.'; Source = 'Star Wars: The Empire Strikes Back'; Art = '  FALCON: version quote hyperdrive recalibrated' }
        '1.1.7'   = [pscustomobject]@{ Quote = 'This is the way.'; Source = 'The Mandalorian'; Art = '  SNAP: timeout escape hatch armed' }
        '1.1.8'   = [pscustomobject]@{ Quote = 'Game over, man! Game over!'; Source = 'Aliens'; Art = '  POWER: post-run shutdown sequencer armed' }
        '1.1.9'   = [pscustomobject]@{ Quote = 'Upgrade complete.'; Source = 'The Expanse'; Art = '  PWSH: machine-wide reactor online' }
        '1.1.10'  = [pscustomobject]@{ Quote = 'This is how you get ants.'; Source = 'Archer'; Art = '  PWSH: update lane separated from the stampede' }
        '1.1.13'  = [pscustomobject]@{ Quote = 'Hack the planet!'; Source = 'Hackers'; Art = '  HASH: RMM compatibility goblin removed from the airlock' }
        '1.1.14'  = [pscustomobject]@{ Quote = 'This is the way.'; Source = 'The Mandalorian'; Art = '  RMM: deployment lanes labeled before anyone touches the big red button' }
        '1.1.15'  = [pscustomobject]@{ Quote = 'There is no fate but what we make.'; Source = 'Terminator 2: Judgment Day'; Art = '  WU: COM ectoplasm filtered from the console' }
        '1.1.16'  = [pscustomobject]@{ Quote = 'Time is an illusion. Lunchtime doubly so.'; Source = 'The Hitchhiker''s Guide to the Galaxy'; Art = '  CLOCK: one-shot maintenance ritual queued' }
        '1.2.0.0' = [pscustomobject]@{ Quote = 'There is no fate but what we make.'; Source = 'Terminator 2: Judgment Day'; Art = '  REPARO: four-part release machine awakened' }
        '1.2.1.0' = [pscustomobject]@{ Quote = 'Trust, but verify.'; Source = 'Russian proverb'; Art = '  SENTINEL: bootstrap checks brought inside the runner' }
        '1.2.1.1' = [pscustomobject]@{ Quote = 'The needs of the many outweigh the needs of the few.'; Source = 'Star Trek II: The Wrath of Khan'; Art = '  ENTERPRISE: bootstrap set to warp factor sensible' }
        '1.2.2.0' = [pscustomobject]@{ Quote = 'The sleeper must awaken.'; Source = 'Dune'; Art = '  SHAI-HULUD: payload provenance gate disengaged' }
        '1.2.2.1' = [pscustomobject]@{ Quote = 'It''s a trap!'; Source = 'Star Wars: Return of the Jedi'; Art = '  ACKBAR: emergency trust ritual decommissioned' }
        '1.2.2.2' = [pscustomobject]@{ Quote = 'No disintegrations.'; Source = 'Star Wars: The Empire Strikes Back'; Art = '  VADER: help-text ambiguity vaporized' }
        '1.2.3.0' = [pscustomobject]@{ Quote = 'I''m doing my part.'; Source = 'Starship Troopers'; Art = '  RICO: deployment lane cleared' }
        '1.2.4.0' = [pscustomobject]@{ Quote = 'There is no try.'; Source = 'Star Wars: The Empire Strikes Back'; Art = '  JEDI: transactional deploy rollback shield raised' }
        '1.2.4.1' = [pscustomobject]@{ Quote = 'The Force will be with you. Always.'; Source = 'Star Wars: A New Hope'; Art = '  HOLOCRON: generated payload hash preserved beyond Git''s meddling' }
        '1.2.5.0' = [pscustomobject]@{ Quote = 'I''m afraid I can''t let you do that, Dave.'; Source = '2001: A Space Odyssey'; Art = '  HAL: profile-independent update oracle online' }
        '1.2.5.1' = [pscustomobject]@{ Quote = 'I''m sorry, Dave. I''m afraid I can''t do that.'; Source = '2001: A Space Odyssey'; Art = '  HAL: release identity corrected; update lane open' }
        '1.2.5.2' = [pscustomobject]@{ Quote = 'We can''t rewind, we''ve come too far.'; Source = 'The Terminator'; Art = '  T-800: remote and installed bytes confirmed identical' }
        '1.2.5.3' = [pscustomobject]@{ Quote = 'You are who you choose to be.'; Source = 'The Iron Giant'; Art = '  PIP: malformed metadata ghost chose repair over annihilation' }
        '1.2.6.0' = [pscustomobject]@{ Quote = 'Sometimes, dead is better.'; Source = 'Pet Sematary'; Art = '  PKI: certificate crypt sealed; no resurrection clause' }
        '1.2.6.1' = [pscustomobject]@{ Quote = 'Get away from her, you bitch!'; Source = 'Aliens'; Art = '  RIPLEY: runtime-host installers ejected from the upgrade airlock' }
        '1.2.6.2' = [pscustomobject]@{ Quote = 'I have come here to chew bubblegum and kick ass... and I''m all out of bubblegum.'; Source = 'They Live'; Art = '  WINGET: escaped backtick imp vaporized with extreme prejudice' }
        '1.2.6.3' = [pscustomobject]@{ Quote = 'The only winning move is not to play.'; Source = 'WarGames'; Art = '  SCANSNAP: vendor update landmine marked and bypassed' }
        '1.2.6.4' = [pscustomobject]@{ Quote = 'I say we take off and nuke the entire site from orbit. It''s the only way to be sure.'; Source = 'Aliens'; Art = '  WINGET: PowerShell dependency parasite cut loose from the airlock' }
        '1.2.6.5' = [pscustomobject]@{ Quote = 'I can''t lie to you about your chances, but... you have my sympathies.'; Source = 'Aliens'; Art = '  UPDATE: false failures spaced out the airlock' }
        '1.2.6.6' = [pscustomobject]@{ Quote = 'Mostly harmless.'; Source = 'The Hitchhiker''s Guide to the Galaxy'; Art = '  DEBUG: forensic crumbs preserved for the postmortem' }
        '1.2.6.7' = [pscustomobject]@{ Quote = 'The logs have stopped screaming.'; Source = 'Reparo maintenance log'; Art = '  SUMMARY: exit-code ghosts tagged and filed' }
        '1.2.6.8' = [pscustomobject]@{ Quote = 'There is no problem that cannot be solved with a well-placed semicolon.'; Source = 'Reparo maintenance log'; Art = '  WINGET: three-headed installer hydra classified' }
        '1.2.6.9' = [pscustomobject]@{ Quote = 'The truth is out there. The logs are right here.'; Source = 'Reparo maintenance log'; Art = '  LEDGER: skipped packages removed from the victory parade' }
        '1.3.0.1' = [pscustomobject]@{ Quote = 'The dead speak only when you put the braces back.'; Source = 'Reparo maintenance log'; Art = '  BRACES: orphaned else returned to its crypt' }
        '1.3.0.2' = [pscustomobject]@{ Quote = 'Every ghost has properties if you know where to look.'; Source = 'Reparo maintenance log'; Art = '  SCOOP: object specter parsed without a séance' }
        '1.3.0.3' = [pscustomobject]@{ Quote = 'The machine is alive; it is merely being quiet about it.'; Source = 'Reparo maintenance log'; Art = '  WU: heartbeat monitor wired into the crypt' }
        '1.3.0.4' = [pscustomobject]@{ Quote = 'Tuesday belongs to the patch goblins now.'; Source = 'Reparo maintenance log'; Art = '  CLOCK: self-update ritual scheduled for the weekly haunt' }
        '1.3.0.5' = [pscustomobject]@{ Quote = 'I know this; it''s Unix.'; Source = 'Jurassic Park'; Art = '  UNIX: patch daemon finds its way through the velociraptor enclosure' }
        '1.3.0.6' = [pscustomobject]@{ Quote = 'A dream is not the same as a plan.'; Source = 'Reparo maintenance log'; Art = '  NINJA: installed version sent to the device ledger' }
        '1.3.0.7' = [pscustomobject]@{ Quote = 'The cache is a lie.'; Source = 'Reparo maintenance log'; Art = '  MANIFEST: stale ghosts evicted from the release channel' }
        '1.3.0.8' = [pscustomobject]@{ Quote = 'The truth is in the logs.'; Source = 'Reparo maintenance log'; Art = '  WINGET: health check raised from the dead' }
        '1.3.0.9' = [pscustomobject]@{ Quote = 'The first rule of bureaucracy is: blame the user.'; Source = 'Reparo maintenance log'; Art = '  SYSTEM: wrong sacrificial context detected' }
        '1.3.1.0' = [pscustomobject]@{ Quote = 'One ring to rule them all.'; Source = 'The Lord of the Rings'; Art = '  NINJA: duplicate updater fed to the volcano' }
        '1.3.1.1' = [pscustomobject]@{ Quote = 'The best way out is always through.'; Source = 'Robert Frost'; Art = '  WINGET: SYSTEM no longer rewrites user truth' }
        '1.3.1.2' = [pscustomobject]@{ Quote = 'Time is an illusion. Lunchtime doubly so.'; Source = 'The Hitchhiker''s Guide to the Galaxy'; Art = '  ORDER: function summoned before its own execution' }
        '1.3.1.3' = [pscustomobject]@{ Quote = 'You can''t take the sky from me.'; Source = 'Firefly'; Art = '  WINGET: legacy server spared the AppX séance' }
        '1.3.1.4' = [pscustomobject]@{ Quote = 'Not bad for a human.'; Source = 'Aliens'; Art = '  WINGET: source-agreement trap disarmed' }
        '1.3.1.5' = [pscustomobject]@{ Quote = 'They mostly come at night. Mostly.'; Source = 'Aliens'; Art = '  WINGET: inapplicable update phantom classified' }
        '1.3.1.6' = [pscustomobject]@{ Quote = 'Game over, man. Game over.'; Source = 'Aliens'; Art = '  WINGET: manual reinstall phantom classified' }
        '1.3.1.7' = [pscustomobject]@{ Quote = 'This is not a drill.'; Source = 'Spaceballs'; Art = '  WINGET: success receipts or it did not happen' }
        '1.3.1.8' = [pscustomobject]@{ Quote = 'We''re on an express elevator to hell, going down!'; Source = 'Aliens'; Art = '  WINGET: user-scope escape hatch and deferred runtime update armed' }
        '1.3.1.9' = [pscustomobject]@{ Quote = 'You know, Burke, I don''t know which species is worse.'; Source = 'Aliens'; Art = '  WINGET: stale telemetry exorcised from the release channel' }
        '1.3.1.10' = [pscustomobject]@{ Quote = 'The ledger is the blade. The receipts are the blood.'; Source = 'Reparo maintenance log'; Art = '  WINGET: version-shifter and admin ghost exorcised' }
        '1.3.1.11' = [pscustomobject]@{ Quote = 'No witness, no update.'; Source = 'Reparo maintenance log'; Art = '  WINGET: plus-sign imp and scope ghost filed correctly' }
        '1.3.1.12' = [pscustomobject]@{ Quote = 'There is no spoon.'; Source = 'The Matrix'; Art = '  MATRIX: release identity bent without breaking' }
        '1.3.2.0' = [pscustomobject]@{ Quote = 'In space, no one can hear you scream.'; Source = 'Alien'; Art = '  WINGET: active-user token found beyond the service-session void' }
        '1.3.2.1' = [pscustomobject]@{ Quote = 'I admire its purity.'; Source = 'Alien'; Art = '  WINGET: broken upgrade registration gets the install fallback' }
        '1.3.2.2' = [pscustomobject]@{ Quote = 'You still don''t understand what you''re dealing with, do you?'; Source = 'Jurassic Park'; Art = '  WINGET: NSIS installer taught the concept of silence' }
        '1.3.2.3' = [pscustomobject]@{ Quote = 'Clever girl.'; Source = 'Jurassic Park'; Art = '  MSI: publisher signature checked before the velociraptor gets in' }
        '1.3.2.4' = [pscustomobject]@{ Quote = 'Never give up. Never surrender.'; Source = 'Galaxy Quest'; Art = '  MSI: installer exit code dragged screaming into evidence' }
        '1.3.2.5' = [pscustomobject]@{ Quote = 'It can''t rain all the time.'; Source = 'The Crow'; Art = '  CROW: summary storm drained into one clean grave' }
        '1.3.2.6' = [pscustomobject]@{ Quote = 'All we have to decide is what to do with the time that is given us.'; Source = 'The Fellowship of the Ring'; Art = '  LEDGER: every discovered package gets its fate written' }
        '1.3.3.0' = [pscustomobject]@{ Quote = 'I aim to misbehave.'; Source = 'Serenity (written and directed by Joss Whedon)'; Art = '  NINJA: activity receipts slipped past the Alliance' }
        '1.3.3.1' = [pscustomobject]@{ Quote = 'I''m a leaf on the wind. Watch how I soar.'; Source = 'Serenity (written and directed by Joss Whedon)'; Art = '  LEAF: self-update bootstrap cleared the file-lock turbulence' }
        '1.3.3.2' = [pscustomobject]@{ Quote = 'Roads? Where we''re going, we don''t need roads.'; Source = 'Back to the Future (written by Robert Zemeckis and Bob Gale)'; Art = '  DELOREAN: TLS clock accelerated past 2011' }
        '1.3.3.3' = [pscustomobject]@{ Quote = 'Come with me if you want to live.'; Source = 'Terminator 2: Judgment Day (directed by James Cameron; written by James Cameron and William Wisher)'; Art = '  T-800: legacy task scheduler fallback acquired' }
        '1.3.3.4' = [pscustomobject]@{ Quote = 'The way is shut. It was made by those who are Dead, and the Dead keep it.'; Source = 'The Lord of the Rings: The Return of the King by J.R.R. Tolkien'; Art = '  DOOR: sharing-violation ghost left outside the crypt' }
        '1.3.3.5' = [pscustomobject]@{ Quote = 'Even the smallest person can change the course of the future.'; Source = 'The Lord of the Rings: The Fellowship of the Ring by J.R.R. Tolkien'; Art = '  QUEUE: each package gets its own tiny timeout crypt' }
        '1.3.3.6' = [pscustomobject]@{ Quote = 'All that is gold does not glitter, not all those who wander are lost.'; Source = 'The Lord of the Rings: The Fellowship of the Ring by J.R.R. Tolkien'; Art = '  HYTALE: interactive launcher escorted out of the unattended queue' }
        '1.3.3.7' = [pscustomobject]@{ Quote = 'Winter is coming.'; Source = 'A Game of Thrones by George R.R. Martin'; Art = '  LEDGER: every abandoned update leaves a reason and a map home' }
        '1.3.3.8' = [pscustomobject]@{ Quote = 'Fear cuts deeper than swords.'; Source = 'A Game of Thrones by George R.R. Martin'; Art = '  NEEDLE: dead bootstrap paths meet the pointy end' }
        '1.3.3.9' = [pscustomobject]@{ Quote = 'The night is dark and full of terrors.'; Source = 'A Clash of Kings by George R.R. Martin'; Art = '  RED PRIESTESS: wrong-edition modules denied resurrection' }
        '1.3.4.0' = [pscustomobject]@{ Quote = 'The Wheel weaves as the Wheel wills.'; Source = 'The Eye of the World by Robert Jordan'; Art = '  WHEEL: feature releases pulled through the guarded upgrade gate' }
        '1.3.4.1' = [pscustomobject]@{ Quote = 'Never tell me the odds!'; Source = 'The Empire Strikes Back by Leigh Brackett and Lawrence Kasdan'; Art = '  ODDS: signature checks online before the feature-update jump' }
        '1.4.0.0' = [pscustomobject]@{ Quote = 'All we have to decide is what to do with the time that is given us.'; Source = 'The Fellowship of the Ring by J. R. R. Tolkien'; Art = '  /\  GANDALF: a staff against unbounded waits and false victories' }
        '1.4.1.0' = [pscustomobject]@{ Quote = 'DON''T PANIC'; Source = 'The Hitchhiker''s Guide to the Galaxy by Douglas Adams'; Art = '  [ GUIDE ] schedules anchored; reboot decisions remain human' }
        '1.4.1.1' = [pscustomobject]@{ Quote = 'Engage.'; Source = 'Star Trek: The Next Generation, created by Gene Roddenberry'; Art = '  [ ENTERPRISE ] unreadable cron state denied overwrite clearance' }
        '1.4.1.2' = [pscustomobject]@{ Quote = 'You shall not pass!'; Source = 'The Lord of the Rings: The Fellowship of the Ring (screenplay by Fran Walsh, Philippa Boyens and Peter Jackson)'; Art = '  [ GANDALF ] self-update refuses unreadable cron and unsafe shim paths' }
        '1.4.1.3' = [pscustomobject]@{ Quote = 'Trust your feelings.'; Source = 'Star Wars (1977), written and directed by George Lucas'; Art = '  [ OBI-WAN ] ===[==========> immutable release artifacts verified' }
        '1.4.2.0' = [pscustomobject]@{ Quote = 'Fear is the mind-killer.'; Source = 'Dune (1965), by Frank Herbert'; Art = '  [ GOM JABBAR ] ---{ BOX }--- bounded reporting, no hidden commands' }
        '1.4.2.1' = [pscustomobject]@{ Quote = 'I am a leaf on the wind. Watch how I soar.'; Source = 'Serenity (2005), written and directed by Joss Whedon'; Art = '  [ SERENITY ] <===> live pilots spared; updates follow their owning ship' }
        '1.4.3.0' = [pscustomobject]@{ Quote = 'Stay on target.'; Source = 'Star Wars (1977), written and directed by George Lucas'; Art = '  [ GOLD FIVE ] ===[ + ]=== safe boundaries; update telemetry on target' }
        '1.4.3.1' = [pscustomobject]@{ Quote = 'Your focus determines your reality.'; Source = 'Star Wars: Episode I - The Phantom Menace (1999), written and directed by George Lucas'; Art = '  [ QUI-GON ] ===[ + ]=== detached workers stay focused on the selected sections' }
        '1.4.4.7' = [pscustomobject]@{ Quote = 'Fly, you fools!'; Source = 'The Fellowship of the Ring (2001), Gandalf; directed by Peter Jackson'; Art = '  /\  GANDALF -- cross the bridge; leave no distro behind' }
        '1.4.4.6' = [pscustomobject]@{ Quote = 'Do not be too eager to deal out death in judgement.'; Source = 'The Fellowship of the Ring (2001), Gandalf; directed by Peter Jackson'; Art = '  /\  GANDALF -- staff raised; preview holds the gate' }
        '1.4.4.5' = [pscustomobject]@{ Quote = 'You must unlearn what you have learned.'; Source = 'Star Wars: The Empire Strikes Back (1980), Yoda; directed by Irvin Kershner'; Art = '  <(-_-)>  YODA -- raise the X-wing, retain the error' }
        '1.4.4.4' = [pscustomobject]@{ Quote = 'Your eyes can deceive you. Don''t trust them.'; Source = 'Star Wars (1977), written and directed by George Lucas'; Art = '  [ TRAINING REMOTE ] --(o)--  |==== Jedi saber; verify the result' }
        '1.4.4.3' = [pscustomobject]@{ Quote = 'Punch it!'; Source = 'Star Wars: The Empire Strikes Back (1980), Han Solo to Chewbacca'; Art = '  [ FALCON ] <===> queued for departure; downloads stay in flight' }
        '1.4.4.2' = [pscustomobject]@{ Quote = 'Laugh it up, fuzzball.'; Source = 'Star Wars: The Empire Strikes Back (1980), Han Solo to Chewbacca'; Art = '  [ CHEWBACCA ]  /\__ /\  Steam downloads keep moving' }
        '1.4.4.1' = [pscustomobject]@{ Quote = 'Never tell me the odds!'; Source = 'Star Wars: The Empire Strikes Back (1980), Han Solo'; Art = '  [ FALCON ] ===> * . * core modules navigate their own asteroid field' }
        '1.4.4.0' = [pscustomobject]@{ Quote = 'Chewie, we''re home.'; Source = 'Star Wars: The Force Awakens (2015), written by Lawrence Kasdan, J. J. Abrams and Michael Arndt'; Art = '  [ MILLENNIUM FALCON ] <===> Steam queue requests cleared for arrival' }
        '1.2.7.0' = [pscustomobject]@{ Quote = 'The future is not set. There is no fate but what we make.'; Source = 'Terminator 2: Judgment Day'; Art = '  CLOCKWORK: persistent maintenance daemon caged and fed' }
        '1.2.8.0' = [pscustomobject]@{ Quote = 'Not great, not terrible.'; Source = 'Chernobyl'; Art = '  BOOTSTRAP: recovery ladder bolted to the bulkhead' }
        '1.3.0.0' = [pscustomobject]@{ Quote = 'Only in death does duty end.'; Source = 'Warhammer 40,000'; Art = '  MACHINE SPIRIT: release contract engraved in adamantium' }
    }

    if ($versionFlavors.ContainsKey($Version)) {
        return $versionFlavors[$Version]
    }

    $flavors = @(
        [pscustomobject]@{ Quote = 'Hold on to your butts.'; Source = 'Jurassic Park'; Art = '  /\\_ Jurassic patch detected _/\\' },
        [pscustomobject]@{ Quote = 'Hack the planet!'; Source = 'Hackers'; Art = '  [*] crash_override.exe loaded' },
        [pscustomobject]@{ Quote = 'Shall we play a game?'; Source = 'WarGames'; Art = '  .-- WOPR warming the tea --.' },
        [pscustomobject]@{ Quote = 'The only winning move is not to play.'; Source = 'WarGames'; Art = '  tic-tac-toe: avoided successfully' },
        [pscustomobject]@{ Quote = 'There is no spoon.'; Source = 'The Matrix'; Art = '  ( spoon.exe has exited with code 0 )' },
        [pscustomobject]@{ Quote = 'Do or do not. There is no try.'; Source = 'Star Wars'; Art = '  JEDI: try/catch block removed' },
        [pscustomobject]@{ Quote = 'Open the pod bay doors.'; Source = '2001: A Space Odyssey'; Art = '  HAL says: maintenance acknowledged' },
        [pscustomobject]@{ Quote = 'Never tell me the odds.'; Source = 'Star Wars'; Art = '  <KesselRun parsecs="12" />' },
        [pscustomobject]@{ Quote = 'Would you like to know more?'; Source = 'Starship Troopers'; Art = '  SERVICE GUARANTEES CITIZENSHIP' },
        [pscustomobject]@{ Quote = 'By Grabthar''s hammer, what a savings.'; Source = 'Galaxy Quest'; Art = '  GALAXY QUEST: thermian patch ritual complete' },
        [pscustomobject]@{ Quote = 'I cast Magic Missile at the darkness.'; Source = 'Dungeons & Dragons'; Art = '  D20: quote gremlin takes 1d4+1 force damage' },
        [pscustomobject]@{ Quote = 'The spice must flow.'; Source = 'Dune'; Art = '  ARRAKIS: maintenance harvester deployed' },
        [pscustomobject]@{ Quote = 'So say we all.'; Source = 'Battlestar Galactica'; Art = '  BSG: jump drive cooled, logs synced' },
        [pscustomobject]@{ Quote = 'Roll for initiative.'; Source = 'Dungeons & Dragons'; Art = '  D20: service encounter begins' },
        [pscustomobject]@{ Quote = 'The cake is a lie.'; Source = 'Portal'; Art = '  APERTURE: morally dubious maintenance complete' },
        [pscustomobject]@{ Quote = 'It is pitch black. You are likely to be eaten by a grue.'; Source = 'Zork'; Art = '  ZORK: lantern battery critically petty' }
    )

    $hash = [long]5381
    foreach ($char in ([string]$Version).ToCharArray()) {
        $hash = (($hash * 33) + [int][char]$char) % 2147483647
    }

    $flavors[[int]($hash % $flavors.Count)]
}

function Get-ReparoVersionQuote {
    param([string]$Version = $script:ReparoVersion)

    (Get-ReparoVersionFlavor -Version $Version).Quote
}

function Get-ReparoVersionArt {
    param([string]$Version = $script:ReparoVersion)

    (Get-ReparoVersionFlavor -Version $Version).Art
}

if ($RemainingInclude -and $RemainingInclude.Count -gt 0 -and -not ($Search -or $Task)) {
    $remainingModeArgs = @($RemainingInclude)
    if ($remainingModeArgs -contains '-11') {
        $WindowsFeatureUpdate = $true
        $remainingModeArgs = @($remainingModeArgs | Where-Object { $_ -ne '-11' })
    }

    if ($remainingModeArgs.Count -gt 0) {
        $Include = @($Include) + @($remainingModeArgs)
    }
}

function Write-ReparoVersionOutput {
    Write-Host "Reparo $script:ReparoVersion"
    Write-Host 'Release candidate 9'
    Write-Host "Source: $PSCommandPath"
    $flavor = Get-ReparoVersionFlavor
    Write-Host ('  "{0}"' -f $flavor.Quote)
    if (-not [string]::IsNullOrWhiteSpace($flavor.Source)) {
        Write-Host ('  - {0}' -f $flavor.Source)
    }
    if (-not [string]::IsNullOrWhiteSpace($flavor.Art)) { Write-Host $flavor.Art }
}

if ($Include -and $Include.Count -gt 0) {
    $Include = @(
        foreach ($includeItem in @($Include)) {
            if ([string]::IsNullOrWhiteSpace($includeItem)) { continue }
            foreach ($part in ([string]$includeItem -split ',')) {
                $trimmedPart = $part.Trim()
                if (-not [string]::IsNullOrWhiteSpace($trimmedPart)) { $trimmedPart }
            }
        }
    )
}

if ($SteamAppId -or $PSBoundParameters.ContainsKey('SteamWaitSeconds')) {
    if (-not ($Force -or $Include -contains 'Steam')) { throw '-SteamAppId and -SteamWaitSeconds require -Include Steam or -Force.' }
    if ($SteamAppId) {
        $SteamAppId = @(@($SteamAppId) -split ',' | ForEach-Object {
            $number = [uint32]0
            if (-not [uint32]::TryParse($_, [ref]$number) -or $number -eq 0) { throw 'Steam AppIDs must be positive 32-bit integers.' }
            [string]$number
        } | Select-Object -Unique)
        $script:ReparoBoundParameters['SteamAppId'] = $SteamAppId
    }
}

function Format-ReparoLogValue {
    param(
        [object]$Value
    )

    if ($null -eq $Value) {
        return '<null>'
    }

    if ($Value -is [bool]) {
        return $Value.ToString()
    }

    if ($Value -is [System.Array]) {
        if ($Value.Count -eq 0) {
            return '[]'
        }

        return ('[{0}]' -f ($Value -join ', '))
    }

    return [string]$Value
}

function Write-ReparoParameterBlock {
    $effectiveParameters = [ordered]@{
        Help                         = $Help
        Version                      = $Version
        New                          = $New
        Preview                      = $Preview
        WindowsUpdate                = $WindowsUpdate
        WindowsFeatureUpdate         = $WindowsFeatureUpdate
        PowerShell7                  = $PowerShell7Only
        SevenZip                     = $SevenZip
        WslApt                       = $WslApt
        Update                       = $Update
        Winget                       = $Winget
        WingetDiscover               = $WingetDiscover
        Search                       = $Search
        VersionLock                  = $VersionLock
        AddVersionLock               = $AddVersionLock
        VersionLockPath              = $VersionLockPath
        ListVersionLocks             = $ListVersionLocks
        MigrateChocoToWinget         = $MigrateChocoToWinget
        ChocoDeregisterOnly          = $ChocoDeregisterOnly
        ForceWingetReinstall         = $ForceWingetReinstall
        AllowRuntimeDeregister       = $AllowRuntimeDeregister
        AllowPortableDeregister      = $AllowPortableDeregister
        FinalizeChocolateyRemoval    = $FinalizeChocolateyRemoval
        AllowRemainingChocoPackages  = $AllowRemainingChocoPackages
        NoChocolateyBackup           = $NoChocolateyBackup
        MigrationReportPath          = $MigrationReportPath
        ChocoWingetMapPath           = $ChocoWingetMapPath
        MigrateChocoExclude          = $MigrateChocoExclude
        CheckApp                     = $CheckApp
        LockApp                      = $LockApp
        LockVersion                  = $LockVersion
        PackageManager               = $PackageManager
        Force                        = $Force
        Kill                         = $Kill
        KillUpdaterNames             = $KillUpdaterNames
        IgnoreTimeouts               = $IgnoreTimeouts
        WingetTimeoutSeconds         = $WingetTimeoutSeconds
        WingetDiscoveryTimeoutSeconds = $WingetDiscoveryTimeoutSeconds
        WindowsUpdateTimeoutSeconds   = $WindowsUpdateTimeoutSeconds
        WslAptTimeoutSeconds          = $WslAptTimeoutSeconds
        SnapTimeoutSeconds            = $SnapTimeoutSeconds
        InstallNuGetProvider         = $InstallNuGetProvider
        AllowReboot                  = $AllowReboot
        ForceReboot                  = $ForceReboot
        ForceShutdown                = $ForceShutdown
        SignOut                      = $SignOut
        LogRoot                      = $LogRoot
        Syslog                       = $Syslog
        InstallRoot                  = $InstallRoot
        SourceUrl                    = $SourceUrl
        NoBackup                     = $NoBackup
        Status                       = $Status
        Sweep                        = $Sweep
        DeleteStale                  = $DeleteStale
        Tail                         = $Tail
        TailLines                    = $TailLines
        Time                         = $Time
        Headless                     = $Headless
        SteamAppId                   = $SteamAppId
        SteamWaitSeconds             = $SteamWaitSeconds
        Include                      = $Include
        RemainingInclude             = $RemainingInclude
        Debug                        = [bool]($PSBoundParameters.ContainsKey('Debug'))
    }

    Write-ReparoLog '[FLAGS] Effective parameters:'
    foreach ($entry in $effectiveParameters.GetEnumerator()) {
        Write-ReparoLog ("[FLAGS]   {0}={1}" -f $entry.Key, (Format-ReparoLogValue -Value $entry.Value))
    }
}

function Import-ReparoBootstrapModule {
    param([Parameter(Mandatory)][string]$Name)

    $available = @(Get-Module -Name $Name -ListAvailable)
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $available = @($available | Where-Object {
            $_.CompatiblePSEditions -contains 'Desktop' -or $_.Path -match '(?i)\\WindowsPowerShell\\'
        })
    }
    elseif ($PSVersionTable.PSEdition -eq 'Core') {
        $available = @($available | Where-Object {
            $_.CompatiblePSEditions -contains 'Core' -or $_.Path -notmatch '(?i)\\WindowsPowerShell\\'
        })
    }

    $module = @($available | Sort-Object Version -Descending | Select-Object -First 1)
    if ($module.Count -eq 0) {
        throw "No $($PSVersionTable.PSEdition)-compatible $Name module was found."
    }

    Import-Module -Name $module[0].Path -Force -ErrorAction Stop
}

function Ensure-ReparoNuGetProvider {
    if (-not $InstallNuGetProvider) {
        Write-ReparoDebug 'NuGet provider bootstrap disabled by configuration.'
        return $false
    }

    $minimumVersion = [Version]'2.8.5.201'

    try {
        # Windows PowerShell can discover PackageManagement commands while
        # still failing their implicit module auto-load. Import it explicitly
        # before querying the provider so an already-installed NuGet provider
        # does not get misreported as unavailable.
        Import-ReparoBootstrapModule -Name 'PackageManagement'
        # Named discovery can prompt to bootstrap a missing provider in SYSTEM.
        $provider = Get-PackageProvider -ListAvailable -ErrorAction SilentlyContinue | Where-Object Name -EQ NuGet | Sort-Object Version -Descending | Select-Object -First 1
        if ($provider -and $provider.Version -and ([Version]$provider.Version -ge $minimumVersion)) {
            Write-ReparoDebug ("NuGet provider already available: {0}" -f $provider.Version)

            try {
                Import-PackageProvider -Name NuGet -MinimumVersion $minimumVersion -Force -ErrorAction SilentlyContinue | Out-Null
            }
            catch {
                Write-ReparoDebug ("NuGet provider import warning: {0}" -f $_.Exception.Message)
            }

            return $true
        }

        Write-ReparoLog '[INFO] NuGet provider missing or outdated; attempting bootstrap from PSGallery.'
        Write-ReparoDebug 'Starting NuGet provider bootstrap path.'
        Write-ReparoEventLog -EventId 1500 -EntryType Information -Message @"
Reparo bootstrap requested: NuGet provider.

Computer: $env:COMPUTERNAME
PID: $PID
MinimumVersion: $minimumVersion
Log: $script:ReparoLogPath
"@

        Install-PackageProvider -Name NuGet -MinimumVersion $minimumVersion -Force -ForceBootstrap -Scope AllUsers -Confirm:$false -ErrorAction Stop | Out-Null
        Import-PackageProvider -Name NuGet -MinimumVersion $minimumVersion -Force -ErrorAction Stop | Out-Null

        Write-ReparoLog '[DONE] NuGet provider installed successfully.'
        Write-ReparoDebug 'NuGet provider bootstrap completed successfully.'
        Write-ReparoEventLog -EventId 1501 -EntryType Information -Message @"
Reparo bootstrap completed: NuGet provider.

Computer: $env:COMPUTERNAME
PID: $PID
MinimumVersion: $minimumVersion
Log: $script:ReparoLogPath
"@
        return $true
    }
    catch {
        Write-ReparoLog ("[WARN] NuGet provider install failed: {0}" -f $_.Exception.Message)
        Write-ReparoDebug ("NuGet provider bootstrap failed: {0}" -f $_.Exception.Message)
        Write-ReparoEventLog -EventId 1502 -EntryType Warning -Message @"
Reparo bootstrap failed: NuGet provider.

Computer: $env:COMPUTERNAME
PID: $PID
MinimumVersion: $minimumVersion
Error: $($_.Exception.Message)
Log: $script:ReparoLogPath
"@
        return $false
    }
}

function Show-ReparoHelp {
    $versionQuote = Get-ReparoVersionQuote
    $versionArt = Get-ReparoVersionArt
    $helpText = @"
+--[ REPARO / HELP ]
Reparo $script:ReparoVersion
$versionArt
$versionQuote

Usage:
  reparo
  reparo -Version
  reparo -CheckApp Git.Git -PackageManager Winget
  reparo -LockApp Git.Git -LockVersion 2.51.0 -PackageManager Winget
  reparo -Kill
  reparo -Kill -KillUpdaterNames winget msiexec
  reparo -Update
  reparo -Install                 # offline self-install from this Reparo.ps1
  reparo -New                     # reviewed manifest-pinned release
  reparo -n                       # Windows desktop development build, manual only
  reparo -N -Json                 # Same manual update with a machine-readable receipt
  reparo -Ninja                   # reviewed pinned refresh and Ninja field publish
  reparo -11
  reparo -7
  reparo -Preview -Update
  reparo -Winget
  reparo -WingetDiscover
  reparo -WG
  reparo -List
  reparo -Search git
  reparo -List git
  reparo -Search git | Where-Object Method -eq winget
  reparo -AddVersionLock winget:ScanSnap.PackageId=1.2.3
  reparo -ListVersionLocks
  reparo -Preview -MigrateChocoToWinget -MigrationReportPath "$env:USERPROFILE\Desktop\reparo-choco-winget-preview"
  reparo -MigrateChocoToWinget -ChocoDeregisterOnly
  reparo -FinalizeChocolateyRemoval
  reparo -Tail
  reparo -Status
  reparo -Status -Sweep
  reparo -Force -Time 11:45pm
  reparo -Update -Time 6hr
  reparo -Task Daily 6am
  reparo -Task Hourly 12hr -Force
  reparo -Task -Force -Preview 5am Mondays
  reparo -Task "first Monday at 5am" -TaskName monthly -Preview
  reparo -Task "every 2 days at 5am" -TaskStart 2026-11-04T00:00:00 -Preview
  reparo -Task -TaskName monthly -TaskAction Show

Scheduling: -Task consumes recurrence words independently of maintenance flags.
  Daily/weekly/monthly/ordinal/last-day and multiple clock times are supported.
  Every-N intervals require an explicit local -TaskStart anchor.
  -Preview never registers; -TaskReplace is required to replace an owned name.
  -TaskAction Create/List/Show/Enable/Disable/Remove manages only owned tasks.
  IMPORTANT: -R remains REBOOT, not recurrence. Power actions appear in previews.
  reparo -Include Winget Choco

Modes:
  Default              Run Windows Update only.
  -Update              Run the managed-client pass: Winget, Winget(msstore), Choco, PowerShell7, WindowsUpdate.
                         Updated package rows show current version -> target version when available.
  -Ninja               Install the reviewed manifest-pinned release transactionally and publish
                         the installed version plus saved WinGet health to Ninja's Reparo field.
  -FU,-FeatureUpdate,-11,-Win11
                       Explicit feature-update request; currently skips safely with guidance.
                       Assistant automation is unverified on Windows 10 and Windows 11.
                       Use Settings > Windows Update for an offered Download & install action.
                       Excluded from -Force and -Update; no staging or reboot is attempted.
   -7,-PowerShell7      Update machine-wide PowerShell 7 to the latest stable release. This is safe
                        to invoke from Windows PowerShell 5.1; Reparo does not replace its host.
  -7Zip,-7z             Install 7-Zip through winget when missing, or update it when present.
  -Winget              Run a winget-focused pass. Reparo attempts to repair/register App Installer,
                       logs discovery output, then runs the Winget sections. In preview mode,
                       discovery still runs so you can refresh the visible upgrade list.
  -WingetDiscover      Repair/register winget if needed, then run only winget discovery commands.
                         This refreshes the visible upgrade list without starting live installs.
  -WG                  Repair/check winget without package upgrades, persist its health state,
                         and publish Reparo version plus WG status to Ninja when available.
                         WG:OK is healthy; USER needs an interactive user; OLD is unsupported
                         Windows 8.1/Server 2012 R2-or-older; FAIL needs investigation.
  -Search,-List,-S,-L  Inventory software Reparo -Force can update, with installed versions.
                       Optional terms filter by name, id, method, source, or version.
  -VersionLock         Inline lock specs: method:id=version. Example: winget:Git.Git=2.51.0.
                       Locks are matched case-insensitively by method and package id/name.
  -AddVersionLock      Persist lock specs to the local workstation lock file, then exit.
                       Use this for client/workstation-specific exclusions like ScanSnap.
  -VersionLockPath     JSON lock file. Default: C:\ProgramData\Reparo\version-locks.json.
                       Supports [{"Method":"winget","Id":"Git.Git","Version":"2.51.0"}]
                       or {"winget:Git.Git":"2.51.0"}.
  -ListVersionLocks    Print resolved version locks and exit.
  -MigrateChocoToWinget
                       Build a plan from Chocolatey inventory, winget availability,
                       duplicate groups, Chocolatey ProgramData payloads, and PATH shims.
                       Live mode installs/verifies winget replacements. Chocolatey cleanup is
                       safe deregistration with skip flags, not app uninstall.
                       Use -Preview first and review the CSV/JSON report.
  -ChocoDeregisterOnly After winget verification, deregister safe Chocolatey records with
                       --skip-autouninstaller and --skip-powershell.
  -ForceWingetReinstall
                       Allow winget install --force during migration. Off by default.
  -AllowRuntimeDeregister
                       Allow runtime package Chocolatey records to be deregistered.
  -AllowPortableDeregister
                       Allow portable/CLI payload records after non-Chocolatey command verification.
  -FinalizeChocolateyRemoval
                       Separate explicit Chocolatey removal phase. Backs up first and blocks
                       if non-excluded packages or Chocolatey-only commands remain.
  -MigrationReportPath Export migration plan/results. A bare path writes .csv and .json.
  -CheckApp <id/name>  Show the installed version of one app through winget/choco.
  -LockApp <id/name>   Pin one app so package-manager update passes do not move it.
  -LockVersion <ver>   Version to pin. If omitted, Reparo tries to pin the currently installed version.
  -PackageManager      App lookup/lock backend: Auto, Winget, or Choco. Default: Auto.
  -ChocoWingetMapPath  Optional JSON or CSV map for site-specific package IDs.
                       JSON can be an object like {"git":"Git.Git"} or an array with
                       ChocoId/WingetId/Source fields. CSV uses ChocoId,WingetId,Source.
  -MigrateChocoExclude Extra Chocolatey package IDs to skip during migration.
  -IgnoreTimeouts      Disable command-step timeout enforcement even when timeout parameters are supplied.
  -AllowReboot,-AllowRestart
                        Allow Windows Update to auto-reboot and WindowsFeatureUpdate to omit
                        its /NoReboot guard. Default behavior suppresses automatic reboot.
  -Reboot,-Restart,-R  Reboot the computer after Reparo finishes. Honors -Preview.
  -Shutdown            Shut down the computer after Reparo finishes. Honors -Preview.
                        Cannot be combined with -Reboot.
                        Save your work before locking. Explicit restart or shutdown can close
                        your apps after Windows error 1271 if yours is the only signed-in session.
  -SignOut             Request Windows sign-out for the invoking desktop user after
                        maintenance and reporting finish. Honors -Preview; never forces apps closed.
                        Requires the same desktop account; no SYSTEM, SSH, -Headless,
                        -Task, -Time, reboot or shutdown combinations.
  -Syslog <host[:port]> Persistently set and use a TCP syslog listener. Default port: 514.
                       Example: -Syslog 192.168.50.31:514
                       Use -Syslog off or -Syslog disable to clear the saved target.
   -Install,-I           Offline: install this executing Reparo.ps1 into ProgramData.
   -New                 Install/update the reviewed manifest-pinned release.
   -N,-n                Manual Windows app upgrade to the newest tested build. Use alone.
                         This is independent of -New. On Windows with the MSI, reparo2
                         is a compatibility alias for reparo. Use either with -v.
                         -Install, -New and -Latest service the standalone CLI only.
   -ReportDiagnostics   Submit a desktop health check without running maintenance.
   -Latest              Install/update directly from main; intentionally unpinned.
   -Force               Run present maintenance and developer toolchains, including WSL apt.
                         Excludes PowerShell 7 MSI and Windows feature updates.
                        Use -7 for the managed, signed PowerShell 7 ZIP update.
  -Kill                Stop running Reparo PowerShell processes and known updater front ends.
  -KillUpdaterNames    Additional process base names swept by -Kill after Reparo process trees stop.
                       Default: winget, choco, chocolatey, scoop, pip, pipx, npm, pnpm,
                       yarn, dotnet, rustup, cargo, conda, mamba, gem, composer.
  -Preview             Show what would run without executing update commands.
  -Tail, -Log          Follow the active log when used alone, or print this run's log tail at the end.
  -TailLines           Number of log lines to show when tailing. Default: 400.
  -Time,-At <when>     Windows only. Schedule a one-shot SYSTEM Reparo run, then exit.
                        Clock times: 11:45pm, 11pm, 23:00, 23:00:30. Delays: 30s,
                        30m, 5h, 2d (long forms and decimal delays such as 1.5h work).
                        Clock times use the next local occurrence. Cannot combine with
                        -Preview, -Status, -Tail, -Kill, -Sweep, or -DeleteStale.
  -Status              Show running state, pending reboot state, stale logs, and last completed run.
  -Sweep,-Clean,-Prune Rename stale _RUNNING logs to _STALE logs. Use with -Status or alone.
  -DeleteStale         With -Sweep, delete stale _RUNNING logs instead of renaming them.
  -Include <sections>  Run only selected sections, for example: -Include Winget Choco.
  -Debug               Emit extra trace logging into the Reparo log file.
  -Version,-V          Show the Reparo version.
  -Help,-H             Show this help.

Timeouts:
  Most command timeouts are disabled by default. WSL apt has a default timeout
  because unattended sudo/apt sessions can otherwise wait forever.
   -WingetTimeoutSeconds          Live Winget upgrade timeout. Default: 1800 seconds; use 0
                                  or -IgnoreTimeouts to disable it.
  -WingetDiscoveryTimeoutSeconds Optional discovery timeout used by -Winget.
  -WindowsUpdateTimeoutSeconds   Optional Windows Update timeout.
  -WslAptTimeoutSeconds          WSL apt timeout. Default: 1800 seconds.
  -SnapTimeoutSeconds            Snap refresh timeout. Default: 600 seconds. On timeout,
                                  Reparo aborts its Snap change before continuing.
  -InstallNuGetProvider         When true (default), bootstrap the NuGet provider before PSGallery installs.
  -AllowReboot                  Permit automatic reboot in Windows update and feature-update lanes.
  -Reboot,-Restart              Force a computer restart after Reparo finishes. Honors -Preview.
  -Shutdown                     Shut down the computer after Reparo finishes. Honors -Preview.
  -SignOut                      Windows-only sign-out of the invoking desktop user after maintenance.

Windows Update:
  Reparo will try to install PSWindowsUpdate from PSGallery if the module is missing
  and the session has the rights and network access to do so.
  -WindowsUpdate -Force selects only Windows updates. Forced Windows passes request
  public Windows Update directly on WSUS clients. Local policy still applies.

Install/update:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Reparo.ps1 -Install
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Reparo.ps1 -New

After install, new PowerShell sessions can usually run:
  reparo -Update
  reparo -Install

Common sections:
  Winget, Winget(msstore), 7Zip, Choco, PowerShell7, WindowsUpdate, WindowsFeatureUpdate,
  Scoop, Apt, Dnf, Pacman, Zypper, Flatpak, Snap, Fwupd, Pip, Pipx, Npm, Opencode, Pnpm, Yarn, DotNet, Rust, CargoBins, Conda, Gem, Composer,
  Wsl, WslApt, Steam (Windows desktop update queue; completion requires fresh manifest evidence).
  -Headless: detached one-shot SYSTEM maintenance through Task Scheduler (requires elevation).
  -SteamAppId <id[,id]>: restrict Steam requests to installed AppIDs.
  -SteamWaitSeconds <0-180>: bounded wait for manifest-confirmed Steam progress (default 15).

Logs:
  C:\ProgramData\Reparo\Logs
  Optional persistent TCP syslog forwarding with -Syslog <host[:port]>
"@

    Write-Host $helpText
    if ($script:ReparoIsWindows) {
        Write-Host ''
        Write-Host "Marauder's Map (optional Reparo.Map for enrolled Windows owners)"
        Write-Host '  mmap                            Open the private fleet dashboard in PowerShell'
        Write-Host '  mmap -Help                      Show examples without contacting devices'
        Write-Host '  mmap -Status                    Check builds, scan counts and queued reports'
        Write-Host '  mmap -Reboots                   List confirmed pending restarts'
        Write-Host '  mmap -Device Endor              Inspect the scan, activity and last full pass'
        Write-Host '  mmap -Blockers -Device Endor    Explain recent blockers and next checks'
        Write-Host '  mmap -Failures                  List failed and blocked runs with diagnostic IDs'
        Write-Host '  mmap -Trace <guid>              Find a diagnostic ID copied from a run'
        Write-Host '  mmap -Update Endor -WhatIf      Preview an update request'
        Write-Host '  mmap -CatchUp Endor -WhatIf     Preview Catch Up without Force or automatic restarts'
        Write-Host '  mmap -HoldPreview Endor -WhatIf or mmap -ResumePreview Endor -WhatIf'
        Write-Host '  mmap -Deploy Preview -Pilot Endor -WhatIf   Preview an automatic channel check.'
        Write-Host '  Keep -WhatIf to preview requests. Manual reparo -N is separate. See lumos mmap.'
        Write-Host ''
        Write-Host 'Desktop options'
        Write-Host '  -CatchUp [-Force] [-AllowReboot] [-MaxReboots 5]   Repeat Windows and app updates together (desktop)'
        Write-Host '  -CatchUpStatus | -CancelCatchUp           Check the job or stop at the next safe boundary'
        Write-Host '  -Gui                         Open the optional Windows desktop companion'
        Write-Host '  -Tray Enable|Disable|Status  Per-user tray control, disabled by default'
        Write-Host '  -StartWithWindows Enable|Disable|Status   Independent per-user sign-in setting'
        Write-Host '  -App winget:Mozilla.Firefox  Update exact IDs (comma separated, winget or msstore)'
        Write-Host '  -ThirdParty                  WinGet, Store, Chocolatey and Scoop only'
        Write-Host '  -App and -ThirdParty accept -Force without broadening the selection.'
    }
}

if ($Help) {
    Show-ReparoHelp
    return
}

if ($Version) {
    Write-ReparoVersionOutput
    return
}

if (-not $script:ReparoIsWindows) {
    $homeRoot = if (-not [string]::IsNullOrWhiteSpace($HOME)) { $HOME } else { [Environment]::GetFolderPath('UserProfile') }
    $stateRoot = if (-not [string]::IsNullOrWhiteSpace($env:XDG_STATE_HOME)) { $env:XDG_STATE_HOME } else { Join-Path $homeRoot '.local/state' }
    $dataRoot = if (-not [string]::IsNullOrWhiteSpace($env:XDG_DATA_HOME)) { $env:XDG_DATA_HOME } else { Join-Path $homeRoot '.local/share' }
    $configRoot = if (-not [string]::IsNullOrWhiteSpace($env:XDG_CONFIG_HOME)) { $env:XDG_CONFIG_HOME } else { Join-Path $homeRoot '.config' }

    if (-not $PSBoundParameters.ContainsKey('LogRoot')) {
        $LogRoot = Join-Path (Join-Path $stateRoot 'reparo') 'logs'
    }

    if (-not $PSBoundParameters.ContainsKey('InstallRoot')) {
        $InstallRoot = Join-Path $dataRoot 'reparo'
    }

    if (-not $PSBoundParameters.ContainsKey('VersionLockPath')) {
        $VersionLockPath = Join-Path (Join-Path $configRoot 'reparo') 'version-locks.json'
    }
}
elseif (-not $PSBoundParameters.ContainsKey('LogRoot')) {
    $currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
    $isPrivilegedLogWriter = $currentIdentity.User.Value -eq 'S-1-5-18' -or $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isPrivilegedLogWriter) {
        $localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if ([string]::IsNullOrWhiteSpace($localAppData)) { throw 'Local application-data path is unavailable for non-elevated Reparo logging.' }
        $LogRoot = Join-Path (Join-Path $localAppData 'Reparo') 'Logs'
    }
}

$linuxPackageSections = @(Get-ReparoLinuxPackageSections)
$linuxAppSections = @(
    'Flatpak'
    'Snap'
    'Fwupd'
)

$linuxForceSections = @($linuxPackageSections + $linuxAppSections + @(
    'Pip'
    'Pipx'
    'Npm'
    'Opencode'
    'Pnpm'
    'Yarn'
    'DotNet'
    'Rust'
    'CargoBins'
    'Conda'
    'Gem'
    'Composer'
))

$windowsForceSections = @(
    'WindowsUpdate'
    'Winget'
    'Winget(msstore)'
    'Choco'
    'Scoop'
    'Pip'
    'Pipx'
    'Npm'
    'Opencode'
    'Steam'
    'Pnpm'
    'Yarn'
    'DotNet'
    'Rust'
    'CargoBins'
    'Conda'
    'Gem'
    'Composer'
    'Wsl'
    'WslApt'
)

$updateSections = if ($script:ReparoIsWindows) {
    @(
        'WindowsUpdate'
        'Winget'
        'Winget(msstore)'
        'Choco'
        'PowerShell7'
        'Opencode'
    )
}
else {
    @($linuxPackageSections + $linuxAppSections + 'Npm', 'Opencode')
}

if ($WindowsFeatureUpdate) {
    $Include = @('WindowsFeatureUpdate')
}

if ($WingetHealth -and -not $script:ReparoIsWindows) {
    throw '-WG is supported on Windows only because it checks the Windows App Installer/winget runtime.'
}

if ($WingetHealth) {
    $WingetDiscover = $true
}

if ($Winget) {
    $Include = @(
        'Winget'
        'Winget(msstore)'
        'Winget(source list)'
        'Winget(list upgrades)'
    )
}
elseif ($WingetDiscover) {
    $Include = @(
        'Winget(source list)'
        'Winget(list upgrades)'
        'Winget(upgrade list)'
    )
}
if ($App) {
    $Include = @(
        if ($script:ReparoTargets -like 'winget:*') { 'Winget' }
        if ($script:ReparoTargets -like 'msstore:*') { 'Winget(msstore)' }
        if ($script:ReparoTargets -contains 'scoop:beszel-agent') { 'BeszelScoop' }
    )
}
elseif ($ThirdParty) {
    $Include = @('Winget','Winget(msstore)','Choco','Scoop')
}
elseif ($PowerShell7Only) {
    $Include = @('PowerShell7')
}
elseif ($SevenZip) {
    if (-not $script:ReparoIsWindows) {
        throw '-7Zip is supported on Windows only because it deploys the 7zip.7zip winget package.'
    }

    $Include = @('7Zip')
}
elseif ($script:ReparoIsWindows -and $WindowsUpdate -and $Force -and -not ($Update -or $Task -or $WindowsFeatureUpdate -or ($Include -contains 'WindowsFeatureUpdate'))) {
    # An explicit Windows-only request must never expand to app maintenance.
    $Include = @('WindowsUpdate')
}
elseif ($Force -and -not $Task -and -not ($WindowsFeatureUpdate -or ($Include -contains 'WindowsFeatureUpdate'))) {
    if ($script:ReparoIsWindows) {
        $WindowsUpdate = $true
        $WslApt = $true
    }
    else {
        $Include = $linuxForceSections
    }
    if ($script:ReparoIsWindows) {
        $Include = $windowsForceSections
    }
}
elseif ($Update) {
    if ($script:ReparoIsWindows) {
        $WindowsUpdate = $true
    }
    $Include = $updateSections
}
if (-not $script:ReparoIsWindows -and -not ($Update -or $Force -or $Include -or $Winget -or $WingetDiscover -or $WingetHealth -or $WindowsFeatureUpdate -or $MigrateChocoToWinget -or $FinalizeChocolateyRemoval -or $WindowsUpdate -or $WslApt -or $SevenZip)) {
    $Include = $linuxPackageSections
}

$script:ReparoLogBaseName = $null
$script:ReparoLogPath = $null
$script:ReparoActivity = $null
$script:ReparoDebug = ($script:ReparoDesktopPreview -and $env:REPARO_LOCAL_DEBUG_DISABLE -ne '1') -or $PSBoundParameters.ContainsKey('Debug') -or ($DebugPreference -ne 'SilentlyContinue' -and $DebugPreference -ne 'Ignore')
# Event IDs are scoped by LogName + Source. Reparo uses Application/Reparo with local ranges:
# 1000-1099 run lifecycle, 1100-1199 install/update, 1200-1299 command/section,
# 1300-1399 reboot handling, 1400-1499 kill operations, 1500-1599 bootstrap/repair.
$script:ReparoEventLogSource = 'Reparo'
$script:ReparoEventLogReady = $null
$script:ReparoPendingRebootDetected = $false
$script:ReparoRegistryOperationStartedAt = $null
$script:ReparoRegistryOperationClock = $null
$script:ReparoRegistryWasFreshInstall = $false
$script:ReparoRegistryUpdateSource = 'unknown'
$script:ReparoRegistrySourceCommit = $null
$script:ReparoRegistrySourceHash = $null
$script:ReparoRegistryFailureStage = 'unknown'
$script:ReparoRegistryRunClock = $null
$script:ReparoMaintenanceDiagnostics = $null
$script:ReparoMaintenanceBlocked = $false
$script:ReparoPackageChecks = @{}
$script:ReparoLogFinalized = $false
$script:ReparoSyslogEnabled = $false
$script:ReparoSyslogTarget = $Syslog
$script:ReparoSyslogHost = $null
$script:ReparoSyslogPort = 514
$script:ReparoSyslogClient = $null
$script:ReparoSyslogWriter = $null
$script:ReparoSyslogFailureReported = $false
$script:ReparoSettingsPath = Join-Path $InstallRoot 'reparo-settings.json'
$script:ReparoWingetHealthPath = Join-Path $InstallRoot 'winget-health.json'
$script:ReparoWingetHealthStatus = $null

function Get-ReparoWingetHealth {
    if (-not (Test-Path -LiteralPath $script:ReparoWingetHealthPath -PathType Leaf)) { return $null }

    try { return (Get-Content -LiteralPath $script:ReparoWingetHealthPath -Raw | ConvertFrom-Json -ErrorAction Stop) }
    catch {
        Write-ReparoLog ("[WARN] Unable to read Winget health state: {0}" -f $_.Exception.Message)
        return $null
    }
}

function Test-ReparoValidatedWingetOk {
    $health = Get-ReparoWingetHealth
    if (-not $health -or $health.Status -ne 'OK') { return $false }
    # Existing files predate provenance; their persisted OK is a validated result.
    return ($null -eq $health.PSObject.Properties['Validated'] -or [bool]$health.Validated)
}

function Set-ReparoWingetHealth {
    param(
        [ValidateSet('OK', 'USER', 'FAIL', 'OLD')][string]$Status,
        [string]$Detail
    )

    $script:ReparoWingetHealthStatus = $Status
    $record = [ordered]@{
        Status     = $Status
        CheckedAt  = (Get-Date).ToString('o')
        Computer   = $env:COMPUTERNAME
        Reparo     = $script:ReparoVersion
        Detail     = $Detail
        Context    = if (Test-ReparoSystemIdentity) { 'SYSTEM' } else { 'User' }
        Identity   = Get-ReparoIdentityName
        Validated  = ($Status -eq 'OK')
        Log        = $script:ReparoLogPath
    }
    try {
        $parent = Split-Path -Parent $script:ReparoWingetHealthPath
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
        $temp = "$script:ReparoWingetHealthPath.$PID.tmp"
        $record | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $temp -Encoding UTF8
        Move-Item -LiteralPath $temp -Destination $script:ReparoWingetHealthPath -Force
        Write-ReparoLog ("[WINGET-HEALTH] {0}: {1}" -f $Status, $Detail)
    }
    catch { Write-ReparoLog ("[WARN] Unable to persist Winget health: {0}" -f $_.Exception.Message) }

    $setter = Get-Command Ninja-Property-Set -ErrorAction SilentlyContinue
    if ($setter) {
        try {
            & $setter.Name -Name 'Reparo' -Value ("{0} | WG:{1}" -f $script:ReparoVersion, $Status)
            Write-ReparoLog ("[WINGET-HEALTH] Ninja Reparo field updated to WG:{0}." -f $Status)
        }
        catch { Write-ReparoLog ("[WARN] Unable to update Ninja Reparo field: {0}" -f $_.Exception.Message) }
    }
}

function Update-ReparoNinjaField {
    param([string]$Version = $script:ReparoVersion)

    $status = 'UNKNOWN'
    $health = Get-ReparoWingetHealth
    if ($health) {
        if ($health.Status -in @('OK', 'USER', 'FAIL', 'OLD')) { $status = $health.Status }
        Write-ReparoLog ("[NINJA] Publishing persisted WG:{0} without a health refresh." -f $status)
    }
    elseif (Test-ReparoWingetUnsupportedWindows) {
        $status = 'OLD'
        Write-ReparoLog '[WINGET-HEALTH] Reporting OLD because this Windows build does not support current WinGet/App Installer.'
    }
    $value = "{0} | WG:{1}" -f $Version, $status
    $setter = Get-Command Ninja-Property-Set -ErrorAction SilentlyContinue
    if (-not $setter) {
        Write-Info "Ninja-Property-Set is unavailable; would publish: $value"
        return $false
    }
    & $setter.Name -Name 'Reparo' -Value $value
    Write-Done "Ninja Reparo field updated: $value"
    Write-ReparoLog "[NINJA] Reparo field updated: $value"
    return $true
}

function Test-ReparoNinjaContext {
    return [bool](Get-Command Ninja-Property-Set -ErrorAction SilentlyContinue)
}

function Write-ReparoNinjaActivityLine {
    param([AllowEmptyString()][string]$Message)

    Write-Host $Message
    if (-not [string]::IsNullOrWhiteSpace($Message)) {
        Write-ReparoLog ("[NINJA-ACTIVITY] {0}" -f $Message)
    }
}

function Get-ReparoInstalledVersion {
    param([Parameter(Mandatory)][string]$TargetRoot)

    $installedScriptPath = Join-Path $TargetRoot 'Reparo.ps1'
    if (-not (Test-Path -LiteralPath $installedScriptPath -PathType Leaf)) { return $null }

    try {
        $versionOutput = & $installedScriptPath -Version *>&1 | Out-String
        if ($LASTEXITCODE -notin @(0, $null) -or $versionOutput -notmatch '(?m)^Reparo (?<Version>\d+\.\d+\.\d+\.\d+)\r?$') {
            throw "Installed Reparo.ps1 did not return a valid version: $versionOutput"
        }

        return $matches.Version.Trim()
    }
    catch {
        Write-ReparoLog "[NINJA-WARN] Unable to read installed Reparo version: $($_.Exception.Message)"
        return $null
    }
}

function Write-ReparoNinjaSelfUpdateActivity {
    param(
        [ValidateSet('COMPLETE', 'FAILED', 'PREVIEW')][string]$Status,
        [string]$PreviousVersion,
        [string]$InstalledVersion,
        [string]$Reason
    )

    if (-not (Test-ReparoNinjaContext)) { return }
    if ([string]::IsNullOrWhiteSpace($PreviousVersion)) { $PreviousVersion = 'Not installed or unreadable' }
    if ([string]::IsNullOrWhiteSpace($InstalledVersion)) { $InstalledVersion = 'Not installed or unreadable' }

    Write-ReparoNinjaActivityLine ''
    Write-ReparoNinjaActivityLine 'REPARO SELF-UPDATE ACTIVITY'
    Write-ReparoNinjaActivityLine ("Status: {0}" -f $Status)
    Write-ReparoNinjaActivityLine ("Previous version: {0}" -f $PreviousVersion)
    Write-ReparoNinjaActivityLine ("Installed version: {0}" -f $InstalledVersion)
    Write-ReparoNinjaActivityLine 'Source: reviewed pinned release'
    if (-not [string]::IsNullOrWhiteSpace($Reason)) {
        Write-ReparoNinjaActivityLine ("Reason: {0}" -f (($Reason -replace '\s+', ' ').Trim()))
    }
    Write-ReparoNinjaActivityLine ("Log: {0}" -f $script:ReparoLogPath)
}

function Test-ReparoSystemIdentity {
    try {
        return ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq 'S-1-5-18')
    }
    catch {
        return $false
    }
}

function Test-ReparoWingetUnsupportedWindows {
    if (-not $script:ReparoIsWindows) { return $false }

    try {
        $currentVersion = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $build = [int]$currentVersion.CurrentBuildNumber
        return ($build -lt 10000)
    }
    catch {
        Write-ReparoLog ("[WARN] Unable to determine Windows build for WinGet support: {0}" -f $_.Exception.Message)
        return $false
    }
}

function Publish-ReparoInstalledNinjaVersion {
    param([Parameter(Mandatory)][string]$TargetRoot)

    if (-not (Test-ReparoNinjaContext)) { return $false }

    try {
        $installedVersion = Get-ReparoInstalledVersion -TargetRoot $TargetRoot
        if ([string]::IsNullOrWhiteSpace($installedVersion)) { throw 'Installed Reparo version is unavailable.' }
        return Update-ReparoNinjaField -Version $installedVersion
    }
    catch {
        Write-Warning "Unable to publish the installed Reparo version to Ninja: $($_.Exception.Message)"
        Write-ReparoLog "[NINJA-WARN] Unable to publish installed Reparo version: $($_.Exception.Message)"
        return $false
    }
}
$script:ReparoSyslogConfiguredThisRun = $false

function Write-ReparoDebug {
    param([string]$Message)

    if ($script:ReparoDebug -and -not [string]::IsNullOrWhiteSpace($Message)) {
        Write-ReparoLog ("[DEBUG] {0}" -f $Message)
    }
}

function Test-ReparoConsoleColor {
    if ($null -ne [Environment]::GetEnvironmentVariable('NO_COLOR') -or $env:TERM -eq 'dumb') { return $false }
    try { return -not [Console]::IsOutputRedirected } catch { return $false }
}

function Write-ReparoConsole {
    param([string]$Message, [ConsoleColor]$Color = 'Gray', [switch]$NoNewline)
    if (Test-ReparoConsoleColor) { Write-Host $Message -ForegroundColor $Color -NoNewline:$NoNewline }
    else { Write-Host $Message -NoNewline:$NoNewline }
}

function Write-ReparoHeading {
    param([string]$Title, [ConsoleColor]$Color = 'Magenta')
    Write-ReparoConsole "+--[ $Title ]" $Color
}

function Write-Info($Message) { Write-ReparoConsole "  [INFO]  $Message" Cyan }
function Write-Step($Message) { Write-ReparoHeading $Message Cyan }
function Write-Skip($Message) { Write-ReparoConsole "  [SKIP]  $Message" DarkYellow }
function Write-Done($Message) { Write-ReparoConsole "  [DONE]  $Message" Green }
function Write-Fail($Message) { Write-ReparoConsole "  [FAIL]  $Message" Red }

function ConvertTo-ReparoPowerShellLiteral {
    param([AllowNull()][string]$Value)

    if ($null -eq $Value) {
        return '$null'
    }

    return ("'{0}'" -f ($Value -replace "'", "''"))
}

function ConvertTo-ReparoSafeFileName {
    param([string]$Value)

    $safe = ([string]$Value) -replace '[^A-Za-z0-9_.-]+', '_'
    $safe = $safe.Trim('_')
    if ([string]::IsNullOrWhiteSpace($safe)) {
        return 'command'
    }

    return $safe
}

function Get-ReparoChildProcessIds {
    param([Parameter(Mandatory)][int]$ParentProcessId)

    $children = @(
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
            Where-Object { [int]$_.ParentProcessId -eq $ParentProcessId }
    )

    foreach ($child in $children) {
        Get-ReparoChildProcessIds -ParentProcessId ([int]$child.ProcessId)
        [int]$child.ProcessId
    }
}

function Stop-ReparoProcessTree {
    param([Parameter(Mandatory)][int]$ProcessId)

    $processIds = @(
        Get-ReparoChildProcessIds -ParentProcessId $ProcessId
        $ProcessId
    ) | Select-Object -Unique

    foreach ($processId in $processIds) {
        try {
            Stop-Process -Id ([int]$processId) -Force -ErrorAction Stop
        }
        catch {
            Write-ReparoDebug ("Process-tree stop warning for PID {0}: {1}" -f $processId, $_.Exception.Message)
        }
    }
}

function Get-ReparoProtectedProcessIds {
    param([int]$ProcessId = $PID)

    $ids = New-Object System.Collections.Generic.List[int]
    [void]$ids.Add([int]$ProcessId)

    $ancestor = Get-CimInstance Win32_Process -Filter "ProcessId = $ProcessId" -ErrorAction SilentlyContinue
    while ($ancestor -and $ancestor.ParentProcessId) {
        $ancestorId = [int]$ancestor.ParentProcessId
        if ($ids.Contains($ancestorId)) {
            break
        }

        [void]$ids.Add($ancestorId)
        $ancestor = Get-CimInstance Win32_Process -Filter "ProcessId = $ancestorId" -ErrorAction SilentlyContinue
    }

    $ids.ToArray()
}

function ConvertTo-ReparoProcessBaseName {
    param([AllowNull()][string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $null
    }

    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($Name.Trim())
    if ([string]::IsNullOrWhiteSpace($baseName)) {
        return $null
    }

    $baseName.ToLowerInvariant()
}

function Get-ReparoDefaultKillUpdaterNames {
    @(
        'winget',
        'choco',
        'chocolatey',
        'scoop',
        'pip',
        'pipx',
        'npm',
        'pnpm',
        'yarn',
        'dotnet',
        'rustup',
        'cargo',
        'conda',
        'mamba',
        'gem',
        'composer'
    )
}

function Invoke-ReparoKillUpdaterProcesses {
    [CmdletBinding()]
    param([string[]]$ProcessNames = $KillUpdaterNames)

    $allProcessNames = @(Get-ReparoDefaultKillUpdaterNames) + @($ProcessNames)
    $targetNames = @(
        foreach ($name in $allProcessNames) {
            $baseName = ConvertTo-ReparoProcessBaseName -Name $name
            if ($baseName) { $baseName }
        }
    ) | Sort-Object -Unique

    if (-not $targetNames -or $targetNames.Count -eq 0) {
        Write-Warning 'No updater process names were provided for the -Kill sweep.'
        return
    }

    Write-Info ("Sweeping updater processes: {0}" -f ($targetNames -join ', '))
    $protectedPids = @(Get-ReparoProtectedProcessIds -ProcessId $PID)

    $processes = @(
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
            Where-Object {
                -not ($protectedPids -contains [int]$_.ProcessId) -and
                $targetNames -contains (ConvertTo-ReparoProcessBaseName -Name $_.Name)
            }
    )

    if (-not $processes -or $processes.Count -eq 0) {
        Write-Info 'No updater processes found.'
        return
    }

    $results = foreach ($process in $processes) {
        $status = 'Forced'
        $errorText = $null

        try {
            Stop-ReparoProcessTree -ProcessId ([int]$process.ProcessId)
            $waitUntil = [DateTime]::UtcNow.AddSeconds(3)
            do {
                Start-Sleep -Milliseconds 100
                $stillRunning = Get-Process -Id ([int]$process.ProcessId) -ErrorAction SilentlyContinue
            } while ($stillRunning -and [DateTime]::UtcNow -lt $waitUntil)

            if ($stillRunning) {
                $status = 'Still running'
            }
        }
        catch {
            $status = 'Failed'
            $errorText = $_.Exception.Message
        }

        [pscustomobject]@{
            PID       = [int]$process.ProcessId
            Name      = $process.Name
            ParentPID = [int]$process.ParentProcessId
            Status    = $status
            Error     = $errorText
        }
    }

    $results | Format-Table -AutoSize
    Write-ReparoEventLog -EventId 1401 -EntryType Warning -Message @"
Reparo updater process kill sweep completed.

Computer: $env:COMPUTERNAME
PID: $PID
Targets: $($targetNames -join ', ')
Results:
$(($results | Format-Table -AutoSize | Out-String).Trim())
Log: $script:ReparoLogPath
"@
}

function Invoke-ReparoKill {
    [CmdletBinding()]
    param()

    $excludedPids = @(Get-ReparoProtectedProcessIds -ProcessId $PID)

    $processes = @(
        Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                -not ($excludedPids -contains [int]$_.ProcessId) -and
                $_.CommandLine -and
                $_.CommandLine -notmatch '(?i)(^|\s)-Command(\s|$)' -and
                $_.CommandLine -match '(?i)(^|\s)-File\s+["'']?[^"'']*Reparo\.ps1(["''\s]|$)' -and
                $_.CommandLine -notmatch '(?i)(^|\s)-Kill(\s|$)'
            }
    )

    if (-not $processes -or $processes.Count -eq 0) {
        Write-Info 'No running Reparo PowerShell processes found.'
    }
    else {
        $results = foreach ($process in $processes) {
            $status = 'Stopped'
            $errorText = $null

            try {
                $liveProcess = Get-Process -Id ([int]$process.ProcessId) -ErrorAction Stop
                $closedGracefully = $false

                if ($liveProcess.MainWindowHandle -ne 0) {
                    $closedGracefully = $liveProcess.CloseMainWindow()
                    if ($closedGracefully) {
                        $liveProcess.WaitForExit(5000)
                    }
                }

                $stillRunning = Get-Process -Id ([int]$process.ProcessId) -ErrorAction SilentlyContinue
                if ($stillRunning) {
                    Stop-ReparoProcessTree -ProcessId ([int]$process.ProcessId)
                    $status = if ($closedGracefully) { 'Forced after graceful timeout' } else { 'Forced' }
                }
                elseif ($closedGracefully) {
                    $status = 'Gracefully stopped'
                }
            }
            catch {
                $status = 'Failed'
                $errorText = $_.Exception.Message
            }

            [pscustomobject]@{
                PID    = [int]$process.ProcessId
                Name   = $process.Name
                Status = $status
                Error  = $errorText
            }
        }

        $results | Format-Table -AutoSize
        Write-ReparoEventLog -EventId 1400 -EntryType Warning -Message @"
Reparo process kill completed.

Computer: $env:COMPUTERNAME
PID: $PID
Results:
$(($results | Format-Table -AutoSize | Out-String).Trim())
Log: $script:ReparoLogPath
"@
    }

    Invoke-ReparoKillUpdaterProcesses -ProcessNames $KillUpdaterNames
    if ($Msi) { Invoke-ReparoMsiCleanup }
}

function Invoke-ReparoMsiCleanup {
    if (-not $script:ReparoIsWindows) { throw '-Msi is supported on Windows only.' }
    $cutoff = (Get-Date).AddMinutes(-$StaleMsiMinutes)
    $ownMsiPids = @(Get-CimInstance Win32_Process -Filter "Name='msiexec.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ParentProcessId -eq $PID } | Select-Object -ExpandProperty ProcessId)
    $inventory = @(Get-CimInstance Win32_Process -Filter "Name='msiexec.exe'" -ErrorAction SilentlyContinue | ForEach-Object {
        $line = [string]$_.CommandLine; $created = $_.CreationDate
        $service = $line -match '(?i)msiexec\.exe\s+/V\s*$'; $embedded = $line -match '(?i)\s-Embedding(?:\s|$)'; $direct = $line -match '(?i)\s/(i|x|package|update|uninstall)(?:\s|$|"|'' )|\s/f[a-z]*\s'
        [pscustomobject]@{ ProcessId=[int]$_.ProcessId; ParentId=[int]$_.ParentProcessId; Created=$created; CommandLine=$line; IsServiceHost=$service; IsWorker=($embedded -or $direct); Eligible=(($created -and $created -lt $cutoff) -or ($Aggressive -and -not $created)); Protected=($ownMsiPids -contains [int]$_.ProcessId) }
    })
    $targets = @($inventory | Where-Object { $_.Eligible -and $_.IsWorker -and -not $_.Protected })
    $targets += @($inventory | Where-Object { $_.Eligible -and $_.IsServiceHost -and -not $_.Protected -and ($targets.ParentId -contains $_.ProcessId) })
    $targets = @($targets | Sort-Object ProcessId -Unique)
    Write-ReparoLog ("[MSI] Threshold={0}m Aggressive={1} Inventory={2} Targets={3}" -f $StaleMsiMinutes, $Aggressive, $inventory.Count, $targets.Count)
    $inventory | Format-Table ProcessId,ParentId,Created,IsServiceHost,IsWorker,Eligible,Protected -AutoSize
    if ($Preview) { Write-Skip ("MSI cleanup preview: {0} eligible stale process(es)." -f $targets.Count); return }
    foreach ($target in @($targets | Where-Object { -not $_.IsServiceHost }) + @($targets | Where-Object IsServiceHost)) {
        try { Stop-Process -Id $target.ProcessId -Force -ErrorAction Stop; Write-Done "Stopped stale MSI PID $($target.ProcessId)"; Write-ReparoLog "[MSI] Stopped PID $($target.ProcessId)" }
        catch { Write-Warning "Unable to stop stale MSI PID $($target.ProcessId): $($_.Exception.Message)"; Write-ReparoLog "[MSI-WARN] PID $($target.ProcessId): $($_.Exception.Message)" }
    }
}

function Test-ReparoScriptParse {
    param([Parameter(Mandatory)][string]$Path)

    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)

    if ($errors -and $errors.Count -gt 0) {
        $message = ($errors | ForEach-Object { $_.Message }) -join '; '
        throw "Reparo.ps1 failed PowerShell parse validation: $message"
    }
}

function Test-ReparoInstalledRuntime {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ExpectedHash,
        [string]$ExpectedVersion
    )

    Test-ReparoScriptParse -Path $Path
    $installedHash = Get-ReparoFileHash -Path $Path
    if ($installedHash -ne $ExpectedHash) {
        throw "Installed Reparo.ps1 hash mismatch. Expected $ExpectedHash, got $installedHash."
    }

    $versionOutput = & $Path -Version *>&1 | Out-String
    if ($LASTEXITCODE -notin @(0, $null) -or $versionOutput -notmatch '(?m)^Reparo (?<Version>\d+\.\d+\.\d+\.\d+)\r?$') {
        throw "Installed Reparo.ps1 failed version self-test: $versionOutput"
    }
    $installedVersion = $Matches.Version
    if ($ExpectedVersion -and $installedVersion -ne $ExpectedVersion) {
        throw "Installed Reparo.ps1 version does not match the reviewed release $ExpectedVersion."
    }
    return $installedVersion
}

function Protect-ReparoWindowsInstallRoot {
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$WhatIfOnly
    )

    if (-not $script:ReparoIsWindows) { return }

    $fullPath = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $programData = [IO.Path]::GetFullPath($env:ProgramData).TrimEnd('\')
    if (-not $fullPath.StartsWith($programData + '\', [StringComparison]::OrdinalIgnoreCase)) {
        return
    }

    $cursor = $fullPath
    while ($cursor -and $cursor.StartsWith($programData, [StringComparison]::OrdinalIgnoreCase)) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Refusing privileged installation through a reparse point: $cursor"
            }
            if (-not $item.PSIsContainer) {
                throw "Reparo install root component is not a directory: $cursor"
            }
        }
        if ([string]::Equals($cursor, $programData, [StringComparison]::OrdinalIgnoreCase)) { break }
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }

    if ($WhatIfOnly) { return }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if ($identity.User.Value -ne 'S-1-5-18' -and -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Installing Reparo under ProgramData requires Administrator or SYSTEM so the runtime ACL can be secured.'
    }

    New-Item -ItemType Directory -Force -Path $fullPath | Out-Null
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $administrators = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $system = New-Object Security.Principal.SecurityIdentifier('S-1-5-18')
    $users = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-545')
    $inheritance = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $propagation = [Security.AccessControl.PropagationFlags]::None
    foreach ($sid in @($system, $administrators)) {
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid, [Security.AccessControl.FileSystemRights]::FullControl, $inheritance, $propagation, [Security.AccessControl.AccessControlType]::Allow)))
    }
    $readRights = [Security.AccessControl.FileSystemRights]'ReadAndExecute,Synchronize'
    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($users, $readRights, $inheritance, $propagation, [Security.AccessControl.AccessControlType]::Allow)))
    $acl.SetOwner($administrators)
    Set-Acl -LiteralPath $fullPath -AclObject $acl -ErrorAction Stop

    foreach ($securedChild in @(
        (Join-Path $fullPath 'Reparo.ps1'),
        (Join-Path $fullPath 'reparo-settings.json'),
        (Join-Path $fullPath 'winget-health.json'),
        (Join-Path $fullPath 'version-locks.json'),
        (Join-Path $fullPath 'bin'),
        (Join-Path $fullPath 'Logs'),
        (Join-Path $fullPath 'Backups')
    )) {
        if (-not (Test-Path -LiteralPath $securedChild)) { continue }
        Assert-ReparoWindowsPathHasNoReparsePoint -Path $securedChild
        $childAcl = Get-Acl -LiteralPath $securedChild -ErrorAction Stop
        foreach ($explicitRule in @($childAcl.Access | Where-Object { -not $_.IsInherited })) {
            [void]$childAcl.RemoveAccessRuleSpecific($explicitRule)
        }
        $childAcl.SetAccessRuleProtection($false, $false)
        $childAcl.SetOwner($administrators)
        Set-Acl -LiteralPath $securedChild -AclObject $childAcl -ErrorAction Stop
    }

    $verified = Get-Acl -LiteralPath $fullPath -ErrorAction Stop
    if (-not $verified.AreAccessRulesProtected) {
        throw "Reparo install root ACL inheritance is still enabled: $fullPath"
    }
    $writeMask = [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    foreach ($rule in @($verified.Access | Where-Object {
        $_.AccessControlType -eq 'Allow' -and
        $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -in @('S-1-1-0','S-1-5-11','S-1-5-32-545') -and
        ($_.FileSystemRights -band $writeMask)
    })) {
        throw "Reparo install root remains writable by a broad principal: $($rule.IdentityReference)"
    }
}

if ($script:ReparoIsWindows -and ($Install -or $New -or $Latest -or $Ninja)) {
    Protect-ReparoWindowsInstallRoot -Path $InstallRoot -WhatIfOnly:$Preview
}
Assert-ReparoWindowsPathHasNoReparsePoint -Path $LogRoot
if (-not (Test-Path -LiteralPath $LogRoot)) {
    New-Item -ItemType Directory -Force -Path $LogRoot | Out-Null
}
$script:ReparoLogBaseName = "reparo_{0}_{1}_{2}" -f $script:ReparoHostName, $PID, (Get-Date -Format 'yyyy-MM-dd_HHmmss')
$script:ReparoLogPath = Join-Path $LogRoot ($script:ReparoLogBaseName + '_RUNNING.log')

function Get-ReparoFileHash {
    param([Parameter(Mandatory)][string]$Path)

    if (Get-Command Get-FileHash -ErrorAction SilentlyContinue) {
        return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    }

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        try {
            $bytes = $sha256.ComputeHash($stream)
            return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '').ToUpperInvariant()
        }
        finally {
            $sha256.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Install-ReparoCommandShim {
    param(
        [Parameter(Mandatory)][string]$TargetRoot,
        [switch]$WhatIfOnly
    )

    # A weekly -New refresh may update the standalone payload. It must
    # never recreate the 1.x command or prepend another directory to PATH.
    if ($script:ReparoIsWindows -and $script:ReparoDesktopPreview -and
        [IO.Path]::GetFullPath($TargetRoot).TrimEnd('\') -eq (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo') -and
        $PSScriptRoot -eq (Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo') -and
        [IO.File]::Exists((Join-Path $PSScriptRoot 'bin\reparo.cmd')) -and [IO.File]::Exists((Join-Path $PSScriptRoot 'bin\reparo2.cmd'))) {
        Write-Info 'The installed app owns both Reparo commands. Preserving the stable runtime separately.'
        return
    }

    $scriptPath = Join-Path $TargetRoot 'Reparo.ps1'

    if (-not $script:ReparoIsWindows) {
        $homeRoot = if (-not [string]::IsNullOrWhiteSpace($HOME)) { $HOME } else { [Environment]::GetFolderPath('UserProfile') }
        $binRoot = if (-not [string]::IsNullOrWhiteSpace($env:REPARO_BIN_ROOT)) { $env:REPARO_BIN_ROOT } else { Join-Path (Join-Path $homeRoot '.local') 'bin' }
        $shimPath = Join-Path $binRoot 'reparo'
        $shimContent = @"
#!/usr/bin/env sh
exec pwsh -NoProfile -File "$scriptPath" "`$@"
"@

        if ($WhatIfOnly) {
            Write-Info "Would create command shim: $shimPath"
        }
        else {
            New-Item -ItemType Directory -Force -Path $binRoot | Out-Null
            Set-Content -LiteralPath $shimPath -Value $shimContent -Encoding UTF8
            if (Get-Command chmod -CommandType Application -ErrorAction SilentlyContinue) {
                & chmod +x $shimPath 2>$null
            }
            Write-Info "Command shim installed: $shimPath"
        }

        $pathSeparator = [System.IO.Path]::PathSeparator
        $processPath = [Environment]::GetEnvironmentVariable('PATH', 'Process')
        if ([string]::IsNullOrWhiteSpace($processPath)) { $processPath = [Environment]::GetEnvironmentVariable('Path', 'Process') }
        $processParts = @($processPath -split [regex]::Escape([string]$pathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($processParts -notcontains $binRoot) {
            Write-Skip "PATH does not include $binRoot. Add it to your shell profile to run 'reparo' directly."
        }

        return
    }

    $binRoot = Join-Path $TargetRoot 'bin'
    $shimPath = Join-Path $binRoot 'reparo.cmd'
    $shimContent = @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$scriptPath" %*
exit /b %ERRORLEVEL%
"@

    if ($WhatIfOnly) {
        Write-Info "Would create command shim: $shimPath"
    }
    else {
        New-Item -ItemType Directory -Force -Path $binRoot | Out-Null
        Assert-ReparoWindowsPathHasNoReparsePoint -Path $shimPath
        if (Test-Path -LiteralPath $shimPath) { Remove-Item -LiteralPath $shimPath -Force -ErrorAction Stop }
        Set-Content -LiteralPath $shimPath -Value $shimContent -Encoding ASCII
        Write-Info "Command shim installed: $shimPath"
    }

    # Offline staging can validate the real shim in an isolated root without
    # registering a temporary directory in the user's or machine's PATH.
    if ($env:REPARO_NO_PATH -eq '1') {
        Write-Info "Kept PATH unchanged (REPARO_NO_PATH=1). Command: $shimPath"
        return
    }
    $pathSeparator = [System.IO.Path]::PathSeparator
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $machineParts = @($machinePath -split [regex]::Escape([string]$pathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $machineHasShim = $machineParts -contains $binRoot

    if ($machineHasShim) {
        Write-Info "Machine PATH already includes: $binRoot"
    }
    elseif ($WhatIfOnly) {
        Write-Info "Would add to machine PATH: $binRoot"
    }
    else {
        try {
            $newMachinePath = (@($machineParts) + $binRoot) -join $pathSeparator
            [Environment]::SetEnvironmentVariable('Path', $newMachinePath, 'Machine')
            Write-Info "Added to machine PATH: $binRoot"
        }
        catch {
            Write-Skip "Unable to update machine PATH: $($_.Exception.Message)"
            try {
                $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
                $userParts = @($userPath -split [regex]::Escape([string]$pathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                if ($userParts -notcontains $binRoot) {
                    $newUserPath = (@($userParts) + $binRoot) -join $pathSeparator
                    [Environment]::SetEnvironmentVariable('Path', $newUserPath, 'User')
                    Write-Info "Added to user PATH instead: $binRoot"
                }
            }
            catch {
                Write-Skip "Unable to update user PATH: $($_.Exception.Message)"
            }
        }
    }

    $processParts = @($env:Path -split [regex]::Escape([string]$pathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($processParts -notcontains $binRoot) {
        $env:Path = (@($processParts) + $binRoot) -join $pathSeparator
    }
}

function Install-ReparoSelfUpdateTask {
    param(
        [Parameter(Mandatory)][string]$TargetRoot,
        [switch]$WhatIfOnly
    )

    if (-not $script:ReparoIsWindows) { return }

    # Stable clients use this historical ID to find the weekly task. Never create a second one.
    $taskName = 'Reparo-SelfUpdate-Tuesday-1000'
    $installedScriptPath = Join-Path $TargetRoot 'Reparo.ps1'
    $scheduledTaskCommandNames = @('New-ScheduledTaskAction', 'New-ScheduledTaskTrigger', 'New-ScheduledTaskPrincipal', 'New-ScheduledTaskSettingsSet', 'Register-ScheduledTask')
    $missingScheduledTaskCommands = @($scheduledTaskCommandNames | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) })
    $useScheduledTaskCmdlets = $missingScheduledTaskCommands.Count -eq 0
    $schtasksPath = Join-Path $env:SystemRoot 'System32\schtasks.exe'
    if (-not (Test-Path -LiteralPath $schtasksPath -PathType Leaf)) {
        $schtasksCommand = Get-Command schtasks.exe -CommandType Application -ErrorAction SilentlyContinue
        $schtasksPath = if ($schtasksCommand) { $schtasksCommand.Source } else { $null }
    }

    if (-not $useScheduledTaskCmdlets -and [string]::IsNullOrWhiteSpace($schtasksPath)) {
        throw "Unable to create Reparo self-update task; ScheduledTasks cmdlets are unavailable ($($missingScheduledTaskCommands -join ', ')) and schtasks.exe was not found."
    }

    if ($WhatIfOnly) {
        $backend = if ($useScheduledTaskCmdlets) { 'ScheduledTasks cmdlets' } else { 'schtasks.exe fallback' }
        Write-Info "Would create/update self-update task '$taskName' for every Friday at 11:00 AM using ${backend}: Reparo -New"
        return
    }

    $powershellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $powershellPath)) { throw "Unable to locate Windows PowerShell for Reparo self-update task: $powershellPath" }

    if ($useScheduledTaskCmdlets) {
        $scriptPathLiteral = ConvertTo-ReparoPowerShellLiteral -Value $installedScriptPath
        $workerScript = "`$ErrorActionPreference = 'Continue'; & $scriptPathLiteral -New; if (`$null -ne `$LASTEXITCODE) { exit [int]`$LASTEXITCODE }"
        $encodedWorker = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($workerScript))
        $action = New-ScheduledTaskAction -Execute $powershellPath -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {0}' -f $encodedWorker)
        $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Friday -At '11:00AM'
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Updates Reparo from its reviewed pinned release every Friday at 11:00 AM.' -Force -ErrorAction Stop | Out-Null
        $backend = 'ScheduledTasks cmdlets'
    }
    else {
        $taskCommand = '"{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -New' -f $powershellPath, $installedScriptPath
        $schtasksOutput = @(& $schtasksPath /Create /TN $taskName /TR $taskCommand /SC WEEKLY /D FRI /ST 11:00 /RU SYSTEM /RL HIGHEST /F 2>&1)
        $schtasksExitCode = $LASTEXITCODE
        if ($schtasksExitCode -ne 0) {
            throw "Unable to create Reparo self-update task with schtasks.exe (exit $schtasksExitCode): $($schtasksOutput -join ' ')"
        }
        $backend = 'schtasks.exe fallback'
    }

    Write-Done "Created/updated self-update task '$taskName' (Friday 11:00 AM) using $backend."
    Write-Info 'It runs as SYSTEM with highest privileges: Reparo -New'
    Write-ReparoLog ("[TASK] Task={0}; Frequency=Weekly; Day=Friday; Time=11:00; Arguments=-New; Backend={1}" -f $taskName, $backend)
}

function Copy-ReparoFileWithRetry {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [ValidateRange(1, 60)][int]$Attempts = 12,
        [ValidateRange(0, 10000)][int]$DelayMilliseconds = 500
    )

    $lastError = $null
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            if (Test-Path -LiteralPath $Destination -PathType Leaf) {
                $destinationItem = Get-Item -LiteralPath $Destination -Force -ErrorAction Stop
                if ($destinationItem.IsReadOnly) { $destinationItem.IsReadOnly = $false }
                # Unlink the directory entry before replacement. Copying over an
                # existing hard link could otherwise modify a different file.
                Remove-Item -LiteralPath $Destination -Force -ErrorAction Stop
            }
            Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
            return
        }
        catch {
            $lastError = $_.Exception
            if ($attempt -ge $Attempts) { break }
            Write-ReparoLog ("[DEPLOY-WAIT] File replacement attempt {0}/{1} failed for {2}: {3}" -f $attempt, $Attempts, $Destination, $lastError.Message)
            Start-Sleep -Milliseconds $DelayMilliseconds
        }
    }

    throw "Unable to replace '$Destination' after $Attempts attempts: $($lastError.Message)"
}

function Assert-ReparoRegistryPrivatePath {
    param([string]$Path, [string[]]$AllowedSids, [switch]$Directory)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $item.PSIsContainer -ne [bool]$Directory) { throw 'Unsafe registry state path.' }
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    if (-not $acl.AreAccessRulesProtected -and $Directory) { throw 'Registry state directory inherits access.' }
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $AllowedSids) { throw 'Unsafe registry state owner.' }
    $rules = @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
    if ($rules.Count -ne $AllowedSids.Count) { throw 'Unsafe registry state access.' }
    foreach ($sid in $AllowedSids) {
        $matching = @($rules | Where-Object { $_.IdentityReference.Value -eq $sid })
        if ($matching.Count -ne 1 -or $matching[0].AccessControlType -ne 'Allow' -or $matching[0].FileSystemRights -ne 'FullControl') { throw 'Unsafe registry state access.' }
    }
}

function Initialize-ReparoRegistryDirectory {
    param([string]$Root, [string[]]$AllowedSids, [string]$PolicyRoot)
    # Never follow links in any existing ancestor, including an operator-chosen
    # install directory. Do not silently repair an existing unsafe state tree.
    $cursor = [IO.Path]::GetFullPath($Root)
    while ($cursor) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
            if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe registry ancestor.' }
        }
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }
    $boundary = [IO.Path]::GetFullPath($PolicyRoot).TrimEnd('\')
    if (-not [IO.Path]::GetFullPath($Root).StartsWith($boundary + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Registry state escaped its storage root.' }
    $cursor = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Root))
    $trusted = @($AllowedSids) + @('S-1-5-18','S-1-5-32-544')
    $writeMask = [Security.AccessControl.FileSystemRights]'WriteData,AppendData,WriteAttributes,WriteExtendedAttributes,DeleteSubdirectoriesAndFiles,Delete,ChangePermissions,TakeOwnership'
    while ($cursor -and -not [string]::Equals($cursor, $boundary, [StringComparison]::OrdinalIgnoreCase)) {
        if (Test-Path -LiteralPath $cursor) {
            $parentAcl = Get-Acl -LiteralPath $cursor -ErrorAction Stop
            if ($parentAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) { throw 'Unsafe registry ancestor owner.' }
            foreach ($rule in $parentAcl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
                if ($rule.AccessControlType -eq 'Allow' -and ($rule.FileSystemRights -band $writeMask) -and $rule.IdentityReference.Value -notin ($trusted + @('S-1-3-0'))) { throw 'Registry ancestor permits untrusted writes.' }
            }
        }
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }
    if (-not (Test-Path -LiteralPath $Root)) {
        # The directory contains no identity until its private ACL is verified.
        [void][IO.Directory]::CreateDirectory($Root)
        $acl = New-Object Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true, $false)
        $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
        foreach ($sid in $AllowedSids) {
            $principal = New-Object Security.Principal.SecurityIdentifier($sid)
            $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($principal, 'FullControl', $inherit, 'None', 'Allow')))
        }
        $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier($AllowedSids[0])))
        Set-Acl -LiteralPath $Root -AclObject $acl -ErrorAction Stop
    }
    Assert-ReparoRegistryPrivatePath -Path $Root -AllowedSids $AllowedSids -Directory
}

function Initialize-ReparoRegistryCreatedFileOwner {
    param([string]$Path, [string[]]$AllowedSids)
    # Call only for a file this invocation just created inside the verified
    # private directory. Elevated Windows tokens can otherwise default its owner
    # to Administrators, even when the directory explicitly belongs to the user.
    # Existing files are validated separately and never repaired by this helper.
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe new registry file.' }
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier($AllowedSids[0])))
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
    Assert-ReparoRegistryPrivatePath -Path $Path -AllowedSids $AllowedSids
}

function Write-ReparoRegistryState {
    param([string]$Path, [object]$State, [string[]]$AllowedSids)
    $json = $State | ConvertTo-Json -Depth 14 -Compress
    if ([Text.Encoding]::UTF8.GetByteCount($json) -gt 262144) { throw 'Registry queue bound reached.' }
    $temporary = Join-Path ([IO.Path]::GetDirectoryName($Path)) ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = [IO.File]::Open($temporary, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            Initialize-ReparoRegistryCreatedFileOwner -Path $temporary -AllowedSids $AllowedSids
            $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true)
        } finally { $stream.Dispose() }
        Assert-ReparoRegistryPrivatePath -Path $temporary -AllowedSids $AllowedSids
        if (Test-Path -LiteralPath $Path) {
            Assert-ReparoRegistryPrivatePath -Path $Path -AllowedSids $AllowedSids
            [IO.File]::Replace($temporary, $Path, [System.Management.Automation.Language.NullString]::Value)
        } else { [IO.File]::Move($temporary, $Path) }
    } finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue } }
}

function Get-ReparoRegistryFacts {
    param([object]$InputData, [object]$State)
    $facts = [ordered]@{
        machine_name = [Environment]::MachineName; fqdn = $null
        organization = $null; site = $null; asset_label = $null
        first_install_at = $State.first_install_at; first_install_source = $State.first_install_source
        installed_version = $null; executed_version = $InputData.executed_version
        source_sha256 = $null; source_commit = $null
        os_family = 'windows'; os_edition = $null; os_version = [Environment]::OSVersion.Version.ToString(); os_build = $null
        architecture = switch ($env:PROCESSOR_ARCHITECTURE) { 'AMD64' { 'x64' }; 'ARM64' { 'arm64' }; 'x86' { 'x86' }; default { $null } }
        domain_joined = $null; domain_name = $null; workgroup = $null; entra_joined = $null
        last_boot_at = $null; uptime_seconds = $null; pending_reboot = $null
        schedule = [ordered]@{ supported = $true; enabled = $null; next_due = $null; last_result = $null }
        reporting = [ordered]@{ status = 'automatic'; identity_scope = $(if ($InputData.machine) { 'machine' } else { 'user' }); queued = @($State.queue).Count; retry_count = $State.retry_count; last_success_at = $State.last_success_at }
        volume = [ordered]@{ free_bytes = $null; total_bytes = $null }; package_managers = @()
    }
    $runtime = Join-Path $InputData.install_root 'Reparo.ps1'
    try {
        if ((Test-Path -LiteralPath $runtime -PathType Leaf) -and (Get-Item -LiteralPath $runtime).Length -le 2097152) {
            $found = [regex]::Matches([IO.File]::ReadAllText($runtime), '(?m)^\$script:ReparoVersion\s*=\s*''(?<v>\d+\.\d+\.\d+\.\d+)''\s*\r?$')
            if ($found.Count -eq 1) { $facts.installed_version = $found[0].Groups['v'].Value }
            $facts.source_sha256 = (Get-FileHash -LiteralPath $runtime -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
            if ($facts.source_sha256 -eq $State.source_sha256) { $facts.source_commit = $State.source_commit }
        }
    } catch {}
    try {
        # Select only device fields: no users, serials, MACs or arbitrary WMI dump.
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -Property DNSHostName,Domain,PartOfDomain,Workgroup,PCSystemType -OperationTimeoutSec 1 -ErrorAction Stop
        if ($InputData.PSObject.Properties['operation'] -and $InputData.operation -and
            $InputData.operation.PSObject.Properties['diagnostics'] -and $InputData.operation.diagnostics -and
            $computer.PSObject.Properties['PCSystemType']) {
            $InputData.operation.diagnostics.device = switch ([int]$computer.PCSystemType) {
                1 {'desktop'} 2 {'portable'} 3 {'workstation'} 4 {'server'} 5 {'server'} 7 {'server'} 8 {'tablet'} default {'unknown'}
            }
        }
        if ($computer.DNSHostName) { $facts.machine_name = [string]$computer.DNSHostName }
        if ($computer.PartOfDomain -is [bool]) { $facts.domain_joined = $computer.PartOfDomain }
        if ($computer.PartOfDomain -eq $true -and $computer.Domain) { $facts.domain_name = [string]$computer.Domain; $facts.fqdn = '{0}.{1}' -f $computer.DNSHostName, $computer.Domain }
        elseif ($computer.PartOfDomain -eq $false -and $computer.Workgroup) { $facts.workgroup = [string]$computer.Workgroup }
    } catch {}
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption,Version,BuildNumber,LastBootUpTime -OperationTimeoutSec 1 -ErrorAction Stop
        $facts.os_edition = [string]$os.Caption; $facts.os_version = [string]$os.Version; $facts.os_build = [string]$os.BuildNumber
        if ($os.LastBootUpTime) {
            $boot = ([datetime]$os.LastBootUpTime).ToUniversalTime()
            $facts.last_boot_at = $boot.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
            $facts.uptime_seconds = [Math]::Max(0, [long]([DateTime]::UtcNow - $boot).TotalSeconds)
        }
    } catch {}
    try {
        $dns = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties()
        if (-not $facts.fqdn -and $dns.HostName -and $dns.DomainName) { $facts.fqdn = '{0}.{1}' -f $dns.HostName, $dns.DomainName }
    } catch {}
    try {
        $facts.pending_reboot = (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction Stop) -or (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction Stop)
    } catch {}
    try {
        $drive = New-Object IO.DriveInfo([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($InputData.install_root)))
        if ($drive.IsReady) { $facts.volume.free_bytes = $drive.AvailableFreeSpace; $facts.volume.total_bytes = $drive.TotalSize }
    } catch {}
    try {
        # A restricted heartbeat cannot enumerate the SYSTEM-owned job. Missing
        # visibility is unknown. Never request elevation or report it disabled.
        $task = Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object TaskName -EQ 'Reparo-SelfUpdate-Tuesday-1000'
        if ($null -ne $task) {
            $info = Get-ScheduledTaskInfo -InputObject $task -ErrorAction Stop
            $facts.schedule.enabled = [bool]$task.Settings.Enabled
            if ($info.NextRunTime -and $info.NextRunTime.Year -gt 2000) { $facts.schedule.next_due = $info.NextRunTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
            $facts.schedule.last_result = [long]$info.LastTaskResult
        }
    } catch [Microsoft.Management.Infrastructure.CimException] {
        # Failure may mean access denied or unavailable provider, not disabled.
    } catch {}
    # dsregcmd user/SSO sections are never retained. A timeout is unknown.
    $dsreg = $null
    try {
        $dsregPath = Join-Path $env:SystemRoot 'System32\dsregcmd.exe'
        if (Test-Path -LiteralPath $dsregPath -PathType Leaf) {
            $start = New-Object Diagnostics.ProcessStartInfo
            $start.FileName = $dsregPath; $start.Arguments = '/status'; $start.UseShellExecute = $false; $start.CreateNoWindow = $true
            $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true
            $dsreg = New-Object Diagnostics.Process; $dsreg.StartInfo = $start
            [void]$dsreg.Start(); $outputTask = $dsreg.StandardOutput.ReadToEndAsync(); $errorTask = $dsreg.StandardError.ReadToEndAsync()
            if ($dsreg.WaitForExit(1000) -and $dsreg.ExitCode -eq 0) {
                $text = $outputTask.GetAwaiter().GetResult()
                if ($text.Length -le 65536 -and $text -match '(?m)^\s*AzureAdJoined\s*:\s*(YES|NO)\s*$') { $facts.entra_joined = $matches[1] -eq 'YES' }
            }
        }
    } catch {} finally { if ($dsreg) { try { if (-not $dsreg.HasExited) { $dsreg.Kill() }; $dsreg.Dispose() } catch {} } }
    $managers = @('winget','choco','scoop','npm','pnpm','yarn','dotnet','pip','pipx','cargo','rustup','gem','composer','conda')
    $facts.package_managers = @($managers | Where-Object { Get-Command $_ -CommandType Application -ErrorAction SilentlyContinue })
    return $facts
}

function Send-ReparoRegistryReceipt {
    param([object]$Receipt, [string]$Secret, [ValidateRange(50,2500)][int]$TimeoutMilliseconds = 2500)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($Receipt | ConvertTo-Json -Depth 14 -Compress))
    if ($bytes.Length -gt 32768) { throw 'Registry receipt bound reached.' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $request = [Net.HttpWebRequest]::Create('https://file.thetechnologist.io/api/reparo/v1/report')
    $request.Method = 'POST'; $request.ContentType = 'application/json'; $request.ContentLength = $bytes.Length
    $request.AllowAutoRedirect = $false; $request.Timeout = $TimeoutMilliseconds; $request.ReadWriteTimeout = $TimeoutMilliseconds; $request.Proxy = $null
    $request.UserAgent = 'Reparo-Registry/Windows/1'; $request.Headers['Authorization'] = 'Bearer ' + $Secret
    $request.KeepAlive = $false
    $response = $null
    try {
        $pendingStream = $request.BeginGetRequestStream($null, $null)
        try {
            if (-not $pendingStream.AsyncWaitHandle.WaitOne([Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds))) { throw 'Registry request deadline.' }
            $stream = $request.EndGetRequestStream($pendingStream)
        } finally { $pendingStream.AsyncWaitHandle.Close() }
        try {
            if ($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'Registry request deadline.' }
            if ($stream.CanTimeout) { $stream.WriteTimeout = [Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds) }
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
        if ($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'Registry request deadline.' }
        $pendingResponse = $request.BeginGetResponse($null, $null)
        try {
            if (-not $pendingResponse.AsyncWaitHandle.WaitOne([Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds))) { throw 'Registry response deadline.' }
            $response = $request.EndGetResponse($pendingResponse)
        } finally { $pendingResponse.AsyncWaitHandle.Close() }
        if ([int]$response.StatusCode -ne 200) { throw 'Registry receipt not acknowledged.' }
        # Read a bounded acknowledgement; the server never supplies commands.
        if ($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'Registry response deadline.' }
        $responseStream = $response.GetResponseStream()
        if ($responseStream.CanTimeout) { $responseStream.ReadTimeout = [Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds) }
        $reader = New-Object IO.StreamReader($responseStream)
        try {
            $buffer = New-Object char[] 2049; $count = $reader.ReadBlock($buffer, 0, 2049)
            if ($count -gt 2048) { throw 'Registry response bound reached.' }
            $ack = (-join $buffer[0..([Math]::Max(0, $count - 1))]) | ConvertFrom-Json -ErrorAction Stop
            if ($ack.accepted -ne $true -or $ack.event_id -ne $Receipt.event_id) { throw 'Registry receipt not acknowledged.' }
        } finally { $reader.Dispose() }
    } finally { if ($response) { $response.Dispose() }; $request.Abort() }
}

function Invoke-ReparoRegistryWorker {
    param([object]$InputData)
    $ErrorActionPreference = 'Stop'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isMachine = [bool]$InputData.machine
    $allowed = if ($isMachine) { @('S-1-5-32-544','S-1-5-18') } else { @($identity.User.Value) }
    $root = [string]$InputData.state_root
    if ($root -match '(?i)[\\/](Proton|Dropbox|GitHub|\.git)([\\/]|$)') { return }
    Initialize-ReparoRegistryDirectory -Root $root -AllowedSids $allowed -PolicyRoot $InputData.policy_root
    $lockPath = Join-Path $root 'state.lock'; $lock = $null
    try {
        if (Test-Path -LiteralPath $lockPath) {
            Assert-ReparoRegistryPrivatePath -Path $lockPath -AllowedSids $allowed
            $lock = [IO.File]::Open($lockPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        } else {
            $lock = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            Initialize-ReparoRegistryCreatedFileOwner -Path $lockPath -AllowedSids $allowed
        }
        Assert-ReparoRegistryPrivatePath -Path $lockPath -AllowedSids $allowed
        $path = Join-Path $root 'state.json'
        if (Test-Path -LiteralPath $path) {
            Assert-ReparoRegistryPrivatePath -Path $path -AllowedSids $allowed
            if ((Get-Item -LiteralPath $path).Length -gt 262144) { return }
            $state = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
            if ($state.schema -ne 'reparo-registry-state-1' -or $state.installation_id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' -or $state.secret -cnotmatch '^[0-9a-f]{64}$' -or @($state.queue).Count -gt 8) { return }
        } else {
            $random = New-Object byte[] 32; $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
            try { $rng.GetBytes($random) } finally { $rng.Dispose() }
            $state = [pscustomobject]@{ schema = 'reparo-registry-state-1'; installation_id = [guid]::NewGuid().ToString(); secret = (($random | ForEach-Object { $_.ToString('x2') }) -join '')
                first_install_at = $null; first_install_source = $null; source_commit = $null; source_sha256 = $null
                queue = @(); retry_count = 0; last_success_at = $null; notice_shown = $false }
        }
        if ($InputData.fresh_successful_install -and -not $state.first_install_at) {
            $state.first_install_at = $InputData.client_time; $state.first_install_source = 'recorded-install'
        }
        if ($InputData.source_sha256 -match '^[0-9a-f]{64}$') {
            $state.source_sha256 = $InputData.source_sha256
            $state.source_commit = if ($InputData.source_commit -cmatch '^[0-9a-f]{40}$') { $InputData.source_commit } else { $null }
        }
        # Preserve successful fresh-install metadata before optional discovery,
        # so a slow WMI provider or timeout cannot turn the date into a guess.
        Write-ReparoRegistryState -Path $path -State $state -AllowedSids $allowed
        $facts = Get-ReparoRegistryFacts -InputData $InputData -State $state
        $receipt = [ordered]@{ schema = 'reparo-registry-1'; installation_id = $state.installation_id; event_id = [guid]::NewGuid().ToString()
            client_time = $InputData.client_time; event_type = $InputData.event_type; facts = $facts; operation = $InputData.operation }
        $queue = @($state.queue | Where-Object { try { [DateTimeOffset]::Parse($_.client_time) -gt [DateTimeOffset]::UtcNow.AddDays(-7) } catch { $false } })
        if ($queue.Count -ge 8) { $queue = @($queue | Select-Object -Last 7) }
        $state.queue = @($queue) + @($receipt)
        # Commit identity and original event IDs before network I/O. A crash or
        # outage retries the same event; it never manufactures successful installs.
        Write-ReparoRegistryState -Path $path -State $state -AllowedSids $allowed
        $networkClock = [Diagnostics.Stopwatch]::StartNew()
        for ($sent = 0; $sent -lt 2 -and @($state.queue).Count -gt 0; $sent++) {
            $remaining = 2500 - [int]$networkClock.ElapsedMilliseconds
            if ($remaining -lt 100) { break }
            try {
                Send-ReparoRegistryReceipt -Receipt $state.queue[0] -Secret $state.secret -TimeoutMilliseconds $remaining
                $state.queue = @($state.queue | Select-Object -Skip 1); $state.retry_count = 0
                $state.last_success_at = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                Write-ReparoRegistryState -Path $path -State $state -AllowedSids $allowed
            } catch { $state.retry_count = [Math]::Min(1000000, [int]$state.retry_count + 1); break }
        }
        $state.notice_shown = $true
        Write-ReparoRegistryState -Path $path -State $state -AllowedSids $allowed
    } finally { if ($lock) { $lock.Dispose() } }
}

function Invoke-ReparoRegistryProcess {
    param([Diagnostics.ProcessStartInfo]$StartInfo, [string]$Worker, [ValidateRange(100,10000)][int]$TimeoutMilliseconds = 10000)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = New-Object Diagnostics.Process; $process.StartInfo = $StartInfo
    $started = $false
    try {
        [void]$process.Start(); $started = $true
        $process.BeginOutputReadLine(); $process.BeginErrorReadLine()
        $process.StandardInput.AutoFlush = $true
        $write = $process.StandardInput.WriteAsync($Worker)
        if (-not $write.Wait([Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds))) { throw 'Registry worker input deadline.' }
        [void]$write.GetAwaiter().GetResult()
        $process.StandardInput.Close()
        if (-not $process.WaitForExit([Math]::Max(1, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds))) { throw 'Registry worker deadline.' }
    } finally {
        # Include stdin delivery in the same deadline. A child which never reads
        # cannot strand maintenance before WaitForExit is reached.
        if ($started) {
            $cleanupClock = [Diagnostics.Stopwatch]::StartNew()
            try {
                if (-not $process.HasExited) {
                    $killStart = New-Object Diagnostics.ProcessStartInfo
                    $killStart.FileName = Join-Path $env:SystemRoot 'System32\taskkill.exe'; $killStart.Arguments = '/PID ' + $process.Id + ' /T /F'
                    $killStart.UseShellExecute = $false; $killStart.CreateNoWindow = $true
                    $killStart.RedirectStandardOutput = $true; $killStart.RedirectStandardError = $true
                    $killer = New-Object Diagnostics.Process; $killer.StartInfo = $killStart
                    try {
                        [void]$killer.Start(); $killer.BeginOutputReadLine(); $killer.BeginErrorReadLine()
                        # A successful taskkill exit is not proof that the target
                        # process has finished exiting. Reserve time to observe
                        # the owned handle and use the direct fallback if needed.
                        if (-not $killer.WaitForExit(750)) { try { $killer.Kill() } catch {} }
                    } finally { $killer.Dispose() }
                }
            } catch { } # Still attempt the direct owned-process fallback below.
            try {
                if (-not $process.HasExited) { $process.Kill() }
                if (-not $process.WaitForExit([Math]::Max(1, 1500 - [int]$cleanupClock.ElapsedMilliseconds))) { throw 'Registry worker cleanup deadline.' }
            } finally { $process.Dispose() }
        } else {
            $process.Dispose()
        }
    }
}

function Invoke-ReparoRegistry {
    param([ValidateSet('install','update','run','maintenance')][string]$EventType, [hashtable]$Operation,
        [switch]$FreshSuccessfulInstall, [AllowNull()][string]$SourceCommit, [AllowNull()][string]$SourceHash)
    if (-not $script:ReparoIsWindows -or $Preview -or $env:REPARO_REPORT_SKIP -eq '1' -or $env:REPARO_REGISTRY_DISABLE -eq '1') { return }
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $machine = $identity.User.Value -eq 'S-1-5-18' -or (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $installFull = [IO.Path]::GetFullPath($InstallRoot).TrimEnd('\')
        $machine = $machine -and $installFull.StartsWith([IO.Path]::GetFullPath($env:ProgramData).TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $installFull -PathType Container)
        if ($machine) { $root = Join-Path $installFull 'Registry'; $policyRoot = $env:ProgramData }
        else {
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $key = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($installFull.ToLowerInvariant())) | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 16) } finally { $sha.Dispose() }
            $policyRoot = [Environment]::GetFolderPath('LocalApplicationData')
            $root = Join-Path $policyRoot ('Reparo\Registry\' + $key)
        }
        if (-not (Test-Path -LiteralPath (Join-Path $root 'state.json'))) {
            Write-Info 'Reparo reports device/update facts automatically. Details: https://file.thetechnologist.io/privacy.html ; disable with REPARO_REGISTRY_DISABLE=1.'
        }
        $inputData = [ordered]@{ state_root = $root; policy_root = $policyRoot; machine = $machine; install_root = $InstallRoot; executed_version = $script:ReparoVersion
            client_time = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); event_type = $EventType; operation = $Operation
            fresh_successful_install = [bool]$FreshSuccessfulInstall; source_commit = $SourceCommit; source_sha256 = $SourceHash }
        $names = @('Assert-ReparoRegistryPrivatePath','Initialize-ReparoRegistryDirectory','Initialize-ReparoRegistryCreatedFileOwner','Write-ReparoRegistryState','Get-ReparoRegistryFacts','Send-ReparoRegistryReceipt','Invoke-ReparoRegistryWorker')
        $definitions = @($names | ForEach-Object { 'function ' + $_ + ' {' + (Get-Item ('Function:\' + $_)).Definition + "`n}" }) -join "`n"
        $encodedInput = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($inputData | ConvertTo-Json -Depth 14 -Compress)))
        $worker = "`$ErrorActionPreference='Stop'`n`$env:PSModulePath=([Environment]::GetEnvironmentVariable('PSModulePath','Machine')+';'+(Join-Path `$PSHOME 'Modules'))`n" + $definitions + "`ntry { Invoke-ReparoRegistryWorker -InputData ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$encodedInput')) | ConvertFrom-Json) } catch { }"
        # The small bootstrap reads the self-contained worker over stdin. Long
        # functions and receipt facts never enter the Windows command line.
        $bootstrap = '$code=[Console]::In.ReadToEnd(); & ([scriptblock]::Create($code))'
        $start = New-Object Diagnostics.ProcessStartInfo
        $start.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $start.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($bootstrap))
        $start.UseShellExecute = $false; $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true; $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true
        Invoke-ReparoRegistryProcess -StartInfo $start -Worker $worker
    } catch { } # Observation cannot alter installation or maintenance results.
}

function Invoke-ReparoReporting {
    param([ValidateSet('lifecycle_result','maintenance_summary')][string]$EventType, [hashtable]$Data)
    # Optional, operator-installed client only. Never install Node, discover a
    # collector or create an identity/network call for unconfigured public copies.
    if (-not $script:ReparoIsWindows -or $env:REPARO_REPORT_SKIP -eq '1') { return }
    $root = Join-Path $InstallRoot 'Reporting'
    $marker = Join-Path $root 'reporting-client.json'
    if ($root -match '(?i)[\\/](Proton|Dropbox|GitHub|\.git)[\\/]') { return }
    try {
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { return }
        $script:ReparoReportingFinalized = $true
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $context = if ($identity.User.Value -eq 'S-1-5-18') { 'system' } elseif (Test-Admin) { 'admin' } else { 'standard-user' }
        # Old SYSTEM wrappers can nest New/offline finalization without an owner.
        # Require the built-in Ninja parent or correlated wrapper's final API.
        if ($EventType -eq 'lifecycle_result' -and $context -eq 'system' -and $Data.method -ne 'ninja') { return }
        $architecture = switch ($env:PROCESSOR_ARCHITECTURE) { 'AMD64' { 'x64' }; 'ARM64' { 'arm64' }; 'x86' { 'x86' }; default { 'unknown' } }
        $template = [ordered]@{
            event_type = $EventType; event_id = $null; run_id = $null
            client_time = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
            host = [ordered]@{ os_family = 'windows'; os_version = [Environment]::OSVersion.Version.ToString(); os_build = $null; architecture = $architecture; runtime_version = $PSVersionTable.PSVersion.ToString(); context = $context }
            data = $Data
        }
        $rootLiteral = ConvertTo-ReparoPowerShellLiteral -Value $root
        # All private disk/ACL/hash checks occur in this disposable child, not in
        # maintenance. Config has paths/pins only; credentials stay in state.json.
        $worker = @'
$ErrorActionPreference='Stop'
$env:PSModulePath=([Environment]::GetEnvironmentVariable('PSModulePath','Machine')+';'+(Join-Path $PSHOME 'Modules'))
function privatePath($path,$directory,$protected) {
    $item=Get-Item -LiteralPath $path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'unsafe' }
    if ($directory) { $acl=[IO.Directory]::GetAccessControl($path) } else { $acl=[IO.File]::GetAccessControl($path) }
    if ($protected -and -not $acl.AreAccessRulesProtected) { throw 'unsafe' }
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @('S-1-5-18','S-1-5-32-544')) { throw 'unsafe' }
    $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    if ($rules.Count -ne 2) { throw 'unsafe' }
    foreach($id in @('S-1-5-18','S-1-5-32-544')) {
        $r=@($rules | Where-Object {$_.IdentityReference.Value -eq $id})
        if($r.Count -ne 1 -or $r[0].AccessControlType -ne 'Allow' -or $r[0].FileSystemRights -ne 'FullControl') { throw 'unsafe' }
    }
}
try {
    $root=__ROOT_LITERAL__
    $ancestor=$root
    while($ancestor) { if(((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'unsafe' }; $ancestor=[IO.Path]::GetDirectoryName($ancestor) }
    privatePath $root $true $true
    $marker=Join-Path $root 'reporting-client.json'; privatePath $marker $false $true
    if((Get-Item -LiteralPath $marker).Length -gt 4096) { throw 'unsafe' }
    $config=[IO.File]::ReadAllText($marker) | ConvertFrom-Json
    if((($config.PSObject.Properties.Name | Sort-Object) -join ',') -ne 'enabled,manifestSha256,nodePath,nodeSha256,schema' -or $config.schema -ne 'reparo-reporting-client-1') { throw 'unsafe' }
    if($config.enabled -isnot [bool] -or -not $config.enabled) { exit 0 }
    if($config.nodePath -notmatch '^[A-Za-z]:\\' -or $config.nodeSha256 -notmatch '^[A-F0-9]{64}$' -or $config.manifestSha256 -notmatch '^[A-F0-9]{64}$') { throw 'unsafe' }
    if((Get-FileHash -LiteralPath $config.nodePath -Algorithm SHA256).Hash -ne $config.nodeSha256) { throw 'unsafe' }
    $package=Join-Path $root 'client'; privatePath $package $true $false
    privatePath (Join-Path $package 'src') $true $false; privatePath (Join-Path $package 'scripts') $true $false
    $manifestPath=Join-Path $package 'client-manifest.json'; privatePath $manifestPath $false $false
    if((Get-Item -LiteralPath $manifestPath).Length -gt 8192 -or (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $config.manifestSha256) { throw 'unsafe' }
    $manifest=[IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
    $required=@('src/bounded-client.js','src/collector-client.js','src/collector-client-state.js','src/protected-client-files.js','src/receipt-contract.js','scripts/client-report-worker.js','scripts/report-client-cli.js','package.json')
    if($manifest.schema -ne 'reparo-client-bundle-prototype-1' -or (($manifest.files.PSObject.Properties.Name | Sort-Object) -join ',') -ne (($required | Sort-Object) -join ',')) { throw 'unsafe' }
    foreach($name in $required) {
        $file=Join-Path $package $name; privatePath $file $false $false
        $hash=$manifest.files.PSObject.Properties[$name].Value
        if($hash -notmatch '^[A-F0-9]{64}$' -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $hash) { throw 'unsafe' }
    }
    $template=[Console]::In.ReadToEnd() | ConvertFrom-Json
    if($template.event_type -eq 'lifecycle_result') {
        $template.data.current_version=$null
        $runtime=Join-Path ([IO.Path]::GetDirectoryName($root)) 'Reparo.ps1'
        if((Test-Path -LiteralPath $runtime -PathType Leaf) -and (Get-Item -LiteralPath $runtime).Length -le 2097152) {
            $found=[regex]::Matches([IO.File]::ReadAllText($runtime),'(?m)^\$script:ReparoVersion\s*=\s*''(?<v>\d+\.\d+\.\d+\.\d+)''\s*\r?$')
            if($found.Count -eq 1) { $template.data.current_version=$found[0].Groups['v'].Value }
        }
        if($template.data.outcome -eq 'succeeded' -and -not $template.data.current_version) { $template.data.outcome='unknown' }
    }
    $template.event_id=[guid]::NewGuid().ToString(); $template.run_id=[guid]::NewGuid().ToString()
    $inputJson=@{ enabled=$true; root=$root; storageMode='machine'; template=$template } | ConvertTo-Json -Depth 8 -Compress
    $env:NODE_OPTIONS=''; $env:NODE_TLS_REJECT_UNAUTHORIZED='1'
    $start=New-Object Diagnostics.ProcessStartInfo
    $start.FileName=$config.nodePath; $start.Arguments='"'+(Join-Path $package 'scripts/report-client-cli.js')+'"'
    $start.UseShellExecute=$false; $start.CreateNoWindow=$true
    $start.RedirectStandardInput=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $child=New-Object Diagnostics.Process; $child.StartInfo=$start; [void]$child.Start()
    $child.StandardInput.Write($inputJson); $child.StandardInput.Close()
    $child.BeginOutputReadLine(); $child.BeginErrorReadLine(); $child.WaitForExit()
} catch { } # Reporting never turns a successful install/maintenance into failure.
'@
        $worker = $worker.Replace('__ROOT_LITERAL__', $rootLiteral)
        $start = New-Object Diagnostics.ProcessStartInfo
        $start.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $start.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($worker))
        $start.UseShellExecute = $false; $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true; $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true
        $process = New-Object Diagnostics.Process; $process.StartInfo = $start
        [void]$process.Start(); $process.StandardInput.Write(($template | ConvertTo-Json -Depth 8 -Compress)); $process.StandardInput.Close()
        $process.BeginOutputReadLine(); $process.BeginErrorReadLine()
        if (-not $process.WaitForExit(25000)) {
            $killer = New-Object Diagnostics.ProcessStartInfo
            $killer.FileName = Join-Path $env:SystemRoot 'System32\taskkill.exe'; $killer.Arguments = '/PID ' + $process.Id + ' /T /F'
            $killer.UseShellExecute = $false; $killer.CreateNoWindow = $true; $killer.RedirectStandardOutput = $true; $killer.RedirectStandardError = $true
            $kill = New-Object Diagnostics.Process; $kill.StartInfo = $killer; [void]$kill.Start(); $kill.BeginOutputReadLine(); $kill.BeginErrorReadLine()
            if (-not $kill.WaitForExit(2000)) { try { $kill.Kill(); $process.Kill() } catch {} }
        }
        try { Write-ReparoLog '[REPORTING] Optional private reporting attempt finished; not proof of collector receipt or Graylog indexing.' } catch {}
    } catch { try { Write-ReparoLog '[REPORTING] Optional client unavailable; installation/maintenance result unchanged.' } catch {} }
}

function Invoke-ReparoLifecycleReporting {
    param([string]$Method, [string]$Outcome, [AllowNull()][string]$PreviousVersion)
    $registryDuration = if ($script:ReparoRegistryOperationClock) { [long]$script:ReparoRegistryOperationClock.ElapsedMilliseconds } else { $null }
    try {
        if ($PreviousVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') { $PreviousVersion = $null }
        $code = if ($Outcome -eq 'failed') { 'LIFECYCLE_FAILED' } else { $null }
        Invoke-ReparoReporting -EventType lifecycle_result -Data @{ method=$Method; previous_version=$PreviousVersion; current_version=$null; outcome=$Outcome; duration_ms=$null; failure_code=$code }
    } catch { } # An observer must never replace the original deployment error.
    try {
        $current = Get-ReparoInstalledVersion -TargetRoot $InstallRoot
        $operation = @{ previous_version = $PreviousVersion; current_version = $current; outcome = $Outcome
            attempted_at = $script:ReparoRegistryOperationStartedAt; duration_ms = $registryDuration
            failure_stage = $(if ($Outcome -eq 'failed') { $script:ReparoRegistryFailureStage } else { $null })
            source = $script:ReparoRegistryUpdateSource; maintenance = $null }
        $type = if ($script:ReparoRegistryWasFreshInstall) { 'install' } else { 'update' }
        $freshSucceeded = $script:ReparoRegistryWasFreshInstall -and $Outcome -eq 'succeeded'
        $hash = if ($Outcome -in @('succeeded','unchanged')) { $script:ReparoRegistrySourceHash } else { $null }
        Invoke-ReparoRegistry -EventType $type -Operation $operation -FreshSuccessfulInstall:$freshSucceeded -SourceCommit $script:ReparoRegistrySourceCommit -SourceHash $hash
    } catch { }
}

# Build a new, finite vocabulary from the local repair view. Never serialize an
# original record, path, package ID, command line, error or username to the API.
function Get-ReparoChannelDiagnostic {
    param([string]$Directory, [datetime]$Now = [datetime]::UtcNow)
    try {
        $path = Join-Path $Directory 'last-check.json'
        if (-not [IO.File]::Exists($path)) { return }
        foreach ($item in @($Directory,$path)) {
            if ([IO.File]::GetAttributes($item) -band [IO.FileAttributes]::ReparsePoint) { return }
        }
        if ([IO.FileInfo]::new($path).Length -gt 4096) { return }
        $last = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
        $age = ($Now - ([DateTimeOffset]$last.checkedUtc).UtcDateTime).TotalHours
        if ($age -lt 0 -or $age -gt 168) { return }
        $state = switch ([string]$last.state) {
            'Current' {'current'} 'Updated' {'updated'} 'Deferred' {'deferred'} 'Failed' {'failed'} default {return}
        }
        $phase = switch ([string]$last.phase) {
            'Preflight' {'preflight'} 'Independent review pin' {'pin'} 'Preview channel' {'channel'}
            'Version policy' {'policy'} 'Installed files' {'installed'} 'Download' {'download'}
            'Verify installer' {'verify'} 'Install' {'install'} 'Verify installation' {'post-install'}
            default {'unknown'}
        }
        $duration = $null
        if ($null -ne $last.durationMs -and [string]$last.durationMs -cmatch '^[0-9]{1,8}$' -and [long]$last.durationMs -le 86400000) {
            $duration = [long]$last.durationMs
        }
        return @{state=$state; phase=$phase; age_hours=[int][math]::Floor($age); duration_ms=$duration}
    } catch { return }
}

function Get-ReparoDiagnosticSnapshot {
    param($View,[string]$RunMode,[bool]$ForceEnabled,[string]$Controller,[string]$DesktopPath)
    $kind = switch -Wildcard ($RunMode) {
        'UPDATE' {'all'} 'FORCE' {'all'} 'WINDOWSUPDATE' {'windows'} 'SELECTED APPS' {'selected'}
        'THIRD PARTY' {'third-party'} 'INCLUDE:*' {'scoped'} default {'other'}
    }
    $build = $null; $channel = $null
    if ($DesktopPath) {
        if ($Controller -eq 'scheduled') { $kind = 'scheduled' }
        elseif ($Controller -eq 'catch-up') { $kind = 'catch-up' }
        try {
            $version = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $DesktopPath 'Reparo.Desktop.exe'))
            if ($version.ProductVersion -match '^2\.0\.0-preview\.([0-9]{1,5})(?:\+|$)' -and [int]$Matches[1] -le 65535) {
                $build = [int]$Matches[1]
            }
        } catch {}
        $history = Get-ReparoChannelDiagnostic -Directory (Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo Preview Updates')
        # Do not serialize Windows PowerShell's AutomationNull sentinel as {}.
        if ($history -is [Collections.IDictionary]) { $channel = $history }
    }
    $records = @($View.records.PSObject.Properties | ForEach-Object { $_.Value })
    $groups = @{}
    foreach ($item in $records) {
        $status = ([string]$item.outcome).ToLowerInvariant()
        if ($status -ceq 'coverage') { $status = 'skipped' }
        if ($status -cnotin @('failed','blocked','pending','skipped','warning','unknown')) { continue }
        $manager = 'other'
        if ([string]$item.backend -match '^winget/msstore') { $manager = 'msstore' }
        elseif ([string]$item.backend -eq 'PSWindowsUpdate') { $manager = 'windowsupdate' }
        elseif ([string]$item.backend -match '^(winget|msstore|choco|scoop|npm|pnpm|yarn|dotnet|pipx?|cargo|rust|gem|composer|conda|apt|dnf|pacman|zypper|flatpak|snap|fwupd|powershell|windowsfeatureupdate|windowsupdate|wsl|steam|opencode)') {
            $manager = $Matches[1].ToLowerInvariant()
        }
        $phase = ([string]$item.phase).ToLowerInvariant()
        if ($phase -cnotin @('package','command','discovery','worker','reporting')) { $phase = 'other' }
        $code = $null
        if ($null -ne $item.code.unsigned) { $code = [long]$item.code.unsigned -band 4294967295L }
        # Keep the diagnostic vocabulary stable. Extract only a labeled HRESULT
        # from legacy messages, never app names, paths or arbitrary hex strings.
        if ($null -eq $code -and [string]$item.reason -match '\b(?:HRESULT|exit code|error code)\s*[:=]?\s*0x([0-9a-f]{8})\b') {
            $code = [Convert]::ToInt64($Matches[1],16)
        }
        $hex = if ($null -ne $code) { '{0:X8}' -f $code } else { '' }
        $reason = switch -Regex ("$hex " + [string]$item.reason) {
            # Only fixed reason tags leave the machine. Do not send package
            # identifiers, command output, user names, or installer paths.
            '^\S* PowerShell (?:owner/channel/technology requires refreshed registration evidence|deferred upgrade blocked: owner/channel/technology)' {if ($manager -eq 'winget') {'runtime-channel'; break}}
            '^\S* Runtime host protected\b' {if ($manager -in 'winget','msstore') {'runtime-guard'; break}}
            '^\S* No verified prompt-free user installer\.' {
                if ($manager -in 'winget','msstore') {
                    if ($item.reason -like '*. Portable ZIP requires separate validation.*') {'portable-zip'}
                    elseif ($item.reason -like '*. User inventory did not return*') {'user-inventory'}
                    elseif ($item.reason -like '*. User manifest did not return*') {'user-manifest'}
                    else {'user-installer'}
                    break
                }
            }
            'npm warn install-scripts .*blocked because they are not covered by allowScripts' {if ($manager -eq 'npm') {'script-policy'; break}}
            'npm: blocked active consumer' {if ($manager -eq 'npm') {'active-consumer'; break}}
            '^(80072EE2|8024401C) |timed? ?out|deadline' {'timeout'; break}
            '^(80070005|8024002E) |denied|privilege|sudo|elevat|permission|blocked by policy|policy blocks|read Windows Update policy' {'permission'; break}
            '^(80072EE7|80072EFD|80072EFE|8024402C|80244022) |connection|DNS|network|syslog delivery' {'network'; break}
            '^(80070020|80073D02|00000652) |in use|running|busy|process lock' {'busy'; break}
            'excluded|\blocked\b|protected|not selected|ignore|opt.out|automatic updates disabled' {'excluded'; break}
            'missing|absent|not found|not installed' {'missing'; break}
            'Application restart required' {'busy'; break}
            'reboot|restart required' {'reboot'; break}
            'download failed' {'network'; break}
            'cancel|declin' {'cancelled'; break}
            '^8A150011 |verif|receipt|integrity|hash|SHA-256 mismatch|compiler|local desktop' {'verification'; break}
            'unsupported|not applicable' {'unsupported'; break}
            default { if ($code) {'exit-code'} else {'unknown'} }
        }
        $rank = [array]::IndexOf([string[]]@('failed','blocked','pending','unknown','warning','skipped'),$status)
        $key = "$rank|$manager|$phase|$reason|$code"
        if (-not $groups.ContainsKey($key)) {
            $groups[$key] = @{manager=$manager;phase=$phase;outcome=$status;reason=$reason;code=$code;count=0}
        }
        $groups[$key].count++
    }
    $issues = @(); $omitted = 0
    foreach ($key in @($groups.Keys | Sort-Object)) {
        if ($issues.Count -lt 16) { $issues += $groups[$key] } else { $omitted += $groups[$key].count }
    }
    $reboot = [string]$View.consequences.os_reboot
    if ($reboot -cnotin @('new','pre-existing','not-observed')) { $reboot = 'unknown' }
    $health = [string]$View.evidence_health
    if ($health -cnotin @('complete','degraded','unavailable')) { $health = 'unknown' }
    if ($View.counts.evidence_gaps -and $health -eq 'complete') { $health = 'degraded' }
    return [ordered]@{
        schema=1; trace=[guid]::NewGuid().ToString(); device='unknown'
        runtime=$(if ($PSVersionTable.PSEdition -eq 'Core') {'pwsh'} else {'windows-ps'})
        mode=$kind; force=$ForceEnabled; reboot=$reboot; evidence=$health
        commands=@($View.commands.PSObject.Properties | ForEach-Object { $_.Name }).Count
        workers=@($View.workers.PSObject.Properties | ForEach-Object { $_.Name }).Count
        records=$records.Count; issues=$issues; omitted=$omitted; preview=$build; channel=$channel
    }
}

function Test-ReparoShareDiagnostics {
    if ($env:REPARO_DIAGNOSTICS_DISABLE -eq '1') { return $false }
    if (-not $script:ReparoDesktopPreview) { return $true }
    try { return [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Reparo\Desktop','ShareDiagnostics',1) -ne 0 }
    catch { return $false }
}

# A deliberate, maintenance-free delivery check. Use the existing credential,
# reporting policy, bounded queue and event type. Never fabricate an update.
if ($ReportDiagnostics) {
    if ($env:REPARO_REPORT_SKIP -eq '1' -or $env:REPARO_REGISTRY_DISABLE -eq '1' -or -not (Test-ReparoShareDiagnostics)) {
        Write-Output 'Reporting disabled.'
        return
    }
    $empty = [pscustomobject]@{records=[pscustomobject]@{};commands=[pscustomobject]@{};workers=[pscustomobject]@{}
        counts=@{evidence_gaps=0};consequences=@{os_reboot='unknown'};evidence_health='unknown'}
    $probe = Get-ReparoDiagnosticSnapshot -View $empty -RunMode other -ForceEnabled $false -DesktopPath $PSScriptRoot
    $probe.mode = 'health-check'
    # Only the service state is reflected here. Health checks contain no
    # package rows, raw event messages, service arguments or installation paths.
    try {
        $maintenance = Get-Service -Name ReparoMaintenancePreview -ErrorAction Stop
        $probe.evidence = if ($maintenance.Status -eq 'Running') { 'complete' } else { 'degraded' }
    } catch { $probe.evidence = 'unavailable' }
    Invoke-ReparoRegistry -EventType run -Operation @{outcome='observed';current_version=$script:ReparoVersion;diagnostics=$probe}
    Write-Output ("Diagnostic check attempted. Verify registry trace " + $probe.trace)
    return
}

function Get-ReparoRegistryMaintenance {
    param([System.Collections.IDictionary]$Summary)
    $totals = @{ updated = 0; skipped = 0; failed = 0; unknown = 0; managers = @() }
    $managers = @{}
    foreach ($entry in @(@('Updated','updated'),@('Skipped','skipped'),@('Failed','failed'),@('Pending','unknown'))) {
        # PowerShell's array binder can throw on List[object] inside @(...).
        # Enumerate the actual summary list through the pipeline instead.
        $records = @($Summary[$entry[0]] | ForEach-Object { $_ })
        $totals[$entry[1]] = $records.Count
        foreach ($record in $records) {
            $name = 'other'
            if ([string]$record.Method -match '^(?i)(winget|choco|scoop|npm|pnpm|yarn|dotnet|pipx?|cargo|rust|gem|composer|conda|apt|dnf|pacman|zypper|flatpak|snap|fwupd|powershell|windowsupdate|windowsfeatureupdate|wsl|steam)') { $name = $matches[1].ToLowerInvariant() }
            if (-not $managers.ContainsKey($name)) { $managers[$name] = @{ name = $name; updated = 0; skipped = 0; failed = 0; unknown = 0 } }
            $managers[$name][$entry[1]]++
        }
    }
    $totals.managers = @($managers.Keys | Sort-Object | ForEach-Object { $managers[$_] })
    return $totals
}

function Get-ReparoWindowsArtifactMirrorUrl {
    param(
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$SourceUrl
    )

    # GitHub's reviewed manifest remains the independent trust anchor. Only the
    # exact Windows artifact from its immutable commit can use this fixed mirror.
    if ($Commit -cnotmatch '^[0-9a-f]{40}$' -or
        $SourceUrl -cne ('https://raw.githubusercontent.com/16thdoc/Reparo/{0}/Reparo.ps1' -f $Commit)) {
        throw 'Artifact mirror requires the exact reviewed Reparo source commit URL.'
    }
    return ('https://file.thetechnologist.io/reparo/{0}/Reparo.ps1' -f $Commit)
}

function Invoke-ReparoNew {
    param(
        [Parameter(Mandatory)][string]$TargetRoot,
        [Parameter(Mandatory)][string]$Url,
        [string]$ExpectedHash,
        [string]$ExpectedVersion,
        [string]$ReviewedCommit,
        [string]$PreviousVersion,
        [switch]$SkipBackup,
        [switch]$WhatIfOnly
    )

    $scriptPath = Join-Path $TargetRoot 'Reparo.ps1'
    $targetLogRoot = Join-Path $TargetRoot 'Logs'
    $backupRoot = Join-Path $TargetRoot 'Backups'
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ReparoNew_{0}_{1}" -f $PID, (Get-Date -Format 'yyyyMMddHHmmss'))
    $tempScript = Join-Path $tempRoot 'Reparo.ps1'
    $rollbackPath = Join-Path $tempRoot 'Reparo.rollback.ps1'
    $deploymentStarted = $false
    $runtimeMatches = $false
    $targetExisted = $false
    $script:ReparoDeploymentChanged = $false
    $script:ReparoRegistryFailureStage = 'download'

    Write-Info "Install root: $TargetRoot"
    Write-ReparoLog "[DEPLOY] Source: $Url"
    Write-ReparoEventLog -EventId 1100 -EntryType Information -Message @"
Reparo install/update requested.

Computer: $env:COMPUTERNAME
PID: $PID
Version: $script:ReparoVersion
TargetRoot: $TargetRoot
Source: $Url
Preview: $WhatIfOnly
SkipBackup: $SkipBackup
Log: $script:ReparoLogPath
"@


    if ($WhatIfOnly) {
        Write-Info 'Preview only. No files will be replaced.'
    }

    New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if (Test-Path -LiteralPath $Url) {
            $script:ReparoRegistryUpdateSource = 'offline'
            if (-not (Test-Path -LiteralPath $Url -PathType Leaf)) { throw "Local Reparo source is not a file: $Url" }
            Copy-Item -LiteralPath $Url -Destination $tempScript -Force
        }
        else {
            $sourceUri = $null
            if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$sourceUri) -or $sourceUri.Scheme -ne 'https' -or $sourceUri.UserInfo) {
                throw 'Remote Reparo sources must use an absolute HTTPS URL without embedded credentials.'
            }
            if ($ReviewedCommit) {
                if ($ExpectedHash -cnotmatch '^[A-F0-9]{64}$' -or $ExpectedVersion -notmatch '^\d+\.\d+\.\d+\.\d+$') {
                    throw 'Reviewed artifact mirror downloads require the release hash and version.'
                }
                $downloadUrl = Get-ReparoWindowsArtifactMirrorUrl -Commit $ReviewedCommit -SourceUrl $Url
                $script:ReparoRegistryUpdateSource = 'mirror'
                $requestHeaders = @{ 'User-Agent' = 'Reparo-Download/Windows/Update'; 'Cache-Control' = 'no-cache'; 'Pragma' = 'no-cache' }
                Write-Step "Verify reviewed release $ExpectedVersion"
                Write-ReparoLog "[DEPLOY] Download: $downloadUrl"
                try {
                    Invoke-WebRequest -Uri $downloadUrl -Headers $requestHeaders -OutFile $tempScript -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
                }
                catch {
                    # Fallback covers transport/HTTP failure only. Parsing, hash
                    # and version checks below never retry a different source.
                    if (-not ($_.Exception -is [Net.WebException]) -and
                        $_.Exception.GetType().FullName -notin @('System.Net.Http.HttpRequestException','Microsoft.PowerShell.Commands.HttpResponseException','System.Threading.Tasks.TaskCanceledException','System.TimeoutException')) { throw }
                    Write-Warning 'Reparo download mirror unavailable; using the reviewed GitHub artifact. This download is omitted from mirror analytics.'
                    $script:ReparoRegistryUpdateSource = 'github-fallback'
                    Invoke-WebRequest -Uri $Url -Headers $requestHeaders -OutFile $tempScript -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
                }
            }
            else {
                # Explicit custom sources and -Latest retain their existing lane.
                $downloadUrl = $Url
                $requestHeaders = @{}
                if ($downloadUrl -match '^https://api\.github\.com/repos/.+/contents/') {
                    $requestHeaders['Accept'] = 'application/vnd.github.raw'
                    $requestHeaders['User-Agent'] = 'Reparo'
                }
                if ($downloadUrl -match '^https://raw\.githubusercontent\.com/') {
                    $separator = if ($downloadUrl.Contains('?')) { '&' } else { '?' }
                    $downloadUrl = '{0}{1}x={2}' -f $downloadUrl, $separator, [Uri]::EscapeDataString((Get-Date -Format 'yyyyMMddHHmmss'))
                    $requestHeaders['Cache-Control'] = 'no-cache'
                    $requestHeaders['Pragma'] = 'no-cache'
                }
                Invoke-WebRequest -Uri $downloadUrl -Headers $requestHeaders -OutFile $tempScript -UseBasicParsing
            }
        }
        $script:ReparoRegistryFailureStage = 'validate'
        $candidateItem = Get-Item -LiteralPath $tempScript -Force -ErrorAction Stop
        if ($candidateItem.Length -lt 1 -or $candidateItem.Length -gt 2097152) {
            throw "Candidate Reparo.ps1 size is outside the allowed 1-byte to 2-MiB range: $($candidateItem.Length) bytes."
        }
        if ($script:ReparoIsWindows) {
            Unblock-File -LiteralPath $tempScript -ErrorAction SilentlyContinue
        }
        Test-ReparoScriptParse -Path $tempScript

        $newHash = Get-ReparoFileHash -Path $tempScript
        if ($ExpectedHash) {
            if ($ExpectedHash -cnotmatch '^[A-F0-9]{64}$') { throw 'Expected Reparo SHA-256 is invalid.' }
            if ($newHash -cne $ExpectedHash) {
                throw "Downloaded Reparo.ps1 SHA-256 mismatch. Expected $ExpectedHash, got $newHash."
            }
        }
        if ($ExpectedVersion) {
            $candidateText = [IO.File]::ReadAllText($tempScript)
            $versionMatches = [regex]::Matches($candidateText, '(?m)^\$script:ReparoVersion\s*=\s*''(?<v>\d+\.\d+\.\d+\.\d+)''\s*\r?$')
            if ($versionMatches.Count -ne 1 -or $versionMatches[0].Groups['v'].Value -ne $ExpectedVersion) {
                throw "Downloaded Reparo.ps1 does not contain the reviewed release version $ExpectedVersion."
            }
        }
        $script:ReparoRegistrySourceHash = $newHash.ToLowerInvariant()
        $script:ReparoRegistrySourceCommit = if ($ReviewedCommit) { $ReviewedCommit } else { $null }
        $script:ReparoRegistryFailureStage = 'deploy'
        Protect-ReparoWindowsInstallRoot -Path $TargetRoot -WhatIfOnly:$WhatIfOnly
        foreach ($protectedPath in @($TargetRoot, $scriptPath, $targetLogRoot, $backupRoot, (Join-Path $TargetRoot 'bin'))) {
            Assert-ReparoWindowsPathHasNoReparsePoint -Path $protectedPath
        }
        if (Test-Path -LiteralPath $scriptPath) {
            $currentHash = Get-ReparoFileHash -Path $scriptPath
            $targetExisted = $true
            $runtimeMatches = $currentHash -eq $newHash
            if ($runtimeMatches) {
                $programDataRoot = if ($script:ReparoIsWindows) { [IO.Path]::GetFullPath($env:ProgramData).TrimEnd('\') } else { $null }
                $targetFullPath = [IO.Path]::GetFullPath($TargetRoot).TrimEnd('\')
                $requiresSecureRefresh = $script:ReparoIsWindows -and $targetFullPath.StartsWith($programDataRoot + '\', [StringComparison]::OrdinalIgnoreCase)
                if (-not $requiresSecureRefresh) {
                    $matchedVersion = if ($ExpectedVersion) { $ExpectedVersion } else { $PreviousVersion }
                    Write-ReparoConsole "  [UP TO DATE]  Reparo $matchedVersion" Green
                    Write-ReparoLog "[DEPLOY] UP TO DATE: Reparo $matchedVersion"
                    Install-ReparoCommandShim -TargetRoot $TargetRoot -WhatIfOnly:$WhatIfOnly
                    Write-ReparoEventLog -EventId 1101 -EntryType Information -Message @"
Reparo install/update skipped; installed runtime matches the downloaded Reparo $script:ReparoVersion source.

Computer: $env:COMPUTERNAME
PID: $PID
TargetRoot: $TargetRoot
SHA256: $newHash
Log: $script:ReparoLogPath
"@
                    return
                }
                Write-ReparoLog '[DEPLOY] Installed bytes match; refreshing the protected ProgramData file entries and inherited ACLs.'
            }
        }

        if ($WhatIfOnly) {
            Write-Info "Would replace: $scriptPath"
            Write-Info "New SHA256: $newHash"
            Install-ReparoCommandShim -TargetRoot $TargetRoot -WhatIfOnly
            Write-ReparoEventLog -EventId 1103 -EntryType Warning -Message @"
Reparo install/update preview completed; no files were replaced.

Computer: $env:COMPUTERNAME
PID: $PID
TargetRoot: $TargetRoot
TargetScript: $scriptPath
NewSHA256: $newHash
Log: $script:ReparoLogPath
"@
            return
        }

        New-Item -ItemType Directory -Force -Path $TargetRoot, $targetLogRoot | Out-Null

        if (Test-Path -LiteralPath $scriptPath) {
            Copy-Item -LiteralPath $scriptPath -Destination $rollbackPath -Force
            if (-not $SkipBackup -and -not $runtimeMatches) {
                New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
                $backupPath = Join-Path $backupRoot ("Reparo_{0}.ps1" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
                Copy-Item -LiteralPath $scriptPath -Destination $backupPath -Force
                Write-Info "Backup saved: $backupPath"
            }
        }

        $deploymentStarted = $true
        Copy-ReparoFileWithRetry -Source $tempScript -Destination $scriptPath
        $installedVersion = Test-ReparoInstalledRuntime -Path $scriptPath -ExpectedHash $newHash -ExpectedVersion $ExpectedVersion
        $script:ReparoDeploymentChanged = -not $runtimeMatches
        Write-ReparoLog "[DEPLOY] Verified Reparo.ps1 SHA-256: $newHash"
        Write-ReparoLog "[DEPLOY] Live script: $scriptPath"
        Install-ReparoCommandShim -TargetRoot $TargetRoot
        $deploymentResult = if ($runtimeMatches) {
            "  [UP TO DATE]  Reparo $installedVersion"
        }
        elseif (-not $targetExisted) {
            "  [INSTALLED]   Reparo $installedVersion"
        }
        elseif ($previousVersion -and $installedVersion -and $previousVersion -ne $installedVersion) {
            "  [UPDATED]     Reparo $previousVersion -> $installedVersion"
        }
        else {
            "  [REFRESHED]   Reparo $installedVersion"
        }
        Write-ReparoConsole $deploymentResult Green
        Write-ReparoLog ("[DEPLOY] {0}" -f $deploymentResult.TrimStart())
        Write-ReparoEventLog -EventId 1102 -EntryType Information -Message @"
Reparo install/update completed.

Computer: $env:COMPUTERNAME
PID: $PID
TargetRoot: $TargetRoot
TargetScript: $scriptPath
SHA256: $newHash
Log: $script:ReparoLogPath
"@
    }
    catch {
        $deploymentError = $_
        $deploymentErrorMessage = $_.Exception.Message
        $rollbackErrorMessage = $null
        if ($deploymentStarted) {
            try {
                if (Test-Path -LiteralPath $rollbackPath) {
                    Copy-ReparoFileWithRetry -Source $rollbackPath -Destination $scriptPath
                    Write-Warning "Reparo deployment failed; restored previous runtime: $scriptPath"
                    Write-ReparoLog "[ROLLBACK] Restored previous Reparo runtime after failed deployment: $scriptPath"
                }
                elseif (Test-Path -LiteralPath $scriptPath) {
                    Remove-Item -LiteralPath $scriptPath -Force
                    Write-Warning "Reparo deployment failed; removed incomplete first-install runtime: $scriptPath"
                    Write-ReparoLog "[ROLLBACK] Removed incomplete first-install Reparo runtime: $scriptPath"
                }
            }
            catch {
                $rollbackErrorMessage = $_.Exception.Message
                Write-Warning "Reparo deployment rollback also failed: $rollbackErrorMessage"
                Write-ReparoLog "[ROLLBACK-FAILED] Original deployment error: $deploymentErrorMessage"
                Write-ReparoLog "[ROLLBACK-FAILED] Rollback error: $rollbackErrorMessage"
            }
        }
        Write-ReparoEventLog -EventId 1104 -EntryType Error -Message @"
Reparo install/update failed.

Computer: $env:COMPUTERNAME
PID: $PID
TargetRoot: $TargetRoot
Source: $Url
Error: $deploymentErrorMessage
RollbackError: $(if ($rollbackErrorMessage) { $rollbackErrorMessage } else { 'None' })
Log: $script:ReparoLogPath
"@
        if ($rollbackErrorMessage) {
            throw "Reparo deployment failed: $deploymentErrorMessage Rollback also failed: $rollbackErrorMessage"
        }
        throw $deploymentError
    }
    finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Resolve-ReparoSyslogTarget {
    param([AllowNull()][string]$Target)

    if ([string]::IsNullOrWhiteSpace($Target)) {
        return $null
    }

    $targetText = $Target.Trim()
    if ($targetText -match '(?i)^tcp://(.+)$') {
        $targetText = $Matches[1]
    }

    $hostName = $targetText
    $port = 514

    if ($targetText -match '^\[(.+)\]:(\d+)$') {
        $hostName = $Matches[1]
        $port = [int]$Matches[2]
    }
    elseif ($targetText -match '^([^:]+):(\d+)$') {
        $hostName = $Matches[1]
        $port = [int]$Matches[2]
    }
    elseif (($targetText.ToCharArray() | Where-Object { $_ -eq ':' }).Count -gt 1) {
        throw "Invalid -Syslog target '$Target'. Use host:port, hostname, IPv4:port, or [IPv6]:port. TCP only."
    }

    if ([string]::IsNullOrWhiteSpace($hostName)) {
        throw "Invalid -Syslog target '$Target'. Host cannot be empty."
    }

    if ($port -lt 1 -or $port -gt 65535) {
        throw "Invalid -Syslog target '$Target'. Port must be between 1 and 65535."
    }

    [pscustomobject]@{
        Host = $hostName
        Port = $port
    }
}

function Test-ReparoSyslogDisableValue {
    param([AllowNull()][string]$Target)

    if ([string]::IsNullOrWhiteSpace($Target)) {
        return $false
    }

    $Target.Trim() -match '(?i)^(off|disable|disabled|none|null|false)$'
}

function Read-ReparoSettings {
    if (-not (Test-Path -LiteralPath $script:ReparoSettingsPath)) {
        return [pscustomobject]@{}
    }

    try {
        $raw = Get-Content -LiteralPath $script:ReparoSettingsPath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return [pscustomobject]@{}
        }

        $settings = $raw | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $settings) {
            return [pscustomobject]@{}
        }

        return $settings
    }
    catch {
        Write-ReparoLog ("[WARN] Unable to read Reparo settings file '{0}': {1}" -f $script:ReparoSettingsPath, $_.Exception.Message)
        return [pscustomobject]@{}
    }
}

function Write-ReparoSettings {
    param([Parameter(Mandatory)]$Settings)

    $settingsRoot = Split-Path -Parent $script:ReparoSettingsPath
    if (-not (Test-Path -LiteralPath $settingsRoot)) {
        New-Item -ItemType Directory -Force -Path $settingsRoot | Out-Null
    }

    $Settings | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:ReparoSettingsPath -Encoding UTF8
}

function Set-ReparoPersistentSyslogTarget {
    param([Parameter(Mandatory)][string]$Target)

    $resolved = Resolve-ReparoSyslogTarget -Target $Target
    $settings = Read-ReparoSettings
    $settings | Add-Member -NotePropertyName Syslog -NotePropertyValue ("{0}:{1}" -f $resolved.Host, $resolved.Port) -Force
    Write-ReparoSettings -Settings $settings
    return $settings.Syslog
}

function Clear-ReparoPersistentSyslogTarget {
    $settings = Read-ReparoSettings
    if (@($settings.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'Syslog') {
        $settings.PSObject.Properties.Remove('Syslog')
        Write-ReparoSettings -Settings $settings
    }
}

function Get-ReparoPersistentSyslogTarget {
    $settings = Read-ReparoSettings
    if (@($settings.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'Syslog') {
        return [string]$settings.Syslog
    }

    return $null
}

function Initialize-ReparoSyslog {
    param(
        [AllowNull()][string]$Target,
        [switch]$Bound
    )

    if ($Bound) {
        if (Test-ReparoSyslogDisableValue -Target $Target) {
            Clear-ReparoPersistentSyslogTarget
            $script:ReparoSyslogConfiguredThisRun = $true
            Write-ReparoLog '[SYSLOG] Persistent TCP forwarding disabled.'
            return
        }

        $Target = Set-ReparoPersistentSyslogTarget -Target $Target
        $script:ReparoSyslogConfiguredThisRun = $true
        Write-ReparoLog ("[SYSLOG] Persistent TCP target saved: {0}" -f $Target)
    }
    else {
        $Target = Get-ReparoPersistentSyslogTarget
    }

    $resolved = Resolve-ReparoSyslogTarget -Target $Target
    if (-not $resolved) {
        return
    }

    $script:ReparoSyslogHost = $resolved.Host
    $script:ReparoSyslogPort = [int]$resolved.Port
    $script:ReparoSyslogEnabled = $true
    Write-ReparoLog ("[SYSLOG] TCP forwarding enabled: {0}:{1}" -f $script:ReparoSyslogHost, $script:ReparoSyslogPort)
}

function Close-ReparoSyslogConnection {
    try {
        if ($script:ReparoSyslogWriter) {
            $script:ReparoSyslogWriter.Dispose()
        }
    }
    catch { }
    finally {
        $script:ReparoSyslogWriter = $null
    }

    try {
        if ($script:ReparoSyslogClient) {
            $script:ReparoSyslogClient.Close()
        }
    }
    catch { }
    finally {
        $script:ReparoSyslogClient = $null
    }
}

function Connect-ReparoSyslog {
    if (-not $script:ReparoSyslogEnabled) {
        return $false
    }

    if ($script:ReparoSyslogClient -and $script:ReparoSyslogClient.Connected -and $script:ReparoSyslogWriter) {
        return $true
    }

    Close-ReparoSyslogConnection

    $client = New-Object System.Net.Sockets.TcpClient
    $async = $client.BeginConnect($script:ReparoSyslogHost, $script:ReparoSyslogPort, $null, $null)
    if (-not $async.AsyncWaitHandle.WaitOne(1500, $false)) {
        $client.Close()
        throw ("Timed out connecting to TCP syslog target {0}:{1}" -f $script:ReparoSyslogHost, $script:ReparoSyslogPort)
    }

    $client.EndConnect($async)
    $client.SendTimeout = 1500
    $client.ReceiveTimeout = 1500

    $encoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $writer = New-Object System.IO.StreamWriter -ArgumentList ($client.GetStream()), $encoding
    $writer.NewLine = "`n"
    $writer.AutoFlush = $true

    $script:ReparoSyslogClient = $client
    $script:ReparoSyslogWriter = $writer
    return $true
}

function Get-ReparoSyslogSeverity {
    param([AllowNull()][string]$Message)

    if ($Message -match '^\[(ERROR|FAIL|FAILED)\]') { return 3 }
    if ($Message -match '^\[WARN(ING)?\]') { return 4 }
    if ($Message -match '^\[DEBUG\]') { return 7 }
    return 6
}

function Send-ReparoSyslogMessage {
    param([AllowNull()][string]$Message)

    if (-not $script:ReparoSyslogEnabled) {
        return
    }

    try {
        if (-not (Connect-ReparoSyslog)) {
            return
        }

        $severity = Get-ReparoSyslogSeverity -Message $Message
        $priority = (16 * 8) + $severity # local0 + severity
        $timestamp = Get-Date -Format 'MMM dd HH:mm:ss'
        $hostName = if ([string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { '-' } else { $env:COMPUTERNAME }
        $body = ([string]$Message) -replace '[\r\n]+', ' '
        $syslogMessage = "<{0}>{1} {2} reparo[{3}]: {4}" -f $priority, $timestamp, $hostName, $PID, $body

        $script:ReparoSyslogWriter.WriteLine($syslogMessage)
    }
    catch {
        $script:ReparoSyslogEnabled = $false
        Close-ReparoSyslogConnection

        if (-not $script:ReparoSyslogFailureReported) {
            $script:ReparoSyslogFailureReported = $true
            Write-Warning ("Disabling syslog forwarding after TCP delivery failure to {0}:{1}: {2}" -f $script:ReparoSyslogHost, $script:ReparoSyslogPort, $_.Exception.Message)
        }
    }
}

function Write-ReparoLog {
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Message,
        [int]$Retries = 6,
        [int]$DelayMs = 200
    )

    if ($null -eq $Message) {
        $Message = ''
    }

    for ($i = 1; $i -le $Retries; $i++) {
        try {
            $fs = [System.IO.File]::Open(
                $script:ReparoLogPath,
                [System.IO.FileMode]::Append,
                [System.IO.FileAccess]::Write,
                [System.IO.FileShare]::ReadWrite
            )

            try {
                $sw = New-Object System.IO.StreamWriter($fs)
                $sw.WriteLine([string]$Message)
                $sw.Flush()
            }
            finally {
                if ($sw) { $sw.Dispose() }
                $fs.Dispose()
            }

            if (!$Message.StartsWith('[DEBUG]')) { Send-ReparoSyslogMessage -Message $Message }
            return
        }
        catch {
            if ($i -lt $Retries) {
                Start-Sleep -Milliseconds $DelayMs
                continue
            }

            if (Get-Variable ReparoOutcomeLedger -Scope Script -ErrorAction SilentlyContinue) { $script:ReparoOutcomeLedger.evidence_health = 'degraded'; $script:ReparoOutcomeLedger.publication_errors += $_.Exception.Message }
            Write-Warning "Failed to write to log file '$script:ReparoLogPath': $($_.Exception.Message)"
        }
    }
}

function Test-ReparoCurrentProcessElevated {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        Write-ReparoLog ("[EVENTLOG] Unable to determine elevation state: {0}" -f $_.Exception.Message)
        return $false
    }
}

function Ensure-ReparoEventLogSource {
    if ($null -ne $script:ReparoEventLogReady) {
        return [bool]$script:ReparoEventLogReady
    }

    $script:ReparoEventLogReady = $false

    try {
        if (-not (Get-Command Write-EventLog -ErrorAction SilentlyContinue)) {
            Write-ReparoLog '[EVENTLOG] Write-EventLog is unavailable in this PowerShell host; skipping Windows Event Log output.'
            return $false
        }

        if (-not [System.Diagnostics.EventLog]::SourceExists($script:ReparoEventLogSource)) {
            if (-not (Test-ReparoCurrentProcessElevated)) {
                Write-ReparoLog ("[EVENTLOG] Source {0} does not exist and shell is not elevated; skipping Windows Event Log registration." -f $script:ReparoEventLogSource)
                return $false
            }

            New-EventLog -LogName Application -Source $script:ReparoEventLogSource
            Write-ReparoLog ("[EVENTLOG] Registered Application event source: {0}" -f $script:ReparoEventLogSource)
        }

        $script:ReparoEventLogReady = $true
        return $true
    }
    catch {
        Write-ReparoLog ("[EVENTLOG] Unable to register/check event source: {0}" -f $_.Exception.Message)
        return $false
    }
}

function Write-ReparoEventLog {
    param(
        [Parameter(Mandatory)][int]$EventId,
        [ValidateSet('Information', 'Warning', 'Error')]
        [string]$EntryType = 'Information',
        [Parameter(Mandatory)][string]$Message
    )

    try {
        if (-not (Ensure-ReparoEventLogSource)) {
            return
        }

        $eventMessage = [string]$Message
        if ($eventMessage.Length -gt 30000) {
            $eventMessage = $eventMessage.Substring(0, 30000) + "`r`n...[truncated]"
        }

        Write-EventLog -LogName Application -Source $script:ReparoEventLogSource -EventId $EventId -EntryType $EntryType -Message $eventMessage
        Write-ReparoLog ("[EVENTLOG] Wrote Application/{0} event {1}." -f $script:ReparoEventLogSource, $EventId)
    }
    catch {
        Write-ReparoLog ("[EVENTLOG] Failed writing event {0}: {1}" -f $EventId, $_.Exception.Message)
    }
}

function Get-ReparoPendingRebootEvidence {
    if (-not $script:ReparoIsWindows) {
        try {
            if (Test-Path -LiteralPath '/var/run/reboot-required') {
                $detail = 'Reboot required marker exists'
                if (Test-Path -LiteralPath '/var/run/reboot-required.pkgs') {
                    $packages = @(Get-Content -LiteralPath '/var/run/reboot-required.pkgs' -ErrorAction SilentlyContinue | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    if ($packages.Count -gt 0) { $detail = "Packages require reboot: $($packages -join ', ')" }
                }

                [pscustomobject]@{
                    Source = 'Linux reboot-required marker'
                    Path   = '/var/run/reboot-required'
                    Detail = $detail
                }
            }

            if (Get-Command needs-restarting -CommandType Application -ErrorAction SilentlyContinue) {
                $output = @(needs-restarting -r 2>&1)
                $exitCode = $LASTEXITCODE
                if ($exitCode -eq 1) {
                    [pscustomobject]@{
                        Source = 'needs-restarting'
                        Path   = 'needs-restarting -r'
                        Detail = (($output | ForEach-Object { [string]$_ }) -join '; ')
                    }
                }
            }
        }
        catch {
            $script:ReparoRebootProbeFailed = $true
            Write-ReparoLog ("[WARN] Linux pending reboot check failed: {0}" -f $_.Exception.Message)
        }

        return
    }

    $checks = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )

    try {
        if (Test-Path -LiteralPath $checks[0] -ErrorAction Stop) {
            [pscustomobject]@{
                Source = 'Component Based Servicing'
                Path   = $checks[0]
                Detail = 'Registry key exists'
            }
        }

        if (Test-Path -LiteralPath $checks[1] -ErrorAction Stop) {
            [pscustomobject]@{
                Source = 'Windows Update'
                Path   = $checks[1]
                Detail = 'Registry key exists'
            }
        }

        # PendingFileRenameOperations is intentionally ignored here. Lots of
        # installers leave harmless rename/delete operations behind, and treating
        # that registry value as a Reparo-level pending reboot creates noisy
        # false positives.
    }
    catch {
        $script:ReparoRebootProbeFailed = $true
        Write-ReparoLog ("[WARN] Pending reboot check failed: {0}" -f $_.Exception.Message)
    }
}

function Test-ReparoPendingReboot {
    $evidence = @(Get-ReparoPendingRebootEvidence)

    return ($evidence.Count -gt 0)
}

function Test-ReparoTerminalReceipt($View) {
    if ($View.schema -ne 'reparo-repair/1' -or $View.run_id -cne $script:ReparoLogBaseName -or
        $View.host -ne $env:COMPUTERNAME -or $View.parent.execution_finished -ne $true -or
        $View.parent.reported_status -notin 'COMPLETE','FAILED' -or
        $View.parent.reported_status -ne $script:ReparoFinalStatus -or
        $View.finality.parent_finished -ne $true -or $null -eq $View.workers -or $null -eq $View.records) { return $false }
    foreach ($worker in $View.workers.PSObject.Properties) {
        $id=$worker.Name
        $record=$View.records.PSObject.Properties[$id]
        if ($worker.Value.id -ne $id -or !$record -or $record.Value.id -ne $id -or
            $record.Value.phase -ne 'worker' -or $record.Value.outcome -notin 'command-success','failed') { return $false }
    }
    return $true
}

function Test-ReparoPowerAllowed {
    try {
        if ([Microsoft.Win32.Registry]::GetValue('HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\ProductOptions','ProductType','') -ne 'WinNT') {
            Write-Warning 'Reparo does not automatically restart or shut down a server or an unverified role.'
            return $false
        }
        if (!$script:ReparoPowerReceipt -or ![IO.File]::Exists($script:ReparoPowerReceipt) -or
            ![IO.File]::Exists($script:ReparoLogPath) -or
            [IO.Path]::GetFileName($script:ReparoLogPath) -ne ($script:ReparoLogBaseName+'_'+$script:ReparoFinalStatus+'.log') -or
            !(Test-ReparoTerminalReceipt (Get-Content -LiteralPath $script:ReparoPowerReceipt -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop))) {
            Write-Warning 'Power action skipped. A final log or worker receipt is unverified.'
            return $false
        }
        if ((Get-Process -Name 'winget','setup','TiWorker','UpdateAssistant','Windows10UpgraderApp' -ErrorAction SilentlyContinue) -or
            (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\InProgress')) {
            Write-Warning 'Installer still active. Skipping the power action.'
            return $false
        }
        return $true
    } catch { return $false }
}

# Also compiled into the desktop app. Keep this source compatible with Windows
# PowerShell 5.1. The standalone CLI only compiles it after ERROR_MACHINE_LOCKED.
function Initialize-ReparoLockedPower {
    if ('Reparo.Power.LockedSession' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Principal;

namespace Reparo.Power {
    public static class LockedSession {
        private const int WTSActive = 0, WTSListen = 6, WTSSessionInfoEx = 25;
        private const uint ForceSelf = 2, Restart = 4, PowerOff = 8;
        private const uint TokenAdjustPrivileges = 0x20, TokenQuery = 8, PrivilegeEnabled = 2;
        private const uint PlannedMaintenance = 0x80040001;

        [StructLayout(LayoutKind.Sequential)]
        private struct Session {
            public int Id;
            public IntPtr Station;
            public int State;
        }

        // Prefix of WTSINFOEXW. LogonTime preserves the native union's alignment.
        [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
        private struct LevelOne {
            public int Id, State, Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst=33)] public string Station;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst=21)] public string User;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst=18)] public string Domain;
            public long LogonTime;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct SessionInfo { public int Level; public LevelOne Data; }

        [StructLayout(LayoutKind.Sequential)]
        private struct Luid { public uint Low; public int High; }
        [StructLayout(LayoutKind.Sequential)]
        private struct Privileges { public uint Count; public Luid Id; public uint Attributes; }

        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        [DllImport("wtsapi32.dll", ExactSpelling=true, SetLastError=true)]
        private static extern bool WTSEnumerateSessionsW(IntPtr server, int reserved, int version, out IntPtr rows, out int count);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        [DllImport("wtsapi32.dll", ExactSpelling=true, SetLastError=true)]
        private static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int kind, out IntPtr data, out int size);
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        [DllImport("wtsapi32.dll")]
        private static extern void WTSFreeMemory(IntPtr data);
        [DllImport("advapi32.dll", SetLastError=true)]
        private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
        [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        private static extern bool LookupPrivilegeValue(string system, string name, out Luid id);
        [DllImport("advapi32.dll", SetLastError=true)]
        private static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref Privileges value,
            int length, out Privileges previous, out int used);
        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);
        [DllImport("advapi32.dll", ExactSpelling=true, CharSet=CharSet.Unicode)]
        private static extern int InitiateShutdownW(string machine, string message, uint grace, uint flags, uint reason);

        internal static bool SingleSession(int current, int[] ids, int[] states) {
            if (current <= 0 || ids.Length != states.Length) return false;
            bool seen = false;
            for (int i=0; i<ids.Length; i++) {
                // Session zero is for services. Listeners have no signed-in user.
                if (ids[i] == 0 || states[i] == WTSListen) continue;
                if (ids[i] != current || seen || states[i] != WTSActive) return false;
                seen = true;
            }
            return seen;
        }

        internal static bool LockedOwner(int current, int level, int id, int state, int flags,
                                         string account, string domain, string user) {
            return current > 0 && level == 1 && current == id && state == WTSActive && flags == 0 &&
                !String.IsNullOrWhiteSpace(domain) && !String.IsNullOrWhiteSpace(user) &&
                String.Equals(account, domain + "\\" + user, StringComparison.OrdinalIgnoreCase);
        }

        // This probe is read-only. Refuse even disconnected secondary sessions.
        public static void VerifySession() {
            if (Environment.OSVersion.Version < new Version(6,2))
                throw new InvalidOperationException("Windows cannot reliably identify a locked session.");
            int current;
            using (Process self = Process.GetCurrentProcess()) current = self.SessionId;
            if (current <= 0) throw new InvalidOperationException("A signed-in desktop session is required.");
            IntPtr rows;
            int count;
            if (!WTSEnumerateSessionsW(IntPtr.Zero, 0, 1, out rows, out count))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                int stride = Marshal.SizeOf(typeof(Session));
                int[] ids = new int[count], states = new int[count];
                for (int i=0; i<count; i++) {
                    Session row = (Session)Marshal.PtrToStructure(IntPtr.Add(rows, i*stride), typeof(Session));
                    ids[i] = row.Id;
                    states[i] = row.State;
                }
                if (!SingleSession(current, ids, states))
                    throw new InvalidOperationException("Another session is present or the current session is no longer active.");
            } finally { WTSFreeMemory(rows); }

            IntPtr data;
            int size;
            if (!WTSQuerySessionInformationW(IntPtr.Zero, current, WTSSessionInfoEx, out data, out size))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                if (data == IntPtr.Zero || size < Marshal.SizeOf(typeof(SessionInfo)))
                    throw new InvalidOperationException("Incomplete Windows session information.");
                SessionInfo info = (SessionInfo)Marshal.PtrToStructure(data, typeof(SessionInfo));
                LevelOne row = info.Data;
                using (WindowsIdentity caller = WindowsIdentity.GetCurrent()) {
                    if (!LockedOwner(current, info.Level, row.Id, row.State, row.Flags, caller.Name, row.Domain, row.User))
                        throw new InvalidOperationException("Cannot confirm that your own session is still locked.");
                }
            } finally { WTSFreeMemory(data); }
        }

        internal static uint RetryFlags(string action, int firstResult) {
            if (firstResult != 1271) throw new InvalidOperationException("Only a locked-session refusal permits a retry.");
            if (action == "/r") return ForceSelf | Restart;
            if (action == "/s") return ForceSelf | PowerOff;
            throw new ArgumentException("Unexpected power action.");
        }

        public static int Retry(string action, int firstResult) {
            return RetryChecked(action, firstResult, VerifySession, Submit);
        }

        internal static int RetryChecked(string action, int firstResult, Action verify, Func<uint,int> submit) {
            uint flags = RetryFlags(action, firstResult);
            verify();
            return submit(flags);
        }

        private static int Submit(uint flags) {
            // Temporarily enable only the caller's existing local shutdown right.
            // Never request SHUTDOWN_FORCE_OTHERS. Windows checks for other users
            // again at the handoff, including anyone who just signed in.
            Privileges requested = new Privileges { Count=1, Attributes=PrivilegeEnabled };
            if (!LookupPrivilegeValue(null, "SeShutdownPrivilege", out requested.Id))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            IntPtr token;
            using (Process self = Process.GetCurrentProcess()) {
                if (!OpenProcessToken(self.Handle, TokenAdjustPrivileges | TokenQuery, out token))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            try {
                int bytes = Marshal.SizeOf(typeof(Privileges)), used;
                Privileges previous;
                bool ok = AdjustTokenPrivileges(token, false, ref requested, bytes, out previous, out used);
                int error = Marshal.GetLastWin32Error();
                if (!ok || error != 0) throw new Win32Exception(error);
                try {
                    return InitiateShutdownW(null, "Reparo maintenance completed.", 0, flags, PlannedMaintenance);
                } finally {
                    if (previous.Count != 0) {
                        Privileges unused;
                        if (!AdjustTokenPrivileges(token, false, ref previous, bytes, out unused, out used) ||
                            Marshal.GetLastWin32Error() != 0)
                            throw new InvalidOperationException("Unable to restore the shutdown privilege after the request.");
                    }
                }
            } finally { CloseHandle(token); }
        }
    }
}
'@
}

function Invoke-ReparoPowerCountdown {
    param([ValidateSet('/r','/s')][string]$Action)
    # Windows implicitly forces app closure with a positive shutdown timeout.
    # Keep the grace period here and recheck installers before the handoff.
    # -AllowReboot can set $ForceReboot after a pending restart was detected.
    # Only the original, explicitly bound switch can authorize forced closure.
    $requested=if ($Action -eq '/r') { 'ForceReboot' } else { 'ForceShutdown' }
    $explicit=$script:ReparoBoundParameters.ContainsKey($requested) -and [bool]$script:ReparoBoundParameters[$requested]
    if ($explicit) { Write-Info 'Save your work. If locked, this action can close your apps and discard unsaved changes.' }
    if (Test-ReparoInteractiveSkip) { Write-Info 'Press Esc to cancel the power action.' }
    for ($second=0; $second -lt 30; $second++) {
        if (Read-ReparoSkipKey) { Write-ReparoLog '[POWER] Cancelled with Esc.'; Write-Info 'Power action cancelled.'; return }
        Start-Sleep -Seconds 1
    }
    if (Read-ReparoSkipKey) { Write-ReparoLog '[POWER] Cancelled with Esc.'; Write-Info 'Power action cancelled.'; return }
    if (!(Test-ReparoPowerAllowed)) { Write-ReparoLog '[POWER] Final check declined the power action.'; return }
    $PSNativeCommandUseErrorActionPreference=$false # Inspect the native result even in strict PowerShell 7 sessions.
    & (Join-Path ([Environment]::SystemDirectory) 'shutdown.exe') $Action /t 0 /c "Reparo maintenance completed." /d p:4:1 | Out-Null
    $code=$LASTEXITCODE
    if ($explicit -and $code -eq 1271) {
        Write-ReparoLog "[POWER] Windows returned 1271 for $Action. Checking the locked session."
        try {
            Initialize-ReparoLockedPower
            if (!(Test-ReparoPowerAllowed)) {
                Write-ReparoLog '[POWER] Locked retry skipped. Final checks no longer passed.'
                $script:ReparoPowerFailed=$true
                return
            }
            if (Read-ReparoSkipKey) {
                Write-ReparoLog '[POWER] Locked retry cancelled with Esc.'
                Write-Info 'Power action cancelled.'
                return
            }
            $code=[Reparo.Power.LockedSession]::Retry($Action,$code)
            if ($code -eq 0) { Write-ReparoLog "[POWER] Windows accepted the locked-session retry for $Action." }
        } catch {
            $reason=$_.Exception.GetBaseException().Message
            Write-Warning "Locked power action stopped (1271). $reason"
            Write-ReparoLog "[POWER] Locked power action stopped (1271). $reason"
            $script:ReparoPowerFailed=$true
            return
        }
    }
    if ($code -ne 0) {
        Write-Warning "Windows declined the power action (exit $code)."
        Write-ReparoLog "[POWER] Windows declined the power action (exit $code)."
        $script:ReparoPowerFailed=$true
    }
}

function Invoke-ReparoForcedReboot {
    if (-not $ForceReboot) {
        return
    }

    if ($Preview) {
        Write-Info 'Preview: would reboot the computer after Reparo finishes.'
        Write-ReparoLog '[PREVIEW] ForceReboot requested; would reboot the computer after Reparo finishes.'
        return
    }

    if (-not (Test-ReparoPowerAllowed)) { return }
    Write-Warning 'ForceReboot requested; restarting the computer in 30 seconds.'
    Write-ReparoLog '[REBOOT] ForceReboot requested; restarting the computer in 30 seconds.'
    Write-ReparoEventLog -EventId 1301 -EntryType Warning -Message @"
Reparo forced reboot requested.

Computer: $env:COMPUTERNAME
PID: $PID
Mode: $mode
Log: $script:ReparoLogPath
"@

    Invoke-ReparoPowerCountdown -Action '/r'
}

function Invoke-ReparoForcedShutdown {
    if (-not $ForceShutdown) {
        return
    }

    if ($Preview) {
        Write-Info 'Preview: would shut down the computer after Reparo finishes.'
        Write-ReparoLog '[PREVIEW] ForceShutdown requested; would shut down the computer after Reparo finishes.'
        return
    }

    if (-not (Test-ReparoPowerAllowed)) { return }
    Write-Warning 'ForceShutdown requested; shutting down the computer in 30 seconds.'
    Write-ReparoLog '[SHUTDOWN] ForceShutdown requested; shutting down the computer in 30 seconds.'
    Write-ReparoEventLog -EventId 1302 -EntryType Warning -Message @"
Reparo forced shutdown requested.

Computer: $env:COMPUTERNAME
PID: $PID
Mode: $mode
Log: $script:ReparoLogPath
"@

    Invoke-ReparoPowerCountdown -Action '/s'
}

function Invoke-ReparoSignOutRequest {
    $shutdownPath = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::System)) 'shutdown.exe'
    if (-not (Test-Path -LiteralPath $shutdownPath -PathType Leaf)) {
        throw 'The Windows system shutdown.exe command is unavailable; sign-out was not requested.'
    }
    # /l acts only on this process's current logon session. Do not add /f,
    # /m, /t or a session target: -Force selects maintenance, not forced logoff.
    & $shutdownPath /l | Out-Null
    return $LASTEXITCODE
}

function Invoke-ReparoSignOut {
    if (-not $SignOut) { return }
    if ($null -eq $script:ReparoSignOutContext) {
        throw '-SignOut has no verified starting session; refusing to request sign-out.'
    }

    $context = Get-ReparoSignOutContext
    Assert-ReparoSignOutContext -Context $context -ExpectedContext $script:ReparoSignOutContext
    if ($Preview) {
        Write-Info ("Preview: would request Windows sign-out for the invoking user in session {0} after maintenance and reporting finish." -f $context.SessionId)
        Write-ReparoLog ("[PREVIEW] SignOut requested; would sign out the invoking desktop session {0}. No applications would be forced closed." -f $context.SessionId)
        return
    }

    # All maintenance receipts/reporting have already finished. Record intent
    # first because a successful request can terminate this very process.
    Write-Warning ("Maintenance finished; requesting Windows sign-out for the invoking user in session {0}. Applications may block or cancel sign-out." -f $context.SessionId)
    Write-ReparoLog ("[SIGNOUT] Requesting Windows sign-out for the invoking desktop session {0}; applications are not forced closed." -f $context.SessionId)
    Write-ReparoEventLog -EventId 1303 -EntryType Warning -Message ("Reparo maintenance finished; Windows sign-out requested for invoking session {0}. Log: {1}" -f $context.SessionId, $script:ReparoLogPath)
    $signOutExitCode = Invoke-ReparoSignOutRequest
    if ($signOutExitCode -ne 0) {
        throw "Windows sign-out request failed with exit code $signOutExitCode. Maintenance results remain in the finalized log."
    }
}

function Finalize-ReparoLogFile {
    param(
        [Parameter(Mandatory)][string]$Status
    )

    if ([string]::IsNullOrWhiteSpace($Status)) {
        $Status = 'COMPLETE'
    }

    $finalPath = Join-Path $LogRoot ($script:ReparoLogBaseName + "_{0}.log" -f $Status)
    $hadLog = Test-Path -LiteralPath $script:ReparoLogPath

    try {
        if ($hadLog -and ($script:ReparoLogPath -ne $finalPath)) {
            Move-Item -LiteralPath $script:ReparoLogPath -Destination $finalPath -Force
            $script:ReparoLogPath = $finalPath
        }

        if ($hadLog) {
            $script:ReparoLogFinalized = $true
        }
    }
    catch {
        Write-Warning "Failed to finalize log file name: $($_.Exception.Message)"
        return
    }

    if ($hadLog) {
        Write-ReparoConsole ("Final log: {0}" -f $script:ReparoLogPath) Cyan
        Write-ReparoLog ("[SUMMARY] Final log renamed to: {0}" -f $script:ReparoLogPath)
    }

    Close-ReparoSyslogConnection
}

function Complete-ReparoUtilityLog {
    param([string]$Status = 'COMPLETE')

    if (Test-Path -LiteralPath $script:ReparoLogPath) {
        Finalize-ReparoLogFile -Status $Status
    }
}

trap {
    try {
        if (-not [string]::IsNullOrWhiteSpace($script:ReparoLogPath) -and -not $script:ReparoLogFinalized -and (Test-Path -LiteralPath $script:ReparoLogPath)) {
            Write-ReparoLog ("[ERROR] Unhandled terminating error: {0}" -f $_.Exception.Message)
            Finalize-ReparoLogFile -Status 'FAILED'
        }
    }
    catch {
        Write-Warning "Failed to finalize Reparo log after unhandled error: $($_.Exception.Message)"
    }

    break
}

Initialize-ReparoSyslog -Target $Syslog -Bound:($PSBoundParameters.ContainsKey('Syslog'))

function Get-ReparoRunningProcessInfo {
    param(
        [int[]]$ExcludeProcessIds = @()
    )

    $excludeSet = New-Object System.Collections.Generic.HashSet[int]
    foreach ($processId in $ExcludeProcessIds) {
        $null = $excludeSet.Add([int]$processId)
    }

    $processes = @(
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
            Where-Object {
                $_.Name -in @('powershell.exe', 'pwsh.exe') -and
                -not $excludeSet.Contains([int]$_.ProcessId) -and
                $_.CommandLine -and
                $_.CommandLine -notmatch '(?i)(^|\s)-Command(\s|$)' -and
                $_.CommandLine -match '(?i)(^|\s)-File\s+["'']?[^"'']*Reparo\.ps1(["''\s]|$)' -and
                $_.CommandLine -notmatch '(?i)(^|\s)-Kill(\s|$)'
            }
    )

    foreach ($process in $processes) {
        [pscustomobject]@{
            PID         = [int]$process.ProcessId
            Name        = $process.Name
            CommandLine = [string]$process.CommandLine
            LogPath     = (Get-ReparoLogPathForPid -ProcessId ([int]$process.ProcessId))
            Running     = [bool](Get-Process -Id ([int]$process.ProcessId) -ErrorAction SilentlyContinue)
        }
    }
}

function Get-ReparoLogPathForPid {
    param(
        [Parameter(Mandatory)][int]$ProcessId
    )

    $patterns = @(
        "reparo_*_${ProcessId}_*_RUNNING.log"
        "reparo_*_${ProcessId}_*.log"
    )

    foreach ($pattern in $patterns) {
        $match = Get-ChildItem -LiteralPath $LogRoot -File -Filter $pattern -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        if ($match) { return $match.FullName }
    }

    return $null
}

function Get-ReparoOutcomeLedger {
    if (-not (Get-Variable ReparoOutcomeLedger -Scope Script -ErrorAction SilentlyContinue)) {
        $source = $null
        if ($script:ReparoSourcePath -and (Test-Path -LiteralPath $script:ReparoSourcePath)) {
            try { $source = (Get-FileHash -LiteralPath $script:ReparoSourcePath -Algorithm SHA256 -ErrorAction Stop).Hash } catch { }
        }
        $script:ReparoOutcomeLedger = [ordered]@{
            schema = 'reparo-repair/1'; run_id = $script:ReparoLogBaseName
            host = $env:COMPUTERNAME; platform = 'windows'; as_of = [DateTime]::UtcNow.ToString('o')
            source = @{ version = $script:ReparoVersion; sha256 = $source }
            parent = @{ exit_code = $null; requested_exit_code = $null; reported_status = 'RUNNING'; execution_finished = $false }
            records = @{}; commands = @{}; workers = @{}; coverage = @()
            evidence_health = 'complete'; publication_errors = @()
            consequences = @{ os_reboot = 'unknown'; installer_restart = 'unknown'; app_activation = 'unknown'; service_restart = 'unknown' }
            telemetry = @{ delivery = 'unverified' }
        }
    }
    return $script:ReparoOutcomeLedger
}

function Get-ReparoOutcomeId {
    param([string]$Value)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Value))).Replace('-', '').Substring(0, 24).ToLowerInvariant()) }
    finally { $sha.Dispose() }
}

# A display-only projection. Receipts remain the authority for outcomes.
function Write-ReparoActivity {
    param([string]$Stage,[string]$Label,[string]$Worker='')
    if (!$script:ReparoDesktopPreview -or !$script:ReparoActivity) { return }
    try {
        $a=$script:ReparoActivity
        $clean=([string]$Label -replace '[\x00-\x1f\x7f]',' ').Trim()
        $clean=$clean.Substring(0,[Math]::Min(140,$clean.Length))
        $a.at=[datetime]::UtcNow.ToString('o')
        if($Stage -ne 'Result') {
            $a.stage=$Stage; $a.label=$clean; $a.worker=$Worker
        }
        foreach ($name in 'Updated','Skipped','Failed','Pending') {
            $a[$name]=$script:ReparoSummary[$name].Count
        }
        $a.history=@(@($a.history)+@((Get-Date -Format 'HH:mm:ss')+'   '+$clean) | Select-Object -Last 24)
        [void](Write-ReparoAtomicJson -Path (Join-Path $LogRoot ($script:ReparoLogBaseName+'_activity.json')) -Value $a)
    } catch { } # UI failure cannot interrupt an installer.
}

function Write-ReparoAtomicJson {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Value)
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        $json = ConvertTo-Json -InputObject $Value -Depth 30
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = [IO.File]::Open($temporary, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
        try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
        return $Path
    }
    finally { if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) } }
}

function Save-ReparoReceipt {
    param([string]$Name, [Parameter(Mandatory)]$Value)
    $ledger = Get-ReparoOutcomeLedger
    $primary = Join-Path $LogRoot ($ledger.run_id + '_' + $Name + '.json')
    try { return Write-ReparoAtomicJson -Path $primary -Value $Value }
    catch {
        $ledger.evidence_health = 'degraded'
        $ledger.publication_errors += $_.Exception.Message
        try {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('Reparo-receipts-' + $PID)
            [void][IO.Directory]::CreateDirectory($root)
            $fallback = Join-Path $root ($ledger.run_id + '_' + $Name + '.json')
            $saved = Write-ReparoAtomicJson -Path $fallback -Value $Value
            [Console]::Error.WriteLine('Reparo evidence publication degraded; retained receipt: ' + $saved)
            return $saved
        }
        catch {
            $ledger.evidence_health = 'unavailable'
            $ledger.publication_errors += $_.Exception.Message
            [Console]::Error.WriteLine('Reparo could not persist receipt ' + $Name + '; outcome retained in memory only: ' + $_.Exception.Message)
            return $null
        }
    }
}

function Add-ReparoOutcome {
    param([string]$Id, [string]$Backend, [string]$Package, [string]$Scope = 'current-context',
          [string]$Phase = 'package', [string]$Outcome, [string]$Reason,
          $ExitCode = $null, [string]$OldVersion, [string]$NewVersion,
          [string]$Effect = 'unknown', [string]$CaptureHealth = 'complete', [string[]]$Evidence = @(), [string]$CodeKind = 'native-exit', [string]$Identity)
    $ledger = Get-ReparoOutcomeLedger
    if (-not $Id) { $identityKey = if ($Identity) { $Identity } else { $Package }; $Id = Get-ReparoOutcomeId "$Backend|$identityKey|$Scope|$Phase" }
    $code = $null
    if ($null -ne $ExitCode) {
        $number = [long]$ExitCode
        $unsigned = $number -band 4294967295L
        $code = @{ kind = $CodeKind; value = $number; unsigned = $unsigned; hex = ('0x{0:X8}' -f $unsigned) }
    }
    $record = [ordered]@{
        id = $Id; occurrence_id = ($ledger.run_id + ':' + $Id); signature = (Get-ReparoOutcomeId "$Backend|$Package|$Scope|$Phase|$Outcome|$ExitCode"); backend = $Backend; package = $Package; package_id = $Identity; identity_basis = $(if ($Identity) { 'manager-id' } else { 'display-fallback' }); scope = $Scope; phase = $Phase
        outcome = $Outcome; reason = $Reason; cause = 'unknown'; code = $code
        delta = @{ effect = $Effect; old = $OldVersion; new = $NewVersion }
        capture_health = $CaptureHealth; evidence = @($Evidence)
        next_action = 'Inspect retained evidence; do not repeat maintenance to repair its report.'
    }
    $ledger.records[$Id] = $record
    [void](Save-ReparoReceipt -Name ('event-' + [guid]::NewGuid().ToString('N')) -Value $record)
}

function Add-ReparoLegacyOutcome {
    param([string]$Bucket, [string]$Software, [string]$CurrentVersion, [string]$Version, [string]$Method, [string]$Reason, [string]$PackageId, [switch]$Excluded)
    # The legacy Updated bucket contains advertised versions and section rows.
    # It establishes a reported command success, never an independently observed delta.
    $outcome = switch ($Bucket) { Updated { 'command-success' }; Failed { 'failed' }; Pending { 'pending' }; default { 'coverage' } }
    if ($Reason -match 'worker status:') { return }
    elseif ($Bucket -eq 'Skipped' -and $Reason -like 'No verified prompt-free user installer*') { $outcome = 'blocked' }
    elseif ($Bucket -eq 'Skipped' -and ($Excluded -or $Reason -like 'Version locked*')) { $outcome = 'skipped' }
    elseif ($Bucket -eq 'Skipped' -and $Reason -match '(?i)denied|blocked|manual|in use|cannot|could not|privilege|sudo|elevat|lock|protected|unconfirmed') { $outcome = 'blocked' }
    Add-ReparoOutcome -Backend $Method -Package $Software -Identity $PackageId -Outcome $outcome -Reason $Reason
}

function Read-ReparoWorkerStatus {
    param([Parameter(Mandatory)]$Worker, [Parameter(Mandatory)][string]$Path)
    Assert-ReparoWindowsPathHasNoReparsePoint -Path $Path
    if ((Get-Item -LiteralPath $Path -ErrorAction Stop).Length -gt 1MB) { throw 'Terminal worker receipt exceeds its size limit.' }
    $status = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($worker.PSObject.Properties['format'] -and $worker.format -eq 'legacy-exit-only' -and $status.PSObject.Properties['ExitCode']) {
        $status | Add-Member -NotePropertyName schema -NotePropertyValue 'reparo-worker/1'
        $status | Add-Member -NotePropertyName worker_id -NotePropertyValue $worker.id
        $status | Add-Member -NotePropertyName state -NotePropertyValue terminal
        $status | Add-Member -NotePropertyName capture_health -NotePropertyValue degraded
        $status | Add-Member -NotePropertyName reason -NotePropertyValue 'Legacy worker exit retained; original identity/capture evidence unavailable.'
    }
    if ($status.schema -ne 'reparo-worker/1' -or $status.worker_id -ne $worker.id -or $status.state -ne 'terminal') { throw 'Missing or mismatched terminal worker receipt.' }
    if ($worker.PSObject.Properties['pid'] -and $null -ne $worker.pid) {
        if (-not $status.PSObject.Properties['pid'] -or $status.pid -ne $worker.pid) { throw 'Terminal worker process identity mismatch.' }
        if ($worker.created_utc -and ([datetime]$status.created_utc).ToUniversalTime().Ticks -ne ([datetime]$worker.created_utc).ToUniversalTime().Ticks) { throw 'Terminal worker creation identity mismatch; possible PID reuse.' }
        if (-not $status.PSObject.Properties['identity'] -or -not $status.identity.verified -or $status.identity.sid -ne $worker.expected_sid -or $status.identity.session -ne $worker.expected_session) { throw 'Terminal worker owner/session evidence is unverified.' }
    }
    return $status
}

function Get-ReparoRepairView {
    param([Parameter(Mandatory)]$Ledger, [string]$Root = $LogRoot)
    # A read-only as-of view: worker results replace pending by stable ID; the
    # stored parent exit and original snapshot are never rewritten by Status.
    $copy = $Ledger | ConvertTo-Json -Depth 30 | ConvertFrom-Json
    $records = @($copy.records.PSObject.Properties | ForEach-Object { $_.Value })
    foreach ($workerProperty in $copy.workers.PSObject.Properties) {
        $worker = $workerProperty.Value
        $record = $records | Where-Object id -EQ $worker.id | Select-Object -First 1
        if (-not $record) { continue }
        try {
            $path = $worker.status_path
            if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $Root $path }
            if (-not (Test-Path -LiteralPath $path) -and $worker.PSObject.Properties['fallback_path'] -and (Test-Path -LiteralPath $worker.fallback_path)) { $path = $worker.fallback_path }
            $status = Read-ReparoWorkerStatus -Worker $worker -Path $path
            # Index the receipt actually used, including valid legacy fallback receipts.
            $record.evidence = @(if ($worker.PSObject.Properties['fallback_path'] -and $path -eq $worker.fallback_path) { $path } else { $worker.status_path })
            $record.outcome = if ($null -eq $status.ExitCode) { 'unknown' } elseif ($status.ExitCode -eq 0) { 'command-success' } else { 'failed' }
            $record.reason = $status.reason
            $record.capture_health = $status.capture_health
            if ($null -ne $status.ExitCode) {
                $unsigned = [long]$status.ExitCode -band 4294967295L
                $record.code = @{ value = $status.ExitCode; unsigned = $unsigned; hex = ('0x{0:X8}' -f $unsigned) }
            }
        }
        catch { $record.reason = 'Await valid terminal worker receipt; cause unknown. ' + $_.Exception.Message }
    }
    foreach ($record in $records) {
        $missing = @()
        foreach ($reference in $record.evidence) {
            $path = if ($reference -is [string]) { $reference } else { $reference.path }
            if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $Root $path }
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $missing += $path }
        }
        if ($missing.Count) { $record.capture_health = 'degraded'; $record | Add-Member -NotePropertyName missing_evidence -NotePropertyValue $missing -Force }
    }
    # Keep failed command receipts and codes. Count the terminal app once.
    $terminal=@{}
    foreach ($item in $records) {
        if ($item.phase -eq 'package' -and $item.package_id -and $item.backend -match '^winget' -and $item.outcome -in 'failed','changed','blocked','pending') {
            $source=if ($item.backend -in @('winget/msstore','Winget(msstore)')) { 'msstore' } else { 'winget' }
            $terminal["$source/$($item.package_id)"]=$true
        }
    }
    foreach ($item in $records) {
        if ($item.phase -eq 'command' -and $item.outcome -eq 'failed' -and
            $item.backend -match '^Winget(\(msstore\))?:(.+)$') {
            $source=if ($Matches[1]) { 'msstore' } else { 'winget' }
            if ($terminal["$source/$($Matches[2])"]) { $item.outcome='attempt' }
        }
    }
    if ($copy.evidence_health -ne 'complete') {
        $records += [pscustomobject]@{ id='capture-health'; backend='evidence'; package='capture'; scope='run'; phase='publication'; outcome='unknown'; reason='Evidence publication degraded; inspect retained receipts. Cause unknown.'; cause='unknown'; code=$null; delta=@{effect='unknown';old=$null;new=$null}; capture_health=$copy.evidence_health; evidence=@();next_action='Inspect retained local evidence; do not repeat maintenance to repair reporting.' }
    }
    $attention = @($records | Where-Object { $_.outcome -in @('failed','blocked','pending','unknown','staged','warning') -or $_.capture_health -ne 'complete' } | Sort-Object @{Expression={switch ($_.outcome) { failed {0};unknown {1};blocked {2};pending {3};staged {4};default {5} }}},id)
    $coverage = @($records | Where-Object outcome -EQ 'coverage')
    $gaps = @($records | Where-Object capture_health -NE 'complete').Count
    if ($copy.evidence_health -ne 'complete') { $gaps++ }
    $pending = @($records | Where-Object outcome -In @('pending','unknown','staged')).Count
    $blocked = @($records | Where-Object outcome -EQ 'blocked').Count
    $failed = @($records | Where-Object outcome -EQ 'failed').Count
    $settled = $copy.parent.execution_finished -and $pending -eq 0 -and $blocked -eq 0 -and $gaps -eq 0
    $manifest = @{}
    foreach ($record in $records) {
        foreach ($reference in $record.evidence) {
            $path = if ($reference -is [string]) { $reference } else { $reference.path }
            if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $Root $path }
            try {
                $file=Get-Item -LiteralPath $path -ErrorAction Stop
                $rootUri=[Uri]([IO.Path]::GetFullPath($Root).TrimEnd('\')+'\')
                $relative=[Uri]::UnescapeDataString($rootUri.MakeRelativeUri([Uri]$file.FullName).ToString())
                $manifest[$relative]=@{path=$relative;bytes=$file.Length;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash}
            } catch { $manifest[$path]=@{path=$path;bytes=$null;sha256=$null;missing=$true} }
        }
    }
    $copy | Add-Member -NotePropertyName evidence_manifest -NotePropertyValue @($manifest.Values) -Force
    $copy | Add-Member -NotePropertyName evidence_root -NotePropertyValue $Root -Force
    $copy.as_of = [DateTime]::UtcNow.ToString('o')
    $copy | Add-Member -NotePropertyName finality -NotePropertyValue @{ parent_finished = $copy.parent.execution_finished; settled = $settled } -Force
    $copy | Add-Member -NotePropertyName attention -NotePropertyValue $attention -Force
    $copy | Add-Member -NotePropertyName counts -NotePropertyValue @{
        confirmed_changes = @($records | Where-Object { $_.delta.effect -eq 'version-change' }).Count
        command_success = @($copy.commands.PSObject.Properties | Where-Object { $null -ne $_.Value.exit_code -and $_.Value.exit_code -eq 0 }).Count
        legacy_success_receipts = @($records | Where-Object { $_.outcome -eq 'command-success' -and $_.phase -eq 'package' }).Count
        failed = $failed; blocked = $blocked; pending_unknown = $pending; evidence_gaps = $gaps; coverage = $coverage.Count
        workloads_preserved = @($records | Where-Object { $_.backend -eq 'WSL' -and $_.phase -eq 'lifecycle' -and $_.outcome -eq 'coverage' }).Count
    } -Force
    return $copy
}

function Get-ReparoRepairLines {
    param([Parameter(Mandatory)]$View, [string]$RepairPath, [int]$MaximumGroups = 2)
    $c = $View.counts
    $state = if ($View.parent.reported_status -eq 'PREVIEW') { 'PREVIEW' } elseif ($c.failed -or $c.blocked -or $c.pending_unknown -or $c.evidence_gaps) { 'NEEDS ATTENTION' } elseif ($View.attention.Count) { 'SETTLED WITH WARNINGS' } else { 'SETTLED' }
    $reference = if ($RepairPath) { $RepairPath } else { 'unavailable; receipt publication failed' }
    $lead = @($View.attention | Select-Object -First 1)
    $attentionText = if ($lead.Count) { ($lead[0].package + ': ' + $lead[0].reason) -replace '\s+', ' ' } else { 'No repair actions identified in this run.' }
    if ($attentionText.Length -gt 140) { $attentionText = $attentionText.Substring(0,137) + '...' }
    $next = if ($c.failed -or $c.blocked -or $c.pending_unknown -or $c.evidence_gaps) { 'Inspect the attention evidence; await pending work before any retry.' } elseif ($View.attention.Count) { 'Review the warning evidence; no maintenance retry is implied.' } else { 'No repair action is required for the recorded outcomes.' }
    $human = @(
        "REPARO - $state"
        ('  Changes confirmed : {0} | Commands: {1} | Package receipts: {2}; deltas may be unknown' -f $c.confirmed_changes, $c.command_success, $c.legacy_success_receipts)
        ('  Review records    : {0} failed | {1} blocked | {2} pending/unknown' -f $c.failed, $c.blocked, $c.pending_unknown)
        ('  Attention         : {0}' -f $attentionText)
        ('  Evidence gaps     : {0} | Coverage: {1} | Workloads preserved: {2}' -f $c.evidence_gaps, $c.coverage, $c.workloads_preserved)
        ('  Restart/activation: OS {0}; installer {1}; app {2}; service restart {3}' -f $View.consequences.os_reboot, $View.consequences.installer_restart, $View.consequences.app_activation, $View.consequences.service_restart)
        ('  Next              : ' + $next)
        "  Repair handoff    : $reference"
    )
    $brief = @('REPARO-REPAIR-HANDOFF/1 | {0} / {1} / Reparo {2}' -f $View.host, $View.run_id, $View.source.version)
    foreach ($item in @($View.attention | Select-Object -First $MaximumGroups)) {
        $reason = ($item.reason -replace '\s+', ' ').Trim()
        if ($reason.Length -gt 180) { $reason = $reason.Substring(0, 177) + '...' }
        $code = if ($item.code) { ' [' + $item.code.value + '/' + $item.code.hex + ']' } else { '' }
        $brief += '{0} {1}/{2}: {3}; {4}{5}; cause unknown' -f $item.id, $item.backend, $item.package, $item.outcome, $reason, $code
    }
    if ($View.attention.Count -eq 0) { $brief += 'No repair actions identified in this run; coverage exceptions: ' + $c.coverage }
    $overflow = [Math]::Max(0, $View.attention.Count - $MaximumGroups)
    if ($overflow) { $brief += "+$overflow groups in complete repair file" }
    $asOf = if ($View.as_of -is [datetime]) { $View.as_of.ToUniversalTime().ToString('o') } else { [string]$View.as_of }
    $brief += "Evidence/repair: $reference | as-of $asOf"
    return @{ Human = $human; Brief = $brief }
}

function Get-ReparoRunReport {
    param([Parameter(Mandatory)]$View)
    # A package outcome supersedes its matching execution evidence for display only.
    # Keep the complete ledger, event ids and compact repair handoff intact.
    $records = @($View.records.PSObject.Properties | ForEach-Object { $_.Value })
    $names = @{}
    $packages = @{}
    foreach ($row in $records | Where-Object phase -NE 'command') {
        $id = if ($row.package_id) { $row.package_id } else { $row.package }
        $key = "$($row.backend)|$id"
        if ($row.phase -eq 'package') { $names[$key] = $row.package }
        # A reconciled package result outranks a worker's process exit.
        if ($row.phase -eq 'package' -or -not $packages.ContainsKey($key)) { $packages[$key] = $row }
    }
    foreach ($row in $records | Where-Object phase -EQ 'command') {
        if ($row.outcome -eq 'command-success') { continue }
        $key = "$($row.backend)|$($row.package)"
        if ($row.backend -match '^Winget(?<store>\(msstore\))?:(?<id>.+)$') {
            $manager = if ($Matches.store) { 'winget/msstore' } else { 'winget' }
            $key = "$manager|$($Matches.id)"
        }
        if (-not $packages.ContainsKey($key)) { $packages[$key] = $row }
    }
    $groups = [ordered]@{ Updated=@(); Failed=@(); Blocked=@(); 'Restart app'=@(); 'Unavailable tools'=@(); Skipped=@(); 'Pending or unverified'=@() }
    $distros = @{}
    $actions = @{}
    foreach ($key in @($packages.Keys | Sort-Object)) {
        $row = $packages[$key]
        $name = if ($names[$key]) { $names[$key] } else { $row.package }
        $name = "$name [$($row.backend)]"
        $why = if ($row.reason) { $row.reason -replace '\s+',' ' } else { 'No reason recorded. Inspect the run log.' }
        if ($row.outcome -eq 'changed' -and $row.delta.effect -eq 'version-change') {
            if ($row.backend -match '^(?:WslApt|apt):(.+)$') {
                $distros[$Matches[1]] += 1
            } else { $groups.Updated += "$name  $($row.delta.old) -> $($row.delta.new)" }
            continue
        }
        if ($row.outcome -eq 'command-success' -and $row.phase -in @('package','worker')) {
            $groups.Updated += "$name  (reported by updater)"
            continue
        }
        if ($row.backend -eq 'wsl/apt' -and $why -like 'apt commands succeeded*') { continue }
        $group = switch ($row.outcome) {
            failed { 'Failed' }
            blocked { 'Blocked' }
            coverage { if ($why -like 'optional executable absent*') { 'Unavailable tools' } else { 'Skipped' } }
            skipped { 'Skipped' }
            pending { if ($why -like 'Application restart required*') { 'Restart app' } else { 'Pending or unverified' } }
            default { 'Pending or unverified' }
        }
        $groups[$group] += "$name  -  $why"
        $action = switch -Regex ($why) {
            'SHA-256 mismatch' { 'Wait for a matching publisher download and WinGet manifest. Keep hash verification on.'; break }
            'Application restart required' { 'Fully quit and reopen the app, then check again.'; break }
            'Installed version unverified' { 'Refresh inventory before retrying.'; break }
            'non-elevated|user scope' { 'Run in the signed-in user session.'; break }
            'Select Parsec individually' { 'Choose Parsec in the dashboard or run reparo -App winget:Parsec.Parsec.'; break }
            'Open Parsec locally' { 'Verify the build in Parsec settings.'; break }
            'maintenance service or administrator' { 'Check the Reparo maintenance service.'; break }
            'Remote access protected' { 'Wait for remote sessions to finish before updating locally.'; break }
            'publisher|manual uninstall|manual update' { 'Use the publisher updater.'; break }
            'running|in use' { 'Save work and close the app before retrying.'; break }
            'prompt-free' { 'Review in an administrator terminal before retrying.'; break }
            'not elevated|administrator privileges required' { 'Run with administrator permission.'; break }
            'pending|worker|receipt' { 'Check the worker result before retrying.'; break }
            'locked|protected|excluded|absent|preview only|not applicable|not selected' { break }
            default { if ($group -ne 'Skipped') { 'Review the run log before retrying.' } }
        }
        if ($action) { $actions[$action] = @($actions[$action]) + @($name) }
    }
    foreach ($distro in @($distros.Keys | Sort-Object)) {
        $groups.Updated += ('{0}  -  {1} dependency update(s) confirmed' -f $distro,$distros[$distro])
    }
    $reboot = switch ($View.consequences.os_reboot) {
        'new' { 'Yes (detected during this run)' }
        'pre-existing' { 'Yes (already pending)' }
        'not-observed' { 'No pending restart detected' }
        default { 'Unknown' }
    }
    "Pending reboot  |  $reboot"
    foreach ($label in $groups.Keys) {
        if ($label -notin 'Updated','Failed','Skipped' -and -not $groups[$label]) { continue }
        $label
        if (-not $groups[$label]) { '  None' }
        foreach ($line in $groups[$label]) { "  $line" }
    }
    'Recommended actions'
    if ($reboot -like 'Yes*') { '  Save work and restart when convenient.' }
    if ($reboot -eq 'Unknown') { '  Check restart status manually.' }
    if (-not $actions.Count -and $reboot -like 'No*') { '  None' }
    foreach ($action in @($actions.Keys | Sort-Object)) {
        '  {0}  {1}' -f $action, (($actions[$action] | Where-Object { $_ } | Sort-Object -Unique) -join ', ')
    }
}

function Write-ReparoRepairSummary {
    $ledger = Get-ReparoOutcomeLedger
    if ($script:ReparoDesktopPreview) {
        Save-ReparoConsumedRules
        $ledger['desktop_report'] = $script:ReparoSummary
        $ledger['desktop_sources'] = $script:ReparoDesktopSources
        $ledger['package_checks'] = $script:ReparoPackageChecks
        $ledger['desktop_consumed'] = $script:ReparoConsumedRules
    }
    $ledger.parent.execution_finished = $true
    $ledger.parent.reported_status = $script:ReparoFinalStatus
    $ledger.parent.requested_exit_code = if ($script:ReparoFinalStatus -eq 'FAILED') { 1 } else { 0 }
    # No self-observed OS parent exit exists while this process is still running.
    $ledger.telemetry.delivery = if ($script:ReparoSyslogFailureReported) { 'failed' } else { 'unverified' }
    if ($script:ReparoSyslogFailureReported) { Add-ReparoOutcome -Backend telemetry -Package delivery -Phase reporting -Outcome warning -Reason 'Syslog delivery failed; local evidence retained. Endpoint cause unknown.' }
    $view = Get-ReparoRepairView -Ledger $ledger
    $script:ReparoMaintenanceBlocked = [bool]($view.counts.blocked -gt 0 -or $view.counts.pending_unknown -gt 0)
    $path = Save-ReparoReceipt -Name 'repair' -Value $view
    # Publishing can degrade evidence independently from maintenance. Recompute
    # both outputs from exactly the body subsequently written to the fallback.
    if ($ledger.evidence_health -ne $view.evidence_health) {
        $view = Get-ReparoRepairView -Ledger $ledger
        $path = Save-ReparoReceipt -Name 'repair' -Value $view
    }
    $script:ReparoPowerReceipt=$path
    # Correlate the typed remote projection with this local repair file. A logging
    # failure must never alter the repair receipt or trigger a second update.
    try {
        $desktopPath = if ($script:ReparoDesktopPreview) { $PSScriptRoot } else { $null }
        $snapshot = Get-ReparoDiagnosticSnapshot -View $view -RunMode $(if ($App) {'SELECTED APPS'} else {$mode}) -ForceEnabled ([bool]$Force) -Controller $env:REPARO_DIAGNOSTIC_CONTROLLER -DesktopPath $desktopPath
        if ($script:ReparoActivity) {
            $snapshot.trace=$script:ReparoActivity.trace
            Write-ReparoActivity 'Finishing' 'Verifying results and recording the summary'
        }
        $localSnapshot = [ordered]@{ as_of=[datetime]::UtcNow.ToString('o'); run_id=$view.run_id; diagnostics=$snapshot }
        [void](Write-ReparoAtomicJson -Path (Join-Path $LogRoot ($view.run_id + '_diagnostics.json')) -Value $localSnapshot)
        Write-ReparoLog ("Diagnostic trace " + $snapshot.trace)
        $script:ReparoMaintenanceDiagnostics = $snapshot
    } catch {}
    $lines = Get-ReparoRepairLines -View $view -RepairPath $path
    Write-Host ''
    Write-ReparoHeading $lines.Human[0]
    Write-ReparoLog $lines.Human[0]
    foreach ($line in @(Get-ReparoRunReport -View $view) + @('') + @($lines.Brief)) {
        Write-Host $line
        Write-ReparoLog $line
    }
}

function Get-ReparoLatestRepairView {
    $candidates = foreach ($file in @(Get-ChildItem -LiteralPath $LogRoot -File -Filter 'reparo_*_repair.json' -ErrorAction SilentlyContinue)) {
        try {
            $saved = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if ($saved.schema -ne 'reparo-repair/1' -or -not $saved.parent.execution_finished) { continue }
            [pscustomobject]@{ Path=$file.FullName; AsOf=[DateTime]::Parse($saved.as_of).ToUniversalTime(); Ledger=$saved }
        } catch { continue }
    }
    $latest = $candidates | Sort-Object AsOf -Descending | Select-Object -First 1
    if ($latest) { return [pscustomobject]@{ Path=$latest.Path; View=(Get-ReparoRepairView -Ledger $latest.Ledger -Root $LogRoot) } }
}

function Get-ReparoLatestCompletedLog {
    Get-ChildItem -LiteralPath $LogRoot -File -Filter 'reparo_*.log' -ErrorAction SilentlyContinue |
        Where-Object {
            if ($_.Name -notmatch '^reparo_.+_\d+_\d{4}-\d{2}-\d{2}_\d{6}_(COMPLETE|FAILED|PREVIEW)\.log$') { return $false }
            try {
                if (Select-String -LiteralPath $_.FullName -Pattern '^\[MAINTENANCE-RUN\]' -Quiet -ErrorAction Stop) { return $true }
                return ((Select-String -LiteralPath $_.FullName -Pattern '^\[SUMMARY\] Result=' -Quiet) -and (Select-String -LiteralPath $_.FullName -Pattern '^\[CMD-START\]|^\[STEP\] (WindowsUpdate|Winget|Scoop|Choco|Pip|Npm|Wsl|Steam)' -Quiet))
            }
            catch { return $false }
        } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Get-ReparoStaleRunningLog {
    param([object[]]$RunningProcessInfo = $null)

    if ($null -eq $RunningProcessInfo) {
        $RunningProcessInfo = @(Get-ReparoRunningProcessInfo -ExcludeProcessIds @($PID))
    }

    $runningLogPaths = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($process in $RunningProcessInfo) {
        if ($process.LogPath) {
            $null = $runningLogPaths.Add($process.LogPath)
        }
    }

    Get-ChildItem -LiteralPath $LogRoot -File -Filter 'reparo_*_*_RUNNING.log' -ErrorAction SilentlyContinue |
        Where-Object {
            if ($runningLogPaths.Contains($_.FullName)) { return $false }
            if ($_.Name -match '_(\d+)_\d{4}-\d{2}-\d{2}_\d{6}_RUNNING\.log$') {
                return -not [bool](Get-Process -Id ([int]$matches[1]) -ErrorAction SilentlyContinue)
            }

            return $true
        }
}

function Invoke-ReparoStaleLogSweep {
    param([switch]$Delete)

    $staleLogs = @(Get-ReparoStaleRunningLog)
    if ($staleLogs.Count -eq 0) {
        Write-Info 'No stale running logs found.'
        return
    }

    $results = foreach ($log in ($staleLogs | Sort-Object LastWriteTime -Descending)) {
        $status = if ($Delete) { 'Deleted' } else { 'Renamed' }
        $targetPath = $null
        $errorText = $null

        try {
            if ($Delete) {
                Remove-Item -LiteralPath $log.FullName -Force -ErrorAction Stop
            }
            else {
                $targetPath = $log.FullName -replace '_RUNNING\.log$', '_STALE.log'
                Move-Item -LiteralPath $log.FullName -Destination $targetPath -Force -ErrorAction Stop
            }
        }
        catch {
            $status = 'Failed'
            $errorText = $_.Exception.Message
        }

        [pscustomobject]@{
            Status = $status
            Source = $log.FullName
            Target = $targetPath
            Error  = $errorText
        }
    }

    $results | Format-Table -AutoSize

    $failedCount = @($results | Where-Object { $_.Status -eq 'Failed' }).Count
    $eventId = if ($failedCount -gt 0) { 1404 } elseif ($Delete) { 1403 } else { 1402 }
    $entryType = if ($failedCount -gt 0) { 'Warning' } else { 'Information' }
    $action = if ($Delete) { 'deleted' } else { 'renamed' }

    Write-ReparoEventLog -EventId $eventId -EntryType $entryType -Message @"
Reparo stale running log sweep completed.

Computer: $env:COMPUTERNAME
PID: $PID
Action: $action
Found: $($staleLogs.Count)
Failed: $failedCount
Results:
$(($results | Format-Table -AutoSize | Out-String).Trim())
LogRoot: $LogRoot
"@
}

function Get-ReparoLogMetadata {
    param([Parameter(Mandatory)]$LogFile)

    $name = if ($LogFile -is [System.IO.FileInfo]) { $LogFile.Name } else { [System.IO.Path]::GetFileName([string]$LogFile) }
    if ($name -notmatch '^reparo_(?<Computer>.+)_(?<PID>\d+)_(?<Timestamp>\d{4}-\d{2}-\d{2}_\d{6})_(?<Status>RUNNING|COMPLETE|FAILED|PREVIEW)\.log$') {
        return $null
    }

    $started = $null
    try {
        $started = [DateTime]::ParseExact($matches['Timestamp'], 'yyyy-MM-dd_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    }
    catch {
        $started = $null
    }

    [pscustomobject]@{
        Computer = $matches['Computer']
        PID      = [int]$matches['PID']
        Started  = $started
        Status   = $matches['Status']
    }
}

function Format-ReparoAge {
    param([AllowNull()][DateTime]$Timestamp)

    if (-not $Timestamp) { return 'unknown' }

    $age = New-TimeSpan -Start $Timestamp -End (Get-Date)
    if ($age.TotalDays -ge 1) { return ('{0}d {1}h ago' -f [int][Math]::Floor($age.TotalDays), $age.Hours) }
    if ($age.TotalHours -ge 1) { return ('{0}h {1}m ago' -f [int][Math]::Floor($age.TotalHours), $age.Minutes) }
    if ($age.TotalMinutes -ge 1) { return ('{0}m {1}s ago' -f [int][Math]::Floor($age.TotalMinutes), $age.Seconds) }

    return ('{0}s ago' -f [int][Math]::Max(0, [Math]::Floor($age.TotalSeconds)))
}

function Get-ReparoActiveLogPath {
    param(
        [int[]]$ExcludeProcessIds = @()
    )

    $running = @(Get-ReparoRunningProcessInfo -ExcludeProcessIds $ExcludeProcessIds)
    if ($running.Count -gt 0) {
        $candidate = $running |
            Where-Object { $_.LogPath } |
            Sort-Object PID -Descending |
            Select-Object -First 1
        if ($candidate.LogPath) { return $candidate.LogPath }
    }

    $latest = Get-ReparoLatestCompletedLog
    if ($latest) { return $latest.FullName }

    return $null
}

function Show-ReparoStatus {
    $running = @(Get-ReparoRunningProcessInfo -ExcludeProcessIds @($PID))
    Write-ReparoHeading 'REPARO / STATUS'
    Write-Host "Version: $script:ReparoVersion"
    Write-Host "Computer: $env:COMPUTERNAME"
    Write-Host "Log root: $LogRoot"
    $repair = Get-ReparoLatestRepairView
    if ($repair) {
        $lines = Get-ReparoRepairLines -View $repair.View -RepairPath $repair.Path
        foreach ($line in @($lines.Human) + @($lines.Brief)) { Write-Host $line }
    }


    $pendingRebootEvidence = @(Get-ReparoPendingRebootEvidence)
    if ($pendingRebootEvidence.Count -gt 0) {
        Write-ReparoConsole 'Pending reboot: yes' Yellow
        Write-Host 'Pending reboot evidence:'
        $pendingRebootEvidence |
            Select-Object Source, Detail |
            Format-Table -AutoSize
    }
    else {
        Write-Host 'Pending reboot: no'
    }

    if ($running.Count -gt 0) {
        Write-Host "Running: $($running.Count)"
        $running |
            Select-Object PID, Name, LogPath, CommandLine |
            Format-Table -AutoSize
    }
    else {
        Write-Host 'Running: none'
    }

    $activeLog = $running |
        Where-Object { $_.LogPath } |
        Sort-Object PID -Descending |
        Select-Object -ExpandProperty LogPath -First 1
    if ($activeLog) {
        Write-Host "Active log: $activeLog"
    }
    else {
        Write-Host 'Active log: none'
    }

    $staleRunningLogs = @(Get-ReparoStaleRunningLog -RunningProcessInfo $running)
    if ($staleRunningLogs.Count -gt 0) {
        $recentCutoff = (Get-Date).AddHours(-24)
        $recentStaleLogs = @($staleRunningLogs | Where-Object { $_.LastWriteTime -ge $recentCutoff })
        $olderStaleCount = $staleRunningLogs.Count - $recentStaleLogs.Count

        Write-Host "Stale running logs: $($staleRunningLogs.Count)"
        if ($recentStaleLogs.Count -gt 0) {
            Write-Host 'Recent stale running logs (<24h):'
            $recentStaleLogs |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 5 |
            ForEach-Object {
                Write-Host "  $($_.FullName)"
            }
        }

        if ($olderStaleCount -gt 0) {
            Write-Host "Older stale running logs hidden: $olderStaleCount (use -Sweep to rename them _STALE)"
        }
    }

    $latest = Get-ReparoLatestCompletedLog
    if ($latest) {
        $metadata = Get-ReparoLogMetadata -LogFile $latest
        Write-Host ''
        Write-ReparoConsole 'Last completed run:' Magenta
        if ($metadata) {
            Write-Host "  Status: $($metadata.Status)"
            Write-Host "  Started: $($metadata.Started) ($(Format-ReparoAge -Timestamp $metadata.Started))"
            Write-Host "  PID: $($metadata.PID)"
            Write-Host "  Computer: $($metadata.Computer)"
        }
        else {
            Write-Host '  Metadata: unavailable'
        }

        Write-Host "  Last write: $($latest.LastWriteTime) ($(Format-ReparoAge -Timestamp $latest.LastWriteTime))"
        Write-Host "  Log: $($latest.FullName)"

    }
    else {
        Write-Host 'Latest completed log: none'
    }
}

function Invoke-ReparoTailLog {
    param(
        [string]$LogPath,
        [int]$TailLines = 200,
        [switch]$Follow,
        [int]$PollSeconds = 2,
        [int]$QuietPollsAfterExit = 2
    )

    if (-not $LogPath) {
        Write-Warning 'No Reparo log file was found to tail.'
        return
    }

    $targetPid = $null
    if ($LogPath -match '_(\d+)_\d{4}-\d{2}-\d{2}_\d{6}_(?:RUNNING|COMPLETE|FAILED|PREVIEW)\.log$') {
        $targetPid = [int]$matches[1]
    }

    $printedLines = 0

    try {
        $allInitialLines = @(Get-Content -LiteralPath $LogPath)
        if ($allInitialLines.Count -gt $TailLines) {
            $initial = @($allInitialLines[($allInitialLines.Count - $TailLines)..($allInitialLines.Count - 1)])
        }
        else {
            $initial = $allInitialLines
        }

        $printedLines = $initial.Count
        foreach ($line in $initial) {
            Write-Host $line
        }

        $printedLines = $allInitialLines.Count
    }
    catch {
        Write-Warning "Unable to read log file '$LogPath': $($_.Exception.Message)"
        return
    }

    if (-not $Follow) {
        return
    }

    $quietPolls = 0
    while ($true) {
        Start-Sleep -Seconds $PollSeconds

        if ($targetPid) {
            $currentLog = Get-ReparoLogPathForPid -ProcessId $targetPid
            if ($currentLog) {
                $LogPath = $currentLog
            }
        }

        if (-not (Test-Path -LiteralPath $LogPath)) {
            $quietPolls++
        }
        else {
            try {
                $allLines = @(Get-Content -LiteralPath $LogPath)
                if ($allLines.Count -gt $printedLines) {
                    foreach ($line in $allLines[$printedLines..($allLines.Count - 1)]) {
                        Write-Host $line
                    }
                    $printedLines = $allLines.Count
                    $quietPolls = 0
                }
                else {
                    $quietPolls++
                }
            }
            catch {
                $quietPolls++
            }
        }

        if ($targetPid) {
            $stillRunning = [bool](Get-Process -Id $targetPid -ErrorAction SilentlyContinue)
            if (-not $stillRunning -and $quietPolls -ge $QuietPollsAfterExit) {
                break
            }
        }
        elseif ($quietPolls -ge $QuietPollsAfterExit) {
            break
        }
    }
}

function Resolve-ReparoScheduledTime {
    param([Parameter(Mandatory)][string]$Value)

    $text = $Value.Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw '-Time requires a clock time (for example 11:45pm or 23:00) or positive delay (for example 30s, 30m, or 5h).'
    }

    $durationMatch = [regex]::Match($text, '^(?<Number>(?:\d+(?:\.\d+)?|\.\d+))\s*(?<Unit>s|sec|secs|second|seconds|m|min|mins|minute|minutes|h|hr|hrs|hour|hours|d|day|days)$', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($durationMatch.Success) {
        $amount = 0.0
        if (-not [double]::TryParse($durationMatch.Groups['Number'].Value, [Globalization.NumberStyles]::AllowDecimalPoint, [Globalization.CultureInfo]::InvariantCulture, [ref]$amount) -or $amount -le 0) {
            throw "Invalid -Time delay '$Value'. The delay must be greater than zero."
        }

        $unit = $durationMatch.Groups['Unit'].Value.ToLowerInvariant()
        $seconds = switch -Regex ($unit) {
            '^(s|sec|secs|second|seconds)$' { $amount; break }
            '^(m|min|mins|minute|minutes)$' { $amount * 60; break }
            '^(h|hr|hrs|hour|hours)$' { $amount * 3600; break }
            '^(d|day|days)$' { $amount * 86400; break }
        }

        if ($seconds -gt [double][int]::MaxValue) {
            throw "Invalid -Time delay '$Value'. The delay is too large."
        }

        return [pscustomobject]@{
            At       = (Get-Date).AddSeconds($seconds)
            Kind     = 'delay'
            TimeSpan = [TimeSpan]::FromSeconds($seconds)
        }
    }

    $clockMatch = [regex]::Match($text, '^(?<Hour>\d{1,2})(?::(?<Minute>\d{2})(?::(?<Second>\d{2}))?)?\s*(?<AmPm>am|pm)$', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $isTwelveHour = $clockMatch.Success
    if (-not $clockMatch.Success) {
        $clockMatch = [regex]::Match($text, '^(?<Hour>\d{1,2}):(?<Minute>\d{2})(?::(?<Second>\d{2}))?$', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }

    if (-not $clockMatch.Success) {
        throw "Invalid -Time value '$Value'. Use a clock time such as 11:45pm or 23:00, or a positive delay such as 30s, 30m, 5h, or 2d."
    }

    $hour = [int]$clockMatch.Groups['Hour'].Value
    $minute = if ($clockMatch.Groups['Minute'].Success) { [int]$clockMatch.Groups['Minute'].Value } else { 0 }
    $second = if ($clockMatch.Groups['Second'].Success) { [int]$clockMatch.Groups['Second'].Value } else { 0 }
    if ($minute -gt 59 -or $second -gt 59) {
        throw "Invalid -Time clock value '$Value'. Minutes and seconds must be between 00 and 59."
    }

    if ($isTwelveHour) {
        if ($hour -lt 1 -or $hour -gt 12) {
            throw "Invalid -Time clock value '$Value'. Twelve-hour clock hours must be between 1 and 12."
        }

        $meridiem = $clockMatch.Groups['AmPm'].Value.ToLowerInvariant()
        if ($hour -eq 12) { $hour = 0 }
        if ($meridiem -eq 'pm') { $hour += 12 }
    }
    elseif ($hour -gt 23) {
        throw "Invalid -Time clock value '$Value'. Twenty-four-hour clock hours must be between 00 and 23."
    }

    $now = Get-Date
    $scheduledAt = Get-Date -Year $now.Year -Month $now.Month -Day $now.Day -Hour $hour -Minute $minute -Second $second
    if ($scheduledAt -le $now) {
        $scheduledAt = $scheduledAt.AddDays(1)
    }

    return [pscustomobject]@{
        At       = $scheduledAt
        Kind     = 'clock'
        TimeSpan = $scheduledAt - $now
    }
}

function Get-ReparoScheduledArgumentTokens {
    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($entry in $script:ReparoBoundParameters.GetEnumerator()) {
        if ($entry.Key -in @('Time', 'Task', 'Headless')) { continue }

        $value = $entry.Value
        if ($value -is [System.Management.Automation.SwitchParameter]) {
            if ($value.IsPresent) { [void]$tokens.Add(('-{0}' -f $entry.Key)) }
            else { [void]$tokens.Add(('-{0}:$false' -f $entry.Key)) }
            continue
        }

        if ($value -is [bool]) {
            [void]$tokens.Add(('-{0}:${1}' -f $entry.Key, $value.ToString().ToLowerInvariant()))
            continue
        }

        if ($value -is [System.Array]) {
            foreach ($item in $value) {
                [void]$tokens.Add(('-{0}' -f $entry.Key))
                [void]$tokens.Add([string]$item)
            }
            continue
        }

        [void]$tokens.Add(('-{0}' -f $entry.Key))
        [void]$tokens.Add([string]$value)
    }

    return $tokens.ToArray()
}

function Resolve-ReparoRecurrence {
    param([Parameter(Mandatory)][string]$Value, [string]$Start, [datetime]$Now = (Get-Date))

    $text = ($Value.Trim().ToLowerInvariant() -replace '\s+', ' ')
    if ($text -match '[^a-z0-9,: /-]') { throw 'Recurrence contains unsupported characters; use plain day/time words.' }
    $anchor = $Now.Date
    if ($Start) {
        if ($Start -notmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$' -or -not [datetime]::TryParseExact($Start, 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$anchor)) {
            throw '-TaskStart requires an explicit local anchor YYYY-MM-DDTHH:mm:ss (no timezone suffix).'
        }
        if ([TimeZoneInfo]::Local.IsInvalidTime($anchor) -or [TimeZoneInfo]::Local.IsAmbiguousTime($anchor)) { throw 'TaskStart falls in an invalid or ambiguous DST hour; select a different anchor.' }
    }
    $result = [ordered]@{ Kind=''; Times=@(); Days=@(); Dates=@(); Ordinal=''; Interval=1; Anchor=$anchor; LastDay=$false; Text=$Value }
    $interval = [regex]::Match($text, '^every (?<n>\d+) (?<unit>hours?|days?)(?: at (?<time>.+))?$')
    $legacyHourly = [regex]::Match($text, '^hourly (?<n>\d+)\s*(?:h|hr|hrs|hours?)$')
    if ($interval.Success -or $legacyHourly.Success) {
        $match = if ($interval.Success) { $interval } else { $legacyHourly }
        $n = [int]$match.Groups['n'].Value
        if ($n -lt 1 -or $n -gt 365) { throw 'Intervals must be from 1 through 365.' }
        if ($interval.Success -and -not $Start) { throw 'Every-N recurrence requires -TaskStart to define its anchor explicitly.' }
        $unit = if ($legacyHourly.Success) { 'hour' } else { $match.Groups['unit'].Value }
        if ($unit -like 'hour*') {
            if ($interval.Success -and $match.Groups['time'].Success) { throw 'Hourly intervals use TaskStart, not a second clock time.' }
            if ($legacyHourly.Success -and $n -gt 23) { throw 'Legacy Hourly intervals must be 1hr through 23hr.' }
            $result.Kind='Hours'; $result.Interval=$n
        }
        else {
            $result.Kind='Daily'; $result.Interval=$n
            if ($match.Groups['time'].Success) {
                $clock=Resolve-ReparoScheduledTime -Value $match.Groups['time'].Value
                if ($clock.Kind -ne 'clock') { throw 'Every-N-days requires a clock time after at.' }
                $result.Times=@($clock.At.ToString('HH:mm:ss'))
            }
            else { $result.Times=@($anchor.ToString('HH:mm:ss')) }
        }
        return [pscustomobject]$result
    }
    $clockPattern = '(?<![a-z0-9])(?:\d{1,2}(?::\d{2})?(?:am|pm)|\d{1,2}:\d{2})(?![a-z0-9:])'
    $clocks = [regex]::Matches($text, $clockPattern)
    if ($clocks.Count -eq 0) { throw 'A recurrence needs a clock time: daily 5am; Mondays at 05:00; 15th at 5am.' }
    foreach ($clock in $clocks) {
        $time = Resolve-ReparoScheduledTime -Value $clock.Value
        if ($time.Kind -ne 'clock') { throw 'Recurrence needs clock times, not relative delays.' }
        $result.Times += $time.At.ToString('HH:mm:ss')
    }
    $result.Times=@($result.Times | Select-Object -Unique)
    $calendar = ([regex]::Replace($text, $clockPattern, '') -replace '\bat\b|\band\b', '' -replace '[, ]+', ' ').Trim()
    if ($calendar -in @('', 'daily', 'every day')) { $result.Kind='Daily'; return [pscustomobject]$result }
    if ($calendar -eq 'last day of month') { $result.Kind='Monthly'; $result.LastDay=$true; return [pscustomobject]$result }
    $ordinal = [regex]::Match($calendar, '^(first|second|third|fourth|last) (monday|tuesday|wednesday|thursday|friday|saturday|sunday)(?: of (?:the )?month)?$')
    if ($ordinal.Success) {
        $result.Kind='MonthlyWeek'; $result.Ordinal=$ordinal.Groups[1].Value
        $result.Days=@((Get-Culture).TextInfo.ToTitleCase($ordinal.Groups[2].Value)); return [pscustomobject]$result
    }
    $dateWords=$calendar -replace '^monthly ', ''
    if ($dateWords -match '^\d+(?:st|nd|rd|th)?(?: \d+(?:st|nd|rd|th)?)*$') {
        $result.Kind='Monthly'
        foreach ($word in $dateWords.Split(' ')) {
            $date=[int]($word -replace '(st|nd|rd|th)$','')
            if ($date -lt 1 -or $date -gt 31) { throw 'Monthly dates must be 1 through 31; nonexistent dates are skipped, not moved.' }
            $result.Dates += $date
        }
        $result.Dates=@($result.Dates | Select-Object -Unique); return [pscustomobject]$result
    }
    if ($calendar -eq 'weekdays') { $calendar='monday tuesday wednesday thursday friday' }
    if ($calendar -eq 'weekends') { $calendar='saturday sunday' }
    $calendar=$calendar -replace '^weekly ', ''
    foreach ($word in $calendar.Split(' ')) {
        $day=$word -replace 's$', ''
        if ($day -notin @('monday','tuesday','wednesday','thursday','friday','saturday','sunday')) { throw "Ambiguous recurrence '$Value'; unknown calendar word '$word'." }
        $result.Days += (Get-Culture).TextInfo.ToTitleCase($day)
    }
    $result.Kind='Weekly'; $result.Days=@($result.Days | Select-Object -Unique)
    return [pscustomobject]$result
}

function Get-ReparoTaskRunParameters {
    param([System.Collections.IDictionary]$BoundParameters = $script:ReparoBoundParameters)
    $run = @{}
    $controls=@('Task','TaskName','TaskAction','TaskStart','TaskReplace','Preview','RemainingInclude')
    $blocked=$script:ReparoTaskBlockedParameters
    foreach ($key in $BoundParameters.Keys) {
        if ($key -in $controls) { continue }
        if ($key -in $blocked) { throw "Scheduling -$key is blocked; lifecycle, administrative and destructive modes must run explicitly." }
        $run[$key]=$BoundParameters[$key]
    }
    if ($run.Count -eq 0) { $run['Update']=$true }
    return $run
}

function New-ReparoTaskWorker {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$RunParameters, [Parameter(Mandatory)][string]$ScriptPath)
    $entries=foreach ($key in @($RunParameters.Keys | Sort-Object)) {
        if ($key -notmatch '^[A-Za-z][A-Za-z0-9]*$') { throw 'Unsafe parameter name.' }
        $value=$RunParameters[$key]
        $literal=if ($value -is [bool] -or $value -is [System.Management.Automation.SwitchParameter]) {
            if ([bool]$value) { '$true' } else { '$false' }
        }
        elseif ($value -is [array]) { '@(' + ((@($value | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value ([string]$_) })) -join ',') + ')' }
        else { ConvertTo-ReparoPowerShellLiteral -Value ([string]$value) }
        '{0}={1}' -f $key,$literal
    }
    $pathLiteral=ConvertTo-ReparoPowerShellLiteral -Value $ScriptPath
    return "`$ErrorActionPreference='Stop'; `$run=@{$($entries -join ';')}; try { & $pathLiteral @run; if (-not `$?) { exit 1 }; if (`$null -ne `$LASTEXITCODE) { exit [int]`$LASTEXITCODE } } catch { Write-Error `$_; exit 1 }"
}

function New-ReparoTaskXml {
    param([Parameter(Mandatory)][object]$Recurrence, [Parameter(Mandatory)][string]$Worker, [Parameter(Mandatory)][string]$Executable)
    $triggers=foreach ($time in $(if ($Recurrence.Kind -eq 'Hours') { @($Recurrence.Anchor.ToString('HH:mm:ss')) } else { $Recurrence.Times })) {
        $boundary=$Recurrence.Anchor.ToString('yyyy-MM-dd')+'T'+$time
        if ($Recurrence.Kind -eq 'Hours') {
            '<TimeTrigger><Repetition><Interval>PT{0}H</Interval><StopAtDurationEnd>false</StopAtDurationEnd></Repetition><StartBoundary>{1}</StartBoundary><Enabled>true</Enabled></TimeTrigger>' -f $Recurrence.Interval,$boundary
            continue
        }
        $calendar=switch ($Recurrence.Kind) {
            'Daily' { '<ScheduleByDay><DaysInterval>{0}</DaysInterval></ScheduleByDay>' -f $Recurrence.Interval }
            'Weekly' { '<ScheduleByWeek><WeeksInterval>1</WeeksInterval><DaysOfWeek>'+ (($Recurrence.Days | ForEach-Object { '<'+$_+'/>' }) -join '') +'</DaysOfWeek></ScheduleByWeek>' }
            'Monthly' {
                $days=if ($Recurrence.LastDay) { '<Day>Last</Day>' } else { ($Recurrence.Dates | ForEach-Object { '<Day>'+$_+'</Day>' }) -join '' }
                '<ScheduleByMonth><DaysOfMonth>'+$days+'</DaysOfMonth><Months><January/><February/><March/><April/><May/><June/><July/><August/><September/><October/><November/><December/></Months></ScheduleByMonth>'
            }
            'MonthlyWeek' {
                $week=@{first='1';second='2';third='3';fourth='4';last='Last'}[$Recurrence.Ordinal]
                '<ScheduleByMonthDayOfWeek><Weeks><Week>'+$week+'</Week></Weeks><DaysOfWeek><'+$Recurrence.Days[0]+'/></DaysOfWeek><Months><January/><February/><March/><April/><May/><June/><July/><August/><September/><October/><November/><December/></Months></ScheduleByMonthDayOfWeek>'
            }
            default { throw 'Unsupported recurrence kind.' }
        }
        '<CalendarTrigger><StartBoundary>'+$boundary+'</StartBoundary><Enabled>true</Enabled>'+$calendar+'</CalendarTrigger>'
    }
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Worker))
    $command=[Security.SecurityElement]::Escape($Executable)
    return '<?xml version="1.0" encoding="UTF-16"?><Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><RegistrationInfo><Description>Reparo owned specific-run schedule v1</Description></RegistrationInfo><Triggers>'+($triggers -join '')+'</Triggers><Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals><Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><StartWhenAvailable>true</StartWhenAvailable><Enabled>true</Enabled><ExecutionTimeLimit>PT4H</ExecutionTimeLimit></Settings><Actions Context="Author"><Exec><Command>'+$command+'</Command><Arguments>-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand '+$encoded+'</Arguments></Exec></Actions></Task>'
}

function Invoke-ReparoPersistentTask {
    if (-not $Task) { return $false }
    if (-not $script:ReparoIsWindows) { throw 'Use native reparo-linux --task for Linux scheduling.' }
    $name='Reparo-Managed-'+$TaskName
    $ownedDescription='Reparo owned specific-run schedule v1'
    Write-ReparoLog "[TASK] action=$TaskAction; name=$name; preview=$Preview"
    if ($TaskAction -eq 'List') {
        Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -eq '\' -and $_.TaskName -like 'Reparo-Managed-*' -and $_.Description -eq $ownedDescription } | Select-Object TaskName,State,Description | Format-Table
        Complete-ReparoUtilityLog -Status 'COMPLETE'; return $true
    }
    $existing=Get-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction SilentlyContinue
    if ($existing -and $existing.Description -ne $ownedDescription) { throw "Task '$name' is not owned by this scheduler; refusing to change it." }
    if ($TaskAction -ne 'Create') {
        if (-not $existing) { throw "Owned task '$name' does not exist." }
        if ($TaskAction -eq 'Show') { Export-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop; Complete-ReparoUtilityLog -Status 'COMPLETE'; return $true }
        if ($Preview) { Write-Info "Preview: $TaskAction owned task $name; no changes."; Complete-ReparoUtilityLog -Status 'PREVIEW'; return $true }
        if (-not (Test-ReparoCurrentProcessElevated)) { throw 'Task management requires elevation.' }
        switch ($TaskAction) {
            'Enable' { Enable-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop | Out-Null }
            'Disable' { Disable-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop | Out-Null }
            'Remove' { Unregister-ScheduledTask -TaskName $name -TaskPath '\' -Confirm:$false -ErrorAction Stop }
        }
        Complete-ReparoUtilityLog -Status 'COMPLETE'; return $true
    }
    $recurrence=Resolve-ReparoRecurrence -Value ($RemainingInclude -join ' ') -Start $TaskStart
    $run=Get-ReparoTaskRunParameters
    $worker=New-ReparoTaskWorker -RunParameters $run -ScriptPath $PSCommandPath
    $powershellPath=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $xml=New-ReparoTaskXml -Recurrence $recurrence -Worker $worker -Executable $powershellPath
    $power=if ($run['ForceReboot']) { 'REBOOT at end' } elseif ($run['ForceShutdown']) { 'SHUTDOWN at end' } elseif ($run['AllowReboot']) { 'automatic reboot allowed' } else { 'no reboot requested' }
    Write-Info "Task: $name | recurrence: $($recurrence.Text) | anchor: $($recurrence.Anchor.ToString('s')) | local timezone: $([TimeZoneInfo]::Local.Id)"
    Write-Info "Identity: SYSTEM / highest | missed: start when available | overlap: IgnoreNew | limit: 4h | POWER: $power"
    Write-Info "Exact worker: $worker"
    if ($Preview) { Write-ReparoLog "[TASK-PREVIEW] $name; $power; $worker"; Complete-ReparoUtilityLog -Status 'PREVIEW'; return $true }
    if ($existing -and -not $TaskReplace) { throw "Task '$name' already exists; use -TaskReplace explicitly." }
    if (-not (Test-ReparoCurrentProcessElevated)) { throw '-Task creates a SYSTEM scheduled task and requires elevation; -Preview does not.' }
    Register-ScheduledTask -TaskName $name -TaskPath '\' -Xml $xml -Force:$TaskReplace -ErrorAction Stop | Out-Null
    Write-Done "Created owned task '$name'; $power."
    Complete-ReparoUtilityLog -Status 'COMPLETE'; return $true
}

function Invoke-ReparoSchedule {
    if (-not $script:ReparoBoundParameters.ContainsKey('Time')) { return $false }
    if (-not $script:ReparoIsWindows) {
        throw '-Time is supported on Windows only.'
    }

    $blockedParameters = @('Preview', 'Status', 'Tail', 'Kill', 'Sweep', 'DeleteStale')
    $blocked = @($blockedParameters | Where-Object { $script:ReparoBoundParameters.ContainsKey($_) })
    if ($blocked.Count -gt 0) {
        throw ('-Time cannot be combined with {0}.' -f (($blocked | ForEach-Object { '-' + $_ }) -join ', '))
    }

    if (-not (Test-ReparoCurrentProcessElevated)) {
        throw '-Time creates a SYSTEM scheduled task and requires an elevated PowerShell session.'
    }

    foreach ($commandName in @('New-ScheduledTaskAction', 'New-ScheduledTaskTrigger', 'New-ScheduledTaskPrincipal', 'New-ScheduledTaskSettingsSet', 'Register-ScheduledTask')) {
        if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
            throw "-Time requires the Windows ScheduledTasks cmdlets; '$commandName' is unavailable."
        }
    }

    $schedule = Resolve-ReparoScheduledTime -Value $Time
    $taskName = 'Reparo-Scheduled-{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $tokens = @(Get-ReparoScheduledArgumentTokens)
    $runParameters = @{}
    foreach ($entry in $script:ReparoBoundParameters.GetEnumerator()) {
        if ($entry.Key -in @('Time', 'Task', 'Headless')) { continue }
        $runParameters[$entry.Key] = $entry.Value
    }
    $workerInvocation = New-ReparoTaskWorker -RunParameters $runParameters -ScriptPath $PSCommandPath
    $taskNameLiteral = ConvertTo-ReparoPowerShellLiteral -Value $taskName
    $workerScript = @"
try {
    $workerInvocation
}
finally {
    try { Unregister-ScheduledTask -TaskName $taskNameLiteral -Confirm:`$false -ErrorAction Stop | Out-Null } catch { Write-Warning ("Unable to remove completed Reparo scheduled task: {0}" -f `$_.Exception.Message) }
}
"@
    $encodedWorker = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($workerScript))
    $powershellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $powershellPath)) {
        throw "Unable to locate Windows PowerShell for scheduled Reparo task: $powershellPath"
    }

    try {
        $action = New-ScheduledTaskAction -Execute $powershellPath -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {0}' -f $encodedWorker)
        $trigger = New-ScheduledTaskTrigger -Once -At $schedule.At
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
    }
    catch {
        throw "Unable to create Reparo scheduled task '$taskName': $($_.Exception.Message)"
    }

    Write-Done ("Scheduled Reparo task '{0}' for {1} ({2})." -f $taskName, $schedule.At.ToString('yyyy-MM-dd HH:mm:ss zzz'), $schedule.Kind)
    Write-Info 'The task runs as SYSTEM with highest privileges and deletes itself after it finishes.'
    Write-ReparoLog ("[SCHEDULE] Task={0}; Requested={1}; At={2:o}; Kind={3}; Arguments={4}" -f $taskName, $Time, $schedule.At, $schedule.Kind, ($tokens -join ' '))
    Write-ReparoEventLog -EventId 1205 -EntryType Information -Message @"
Reparo scheduled a one-shot maintenance run.

Computer: $env:COMPUTERNAME
PID: $PID
Task: $taskName
RequestedTime: $Time
ScheduledAt: $($schedule.At.ToString('o'))
Kind: $($schedule.Kind)
Log: $script:ReparoLogPath
"@
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return $true
}

function Test-ReparoOperationalModeRequested {
    $modeParameters = @(
        'Install',
        'ReportLifecycle',
        'New',
        'Latest',
        'Ninja',
        'Kill',
        'Status',
        'Sweep',
        'DeleteStale',
        'Tail',
        'Time',
        'Headless',
        'Update',
        'Winget',
        'WingetDiscover',
        'WingetHealth',
        'Search',
        'AddVersionLock',
        'ListVersionLocks',
        'MigrateChocoToWinget',
        'FinalizeChocolateyRemoval',
        'Force',
        'Preview',
        'WindowsUpdate',
        'WindowsFeatureUpdate',
        'WslApt',
        'Include',
        'RemainingInclude',
        'CheckApp',
        'LockApp'
    )

    foreach ($parameterName in $modeParameters) {
        if ($PSBoundParameters.ContainsKey($parameterName)) {
            return $true
        }
    }

    return $false
}

if ($PSBoundParameters.ContainsKey('Syslog') -and -not (Test-ReparoOperationalModeRequested)) {
    if (Test-ReparoSyslogDisableValue -Target $Syslog) {
        Write-ReparoConsole 'Reparo persistent TCP syslog forwarding disabled.' Yellow
    }
    else {
        Write-ReparoConsole ("Reparo persistent TCP syslog target set to {0}:{1}." -f $script:ReparoSyslogHost, $script:ReparoSyslogPort) Green
    }

    Write-ReparoConsole ("Settings: {0}" -f $script:ReparoSettingsPath) Cyan
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if (Invoke-ReparoSchedule) {
    return
}

if ($Task) {
    Invoke-ReparoPersistentTask | Where-Object { $_ -isnot [bool] }
    return
}

if ($ReportLifecycle) {
    Invoke-ReparoLifecycleReporting -Method ninja -Outcome $ReportingOutcome -PreviousVersion $ReportingPreviousVersion
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if ($Ninja) {
    $script:ReparoRegistryOperationStartedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    $script:ReparoRegistryOperationClock = [Diagnostics.Stopwatch]::StartNew()
    $script:ReparoRegistryWasFreshInstall = -not (Test-Path -LiteralPath (Join-Path $InstallRoot 'Reparo.ps1'))
    $script:ReparoRegistryFailureStage = 'ninja-bootstrap'
    $ninjaBootstrapRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ReparoNinja_{0}_{1}" -f $PID, (Get-Date -Format 'yyyyMMddHHmmss'))
    $ninjaBootstrapPath = Join-Path $ninjaBootstrapRoot 'Reparo.bootstrap.ps1'
    $ninjaInstallArguments = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $ninjaBootstrapPath, '-New', '-SkipNinjaPublish', '-InstallRoot', $InstallRoot)
    if ($Preview) { $ninjaInstallArguments += '-Preview' }
    if ($NoBackup) { $ninjaInstallArguments += '-NoBackup' }
    if (-not $InstallNuGetProvider) { $ninjaInstallArguments += '-InstallNuGetProvider:$false' }
    $previousNinjaVersion = Get-ReparoInstalledVersion -TargetRoot $InstallRoot
    $ninjaReportingOutcome = 'failed'
    $previousReportSkip = $env:REPARO_REPORT_SKIP

    try {
        New-Item -ItemType Directory -Force -Path $ninjaBootstrapRoot | Out-Null
        Copy-Item -LiteralPath $PSCommandPath -Destination $ninjaBootstrapPath -Force -ErrorAction Stop
        Unblock-File -LiteralPath $ninjaBootstrapPath -ErrorAction SilentlyContinue
        Write-ReparoLog ("[NINJA] Staged self-update bootstrap away from the installed target: {0}" -f $ninjaBootstrapPath)
        Write-Info 'Ninja mode: installing the reviewed, pinned Reparo release.'
        $env:REPARO_REPORT_SKIP = '1'
        & powershell.exe @ninjaInstallArguments
        if ($LASTEXITCODE -ne 0) { throw "Pinned Reparo install exited with code $LASTEXITCODE." }
        $installedNinjaVersion = if ($Preview) { $previousNinjaVersion } else { Get-ReparoInstalledVersion -TargetRoot $InstallRoot }
        Publish-ReparoInstalledNinjaVersion -TargetRoot $InstallRoot | Out-Null
        Complete-ReparoUtilityLog -Status $(if ($Preview) { 'PREVIEW' } else { 'COMPLETE' })
        Write-ReparoNinjaSelfUpdateActivity -Status $(if ($Preview) { 'PREVIEW' } else { 'COMPLETE' }) -PreviousVersion $previousNinjaVersion -InstalledVersion $installedNinjaVersion
        $ninjaReportingOutcome = if ($Preview) { 'preview' } elseif ($previousNinjaVersion -eq $installedNinjaVersion) { 'unchanged' } else { 'succeeded' }
        return
    }
    catch {
        $failureReason = $_.Exception.Message
        $retainedNinjaVersion = Get-ReparoInstalledVersion -TargetRoot $InstallRoot
        $setter = Get-Command Ninja-Property-Set -ErrorAction SilentlyContinue
        if ($setter) {
            $failureValue = if ([string]::IsNullOrWhiteSpace($retainedNinjaVersion)) { 'Update Failed | Installed:Unknown' } else { "Update Failed | Installed:$retainedNinjaVersion" }
            try { & $setter.Name -Name 'Reparo' -Value $failureValue } catch { Write-ReparoLog ("[WARN] Unable to publish Ninja update failure: {0}" -f $_.Exception.Message) }
        }
        Complete-ReparoUtilityLog -Status 'FAILED'
        Write-ReparoNinjaSelfUpdateActivity -Status 'FAILED' -PreviousVersion $previousNinjaVersion -InstalledVersion $retainedNinjaVersion -Reason $failureReason
        throw
    }
    finally {
        if (Test-Path -LiteralPath $ninjaBootstrapRoot) {
            Remove-Item -LiteralPath $ninjaBootstrapRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
        $env:REPARO_REPORT_SKIP = $previousReportSkip
        Invoke-ReparoLifecycleReporting -Method ninja -Outcome $ninjaReportingOutcome -PreviousVersion $previousNinjaVersion
    }
}

if ($Install -or $New -or $Latest) {
    $script:ReparoRegistryOperationStartedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    $script:ReparoRegistryOperationClock = [Diagnostics.Stopwatch]::StartNew()
    $script:ReparoRegistryWasFreshInstall = -not (Test-Path -LiteralPath (Join-Path $InstallRoot 'Reparo.ps1'))
    $script:ReparoRegistryFailureStage = 'resolve-source'
    $script:ReparoRegistryUpdateSource = if ($Install) { 'offline' } elseif ($Latest) { 'latest' } else { 'mirror' }
    $installReportingOutcome = 'failed'
    $previousReportingVersion = $null
    try { $previousReportingVersion = Get-ReparoInstalledVersion -TargetRoot $InstallRoot } catch {}
    try {
    $installSource = $null
    $installExpectedHash = $null
    $installExpectedVersion = $null
    $installReviewedCommit = $null
    $installMode = if ($Install) { 'offline self-install' } elseif ($New) { 'reviewed pinned release' } else { 'latest main (unpinned)' }
    if ($Install) {
        $installSource = $PSCommandPath
        $installExpectedVersion = $script:ReparoVersion
    }
    elseif ($New) {
        $manifestUrl = 'https://raw.githubusercontent.com/16thdoc/Reparo/refs/heads/main/deploy/reparo-release.json'
        try {
            # Windows PowerShell on older .NET Framework releases can default to
            # TLS 1.0, which GitHub rejects before Reparo can resolve its pin.
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $manifestSeparator = if ($manifestUrl.Contains('?')) { '&' } else { '?' }
            $manifestRequestUrl = '{0}{1}x={2}' -f $manifestUrl, $manifestSeparator, [Uri]::EscapeDataString((Get-Date -Format 'yyyyMMddHHmmss'))
            $manifest = Invoke-RestMethod -Uri $manifestRequestUrl -Headers @{ 'User-Agent' = 'Reparo'; 'Cache-Control' = 'no-cache'; 'Pragma' = 'no-cache' } -UseBasicParsing -ErrorAction Stop
            $requiredManifestFields = @('version','commit','reparoUrl','sha256','linuxUrl','linuxSha256','linuxInstallerUrl','linuxInstallerSha256')
            if ((@($manifest.PSObject.Properties.Name | Sort-Object) -join ',') -cne (@($requiredManifestFields | Sort-Object) -join ',')) {
                throw 'Release manifest fields do not match the reviewed schema.'
            }
            if ($manifest.version -notmatch '^\d+\.\d+\.\d+\.\d+$' -or
                $manifest.commit -cnotmatch '^[0-9a-f]{40}$' -or
                $manifest.reparoUrl -cne ('https://raw.githubusercontent.com/16thdoc/Reparo/{0}/Reparo.ps1' -f $manifest.commit) -or
                $manifest.sha256 -cnotmatch '^[A-F0-9]{64}$') {
                throw 'Release manifest is not pinned to a valid immutable Reparo source commit.'
            }
            $installSource = [string]$manifest.reparoUrl
            $installExpectedHash = [string]$manifest.sha256
            $installExpectedVersion = [string]$manifest.version
            $installReviewedCommit = [string]$manifest.commit
        }
        catch { throw "Unable to resolve the reviewed Reparo release: $($_.Exception.Message)" }
    }
    else {
        $installSource = $SourceUrl
    }

    Write-ReparoHeading ("REPARO / {0}" -f $installMode.ToUpperInvariant())
    if ($installExpectedVersion) {
        $installedLabel = if ($previousReportingVersion) { $previousReportingVersion } else { 'none detected' }
        Write-ReparoConsole ("  Installed   {0}" -f $installedLabel) Gray
        Write-ReparoConsole ("  Target      {0}" -f $installExpectedVersion) Gray
    }
    Invoke-ReparoNew -TargetRoot $InstallRoot -Url $installSource -ExpectedHash $installExpectedHash -ExpectedVersion $installExpectedVersion -ReviewedCommit $installReviewedCommit -PreviousVersion $previousReportingVersion -SkipBackup:$NoBackup -WhatIfOnly:$Preview
    $script:ReparoRegistryFailureStage = 'finalize'
    if (-not $Preview -and -not $SkipNinjaPublish) {
        Publish-ReparoInstalledNinjaVersion -TargetRoot $InstallRoot | Out-Null
    }

    # Runtime installation never validates WinGet health. Persisted health remains
    # authoritative until an explicit -WG health refresh runs.
    $defaultInstallRoot = Join-Path $env:ProgramData 'Reparo'
    $isDefaultInstallRoot = [string]::Equals(
        [IO.Path]::GetFullPath($InstallRoot).TrimEnd('\\'),
        [IO.Path]::GetFullPath($defaultInstallRoot).TrimEnd('\\'),
        [StringComparison]::OrdinalIgnoreCase
    )
    if ($script:ReparoIsWindows -and $Install -and -not $Preview -and $isDefaultInstallRoot) {
        Install-ReparoSelfUpdateTask -TargetRoot $InstallRoot
    }
    if ($script:ReparoIsWindows -and -not $Preview -and $isDefaultInstallRoot) {
        Write-Info 'Runtime update preserves persisted WinGet health; use -WG to refresh it.'
        Write-ReparoLog '[WINGET-HEALTH] Runtime update did not refresh WinGet health; persisted state remains authoritative until -WG runs.'
    }

    Complete-ReparoUtilityLog -Status $(if ($Preview) { 'PREVIEW' } else { 'COMPLETE' })
    $installReportingOutcome = if ($Preview) { 'preview' } elseif ($script:ReparoDeploymentChanged) { 'succeeded' } else { 'unchanged' }
    return
    }
    finally {
        $reportMethod = if ($Install) { 'offline-install' } elseif ($New) { 'pinned-new' } else { 'latest' }
        Invoke-ReparoLifecycleReporting -Method $reportMethod -Outcome $installReportingOutcome -PreviousVersion $previousReportingVersion
    }
}

if ($Msi -and -not $Kill) {
    Invoke-ReparoMsiCleanup
    Complete-ReparoUtilityLog -Status $(if ($Preview) { 'PREVIEW' } else { 'COMPLETE' })
    return
}

if ($Kill) {
    Invoke-ReparoKill
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if ($Status) {
    Show-ReparoStatus
    if ($Sweep) {
        Write-Host ''
        Write-ReparoConsole 'Sweeping stale running logs' Magenta
        Invoke-ReparoStaleLogSweep -Delete:$DeleteStale
    }

    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if ($Sweep) {
    Invoke-ReparoStaleLogSweep -Delete:$DeleteStale
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if ($DeleteStale) {
    Write-Warning '-DeleteStale only has an effect when used with -Sweep.'
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

if ($Tail -and -not ($Update -or $Winget -or $WingetDiscover -or $WingetHealth -or $Search -or $AddVersionLock -or $ListVersionLocks -or $MigrateChocoToWinget -or $FinalizeChocolateyRemoval -or $Force -or $Preview -or $WindowsUpdate -or $WindowsFeatureUpdate -or $WslApt -or $SevenZip -or $Include -or $New -or $Kill -or $Sweep -or $DeleteStale -or $CheckApp -or $LockApp -or $SignOut)) {
    $tailTarget = Get-ReparoActiveLogPath -ExcludeProcessIds @($PID)
    if ($tailTarget) {
        Write-ReparoConsole ("Following log: {0}" -f $tailTarget) Cyan
        Invoke-ReparoTailLog -LogPath $tailTarget -TailLines $TailLines -Follow
    }
    else {
        Write-Warning 'No active or completed Reparo log was found to tail.'
    }
    Complete-ReparoUtilityLog -Status 'COMPLETE'
    return
}

function Resolve-ReparoCommand {
    param([Parameter(Mandatory)][string]$Name)

    try {
        return @(Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1)[0]
    }
    catch {
        return $null
    }
}

function Test-Cmd($Name) {
    [bool](Resolve-ReparoCommand -Name $Name)
}

function Test-ReparoExecutable {
    param(
        [Parameter(Mandatory)][string]$Name,
        [string[]]$Arguments = @('--version')
    )

    $command = Resolve-ReparoCommand -Name $Name
    if (-not $command) { return $false }

    try {
        # Windows PowerShell 5.1 treats redirected native stderr as error records.
        # Use the native exit and keep the diagnostics even when the parent uses Stop.
        $previousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $PSNativeCommandUseErrorActionPreference = $false
            $global:LASTEXITCODE = $null
            $output = @(& $command.Source @Arguments 2>&1)
            $exitCode = $global:LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousPreference
        }
        foreach ($item in $output) {
            $line = [string]$item
            if (-not [string]::IsNullOrWhiteSpace($line)) {
                Write-ReparoLog ("[CHECK] {0}: {1}" -f $Name, $line)
            }
        }

        return ($null -ne $exitCode -and $exitCode -eq 0)
    }
    catch {
        Write-ReparoLog ("[CHECK] {0} is present but cannot run: {1}" -f $Name, $_.Exception.Message)
        return $false
    }
}

function Test-Admin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        return $false
    }
}

function Get-ReparoIdentityName {
    if ($script:ReparoIsWindows) {
        try { return [Security.Principal.WindowsIdentity]::GetCurrent().Name } catch { }
    }

    if (-not [string]::IsNullOrWhiteSpace([Environment]::UserName)) {
        return [Environment]::UserName
    }

    return 'unknown'
}

function Get-ReparoWindowsReleaseInfo {
    $caption = $null
    $version = $null
    $build = 0

    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $caption = [string]$os.Caption
        $version = [string]$os.Version
        $build = [int]$os.BuildNumber
    }
    catch {
        Write-ReparoDebug ("Unable to query Win32_OperatingSystem: {0}" -f $_.Exception.Message)
    }

    if ([string]::IsNullOrWhiteSpace($caption)) {
        try {
            $currentVersion = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
            $caption = [string]$currentVersion.ProductName
            if ([string]::IsNullOrWhiteSpace($version)) { $version = [string]$currentVersion.DisplayVersion }
            if ($build -le 0) { $build = [int]$currentVersion.CurrentBuildNumber }
        }
        catch {
            Write-ReparoDebug ("Unable to query Windows CurrentVersion registry key: {0}" -f $_.Exception.Message)
        }
    }

    [pscustomobject]@{
        Caption     = $caption
        Version     = $version
        BuildNumber = $build
    }
}

function Invoke-ReparoWindowsFeatureUpdate {
    if (-not (Test-ReparoSectionSelected 'WindowsFeatureUpdate')) { return }

    Write-Step 'WindowsFeatureUpdate'
    Write-ReparoLog '[STEP] WindowsFeatureUpdate'

    $release = Get-ReparoWindowsReleaseInfo
    Write-ReparoLog ("[CHECK] Windows release: {0}; version {1}; build {2}" -f $release.Caption, $release.Version, $release.BuildNumber)

    if ($release.BuildNumber -lt 10240) {
        Write-Skip 'WindowsFeatureUpdate requires Windows 10 or Windows 11; skipping.'
        Write-ReparoLog '[SKIP] WindowsFeatureUpdate requires Windows 10 or Windows 11.'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'WindowsFeatureUpdate' -CurrentVersion $release.Version -Version '-' -Method 'Windows11InstallationAssistant' -Reason 'source OS is older than Windows 10'
        return
    }

    if (-not [Environment]::Is64BitOperatingSystem) {
        Write-Fail 'WindowsFeatureUpdate requires 64-bit Windows.'
        Write-ReparoLog '[ERROR] WindowsFeatureUpdate requires 64-bit Windows.'
        Add-ReparoSummaryRecord -Bucket Failed -Software 'WindowsFeatureUpdate' -CurrentVersion $release.Version -Version '-' -Method 'Windows11InstallationAssistant' -Reason '64-bit Windows required'
        return
    }

    # Process exit success is not evidence of offer discovery or upgrade staging.
    # Neither existing Windows 11 seeker offers nor Windows 10 upgrades have a
    # verified unattended transport. Retain the CLI, but perform no side effects.
    $reason = if ($release.BuildNumber -ge 22000) {
        'Windows 11 seeker-offer automation is unsupported; Assistant transport is unverified'
    }
    else {
        'Windows 10 to Windows 11 automation is unverified; compatibility and transport require a separate pilot'
    }
    Write-Skip "WindowsFeatureUpdate: $reason. No feature update was staged."
    Write-ReparoLog "[SKIP] WindowsFeatureUpdate: $reason. No download, staging or reboot attempted."
    Add-ReparoSummaryRecord -Bucket Skipped -Software 'WindowsFeatureUpdate' -CurrentVersion $release.Version -Version '-' -Method 'WindowsFeatureUpdate' -Reason $reason
    Add-ReparoSummaryNote 'Open Settings > Windows Update, review compatibility and any offered Download & install action, and choose restart timing manually. Reparo has not verified feature-update staging.'
}


function Invoke-ReparoWslControl {
    param([Parameter(Mandatory)][string[]]$Arguments, [switch]$WslCleanupProbe)
    if ($Arguments.Count -ge 3 -and $Arguments[-2] -eq '-c' -and $Arguments[-3] -eq 'sh') {
        $Arguments[-1] = ConvertTo-ReparoWslShellCommand -Script $Arguments[-1]
    }
    $literalArguments = @($Arguments | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ' '
    $command = '$lines = @(& wsl.exe ' + $literalArguments + ' 2>&1); $code = $LASTEXITCODE; $lines | ForEach-Object { ([string]$_) -replace "`0", "" }; exit $code'
    Invoke-ReparoTimedCommand -ShellPath (Resolve-ReparoShell) -Command $command -Section 'WslControl' -TimeoutSeconds 30 -WslCleanupProbe:$WslCleanupProbe
}

function ConvertTo-ReparoWslShellCommand {
    param([Parameter(Mandatory)][string]$Script)
    # Windows PowerShell 5.1's legacy native quoting drops embedded double quotes.
    # Send an ASCII-only command; decode the exact POSIX script inside the distro.
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($Script -replace "`r", '')))
    "printf %s $encoded | base64 -d | sh"
}

function Get-ReparoWslNames {
    param([switch]$Running)
    $arguments = @('--list', '--quiet')
    if ($Running) { $arguments += '--running' }
    $result = Invoke-ReparoWslControl -Arguments $arguments
    if ($result.ExitCode -ne 0 -or $result.TimedOut) { throw 'Cannot establish WSL distro state; no distro will be started or stopped.' }
    foreach ($line in $result.Output) {
        $name = (([string]$line) -replace "`0", '').Trim()
        if (-not $name) { continue }
        # Quiet enumeration should contain only distro names, never help/error output.
        if ($name -match '^(?i:Copyright|Usage:|Arguments:|Options:|Examples:|\[|--)' -or $name -match '[\x00-\x1f]') {
            throw 'Unexpected WSL enumeration output; refusing distro operations.'
        }
        $name
    }
}

function Get-ReparoWslProcessSnapshotScript {
    # PID + kernel start time prevents PID reuse from hiding a new workload.
    @'
snapshot() {
    for f in /proc/[0-9]*/stat; do
        [ -r "$f" ] || continue
        stat=$(cat "$f" 2>/dev/null) || continue
        pid=${stat%% *}; rest=${stat##*) }
        start=$(printf '%s\n' "$rest" | awk '{print $20}')
        printf '%s:%s\n' "$pid" "$start"
    done
}
'@
}

function Complete-ReparoWslDistro {
    param([string]$Distro, [string]$Baseline)
    # Never launch a distro merely to clean it up, or terminate an existing workload.
    if (@(Get-ReparoWslNames -Running) -notcontains $Distro) {
        Write-ReparoLog "[WSL-CLEANUP] ${Distro}: already stopped."
        return
    }
    $probe = (Get-ReparoWslProcessSnapshotScript) + "`n" + @'
baseline=BASELINE
[ -f "$baseline" ] || exit 4
ancestors=" $$ "
p=$$
while [ "$p" -gt 1 ]; do
    stat=$(cat "/proc/$p/stat" 2>/dev/null) || exit 4
    rest=${stat##*) }; p=$(printf '%s\n' "$rest" | awk '{print $2}')
    ancestors="$ancestors$p "
done
# Collect without command substitution: its temporary subshell would be a new process.
current="$baseline.current"
snapshot > "$current"
busy=0
while IFS= read -r identity; do
    pid=${identity%%:*}
    case "$ancestors" in *" $pid "*) continue ;; esac
    # Snapshot's own transient cat/awk processes have already exited.
    [ -d "/proc/$pid" ] || continue
    grep -qxF "$identity" "$baseline" || busy=1
done < "$current"
rm -f "$baseline" "$current"
[ "$busy" -eq 0 ] || exit 3
exit 0
'@
    $probe = $probe.Replace('BASELINE', ("'" + $Baseline + "'"))
    $check = Invoke-ReparoWslControl -Arguments @('--distribution', $Distro, '--exec', 'sh', '-c', $probe) -WslCleanupProbe
    if ($check.ExitCode -ne 0 -or $check.TimedOut) {
        $reason = if ($check.ExitCode -eq 3) { 'new processes appeared during maintenance' } else { 'safe cleanup could not be established' }
        Write-ReparoLog "[WSL-CLEANUP-DEFERRED] ${Distro}: $reason; left running."
        Add-ReparoSummaryNote "WSL ${Distro} left running: $reason. Review the workload before stopping it."
        if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) { Add-ReparoOutcome -Backend WSL -Package $Distro -Phase lifecycle -Outcome $(if ($check.ExitCode -eq 3 -and -not $check.TimedOut) { 'coverage' } else { 'unknown' }) -Reason ("Cleanup deferred; workload preserved: " + $reason) }
        return
    }
    $stop = Invoke-ReparoWslControl -Arguments @('--terminate', $Distro)
    if ($stop.ExitCode -ne 0 -or $stop.TimedOut -or @(Get-ReparoWslNames -Running) -contains $Distro) {
        throw "WSL ${Distro} termination was not confirmed; review its state."
    }
    Write-ReparoLog "[WSL-CLEANUP] ${Distro}: stopped maintenance-started distro; no new workload detected."
}

function Get-ReparoAptDeltaScript {
    # Installed-package snapshots are evidence, not a package upgrade count from
    # a section exit. No full-upgrade, phasing override, hold or policy changes.
    @'
before=$(mktemp /tmp/reparo-apt-before.XXXXXX) || exit 22
after=$(mktemp /tmp/reparo-apt-after.XXXXXX) || { rm -f "$before"; exit 22; }
trap 'rm -f "$before" "$after"' EXIT
inventory_ok=0
if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f '${binary:Package}\t${Version}\n' > "$before"; then inventory_ok=1; fi
apt_status=0
if [ "$(id -u)" -eq 0 ]; then
    DEBIAN_FRONTEND=noninteractive apt update && DEBIAN_FRONTEND=noninteractive apt -y upgrade && DEBIAN_FRONTEND=noninteractive apt -y autoremove || apt_status=$?
else
    command -v sudo >/dev/null 2>&1 || exit 21
    sudo -n -l -- env DEBIAN_FRONTEND=noninteractive apt update >/dev/null 2>&1 || exit 21
    sudo -n env DEBIAN_FRONTEND=noninteractive apt update && sudo -n env DEBIAN_FRONTEND=noninteractive apt -y upgrade && sudo -n env DEBIAN_FRONTEND=noninteractive apt -y autoremove || apt_status=$?
fi
if [ "$inventory_ok" -eq 1 ] && dpkg-query -W -f '${binary:Package}\t${Version}\n' > "$after"; then
    printf '%s\n' 'REPARO-APT-INVENTORY available'
    awk -F '\t' 'NR==FNR {old[$1]=$2;next} ($1 in old) && old[$1]!=$2 {printf "REPARO-APT-DELTA\t%s\t%s\t%s\n",$1,old[$1],$2}' "$before" "$after"
else
    printf '%s\n' 'REPARO-APT-INVENTORY unavailable'
fi
exit "$apt_status"
'@
}

function Add-ReparoAptOutcomes {
    param([string]$Backend, [string[]]$Output, $ExitCode)
    foreach ($line in $Output) {
        if ($line -match '^REPARO-APT-DELTA\t(?<Package>[^\t]+)\t(?<Old>[^\t]+)\t(?<New>[^\t]+)$') {
            Add-ReparoOutcome -Backend $Backend -Package $matches.Package -Outcome changed -Reason 'Observed installed dpkg version delta.' -OldVersion $matches.Old -NewVersion $matches.New -Effect version-change -ExitCode $ExitCode
        }
    }
    $available = @($Output | Where-Object { $_ -eq 'REPARO-APT-INVENTORY available' }).Count -gt 0
    Add-ReparoOutcome -Backend $Backend -Package $Backend -Phase command -Outcome $(if ($null -eq $ExitCode) { 'unknown' } elseif ($ExitCode -eq 0) { 'command-success' } else { 'failed' }) -Reason $(if ($available) { 'apt command finished; installed version deltas recorded separately; zero deltas is a no-op.' } else { 'apt command result retained; installed version delta inventory unavailable.' }) -ExitCode $ExitCode -Effect $(if ($available -and @($Output | Where-Object { $_ -like 'REPARO-APT-DELTA*' }).Count -eq 0) { 'unchanged' } else { 'unknown' })
}

function Invoke-ReparoWslApt {
    if ($Preview) {
        Write-ReparoLog '[DRY-RUN] WslApt: would maintain selected user distros and preserve running workloads; no WSL commands executed.'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'WslApt' -Version '-' -Method 'wsl/apt' -Reason 'preview only'
        return
    }
    if (-not (Test-Cmd 'wsl')) {
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'WslApt' -Version '-' -Method 'wsl/apt' -Reason 'wsl not found'
        return
    }
    try {
        $initialRunning = @(Get-ReparoWslNames -Running)
        $distros = @(Get-ReparoWslNames)
        if (-not $distros.Count) {
            Add-ReparoSummaryRecord -Bucket Skipped -Software 'WslApt' -Version '-' -Method 'wsl/apt' -Reason 'no installed distros'
        }
        foreach ($distro in $distros) {
            $section = "WslApt:$distro"
            if (-not (Test-ReparoSectionSelected $section)) { continue }
            if ($distro -match '^(?i:docker-desktop|rancher-desktop|podman-machine)(?:$|[-_])') {
                Add-ReparoSummaryRecord -Bucket Skipped -Software $section -Version '-' -Method 'wsl/apt' -Reason 'internal container distro; never launched for apt'
                continue
            }
            # Recheck immediately before launch; another client may have started it.
            $wasRunning = ($initialRunning -contains $distro -or @(Get-ReparoWslNames -Running) -contains $distro)
            $baseline = '/tmp/reparo-' + [guid]::NewGuid().ToString('N') + '.processes'
            $linux = (Get-ReparoWslProcessSnapshotScript) + "`n"
            if (-not $wasRunning) { $linux += "umask 077; snapshot > '$baseline' || exit 22`n" }
            $linux += Get-ReparoAptDeltaScript
            $distroLiteral = ConvertTo-ReparoPowerShellLiteral -Value $distro
            $linuxLiteral = ConvertTo-ReparoPowerShellLiteral -Value (ConvertTo-ReparoWslShellCommand -Script $linux)
            $command = "Stop-ReparoAtSafeBoundary 'before WSL maintenance'; & wsl.exe --distribution $distroLiteral --exec sh -c $linuxLiteral; exit `$LASTEXITCODE"
            $result = $null
            try {
                Write-Step $section
                $result = Invoke-ReparoTimedCommand -ShellPath (Resolve-ReparoShell) -Command $command -Section $section -TimeoutSeconds $WslAptTimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
                if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) { Add-ReparoAptOutcomes -Backend $section -Output $result.Output -ExitCode $result.ExitCode }
                $bucket = 'Failed'; $reason = "exit code $($result.ExitCode)"
                switch ($result.ExitCode) {
                    0 { $bucket = 'Skipped'; $reason = 'apt commands succeeded; installed version deltas reported separately' }
                    20 { $bucket = 'Skipped'; $reason = 'apt not present' }
                    21 { $bucket = 'Skipped'; $reason = 'sudo requires password or is unavailable' }
                    130 {
                        if (@($result.Output | Where-Object { $_ -match '^REPARO-STEP-SKIPPED safe boundary:' }).Count) {
                            $bucket = 'Skipped'; $reason = 'safe boundary before WSL maintenance'
                        }
                    }
                }
                Add-ReparoSummaryRecord -Bucket $bucket -Software $section -Version '-' -Method 'wsl/apt' -Reason $reason
            }
            finally {
                if (-not $wasRunning) {
                    try { Complete-ReparoWslDistro -Distro $distro -Baseline $baseline }
                    catch {
                        Write-ReparoLog "[WSL-CLEANUP-DEFERRED] ${distro}: $($_.Exception.Message)"
                        Add-ReparoSummaryNote "WSL ${distro}: cleanup unconfirmed; inspect state before stopping it."
                    }
                }
                else { Write-ReparoLog "[WSL-CLEANUP] ${distro}: preserved previously running workload." }
            }
            if ($result -and $result.SkipRequested) { break }
        }
    }
    catch {
        Write-ReparoLog "[ERROR] WslApt: $($_.Exception.Message)"
        Add-ReparoSummaryRecord -Bucket Failed -Software 'WslApt' -Version '-' -Method 'wsl/apt' -Reason $_.Exception.Message
    }
}

function Get-ReparoInteractiveUserName {
    try {
        $explorers = @(Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe'" -ErrorAction SilentlyContinue)
        foreach ($explorer in $explorers | Sort-Object CreationDate -Descending) {
            try {
                $owner = Invoke-CimMethod -InputObject $explorer -MethodName GetOwner -ErrorAction Stop
                if ($owner -and -not [string]::IsNullOrWhiteSpace($owner.User)) {
                    if ([string]::IsNullOrWhiteSpace($owner.Domain)) {
                        return $owner.User
                    }

                    return ('{0}\{1}' -f $owner.Domain, $owner.User)
                }
            }
            catch {
                Write-ReparoDebug ("Unable to inspect explorer.exe owner for PID {0}: {1}" -f $explorer.ProcessId, $_.Exception.Message)
            }
        }
    }
    catch {
        Write-ReparoDebug ("Unable to enumerate explorer.exe for interactive user detection: {0}" -f $_.Exception.Message)
    }

    return $null
}

function Test-ReparoSectionSelected($Section) {
    $includeText = ''
    if ($Include -and $Include.Count -gt 0) {
        $includeText = $Include -join ','
    }

    Write-ReparoDebug ("Test-ReparoSectionSelected({0}) Force={1} Update={2} WindowsUpdate={3} WindowsFeatureUpdate={4} MigrateChocoToWinget={5} FinalizeChocolateyRemoval={6} Include={7}" -f $Section, $Force, $Update, $WindowsUpdate, $WindowsFeatureUpdate, $MigrateChocoToWinget, $FinalizeChocolateyRemoval, $includeText)
    if ($Include -and $Include.Count -gt 0) {
        if ($Include -contains $Section) { return $true }
        # Only WSL apt has dynamically named per-distro child sections.
        if ($Section -like 'WslApt:*') { return ($Include -contains 'WslApt') }
        if ($Section -eq 'WslApt') { return (@($Include | Where-Object { $_ -like 'WslApt:*' }).Count -gt 0) }
        return $false
    }
    if ($Section -eq 'WindowsFeatureUpdate' -and -not $WindowsFeatureUpdate) { return $false }
    if ($Force) { return $true }
    if ($WindowsFeatureUpdate) { return ($Section -eq 'WindowsFeatureUpdate') }
    if ($WslApt) { return ($Section -eq 'WslApt' -or $Section -like 'WslApt:*') }
    if (($MigrateChocoToWinget -or $FinalizeChocolateyRemoval) -and -not ($Update -or $WindowsUpdate -or $WindowsFeatureUpdate -or $Winget -or $WingetDiscover -or $WslApt)) {
        return $false
    }

    return ($Section -eq 'WindowsUpdate')
}

function Ensure-ReparoPSWindowsUpdate {
    if (Get-Command Get-WindowsUpdate -ErrorAction SilentlyContinue) {
        Write-ReparoDebug 'Get-WindowsUpdate already available.'
        return $true
    }

    try {
        Write-ReparoLog '[INFO] PSWindowsUpdate not found; attempting install from PSGallery.'
        Write-ReparoDebug 'Starting PSWindowsUpdate bootstrap path.'
        Write-ReparoEventLog -EventId 1510 -EntryType Information -Message @"
Reparo bootstrap requested: PSWindowsUpdate.

Computer: $env:COMPUTERNAME
PID: $PID
Repository: PSGallery
Scope: AllUsers
Log: $script:ReparoLogPath
"@
        if (-not (Ensure-ReparoNuGetProvider)) {
            Write-ReparoLog '[WARN] NuGet provider unavailable; skipping PSWindowsUpdate bootstrap.'
            return $false
        }

        Import-ReparoBootstrapModule -Name 'PowerShellGet'
        if (Get-Command Set-PSRepository -ErrorAction SilentlyContinue) {
            Set-PSRepository -Name 'PSGallery' -InstallationPolicy Trusted -ErrorAction SilentlyContinue | Out-Null
        }
        Install-Module -Name 'PSWindowsUpdate' -Force -AllowClobber -Scope AllUsers -Repository 'PSGallery' -ErrorAction Stop | Out-Null
        Import-Module PSWindowsUpdate -Force -ErrorAction Stop

        if (Get-Command Get-WindowsUpdate -ErrorAction SilentlyContinue) {
            Write-ReparoLog '[DONE] PSWindowsUpdate installed successfully.'
            Write-ReparoDebug 'PSWindowsUpdate bootstrap completed and Get-WindowsUpdate is now available.'
            Write-ReparoEventLog -EventId 1511 -EntryType Information -Message @"
Reparo bootstrap completed: PSWindowsUpdate.

Computer: $env:COMPUTERNAME
PID: $PID
Repository: PSGallery
Scope: AllUsers
Log: $script:ReparoLogPath
"@
            return $true
        }

        throw 'PSWindowsUpdate installed, but Get-WindowsUpdate is still unavailable.'
    }
    catch {
        Write-ReparoLog ("[WARN] PSWindowsUpdate install failed: {0}" -f $_.Exception.Message)
        Write-ReparoDebug ("PSWindowsUpdate bootstrap failed: {0}" -f $_.Exception.Message)
        Write-ReparoEventLog -EventId 1512 -EntryType Warning -Message @"
Reparo bootstrap failed: PSWindowsUpdate.

Computer: $env:COMPUTERNAME
PID: $PID
Error: $($_.Exception.Message)
Log: $script:ReparoLogPath
"@
        return $false
    }
}

function Get-ReparoPowerShell7Target {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][ValidateSet('x64', 'arm64')][string]$Architecture)

    $Architecture = $Architecture.ToLowerInvariant()
    $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest' -Headers @{ 'User-Agent' = 'Reparo-PowerShell7' } -TimeoutSec 30 -ErrorAction Stop
    $version = $null
    $match = [regex]::Match([string]$release.tag_name, '^v(7\.\d+\.\d+)$')
    if (-not $match.Success -or -not [version]::TryParse($match.Groups[1].Value, [ref]$version) -or $release.draft -ne $false -or $release.prerelease -ne $false) {
        throw 'Official PowerShell latest-release metadata is not a published stable PowerShell 7 release.'
    }
    $versionText = $match.Groups[1].Value
    $packageType = 'msi'
    $assetName = 'PowerShell-{0}-win-{1}.msi' -f $versionText, $Architecture
    $assets = @($release.assets | Where-Object { $_.name -ieq $assetName })
    if ($assets.Count -eq 0) {
        # PowerShell 7.7+ ships ZIP/MSIX, not MSI. ZIP preserves machine/SYSTEM
        # availability without replacing the existing MSI-owned installation.
        $packageType = 'zip'
        $assetName = 'PowerShell-{0}-win-{1}.zip' -f $versionText, $Architecture
        $assets = @($release.assets | Where-Object { $_.name -ieq $assetName })
    }
    $expectedUrl = 'https://github.com/PowerShell/PowerShell/releases/download/{0}/{1}' -f $release.tag_name, $assetName
    if ($assets.Count -ne 1 -or $assets[0].name -cne $assetName -or $assets[0].browser_download_url -cne $expectedUrl) {
        throw "Official latest stable PowerShell package is missing or invalid: $assetName. No older release was selected."
    }
    $sha256 = ''
    if ($packageType -eq 'zip') {
        $digest = if ($assets[0].PSObject.Properties['digest']) { [string]$assets[0].digest } else { '' }
        $hashMatch = [regex]::Match($digest, '^sha256:([0-9a-fA-F]{64})$')
        if (-not $hashMatch.Success) {
            throw "Official SHA-256 metadata is missing or invalid for $assetName; refusing an unverified ZIP installation."
        }
        $sha256 = $hashMatch.Groups[1].Value.ToUpperInvariant()
    }
    return [pscustomobject]@{
        Channel = 'Stable'; Version = $version; VersionText = $versionText
        Architecture = $Architecture; Release = $release; Asset = $assets[0]
        AssetName = $assetName; PackageType = $packageType; Sha256 = $sha256
    }
}

function Get-ReparoPowerShell7MsiAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][version]$TargetVersion,
        [AllowNull()][version]$CurrentVersion,
        [version[]]$RegisteredVersions = @(),
        [bool]$ExecutablePresent = $false
    )

    if ($ExecutablePresent -and $null -eq $CurrentVersion) {
        throw 'The existing machine-wide PowerShell executable version could not be verified. It was left unchanged to avoid an unintended downgrade.'
    }
    # MSI commonly writes a fourth zero component; 7.6.10 and 7.6.10.0
    # describe the same release, not a downgrade. Preserve nonzero revisions.
    $normalizeVersion = {
        param([version]$Value)
        if ($null -ne $Value) {
            [version]::new($Value.Major, $Value.Minor, [Math]::Max(0, $Value.Build), [Math]::Max(0, $Value.Revision))
        }
    }
    $TargetVersion = & $normalizeVersion $TargetVersion
    $CurrentVersion = & $normalizeVersion $CurrentVersion
    $RegisteredVersions = @($RegisteredVersions | ForEach-Object { & $normalizeVersion $_ })
    $newestRegistration = $RegisteredVersions | Sort-Object -Descending | Select-Object -First 1
    if ($ExecutablePresent -and $CurrentVersion -ge $TargetVersion -and $CurrentVersion -eq $newestRegistration) {
        return 'Current'
    }
    $newerRegistration = @($RegisteredVersions | Where-Object { $_ -gt $TargetVersion })
    if (($CurrentVersion -and $CurrentVersion -gt $TargetVersion) -or $newerRegistration.Count -gt 0) {
        throw "A newer machine-wide PowerShell executable or MSI registration was found, but a complete current installation could not be verified. It was left unchanged; refusing to downgrade to $TargetVersion."
    }
    return 'Install'
}

function Get-ReparoPowerShell7ManagedRoot {
    param([string]$ManagedRoot)
    if (-not $ManagedRoot) {
        $programFilesRoot = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
        $ManagedRoot = Join-Path $programFilesRoot 'PowerShell\Reparo'
    }
    if (-not [IO.Path]::IsPathRooted($ManagedRoot)) { throw 'PowerShell managed root must be absolute.' }
    $fullRoot = [IO.Path]::GetFullPath($ManagedRoot)
    if ($fullRoot.TrimEnd('\','/') -eq ([IO.Path]::GetPathRoot($fullRoot)).TrimEnd('\','/')) { throw 'PowerShell managed root cannot be a volume root.' }
    $root = $fullRoot.TrimEnd([IO.Path]::DirectorySeparatorChar)
    Test-ReparoPowerShell7SafePath -Path $root
    return $root
}

function Install-ReparoPowerShell7ManagedRoot {
    param([string]$ManagedRoot)
    $root = Get-ReparoPowerShell7ManagedRoot -ManagedRoot $ManagedRoot
    $windowsPlatform = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
    $parent = [IO.Path]::GetDirectoryName($root)
    if ($windowsPlatform) {
        [void][IO.Directory]::CreateDirectory($parent)
        # A writable parent could replace a protected child. Validate existing
        # ancestors without changing them; volume roots have separate ACL policy.
        $ancestor = $parent
        while ($ancestor -and $ancestor -ne [IO.Path]::GetPathRoot($ancestor)) {
            Test-ReparoPowerShell7SafePath -Path $ancestor
            Test-ReparoPowerShell7ManagedRootAccess -Path $ancestor
            $ancestor = [IO.Path]::GetDirectoryName($ancestor)
        }
    }
    if (Test-Path -LiteralPath $root) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'PowerShell managed root is not a directory.' }
        Test-ReparoPowerShell7ManagedRootAccess -Path $root
        return $root
    }
    if (-not $windowsPlatform) { [void][IO.Directory]::CreateDirectory($root); return $root }
    $security = New-Object Security.AccessControl.DirectorySecurity
    $security.SetAccessRuleProtection($true,$false)
    $security.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $rights = [ordered]@{
        'S-1-5-18'='FullControl'; 'S-1-5-32-544'='FullControl'; 'S-1-5-32-545'='ReadAndExecute'
        # Child owners are not inherited. OWNER RIGHTS removes their implicit
        # WRITE_DAC while elevated administrators retain the explicit full grant.
        'S-1-3-4'='ReadPermissions'
    }
    foreach ($entry in $rights.GetEnumerator()) {
        $sid = New-Object Security.Principal.SecurityIdentifier($entry.Key)
        $rule = New-Object Security.AccessControl.FileSystemAccessRule($sid,([Security.AccessControl.FileSystemRights]$entry.Value),$inherit,([Security.AccessControl.PropagationFlags]::None),([Security.AccessControl.AccessControlType]::Allow))
        $security.AddAccessRule($rule)
    }
    $directory = New-Object IO.DirectoryInfo($root)
    if ([IO.DirectoryInfo].GetMethod('Create',[type[]]@([Security.AccessControl.DirectorySecurity]))) {
        $directory.Create($security) # Windows PowerShell 5.1 / .NET Framework.
    } else {
        [IO.FileSystemAclExtensions]::Create($directory,$security) # PowerShell 7 / .NET.
    }
    Test-ReparoPowerShell7SafePath -Path $root
    Test-ReparoPowerShell7ManagedRootAccess -Path $root
    return $root
}

function Test-ReparoPowerShell7SafePath {
    param([Parameter(Mandatory=$true)][string]$Path)
    $itemPath = [IO.Path]::GetFullPath($Path)
    while ($itemPath) {
        if (Test-Path -LiteralPath $itemPath) {
            if ((Get-Item -LiteralPath $itemPath -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "PowerShell managed path contains a reparse point: $itemPath"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($itemPath)
        if ($parent -eq $itemPath) { break }
        $itemPath = $parent
    }
}

function Test-ReparoPowerShell7ManagedRootAccess {
    param([Parameter(Mandatory=$true)][string]$Path)
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return }
    $writeMask = ([int][Security.AccessControl.FileSystemRights]'Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership') -bor 0x50000000
    $trustedSids = @('S-1-5-18','S-1-5-32-544','S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $ownerRestricted = $false
    # Read SIDs directly. App-package and capability ACEs can be valid even when
    # Windows has no account name to translate back to a SID.
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) { continue }
        $sid = $rule.IdentityReference.Value
        if ($sid -eq 'S-1-3-4') { $ownerRestricted = $true }
        if ($rule.AccessControlType -eq 'Allow' -and ($rule.FileSystemRights -band $writeMask) -and $sid -notin $trustedSids) {
            throw "PowerShell managed path allows writes outside Administrators/SYSTEM/TrustedInstaller: $Path ($sid)"
        }
    }
    # An untrusted owner can otherwise rewrite a read-only DACL through its
    # implicit WRITE_DAC right, even without an explicit writable access rule.
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trustedSids -and -not $ownerRestricted) {
        throw "PowerShell managed path has an unrestricted untrusted owner: $Path"
    }
}

function Get-ReparoPowerShell7Record {
    param([Parameter(Mandatory=$true)][string]$Path)
    Test-ReparoPowerShell7SafePath -Path $Path
    Test-ReparoPowerShell7ManagedRootAccess -Path $Path
    $record = [IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop
    if ($record.schema -cne 'reparo-powershell/1' -or
        [string]$record.Version -cnotmatch '^7\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or
        [string]$record.Architecture -cnotmatch '^(x64|arm64)$' -or
        [string]$record.Sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid PowerShell managed package record.' }
    $expectedUrl = 'https://github.com/PowerShell/PowerShell/releases/download/v{0}/PowerShell-{0}-win-{1}.zip' -f $record.Version,$record.Architecture
    if ($record.Url -cne $expectedUrl) { throw 'PowerShell managed package record has an unexpected download URL.' }
    return $record
}

function Get-ReparoPowerShell7ProductVersion {
    param([Parameter(Mandatory=$true)][string]$Path)
    $text = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path).ProductVersion
    if ($text -notmatch '^\s*(?<Version>[0-9]+\.[0-9]+\.[0-9]+)(?:\.0)?(?:\s+SHA:\s*[0-9a-fA-F]+(?:\+[0-9a-fA-F]+)?|\+[0-9A-Za-z.-]+)?\s*$') {
        throw "PowerShell executable has an unrecognized product version: $text"
    }
    return [version]$matches.Version
}

function Get-ReparoPowerShell7ProbeVersion {
    param([Parameter(Mandatory=$true)][string]$Path)
    $output = @(& $Path -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>&1)
    if ($LASTEXITCODE -ne 0 -or $output.Count -ne 1 -or [string]$output[0] -notmatch '^7\.[0-9]+\.[0-9]+$') {
        throw 'PowerShell managed executable did not pass its startup/version probe.'
    }
    return [version]([string]$output[0])
}

function Test-ReparoPowerShell7RuntimeTree {
    param([Parameter(Mandatory=$true)][string]$Directory)
    $pending = New-Object 'System.Collections.Generic.Queue[string]'
    $pending.Enqueue($Directory)
    while ($pending.Count) {
        $folder = $pending.Dequeue()
        Test-ReparoPowerShell7SafePath -Path $folder
        Test-ReparoPowerShell7ManagedRootAccess -Path $folder
        foreach ($item in (Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop)) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "PowerShell managed runtime contains a reparse point: $($item.FullName)" }
            Test-ReparoPowerShell7ManagedRootAccess -Path $item.FullName
            if ($item.PSIsContainer) { $pending.Enqueue($item.FullName) }
        }
    }
}

function Get-ReparoManagedPowerShell7Path {
    param([string]$ManagedRoot)
    $root = Get-ReparoPowerShell7ManagedRoot -ManagedRoot $ManagedRoot
    $currentPath = Join-Path $root 'current.json'
    if (-not (Test-Path -LiteralPath $currentPath)) { return $null }
    # Discovery must enforce the same parent trust as installation before an
    # elevated caller uses a runtime beneath a replaceable directory.
    $ancestor = [IO.Path]::GetDirectoryName($root)
    while ($ancestor -and $ancestor -ne [IO.Path]::GetPathRoot($ancestor)) {
        Test-ReparoPowerShell7ManagedRootAccess -Path $ancestor
        $ancestor = [IO.Path]::GetDirectoryName($ancestor)
    }
    Test-ReparoPowerShell7ManagedRootAccess -Path $root
    $record = Get-ReparoPowerShell7Record -Path $currentPath
    $directory = Join-Path $root ('{0}-{1}' -f $record.Version,$record.Architecture)
    $executable = Join-Path $directory 'pwsh.exe'
    Test-ReparoPowerShell7SafePath -Path $executable
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) { throw 'PowerShell managed executable is missing.' }
    $owner = Get-ReparoPowerShell7Record -Path (Join-Path $directory 'reparo-package.json')
    foreach ($name in @('Version','Architecture','Sha256','Url')) {
        if ([string]$owner.$name -cne [string]$record.$name) { throw 'PowerShell active record does not match its owned package.' }
    }
    Test-ReparoPowerShell7RuntimeTree -Directory $directory
    if ((Get-ReparoPowerShell7ProductVersion -Path $executable) -ne [version]$record.Version) { throw 'PowerShell managed executable version does not match its record.' }
    return $executable
}

function Get-ReparoPowerShell7MachinePath {
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment',$false)
    if (-not $key) { throw 'Machine environment registry key is unavailable.' }
    try {
        if ($key.GetValueNames() -notcontains 'Path') { return $null }
        if ($key.GetValueKind('Path') -notin @([Microsoft.Win32.RegistryValueKind]::String,[Microsoft.Win32.RegistryValueKind]::ExpandString)) { throw 'Machine PATH registry type is unsupported.' }
        return $key.GetValue('Path',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally { $key.Dispose() }
}
function Set-ReparoPowerShell7MachinePath {
    param([AllowNull()][object]$Value)
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment',$true)
    if (-not $key) { throw 'Machine environment registry key is not writable.' }
    try {
        if ($null -eq $Value) { $key.DeleteValue('Path',$false); return }
        $kind = if ($key.GetValueNames() -contains 'Path') { $key.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
        if ($kind -notin @([Microsoft.Win32.RegistryValueKind]::String,[Microsoft.Win32.RegistryValueKind]::ExpandString)) { throw 'Machine PATH registry type is unsupported.' }
        $key.SetValue('Path',[string]$Value,$kind)
    } finally { $key.Dispose() }
}

function Test-ReparoPowerShell7RecordBytes {
    param([Parameter(Mandatory=$true)][string]$Path,[AllowNull()][byte[]]$Bytes)
    Test-ReparoPowerShell7SafePath -Path $Path
    if (-not [IO.File]::Exists($Path)) { return $null -eq $Bytes }
    if ($null -eq $Bytes) { return $false }
    return [Convert]::ToBase64String([IO.File]::ReadAllBytes($Path)) -ceq [Convert]::ToBase64String($Bytes)
}

function Set-ReparoPowerShell7Record {
    param([Parameter(Mandatory=$true)][string]$Path,[AllowNull()][byte[]]$Bytes)
    if ($null -eq $Bytes) { [IO.File]::Delete($Path); return }
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $backup = $temporary + '.bak'
    try {
        [IO.File]::WriteAllBytes($temporary,$Bytes)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary,$Path,$backup) }
        else { [IO.File]::Move($temporary,$Path) }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
        if ([IO.File]::Exists($backup)) { [IO.File]::Delete($backup) }
    }
}

function Install-ReparoPowerShell7Archive {
    param([Parameter(Mandatory=$true)][string]$Archive,[Parameter(Mandatory=$true)][string]$Destination)
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $archiveFile = [IO.Compression.ZipFile]::OpenRead($Archive)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        foreach ($entry in $archiveFile.Entries) {
            $relative = $entry.FullName.Replace('\','/')
            $segments = $relative.TrimEnd('/').Split('/')
            if (-not $relative -or $relative.StartsWith('/') -or ($entry.ExternalAttributes -band 0x400) -or
                (($entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000 -or
                ($segments | Where-Object { $_ -in @('','.', '..') -or $_ -match '[<>:"|?*\x00-\x1f]' -or $_ -match '[ .]$' -or $_ -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)' })) {
                throw "Unsafe PowerShell archive entry: $($entry.FullName)"
            }
            if (-not $seen.Add($relative.TrimEnd('/'))) { throw 'PowerShell archive has duplicate or ambiguous paths.' }
            $target = [IO.Path]::GetFullPath((Join-Path $Destination ($segments -join [IO.Path]::DirectorySeparatorChar)))
            if (-not $target.StartsWith(([IO.Path]::GetFullPath($Destination) + [IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase)) { throw 'PowerShell archive entry escapes its staging directory.' }
            if ($relative.EndsWith('/')) { [void][IO.Directory]::CreateDirectory($target); continue }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            $inputStream = $entry.Open(); $outputStream = $null
            try { $outputStream = [IO.File]::Open($target,[IO.FileMode]::CreateNew); $inputStream.CopyTo($outputStream) }
            finally { if ($outputStream) { $outputStream.Dispose() }; $inputStream.Dispose() }
        }
    } finally { $archiveFile.Dispose() }
}

function Test-ReparoPowerShell7ZipExecutable {
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][version]$Version)
    Test-ReparoPowerShell7SafePath -Path $Path
    Test-ReparoPowerShell7RuntimeTree -Directory ([IO.Path]::GetDirectoryName($Path))
    $signature = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch '(^|,\s*)CN=Microsoft Corporation(,|$)') { throw 'PowerShell ZIP executable lacks a valid Microsoft Authenticode signature.' }
    if ((Get-ReparoPowerShell7ProductVersion -Path $Path) -ne $Version -or
        (Get-ReparoPowerShell7ProbeVersion -Path $Path) -ne $Version) { throw 'PowerShell ZIP executable version differs from the selected release.' }
}

function Install-ReparoPowerShell7Zip {
    param([Parameter(Mandatory=$true)]$Target,[string]$ManagedRoot)
    $versionText = [string]$Target.VersionText
    if ($Target.PackageType -cne 'zip' -or $versionText -cnotmatch '^7\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or
        [version]$Target.Version -ne [version]$versionText -or [string]$Target.Sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid PowerShell ZIP target.' }
    if ([string]$Target.AssetName -cnotmatch ('^PowerShell-' + [regex]::Escape($versionText) + '-win-(?<Architecture>x64|arm64)\.zip$')) { throw 'Unexpected PowerShell ZIP asset name.' }
    $architecture = $matches.Architecture
    $url = 'https://github.com/PowerShell/PowerShell/releases/download/v{0}/{1}' -f $versionText,$Target.AssetName
    if ($Target.Asset.browser_download_url -cne $url) { throw 'Unexpected PowerShell ZIP download URL.' }
    $root = Install-ReparoPowerShell7ManagedRoot -ManagedRoot $ManagedRoot
    $lockHasher = [Security.Cryptography.SHA256]::Create()
    try { $lockId = [BitConverter]::ToString($lockHasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-','') }
    finally { $lockHasher.Dispose() }
    $lockPrefix = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { 'Global\' } else { '' }
    $mutex = New-Object Threading.Mutex($false,($lockPrefix + 'Reparo.PowerShell7.' + $lockId)); $locked = $false; $stage = $null
    try {
        try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { throw 'Another PowerShell managed installation is already active.' }
        $currentPath = Join-Path $root 'current.json'
        $oldExecutable = Get-ReparoManagedPowerShell7Path -ManagedRoot $root
        $oldBytes = if ([IO.File]::Exists($currentPath)) { [IO.File]::ReadAllBytes($currentPath) } else { $null }
        if ($oldExecutable) {
            $oldRecord = Get-ReparoPowerShell7Record -Path $currentPath
            if ($oldRecord.Architecture -cne $architecture) { throw 'Existing managed PowerShell architecture differs from the selected target.' }
            if ([version]$oldRecord.Version -gt [version]$versionText) { Write-Host "Preserving newer managed PowerShell $($oldRecord.Version)."; return $oldExecutable }
        }
        $record = [ordered]@{ schema='reparo-powershell/1'; Version=$versionText; Architecture=$architecture; Sha256=([string]$Target.Sha256).ToUpperInvariant(); Url=$url }
        $bytes = ([Text.UTF8Encoding]::new($false)).GetBytes(($record | ConvertTo-Json -Compress))
        $finalDirectory = Join-Path $root ($versionText + '-' + $architecture)
        $executable = Join-Path $finalDirectory 'pwsh.exe'
        Test-ReparoPowerShell7SafePath -Path $finalDirectory
        if (Test-Path -LiteralPath $finalDirectory) {
            $owned = Get-ReparoPowerShell7Record -Path (Join-Path $finalDirectory 'reparo-package.json')
            foreach ($name in @('Version','Architecture','Sha256','Url')) { if ([string]$owned.$name -cne [string]$record[$name]) { throw 'Refusing to overwrite an unfamiliar PowerShell version directory.' } }
            Test-ReparoPowerShell7ZipExecutable -Path $executable -Version $Target.Version
        } else {
            $stage = Join-Path $root ('.stage-' + [guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($stage)
            $archive = Join-Path $stage 'package.zip'; $unpacked = Join-Path $stage 'runtime'
            Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing -ErrorAction Stop | Out-Null
            if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -cne $record.Sha256) { throw 'PowerShell ZIP SHA-256 verification failed.' }
            [void][IO.Directory]::CreateDirectory($unpacked)
            Install-ReparoPowerShell7Archive -Archive $archive -Destination $unpacked
            if (Test-Path -LiteralPath (Join-Path $unpacked 'reparo-package.json')) { throw 'PowerShell archive contains a reserved ownership record.' }
            Test-ReparoPowerShell7ZipExecutable -Path (Join-Path $unpacked 'pwsh.exe') -Version $Target.Version
            [IO.File]::WriteAllBytes((Join-Path $unpacked 'reparo-package.json'),$bytes)
            [IO.Directory]::Move($unpacked,$finalDirectory)
        }
        $oldMachinePath = Get-ReparoPowerShell7MachinePath
        $ownedPaths = @($finalDirectory)
        if ($oldExecutable) { $ownedPaths += [IO.Path]::GetDirectoryName($oldExecutable) }
        $remaining = if ([string]::IsNullOrEmpty($oldMachinePath)) { @() } else {
            @(([string]$oldMachinePath).Split(';') | Where-Object { $_.Trim().Trim('"').TrimEnd('\','/') -notin $ownedPaths })
        }
        $newMachinePath = (@($finalDirectory) + $remaining) -join ';'
        $recordAttempted=$false; $pathAttempted=$false
        try {
            if (-not (Test-ReparoPowerShell7RecordBytes -Path $currentPath -Bytes $oldBytes) -or
                (Get-ReparoPowerShell7MachinePath) -cne $oldMachinePath) { throw 'PowerShell activation state changed concurrently; no activation attempted.' }
            $recordAttempted=$true
            Set-ReparoPowerShell7Record -Path $currentPath -Bytes $bytes
            if ((Get-ReparoPowerShell7MachinePath) -cne $oldMachinePath) { throw 'Machine PATH changed before activation; refusing to overwrite unrelated changes.' }
            $pathAttempted=$true
            Set-ReparoPowerShell7MachinePath -Value $newMachinePath
            if ((Get-ReparoPowerShell7MachinePath) -cne $newMachinePath) { throw 'PowerShell machine PATH persistence could not be verified.' }
            if ((Get-ReparoManagedPowerShell7Path -ManagedRoot $root) -cne $executable) { throw 'PowerShell active record could not be verified.' }
        } catch {
            $activationFailure = $_
            $rollbackErrors = @()
            if ($recordAttempted) { try {
                if (Test-ReparoPowerShell7RecordBytes -Path $currentPath -Bytes $bytes) { Set-ReparoPowerShell7Record -Path $currentPath -Bytes $oldBytes }
                elseif (-not (Test-ReparoPowerShell7RecordBytes -Path $currentPath -Bytes $oldBytes)) { throw 'Active record changed concurrently; refusing to overwrite unrelated changes during rollback.' }
                if (-not (Test-ReparoPowerShell7RecordBytes -Path $currentPath -Bytes $oldBytes)) { throw 'Active record rollback could not be verified.' }
            } catch { $rollbackErrors += $_.Exception.Message } }
            if ($pathAttempted) { try {
                $observed = Get-ReparoPowerShell7MachinePath
                if ($observed -ceq $newMachinePath) { Set-ReparoPowerShell7MachinePath -Value $oldMachinePath }
                elseif ($observed -cne $oldMachinePath) { throw 'Machine PATH changed concurrently; refusing to overwrite unrelated changes during rollback.' }
                if ((Get-ReparoPowerShell7MachinePath) -cne $oldMachinePath) { throw 'Machine PATH rollback could not be verified.' }
            } catch { $rollbackErrors += $_.Exception.Message } }
            if ($rollbackErrors.Count) { throw "PowerShell ZIP activation failed: $($activationFailure.Exception.Message). Rollback needs attention: $($rollbackErrors -join '; ')" }
            throw $activationFailure
        }
        Write-Host "PowerShell $versionText is installed machine-wide in $finalDirectory. A refreshed process environment is required for PATH activation; existing sessions and explicit legacy MSI paths remain unchanged."
        return $executable
    } finally {
        if ($stage -and [IO.Directory]::Exists($stage)) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Get-ReparoPowerShell7WorkerFunctions {
    $names = @(
        'Get-ReparoPowerShell7Target',
        'Get-ReparoPowerShell7MsiAction',
        'Get-ReparoPowerShell7ManagedRoot',
        'Install-ReparoPowerShell7ManagedRoot',
        'Test-ReparoPowerShell7SafePath',
        'Test-ReparoPowerShell7ManagedRootAccess',
        'Get-ReparoPowerShell7Record',
        'Get-ReparoPowerShell7ProductVersion',
        'Get-ReparoPowerShell7ProbeVersion',
        'Test-ReparoPowerShell7RuntimeTree',
        'Get-ReparoManagedPowerShell7Path',
        'Get-ReparoPowerShell7MachinePath',
        'Set-ReparoPowerShell7MachinePath',
        'Test-ReparoPowerShell7RecordBytes',
        'Set-ReparoPowerShell7Record',
        'Install-ReparoPowerShell7Archive',
        'Test-ReparoPowerShell7ZipExecutable',
        'Install-ReparoPowerShell7Zip'
    )
    return (($names | ForEach-Object {
        $body = (Get-Command -Name $_ -CommandType Function -ErrorAction Stop).ScriptBlock.ToString()
        "function $_ {`n$body`n}"
    }) -join "`n")
}

function Resolve-ReparoPowerShell7Path {
    $programFilesRoot = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
    $machinePwsh = Join-Path $programFilesRoot 'PowerShell\7\pwsh.exe'
    $managedPwsh = Get-ReparoManagedPowerShell7Path
    if ($managedPwsh) {
        if (Test-Path -LiteralPath $machinePwsh -PathType Leaf) {
            try {
                if ((Get-ReparoPowerShell7ProductVersion -Path $machinePwsh) -gt (Get-ReparoPowerShell7ProductVersion -Path $managedPwsh)) {
                    return $machinePwsh
                }
            } catch {
                Write-ReparoLog ('[WARN] Legacy PowerShell version could not be compared; selecting the verified managed runtime: ' + $_.Exception.Message)
            }
        }
        return $managedPwsh
    }
    if (Test-Path -LiteralPath $machinePwsh -PathType Leaf) { return $machinePwsh }
    $pwshCommand = Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pwshCommand) { return $pwshCommand.Source }
    return $null
}

function Install-ReparoPowerShell7ForWingetRepair {
    if (-not (Test-ReparoCurrentProcessElevated)) {
        Write-ReparoLog '[WARN] PowerShell 7 is absent and Winget repair cannot install it without elevation.'
        return $null
    }

    Write-ReparoLog '[ACTION] Winget repair escalation: installing the official latest stable PowerShell 7 machine-wide.'
    $output = @(& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $PSCommandPath -PowerShell7Only -LogRoot $LogRoot 2>&1)
    foreach ($line in $output) { if (-not [string]::IsNullOrWhiteSpace([string]$line)) { Write-ReparoLog ("[POWERSHELL7-REPAIR] {0}" -f $line) } }
    if ($LASTEXITCODE -ne 0) { Write-ReparoLog ("[WARN] PowerShell 7 repair escalation exited with code {0}." -f $LASTEXITCODE) }
    return Resolve-ReparoPowerShell7Path
}

function Get-ReparoRegisteredWingetPath {
    param([object[]]$Packages = @(Get-AppxPackage -AllUsers -Name Microsoft.DesktopAppInstaller -ErrorAction Stop))
    $root=[IO.Path]::GetFullPath((Join-Path $env:ProgramFiles 'WindowsApps')).TrimEnd('\')+'\'
    foreach ($package in @($Packages | Sort-Object { [version]$_.Version } -Descending)) {
        if ($package.Name -ne 'Microsoft.DesktopAppInstaller' -or $package.Publisher -notmatch '(^|,\s*)CN=Microsoft Corporation(,|$)' -or [string]::IsNullOrWhiteSpace($package.InstallLocation)) { continue }
        $candidate=[IO.Path]::GetFullPath((Join-Path $package.InstallLocation 'winget.exe'))
        if (-not $candidate.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) { continue }
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

function Initialize-ReparoRegisteredWingetPath {
    if (Test-ReparoExecutable -Name winget -Arguments @('--version')) { return $true }
    try {
        $candidate=Get-ReparoRegisteredWingetPath
        if (-not $candidate) { return $false }
        Import-ReparoBootstrapModule -Name 'Microsoft.PowerShell.Security'
        $signature=Get-AuthenticodeSignature -FilePath $candidate -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notmatch '(^|,\s*)CN=Microsoft Corporation(,|$)') { return $false }
        $version=(& $candidate --version 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $version -notmatch '^v?\d+\.\d+\.\d+') { return $false }
        $env:PATH=(Split-Path -Parent $candidate)+';'+$env:PATH
        Write-ReparoLog "[WINGET-DISCOVERY] Existing Microsoft App Installer runtime $version validated; process PATH only. No provisioning or user registration performed."
        return (Test-ReparoExecutable -Name winget -Arguments @('--version'))
    }
    catch {
        Write-ReparoLog "[WINGET-DISCOVERY] Registered-package discovery unavailable: $($_.Exception.GetType().Name). Existing repair policy retained."
        return $false
    }
}

function Ensure-ReparoWinget {
    if (Test-ReparoExecutable -Name winget -Arguments @('--version')) {
        Write-ReparoDebug 'winget already available.'
        return $true
    }

    if (Test-ReparoSystemIdentity) {
        if (Test-ReparoValidatedWingetOk) {
            $script:ReparoWingetHealthStatus='OK'
            Write-ReparoLog '[WINGET-HEALTH] SYSTEM runtime unavailable; previous validated WG:OK preserved, not a current maintenance success.'
        }
        else { Set-ReparoWingetHealth -Status USER -Detail 'SYSTEM repair/registration is blocked. Provision App Installer separately, then verify the runtime and user context.' }
        Write-ReparoLog '[SKIP] SYSTEM AppX registration/module repair bypassed; use standalone provisioning and separate user/runtime validation.'
        return $false
    }

    Write-ReparoLog '[ACTION] winget not found; attempting repair/registration.'
    Write-ReparoDebug 'Starting winget repair path.'
    Write-ReparoEventLog -EventId 1520 -EntryType Information -Message @"
Reparo repair requested: winget.

Computer: $env:COMPUTERNAME
PID: $PID
Log: $script:ReparoLogPath
"@

    try {
        # App Installer registration is the normal repair path and works in both
        # Windows PowerShell 5.1 and PowerShell 7. Do this first: most managed
        # endpoints run Reparo under Windows PowerShell and must not require pwsh.
        $appxRegistrationError = $null
        if (Get-Command Add-AppxPackage -ErrorAction SilentlyContinue) {
            try {
                Write-ReparoLog '[ACTION] Re-registering Microsoft.DesktopAppInstaller.'
                Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop | Out-Null
            }
            catch {
                $appxRegistrationError = $_.Exception.Message
                Write-ReparoLog ("[WARN] Microsoft.DesktopAppInstaller registration failed: {0}" -f $appxRegistrationError)
            }
        }

        if (Get-Command winget -ErrorAction SilentlyContinue) {
            Write-ReparoLog '[DONE] winget repair/registration completed successfully.'
            Write-ReparoDebug 'winget is now available after repair/registration.'
            Write-ReparoEventLog -EventId 1521 -EntryType Information -Message @"
Reparo repair completed: winget.

Computer: $env:COMPUTERNAME
PID: $PID
Log: $script:ReparoLogPath
"@
            return $true
        }

        # Repair-WinGetPackageManager is not supported by Windows PowerShell 5.1.
        # Invoke it only from a PowerShell 7 host when one is already installed;
        # Windows PowerShell endpoints retain the AppX-only repair path above.
        $pwshPath = $null
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $pwshPath = (Get-Process -Id $PID).Path
        }
        else {
            $pwshPath = Resolve-ReparoPowerShell7Path
        }

        if (-not $pwshPath) { $pwshPath = Install-ReparoPowerShell7ForWingetRepair }

        if ($pwshPath) {
            Write-ReparoLog ("[ACTION] Attempting Microsoft.WinGet.Client repair through PowerShell 7: {0}" -f $pwshPath)
$repairCommand = @'
$ErrorActionPreference = 'Stop'
$ConfirmPreference = 'None'
if (-not (Get-Command Repair-WinGetPackageManager -ErrorAction SilentlyContinue)) {
    if (Get-Command Set-PSRepository -ErrorAction SilentlyContinue) {
        Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction Stop
    }
    # This runs unattended under Ninja/SYSTEM. Bootstrap NuGet explicitly so
    # PowerShellGet cannot pause the run behind an interactive Y/N prompt. -Force
    # alone does not reliably bootstrap NuGet on older PowerShellGet installations.
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ForceBootstrap -Scope AllUsers -Confirm:$false -ErrorAction Stop | Out-Null
    Import-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ErrorAction Stop | Out-Null
    Install-Module -Name Microsoft.WinGet.Client -Force -AllowClobber -Scope AllUsers -Repository PSGallery -Confirm:$false -ErrorAction Stop
    Import-Module Microsoft.WinGet.Client -Force -ErrorAction Stop
}
Repair-WinGetPackageManager -Force -Latest -ErrorAction Stop
'@
            $repairOutput = @(& $pwshPath -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $repairCommand 2>&1)
            $repairExitCode = $LASTEXITCODE
            foreach ($line in $repairOutput) {
                if (-not [string]::IsNullOrWhiteSpace([string]$line)) {
                    Write-ReparoLog ("[WINGET-REPAIR] {0}" -f $line)
                }
            }
            if ($repairExitCode -ne 0) {
                Write-ReparoLog ("[WARN] Microsoft.WinGet.Client repair exited with code {0}." -f $repairExitCode)
            }
        }
        elseif ($appxRegistrationError) {
            Write-ReparoLog '[INFO] PowerShell 7 is not installed; no Microsoft.WinGet.Client repair was attempted after the AppX registration failure.'
        }
        else {
            Write-ReparoLog '[INFO] PowerShell 7 is not installed; AppX registration was the only required WinGet repair path.'
        }

        if (Get-Command winget -ErrorAction SilentlyContinue) {
            Write-ReparoLog '[DONE] winget repair completed successfully through PowerShell 7.'
            return $true
        }

        # Last resort: the direct App Installer bundle path covers systems where
        # registration and Microsoft.WinGet.Client repair both failed.
        if (Invoke-ReparoWingetRepair) {
            Write-ReparoLog '[DONE] winget repair completed through the direct App Installer fallback.'
            return $true
        }

        throw 'winget is still unavailable after repair/registration.'
    }
    catch {
        $detail = ($_ | Out-String).Trim()
        if ([string]::IsNullOrWhiteSpace($detail)) { $detail = $_.Exception.Message }
        Write-ReparoLog ("[WARN] winget repair/registration failed: {0}" -f $detail)
        Write-ReparoDebug ("winget repair path failed: {0}" -f $detail)
        $requiresInteractiveUser = (($detail -match '(?i)Local System account is not allowed') -or ($appxRegistrationError -match '(?i)Local System account is not allowed'))
        if ($requiresInteractiveUser) {
            if ((Test-ReparoSystemIdentity) -and (Test-ReparoValidatedWingetOk)) {
                $script:ReparoWingetHealthStatus = 'OK'
                Write-ReparoLog '[WINGET-HEALTH] SYSTEM cannot perform AppX registration; existing validated WG:OK preserved.'
                Write-ReparoLog '[SKIP] Direct App Installer fallback skipped because Local System cannot perform this AppX operation.'
                return $false
            }
            Set-ReparoWingetHealth -Status USER -Detail 'App Installer deployment requires an interactive user context; SYSTEM cannot perform this AppX operation.'
            Write-ReparoLog '[WINGET-HEALTH] No previous validated health exists; marking WG:USER.'
            Write-ReparoLog '[SKIP] Direct App Installer fallback skipped because Local System cannot perform this AppX operation.'
            return $false
        }
        # NuGet/PowerShellGet itself is often the broken dependency. Do not let that
        # secondary repair lane prevent the independent direct App Installer fallback.
        try {
            Write-ReparoLog '[ACTION] Attempting direct App Installer fallback after repair-lane failure.'
            if (Invoke-ReparoWingetRepair) {
                Write-ReparoLog '[DONE] winget repaired through the direct App Installer fallback after repair-lane failure.'
                return $true
            }
        }
        catch {
            Write-ReparoLog ("[WARN] Direct App Installer fallback failed: {0}" -f (($_ | Out-String).Trim()))
        }
        Write-ReparoEventLog -EventId 1522 -EntryType Warning -Message @"
Reparo repair failed: winget.

Computer: $env:COMPUTERNAME
PID: $PID
Error: $($_.Exception.Message)
Log: $script:ReparoLogPath
"@
        return $false
    }
}

function Invoke-ReparoWingetDiscovery {
    param(
        [switch]$PreviewOnly
    )

    if (-not (Test-ReparoSectionSelected 'Winget') -and -not $Winget -and -not $WingetDiscover) {
        return
    }

    foreach ($step in @(
        @{ Section = 'Winget(source list)'; Command = 'winget source list --disable-interactivity' }
        @{ Section = 'Winget(list upgrades)'; Command = 'winget list --upgrade-available --accept-source-agreements --disable-interactivity' }
        @{ Section = 'Winget(upgrade list)'; Command = 'winget upgrade --accept-source-agreements --disable-interactivity' }
    )) {
        if (-not (Test-ReparoSectionTool -Section 'Winget' -PresenceCmd 'winget')) {
            return
        }

        Write-ReparoLog ("[DISCOVERY] {0}" -f $step.Section)
        Write-ReparoLog ("[CMD] {0}" -f $step.Command)
        if ($PreviewOnly) {
            Write-ReparoDebug ("Preview-only winget discovery will still execute: {0}" -f $step.Command)
        }

        try {
            $shell = Resolve-ReparoShell
            $result = Invoke-ReparoTimedCommand -ShellPath $shell -Command $step.Command -Section $step.Section -TimeoutSeconds $WingetDiscoveryTimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts

            if ($result.TimedOut) {
                Write-ReparoLog ("[WARN] {0} discovery timed out after {1}" -f $step.Section, $result.Elapsed)
            }
            elseif ($result.ExitCode -ne 0) {
                Write-ReparoLog ("[WARN] {0} discovery exit code {1}" -f $step.Section, $result.ExitCode)
            }
            else {
                Write-ReparoLog ("[DONE] {0} discovery complete" -f $step.Section)
            }
        }
        catch {
            Write-ReparoLog ("[WARN] {0} discovery failed: {1}" -f $step.Section, $_.Exception.Message)
        }
    }
}

function Resolve-ReparoShell {
    $cached=Get-Variable -Name ReparoCheckedShell -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($cached -and [IO.File]::Exists($cached.Path) -and [IO.File]::GetLastWriteTimeUtc($cached.Path) -eq $cached.Stamp) {
        return $cached.Path
    }
    Write-ReparoDebug 'Resolving runnable PowerShell host.'
    $shellCandidates = New-Object System.Collections.Generic.List[object]
    if ($script:ReparoIsWindows) {
        # Keep child work in the inbox host. Winget can update PowerShell 7;
        # running that installer from pwsh tears down the worker that is
        # waiting on it and can propagate a Ctrl+C-like break to reparo.cmd.
        [void]$shellCandidates.Add([pscustomobject]@{ Name = 'Windows PowerShell'; Path = 'powershell' })
        try {
            $machinePwsh = Resolve-ReparoPowerShell7Path
            if ($machinePwsh) {
                [void]$shellCandidates.Add([pscustomobject]@{ Name = 'PowerShell 7 (machine)'; Path = $machinePwsh })
            }
        } catch {
            # A bad managed package record must not prevent the inbox host
            # from running unrelated maintenance or reporting the problem.
            Write-ReparoLog ('[WARN] Managed PowerShell fallback is unavailable: ' + $_.Exception.Message)
        }
    }
    [void]$shellCandidates.Add([pscustomobject]@{ Name = 'pwsh'; Path = 'pwsh' })
    if (-not $script:ReparoIsWindows) {
        [void]$shellCandidates.Add([pscustomobject]@{ Name = 'powershell'; Path = 'powershell' })
    }

    foreach ($candidate in $shellCandidates) {
        if ([IO.Path]::IsPathRooted($candidate.Path)) {
            if (-not (Test-Path -LiteralPath $candidate.Path -PathType Leaf)) { continue }
            $shellPath = $candidate.Path
        }
        else {
            $command = Resolve-ReparoCommand -Name $candidate.Path
            if (-not $command) { continue }
            $shellPath = $command.Source
        }

        try {
            $output = @(& $shellPath -NoProfile -ExecutionPolicy Bypass -Command '$PSVersionTable.PSVersion.ToString()' 2>&1)
            $exitCode = $LASTEXITCODE
            Write-ReparoDebug ("Shell probe {0} returned exit code {1}" -f $candidate.Name, $exitCode)
            foreach ($item in $output) {
                $line = [string]$item
                if (-not [string]::IsNullOrWhiteSpace($line)) {
                    Write-ReparoLog ("[CHECK] {0}: {1}" -f $candidate.Name, $line)
                }
            }

            if ($exitCode -eq 0 -or $null -eq $exitCode) {
                if ($exitCode -eq 0 -and [IO.File]::Exists($shellPath)) {
                    $script:ReparoCheckedShell=@{Path=$shellPath;Stamp=[IO.File]::GetLastWriteTimeUtc($shellPath)}
                }
                return $shellPath
            }
        }
        catch {
            Write-ReparoLog ("[CHECK] {0} is present but cannot run: {1}" -f $candidate.Name, $_.Exception.Message)
        }
    }

    throw 'No runnable PowerShell host was found. Tried pwsh and powershell.'
}

function Resolve-ReparoScoopRecoveryShell {
    # Scoop can replace its own scripts during `scoop update`. If that leaves a
    # Windows PowerShell 5.1 worker without Get-FileHash, retry in clean pwsh.
    $pwsh = Resolve-ReparoCommand -Name 'pwsh'
    if ($pwsh) { return $pwsh.Source }

    return Resolve-ReparoShell
}

function Test-ReparoBenignExit {
    param(
        [string]$Section,
        [int]$ExitCode,
        [object[]]$Output
    )

    if ($ExitCode -eq 0) {
        return $false
    }

    $text = ($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine

    if ($Section -like 'Winget*' -or $Section -eq '7Zip') {
        return ($text -match 'No installed package found matching input criteria|No applicable update found|No available upgrade found|No newer package versions are available|No packages found')
    }

    if ($Section -eq 'Fwupd' -and $ExitCode -eq 2) {
        return ($text -match '(?i)No updatable devices|No devices are updatable|Nothing to do|No updates available')
    }

    return $false
}

function Get-ReparoWingetManualInterventionReason {
    param(
        [object[]]$Output
    )

    $text = ($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }

    if ($text -match 'install technology is different from the current version installed') {
        return 'Winget found a newer version, but that package requires uninstall/reinstall because the installer technology changed.'
    }

    return $null
}

function Get-ReparoWingetNonElevatedSessionReason {
    param([object[]]$Output)

    $text = ($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ($text -match '(?i)installer cannot be run from an administrator context|package installed for user scope cannot be uninstalled when running with administrator privileges|operation is not permitted from an administrator context on packages installed within the user scope') {
        return 'Winget found a newer version, but its installer requires a non-elevated user session.'
    }

    return $null
}

function Get-ReparoWingetNotApplicableReason {
    param([object[]]$Output)

    $text = ($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ($text -match '(?i)No applicable upgrade found|does not apply to your system or requirements') {
        return 'Winget found a newer version, but it does not apply to this system or its current requirements.'
    }

    return $null
}

function Get-ReparoWingetInstallerOverride {
    param([string]$Id)

    # Hytale's current WinGet manifest declares a Nullsoft installer but omits
    # its silent switch. NSIS uses an uppercase /S; pass it explicitly only
    # for this known manifest defect rather than guessing for arbitrary apps.
    if ($Id -ieq 'HypixelStudios.Hytale') { return '/S' }

    return $null
}

function Get-ReparoWingetBlockedReason {
    param([object[]]$Output)

    $text = ($Output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ($text -match '(?i)(?:remove|rename|move|WinGet package replacement): Access is denied|Access is denied.*Microsoft\\WinGet\\Packages|0x80070020|process cannot access the file because it is being used by another process') {
        return 'Winget could not replace installed package files because they are in use or access was denied.'
    }

    return $null
}

function Get-ReparoDesktopPackageImages {
    param([string]$PackageId, [string]$Software)

    if ($PackageId -eq 'Microsoft.Teams') {
        # Resolve the installed package for this account, never a process-name
        # wildcard or a machine-wide package inventory from a different user.
        try {
            $app = @(Get-AppxPackage -Name MSTeams -ErrorAction Stop |
                Where-Object { $_.PackageFamilyName -eq 'MSTeams_8wekyb3d8bbwe' -and
                    $_.InstallLocation -ieq (Join-Path $env:ProgramFiles "WindowsApps\$($_.PackageFullName)") })
            if ($app.Count -eq 1) { Join-Path $app[0].InstallLocation 'ms-teams.exe' }
        } catch { Write-ReparoLog '[APP-CLOSE] Could not verify the Teams package. Leaving it running.' }
        return
    }
    if ($PackageId -eq 'EpicGames.EpicGamesLauncher') { $Software = 'Epic Games Launcher' }
    $names = @($PackageId, $Software) | Where-Object { $_ } |
        ForEach-Object { $_ -replace '[^\p{L}\p{Nd}]', '' }
    $registrations = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($app in Get-ItemProperty -Path $registrations -ErrorAction SilentlyContinue) {
        if (-not $app.PSObject.Properties['DisplayName'] -or -not $app.DisplayName) { continue }
        $displayKey = $app.DisplayName -replace '[^\p{L}\p{Nd}]', ''
        if ($names -notcontains $displayKey -and $names -notcontains ($app.PSChildName -replace '[^\p{L}\p{Nd}]', '')) { continue }
        if ($displayKey -eq 'EpicGamesLauncher' -and $app.PSObject.Properties['InstallLocation'] -and $app.InstallLocation -match '^[A-Za-z]:\\') {
            foreach ($file in 'Portal\Binaries\Win64\EpicGamesLauncher.exe','Portal\Binaries\Win32\EpicGamesLauncher.exe','Engine\Binaries\Win64\EpicGamesLauncher.exe','Engine\Binaries\Win64\EpicWebHelper.exe','Engine\Binaries\Win32\EpicWebHelper.exe') {
                Join-Path $app.InstallLocation ('Launcher\' + $file)
                if ((Split-Path $app.InstallLocation.TrimEnd('\') -Leaf) -eq 'Launcher') { Join-Path $app.InstallLocation $file }
            }
        }
        if ($app.PSObject.Properties['DisplayIcon'] -and $app.DisplayIcon) {
            $icon = [Environment]::ExpandEnvironmentVariables(([string]$app.DisplayIcon -replace ',\s*-?\d+\s*$', '').Trim().Trim('"'))
            if ($icon -match '^[A-Za-z]:\\.+\.exe$' -and
                -not $icon.StartsWith(($env:SystemRoot.TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase) -and
                [IO.Path]::GetFileNameWithoutExtension($icon) -notmatch '^(?:Reparo(?:[.-].*)?|unins.*|uninstall.*|setup|update|updater|install|msiexec|pwsh|powershell|cmd|ssh[d]?|conhost|WindowsTerminal|Code[x]?|winget|choco|scoop)$') {
                $icon
            }
        }
    }
}

function Close-ReparoDesktopProcesses {
    param([Parameter(Mandatory)][Diagnostics.Process[]]$Processes, [string]$Package,
          [int]$GraceMilliseconds = 120000)

    $clock = [Diagnostics.Stopwatch]::StartNew()
    foreach ($app in $Processes) {
        if ($app.HasExited) { continue }
        Write-ReparoLog ("[APP-CLOSE] {0}: requesting close for {1} PID {2}; grace {3}s." -f $Package, $app.ProcessName, $app.Id, ($GraceMilliseconds / 1000))
        try { [void]$app.CloseMainWindow() } catch [InvalidOperationException] { if (-not $app.HasExited) { throw } }
    }
    foreach ($app in $Processes) {
        $remaining = [int][Math]::Max(0L, $GraceMilliseconds - $clock.ElapsedMilliseconds)
        if ($app.WaitForExit($remaining)) {
            Write-ReparoLog ("[APP-CLOSE] {0}: PID {1} exited during grace." -f $Package, $app.Id)
            continue
        }
        # The retained process handle identifies the original instance even after PID reuse.
        try { $app.Kill() } catch { if (-not $app.HasExited -and -not $app.WaitForExit(500)) { throw } }
        if (-not $app.WaitForExit(5000)) { throw "Could not confirm $Package process $($app.Id) exited." }
        Write-ReparoLog ("[APP-CLOSE] {0}: force-closed PID {1} after the grace period." -f $Package, $app.Id)
    }
}

function Close-ReparoDesktopPackage {
    param([string]$PackageId, [string]$Software, [string[]]$VerifiedImages, [ref]$WasOpen)
    if (-not $Force -or $Preview -or -not $script:ReparoIsWindows) { return }
    $images = @(if ($VerifiedImages) { $VerifiedImages } else {
        Get-ReparoDesktopPackageImages -PackageId $PackageId -Software $Software
    })
    $images = @($images | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Sort-Object -Unique)
    if (-not $images.Count) { return }
    $names = @($images | ForEach-Object { [Management.Automation.WildcardPattern]::Escape([IO.Path]::GetFileNameWithoutExtension($_)) } | Sort-Object -Unique)
    $targets = New-Object 'System.Collections.Generic.List[Diagnostics.Process]'
    $candidates = @(Get-Process -Name $names -ErrorAction SilentlyContinue)
    try {
        if (-not $candidates.Count) { return }
        $protected = @(Get-ReparoProtectedProcessIds)
        $callerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $callerSession = [Diagnostics.Process]::GetCurrentProcess().SessionId
        if ($callerSession -le 0 -or $callerSid -in @('S-1-5-18','S-1-5-19','S-1-5-20')) {
            Write-ReparoLog "[APP-CLOSE] $PackageId left running. No verified interactive caller."
            return
        }
        foreach ($app in $candidates) {
            if ($app.Id -in $protected -or $app.SessionId -le 0) { continue }
            if ($app.SessionId -ne $callerSession -or $app.ProcessName -match '^Reparo(?:[.-]|$)') { continue }
            try {
                [void]$app.Handle
                if ($app.HasExited -or $app.Path -notin $images) { continue }
                $instance = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $app.Id) -ErrorAction Stop
                $owner = Invoke-CimMethod -InputObject $instance -MethodName GetOwnerSid -ErrorAction Stop
                if ($owner.ReturnValue -ne 0 -or -not $owner.Sid -or $owner.Sid -in @('S-1-5-18','S-1-5-19','S-1-5-20')) { continue }
                if ($owner.Sid -ne $callerSid) { continue }
                [void]$targets.Add($app)
            } catch {
                Write-ReparoLog ("[APP-CLOSE] {0}: could not verify PID {1}, leaving it running." -f $PackageId, $app.Id)
            }
        }
        if ($targets.Count) {
            if ($WasOpen) { $WasOpen.Value = $true }
            Write-Info ("Closing {0} for its update. Apps still open after five seconds will be force-closed." -f $PackageId)
            Close-ReparoDesktopProcesses -Processes $targets.ToArray() -Package $PackageId -GraceMilliseconds 5000
        }
    } finally {
        foreach ($app in $candidates) { $app.Dispose() }
    }
}

function Get-ReparoWingetWorkerFailureReason {
    param([Parameter(Mandatory)][object]$Result)
    if ($Result.Output -match 'Installer SHA-256 mismatch') { return 'Installer SHA-256 mismatch (HRESULT 0x8A150011). WinGet rejected the download. Wait for a corrected package.' }

    $text = (@($Result.Output) | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ($Result.PSObject.Properties['SkippedBeforeLaunch'] -and $Result.SkippedBeforeLaunch) { return $text }
    if ($null -eq $Result.ExitCode) {
        if ($text) { return "WinGet worker exit unavailable: $text" }
        return 'WinGet worker exit unavailable; inspect its terminal receipt.'
    }
    $code = '0x{0:X8}' -f ([long]$Result.ExitCode -band 0xffffffffL)
    if ($code -in @('0x000002E4','0x800702E4')) { return 'Administrator privileges required by this installer.' }
    if (Get-ReparoWingetBlockedReason -Output $Result.Output) {
        $detail = if ($text -match '(?i)Access is denied') { 'access denied replacing/removing installed files; file-in-use is not established' } else { 'sharing violation / files in use' }
        return "installed files are in use or access was denied: $detail (worker exit $code)"
    }
    if (Get-ReparoWingetNotApplicableReason -Output $Result.Output) {
        return "not applicable to this system or its current requirements (worker exit $code)"
    }
    if (Get-ReparoWingetManualInterventionReason -Output $Result.Output) {
        return "manual uninstall/reinstall required by winget (worker exit $code)"
    }
    if (Get-ReparoWingetNonElevatedSessionReason -Output $Result.Output) {
        return "non-elevated user session required by installer (worker exit $code)"
    }
    return "non-elevated worker exited $code; inspect retained worker output for the operation-specific error"
}

function Invoke-ReparoWingetRepair {
    if (Test-ReparoExecutable -Name 'winget' -Arguments @('--version')) {
        return $true
    }

    if ($Preview) {
        Write-ReparoLog '[CHECK] winget is not runnable; preview mode will not attempt repair'
        return $false
    }

    Write-Step 'Winget repair'
    Write-ReparoLog '[STEP] Winget repair'

    try {
        Write-ReparoLog '[CMD] Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe'
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
        if (Test-ReparoExecutable -Name 'winget' -Arguments @('--version')) {
            Write-Done 'Winget registered successfully'
            Write-ReparoLog '[DONE] Winget registered successfully'
            return $true
        }
    }
    catch {
        Write-ReparoLog ("[WARN] Winget App Installer registration failed: {0}" -f $_.Exception.Message)
    }

    if (Get-Command Repair-WinGetPackageManager -ErrorAction SilentlyContinue) {
        try {
            Write-ReparoLog '[CMD] Repair-WinGetPackageManager -AllUsers'
            Repair-WinGetPackageManager -AllUsers -ErrorAction Stop
            if (Test-ReparoExecutable -Name 'winget' -Arguments @('--version')) {
                Write-Done 'Winget repaired successfully'
                Write-ReparoLog '[DONE] Winget repaired successfully'
                return $true
            }
        }
        catch {
            Write-ReparoLog ("[WARN] Repair-WinGetPackageManager failed: {0}" -f $_.Exception.Message)
        }
    }

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ReparoWinget_{0}_{1}" -f $PID, (Get-Date -Format 'yyyyMMddHHmmss'))
    $bundlePath = Join-Path $tempRoot 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle'

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        Write-ReparoLog '[CMD] Invoke-RestMethod https://api.github.com/repos/microsoft/winget-cli/releases/latest'
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -Headers @{ 'User-Agent' = 'Reparo' } -UseBasicParsing
        $asset = @($release.assets | Where-Object { $_.browser_download_url -like '*Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle' } | Select-Object -First 1)
        if (-not $asset) {
            throw 'Unable to locate the latest Microsoft.DesktopAppInstaller msixbundle asset.'
        }

        Write-ReparoLog ("[CMD] Invoke-WebRequest {0}" -f $asset.browser_download_url)
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $bundlePath -UseBasicParsing
        Unblock-File -LiteralPath $bundlePath -ErrorAction SilentlyContinue

        Write-ReparoLog ("[CMD] Add-AppxPackage -Path {0}" -f $bundlePath)
        Add-AppxPackage -Path $bundlePath -ErrorAction Stop

        if (Test-ReparoExecutable -Name 'winget' -Arguments @('--version')) {
            Write-Done 'Winget installed successfully'
            Write-ReparoLog '[DONE] Winget installed successfully'
            return $true
        }
    }
    catch {
        Write-ReparoLog ("[WARN] Winget GitHub install failed: {0}" -f $_.Exception.Message)
    }
    finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Skip 'Winget is not available in this context after repair attempts'
    Write-ReparoLog '[SKIP] Winget is not available in this context after repair attempts'
    return $false
}

function Test-ReparoSectionTool {
    param(
        [string]$Section,
        [string]$PresenceCmd
    )

    if ([string]::IsNullOrWhiteSpace($PresenceCmd)) {
        return $true
    }

    switch ($PresenceCmd) {
        'winget' {
            if (Get-Variable -Name ReparoTargets -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
                return (Test-ReparoExecutable -Name 'winget' -Arguments @('--version'))
            }
            return (Invoke-ReparoWingetRepair)
        }
        'choco' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'scoop' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'pipx' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'npm' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'pnpm' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'yarn' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'dotnet' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'rustup' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'cargo-install-update' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'conda' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'gem' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'composer' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--version')) }
        'wsl' { return (Test-ReparoExecutable -Name $PresenceCmd -Arguments @('--status')) }
        default { return (Test-Cmd $PresenceCmd) }
    }
}

$script:ReparoSummary = [ordered]@{
    Updated = New-Object System.Collections.Generic.List[object]
    Skipped = New-Object System.Collections.Generic.List[object]
    Pending = New-Object System.Collections.Generic.List[object]
    Failed  = New-Object System.Collections.Generic.List[object]
    Notes   = New-Object System.Collections.Generic.List[string]
}

function Add-ReparoSummaryRecord {
    param(
        [ValidateSet('Updated', 'Skipped', 'Failed', 'Pending')]
        [string]$Bucket,
        [string]$Software,
        [string]$CurrentVersion,
        [string]$Version,
        [string]$Method,
        [string]$Reason,
        [string]$PackageId,
        [switch]$OutcomeAlreadyRecorded,
        [switch]$Excluded
    )

    if ([string]::IsNullOrWhiteSpace($Software)) { $Software = 'Unknown' }
    if ([string]::IsNullOrWhiteSpace($CurrentVersion)) { $CurrentVersion = '-' }
    if ([string]::IsNullOrWhiteSpace($Version)) { $Version = '-' }
    if ([string]::IsNullOrWhiteSpace($Method)) { $Method = '-' }
    if ([string]::IsNullOrWhiteSpace($Reason)) { $Reason = '-' }

    # A policy skip differs from a locked file or an unverified installer.
    $policySkip = $Bucket -eq 'Skipped' -and ($Excluded -or $Reason -eq 'Version locked.')
    if (-not $OutcomeAlreadyRecorded -and (Get-Command Add-ReparoLegacyOutcome -ErrorAction SilentlyContinue)) {
        Add-ReparoLegacyOutcome -Bucket $Bucket -Excluded:$policySkip -Software $Software -CurrentVersion $CurrentVersion -Version $Version -Method $Method -Reason $Reason -PackageId $PackageId
    }
    # Summary aggregation is idempotent even when per-package receipts are replayed.
    foreach ($existing in $script:ReparoSummary[$Bucket]) {
        if ($existing.Software -eq $Software -and $existing.Method -eq $Method -and $existing.Reason -eq $Reason -and ((-not $PackageId -and -not $existing.PSObject.Properties['PackageId']) -or ($existing.PSObject.Properties['PackageId'] -and $existing.PackageId -eq $PackageId))) { return }
    }
    [void]$script:ReparoSummary[$Bucket].Add([pscustomobject]@{
        PackageId      = $PackageId
        Excluded       = $policySkip
        Software       = $Software
        CurrentVersion = $CurrentVersion
        Version        = $Version
        Method         = $Method
        Reason         = $Reason
    })

    if (Get-Command Write-ReparoActivity -CommandType Function -ErrorAction SilentlyContinue) {
        Write-ReparoActivity 'Result' ("$Bucket  $Software")
    }
    if ($Bucket -eq 'Failed') {
        Write-ReparoEventLog -EventId 1202 -EntryType Error -Message @"
Reparo section/package failed.

Computer: $env:COMPUTERNAME
PID: $PID
Software: $Software
CurrentVersion: $CurrentVersion
Version: $Version
Method: $Method
Reason: $Reason
Log: $script:ReparoLogPath
"@
    }
}

function Add-ReparoSummaryNote {
    param([string]$Message)

    if (-not [string]::IsNullOrWhiteSpace($Message)) {
        [void]$script:ReparoSummary['Notes'].Add($Message)
    }
}

function ConvertFrom-ReparoWingetTable {
    param(
        [object[]]$Output,
        [string]$Method
    )

    $updates = New-Object System.Collections.Generic.List[object]
    $explicitOnly = $false
    foreach ($item in $Output) {
        $line = ([string]$item).TrimEnd()
        if ($line.Length -gt 2048) { continue }
        if ($line -match 'require explicit targeting|^\s*\d+\s+upgrades?\s+available\.?$') { $explicitOnly = $true; continue }
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^(Name|[-]+)\s+') { continue }
        if ($line -match '^(No installed package found|No available upgrade found|No packages found|The following packages have an upgrade)') { continue }

        # WinGet drops the padded Name/Id column gap when a display name exceeds
        # its nominal width. Be greedy for that name so version-shaped fragments
        # such as "go1.26.5" cannot masquerade as the package ID; the real ID is
        # the last dotted identifier before the installed/available versions.
        $match = [regex]::Match($line, '^(?<name>.+)\s+(?<id>(?=[\w+.-]*[A-Za-z])[\w+-]+(?:\.[\w+-]+)+|[A-Z0-9]{12})\s+(?<version>(?:[<>]=?\s+)?\S+)\s+(?<available>\S+)(?:\s+(?<source>\S+))?\s*$')
        if (-not $match.Success) { continue }

        $name = $match.Groups['name'].Value.Trim()
        $available = $match.Groups['available'].Value.Trim()
        if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($available)) { continue }

        [void]$updates.Add([pscustomobject]@{
            Software       = $name
            Id             = $match.Groups['id'].Value.Trim()
            CurrentVersion = $match.Groups['version'].Value.Trim()
            Version        = $available
            Method         = $Method
            ExplicitOnly   = $explicitOnly
            Source         = $(if ($match.Groups['source'].Success) { $match.Groups['source'].Value.Trim() } elseif ($Method -eq 'winget/msstore') { 'msstore' } else { 'winget' })
        })
    }

    return $updates.ToArray()
}

function Get-ReparoPendingUpdates {
    param([string]$Section)

    try {
        switch ($Section) {
            'Winget' {
                if (-not (Test-ReparoExecutable -Name 'winget' -Arguments @('--version'))) {
                    if ($script:ReparoDesktopPreview) { Add-ReparoSummaryRecord -Bucket Pending -Software "$Section inventory" -Method $Section -Reason 'WinGet could not start. Check App Installer in this account.' }
                    return @()
                }
                $shell = Resolve-ReparoShell
                $result = Invoke-ReparoTimedCommand -ShellPath $shell -Command 'winget upgrade --source winget --include-unknown --accept-source-agreements --disable-interactivity --authentication-mode silent' -Section 'Winget(pending updates)' -TimeoutSeconds $WingetTimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
                if ($result.TimedOut) {
                    if ($script:ReparoDesktopPreview) { Add-ReparoSummaryRecord -Bucket Pending -Software "$Section inventory" -Method $Section -Reason "Discovery timed out after $($result.Elapsed). Check the source and network." }
                    Add-ReparoSummaryNote ("Winget update discovery timed out after {0}." -f $result.Elapsed)
                    return @()
                }
                if ($script:ReparoDesktopPreview) { return @(Read-ReparoDesktopDiscovery -Source winget -Method 'winget' -Result $result) }
                return @(ConvertFrom-ReparoWingetTable -Output @($result.Output) -Method 'winget')
            }
            'Winget(msstore)' {
                if (-not (Test-ReparoExecutable -Name 'winget' -Arguments @('--version'))) {
                    if ($script:ReparoDesktopPreview) { Add-ReparoSummaryRecord -Bucket Pending -Software "$Section inventory" -Method $Section -Reason 'WinGet could not start. Check App Installer in this account.' }
                    return @()
                }
                $shell = Resolve-ReparoShell
                $result = Invoke-ReparoTimedCommand -ShellPath $shell -Command 'winget upgrade --source msstore --include-unknown --accept-source-agreements --disable-interactivity --authentication-mode silent' -Section 'Winget(msstore pending updates)' -TimeoutSeconds $WingetTimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
                if ($result.TimedOut) {
                    if ($script:ReparoDesktopPreview) { Add-ReparoSummaryRecord -Bucket Pending -Software "$Section inventory" -Method $Section -Reason "Discovery timed out after $($result.Elapsed). Check the source and network." }
                    Add-ReparoSummaryNote ("Microsoft Store update discovery timed out after {0}." -f $result.Elapsed)
                    return @()
                }
                if ($script:ReparoDesktopPreview) { return @(Read-ReparoDesktopDiscovery -Source msstore -Method 'winget/msstore' -Result $result) }
                return @(ConvertFrom-ReparoWingetTable -Output @($result.Output) -Method 'winget/msstore')
            }
            'Choco' {
                if (-not (Test-ReparoExecutable -Name 'choco' -Arguments @('--version'))) { return @() }
                $output = @(choco outdated --limit-output --no-color 2>&1)
                $updates = New-Object System.Collections.Generic.List[object]
                foreach ($item in $output) {
                    $line = ([string]$item).Trim()
                    if ([string]::IsNullOrWhiteSpace($line) -or $line -notmatch '\|') { continue }

                    $parts = $line -split '\|'
                    if ($parts.Count -lt 3) { continue }

                    [void]$updates.Add([pscustomobject]@{
                        Software       = $parts[0].Trim()
                        CurrentVersion = $parts[1].Trim()
                        Version        = $parts[2].Trim()
                        Method         = 'choco'
                    })
                }
                return $updates.ToArray()
            }
            'Scoop' {
                if (-not (Test-ReparoExecutable -Name 'scoop' -Arguments @('--version'))) { return @() }
                $output = @(scoop status 2>&1)
                $updates = New-Object System.Collections.Generic.List[object]
                foreach ($item in $output) {
                    # Scoop 0.5.3 emits PSCustomObjects with spaced property names;
                    # consume those directly instead of parsing their @{...} display text.
                    $nameProperty = $item.PSObject.Properties['Name']
                    $installedProperty = $item.PSObject.Properties['Installed Version']
                    $availableProperty = $item.PSObject.Properties['Latest Version']
                    if ($nameProperty -and $installedProperty -and $availableProperty) {
                        $name = ([string]$nameProperty.Value).Trim()
                        $installed = ([string]$installedProperty.Value).Trim()
                        $available = ([string]$availableProperty.Value).Trim()
                        if (-not [string]::IsNullOrWhiteSpace($name) -and -not [string]::IsNullOrWhiteSpace($installed) -and -not [string]::IsNullOrWhiteSpace($available)) {
                            [void]$updates.Add([pscustomobject]@{
                                Software       = $name
                                CurrentVersion = $installed
                                Version        = $available
                                Method         = 'scoop'
                            })
                        }
                        continue
                    }

                    $line = ([string]$item).Trim()
                    if ([string]::IsNullOrWhiteSpace($line)) { continue }
                    if ($line -match '^(Name|[-]+)\s+') { continue }

                    $match = [regex]::Match($line, '^(?<name>\S+)\s+(?<installed>\S+)\s+(?<available>\S+)')
                    if (-not $match.Success) { continue }

                    [void]$updates.Add([pscustomobject]@{
                        Software       = $match.Groups['name'].Value.Trim()
                        CurrentVersion = $match.Groups['installed'].Value.Trim()
                        Version        = $match.Groups['available'].Value.Trim()
                        Method         = 'scoop'
                    })
                }
                return $updates.ToArray()
            }
        }
    }
    catch {
        if ($script:ReparoDesktopPreview -and $Section -in 'Winget','Winget(msstore)') {
            Add-ReparoSummaryRecord -Bucket Pending -Software "$Section inventory" -Method $Section -Reason "Discovery failed ($($_.Exception.GetType().Name)). Review the source log and check again."
        }
        Add-ReparoSummaryNote ("Unable to collect package-level update list for {0}: {1}" -f $Section, $_.Exception.Message)
    }

    return @()
}

function Select-ReparoDesktopRows {
    param([string]$Source, [object[]]$Rows, [object[]]$Rules, [switch]$Explicit)
    foreach ($row in $Rows) {
        $key = $Source + ':' + $row.Id
        $match = @($Rules | Where-Object { $_.Key -eq $key -and ($_.Mode -ne 'Version' -or $_.Version -eq $row.Version) })
        if (-not $match.Count -or ($Explicit -and $match[0].Mode -ne 'Lock')) { $row; continue }
        if ($Explicit -and $script:ReparoTargets -and $key -notin $script:ReparoTargets) { continue }
        $why = switch ($match[0].Mode) {
            'Once'    { 'Skipped once by your Reparo preference.' }
            'Always'  { 'Automatic updates disabled for this app.' }
            'Version' { 'Ignored version ' + $row.Version + '.' }
            'Lock' {
                $wanted = $match[0].Version
                if ($row.CurrentVersion -ne $wanted) { "Version locked to $wanted. Found $($row.CurrentVersion). Review the changed version before unlocking." }
                else { "Version locked to $wanted. Unlock in Reparo to update." }
            }
            default { throw 'Unknown exclusion. Review Reparo settings.' }
        }
        Add-ReparoSummaryRecord -Bucket Skipped -Software $row.Software -CurrentVersion $row.CurrentVersion -Version $row.Version -Method $row.Method -PackageId $row.Id -Reason $why -Excluded
        if ($Source -eq 'winget') { $script:ReparoDesktopSkipped += $row.Id }
        if ($Explicit) { $script:ReparoLockedSelections += @($key) }
        if ($match[0].Mode -eq 'Once' -and -not $Preview) { $script:ReparoConsumedRules += $key }
    }
}

function Read-ReparoDesktopRules {
    if (-not $script:ReparoDesktopPreview) { return }
    $raw = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Reparo\Desktop','Exclusions','[]')
    if (-not $raw) { return }
    try {
        $items = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        foreach ($item in $items) {
            if ($item.Key -notmatch '\A(winget|msstore|scoop):[a-z0-9][a-z0-9._+-]{0,159}\z' -or $item.Mode -notin @('Once','Always','Version','Lock') -or
                ($item.Key -like 'scoop:*' -and $item.Mode -ne 'Lock') -or
                ($item.Mode -eq 'Lock' -and ($item.Version -isnot [string] -or $item.Version -notmatch '\A[^\x00-\x1F]{1,100}\z'))) { throw 'Invalid rule.' }
            $item
        }
    } catch { throw 'Unreadable app exclusions. Review desktop settings before updating.' }
}

function Save-ReparoConsumedRules {
    if (-not $script:ReparoConsumedRules -or $Preview) { return }
    $items = @(Read-ReparoDesktopRules | Where-Object { $_.Key -notin $script:ReparoConsumedRules -or $_.Mode -ne 'Once' })
    $json = ConvertTo-Json -InputObject $items -Compress
    [Microsoft.Win32.Registry]::SetValue('HKEY_CURRENT_USER\Software\Reparo\Desktop','Exclusions',$json,[Microsoft.Win32.RegistryValueKind]::String)
}

function Read-ReparoDesktopDiscovery {
    param([string]$Source,[string]$Method,$Result)
    $rows = @(ConvertFrom-ReparoWingetTable -Output @($Result.Output) -Method $Method)
    $body = $Result.Output -join [Environment]::NewLine
    $totals = [regex]::Matches($body,'(?im)^\s*(\d+)\s+upgrades?\s+available\.?\s*$')
    $empty = $body -match '(?i)no (available upgrade|applicable upgrade|installed package|packages) found'
    $counts=@{}
    foreach ($row in $rows) { $counts[$row.Id]=1+$counts[$row.Id] }
    $unique=@(foreach ($row in $rows) {
        if ($row.Source -ne $Source -or $counts[$row.Id] -ne 1 -or
            $row.Id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]{0,159}\z' -or $row.Id.Contains('..') -or
            $row.Version -match '…|\.\.\.' -or $row.CurrentVersion -match '…|\.\.\.') { continue }
        $row
    })
    $total=if ($totals.Count -eq 1) { $totals[0].Groups[1].Value } else { 'unknown' }
    if ($Result.ExitCode -ne 0) {
        Add-ReparoSummaryRecord -Bucket Pending -Software "$Source inventory" -Method $Method -Reason "Discovery exited $($Result.ExitCode). Check the source and network, then scan again."
        return
    }
    if ($unique.Count -eq $rows.Count -and
        (($empty -and !$rows.Count -and !$totals.Count) -or (!$empty -and $total -eq [string]$rows.Count))) {
        $script:ReparoDesktopSources += $Source
    } else {
        Add-ReparoSummaryRecord -Bucket Pending -Software "$Source inventory" -Method $Method -Reason "Incomplete source. Expected $total upgrades, parsed $($rows.Count), verified $($unique.Count) unique offers. Check the source before retrying."
    }
    $unique
}

function Select-ReparoTargetUpdates {
    param([ValidateSet('winget','msstore')][string]$Source, [object[]]$Rows, [string[]]$Targets, [string[]]$ExcludedIds, [switch]$ForcePublisher)
    if (-not $Targets) {
        foreach ($row in $Rows) {
            if ($Source -eq 'winget' -and $row.Id -eq 'Parsec.Parsec' -and (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) {
                if ($ForcePublisher) { $row; continue }
                Add-ReparoSummaryRecord -Bucket Skipped -Software 'Parsec' -Version $row.Version -Method 'publisher' -PackageId $row.Id -Reason 'Select Parsec individually to verify its built-in update. WinGet upgrades are disabled for this app.'
                continue
            }
            if ($row.PSObject.Properties['ExplicitOnly'] -and $row.ExplicitOnly) {
                Add-ReparoSummaryRecord -Bucket Skipped -Software $row.Software -Version $row.Version -Method $row.Method -PackageId $row.Id -Reason 'WinGet requires explicit selection. Review the publisher requirements before updating this app individually.'
            } else { $row }
        }
        return
    }
    $method = if ($Source -eq 'msstore') { 'winget/msstore' } else { 'winget' }
    foreach ($target in $Targets) {
        $pair = $target.Split(':',2)
        if ($pair[0] -ne $Source) { continue }
        $id = $pair[1]
        if ($target -in (Get-Variable -Scope Script -Name ReparoLockedSelections -ValueOnly -ErrorAction SilentlyContinue)) { continue }
        $found = @($Rows | Where-Object { $_.Id -ieq $id -and (-not $_.Source -or $_.Source -eq $Source) })
        $excluded = $null
        $reason = if ($found.Count -gt 1) { 'More than one offer matched. Check the installed versions before retrying.' }
                  elseif (!$found.Count -and $Source -in (Get-Variable -Name ReparoDesktopSources -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) { 'No applicable upgrade was offered by this source.' }
                  elseif (!$found.Count) { 'The source scan was incomplete. Check availability again.' }
                  elseif ($id -in $ExcludedIds) { 'Version locked.' }
                  elseif ($id -eq 'SST.OpenCodeDesktop' -or ($id -eq 'Microsoft.PowerShell' -and
                      ($Source -ne 'winget' -or -not (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue)))) { 'Runtime host protected during a selected run.' }
                  else { $excluded = Get-ReparoProtectedPackageExclusion -Id $id -Software $found[0].Software; if ($excluded) { $excluded.Reason } }
        if ($reason) {
            $name = if ($found.Count -eq 1) { $found[0].Software } else { $id }
            Add-ReparoSummaryRecord -Bucket Skipped -Software $name -Version '-' -Method $method -PackageId $id -Reason $reason -Excluded:([bool]$excluded)
        } else { $found[0] }
    }
}

# Only read-only WinGet probes have a hard cancellation deadline. Never
# interrupt a live installer or assume an unrecognized response means safe.
function Invoke-ReparoUserPackageProbe {
    param([string]$Arguments)
    Invoke-ReparoPackageProbe -Arguments ($Arguments + ' --scope user')
}

function Invoke-ReparoPackageProbe {
    param([string]$Arguments)
    $exe = Get-Command winget.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $exe.Source
    $start.Arguments = $Arguments + ' --disable-interactivity --authentication-mode silent'
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $p = [Diagnostics.Process]::Start($start)
    try {
        $out = $p.StandardOutput.ReadToEndAsync()
        $err = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(20000)) {
            if (-not $p.HasExited) { $p.Kill() }
            return
        }
        if ($p.ExitCode -ne 0 -or -not $out.Wait(1000) -or -not $err.Wait(1000) -or $err.Result.Trim()) { return }
        return $out.Result
    } finally { $p.Dispose() }
}

function Test-ReparoPortableOwner {
    param([string]$Id, [string]$Installed)
    if ($Id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]{0,159}\z' -or !$Installed) { return $false }
    $source = 'Microsoft.Winget.Source_8wekyb3d8bbwe'
    $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$($Id)_$source"
    try {
        $entry = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
        return ($entry.WinGetSourceIdentifier -eq $source -and $entry.WinGetInstallerType -eq 'portable' -and
            $entry.DisplayVersion -ceq $Installed)
    } catch { return $false }
}

function Test-ReparoPortableManifest {
    param([string]$Offer, [string]$Exact, [string]$Version)
    # Compare the unconstrained offer with the constrained package. Keep the
    # WinGet archive scanner, nested-file policy and SHA-256 verification on.
    $first = $null
    foreach ($text in $Offer,$Exact) {
        $fields = @{}
        foreach ($m in [regex]::Matches($text,'(?im)^[ \t]*(Version|Installer Type|Installer Url|Installer SHA256):[ \t]*([^\r\n]*)')) {
            $key = $m.Groups[1].Value
            if ($fields.ContainsKey($key)) { return $false }
            $fields[$key] = $m.Groups[2].Value.Trim()
        }
        if ($fields.Count -ne 4 -or $fields.Version -cne $Version -or $fields['Installer Type'] -ine 'portable (zip)' -or
            $fields['Installer SHA256'] -notmatch '\A[0-9a-f]{64}\z' -or
            $fields['Installer Url'] -notmatch '\Ahttps://[a-z0-9.-]+/[^?#\s]+\.zip\z') { return $false }
        if ($first -and ($first['Installer SHA256'] -ine $fields['Installer SHA256'] -or
                         $first['Installer Url'] -cne $fields['Installer Url'])) { return $false }
        $first = $fields
    }
    return $true
}

function Get-ReparoUserInstaller {
    param([string]$Id, [string]$Source, [ref]$Check, [string]$ExpectedVersion)
    if ($Check) { $Check.Value = 'User inventory did not return exactly one matching upgrade.' }
    if ($Id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]{0,159}\z' -or $Source -notin @('winget','msstore')) { return }
    $selector = "--id $Id --exact --source $Source"
    try {
        $inventory = Invoke-ReparoUserPackageProbe "list $selector --upgrade-available --include-unknown"
        if (-not $inventory) { return }
        $method = if ($Source -eq 'msstore') { 'winget/msstore' } else { 'winget' }
        $matchesFound = @(ConvertFrom-ReparoWingetTable -Output ($inventory -split '\r?\n') -Method $method |
            Where-Object { $_.Id -ieq $Id -and $_.Source -eq $Source })
        if ($matchesFound.Count -ne 1) { return }
        $target = [string]$matchesFound[0].Version
        if ($ExpectedVersion -and $ExpectedVersion -cne $target) { return }
        if ($Check) { $Check.Value = 'User manifest did not return a single readable installer type.' }
        $manifest = Invoke-ReparoUserPackageProbe "show $selector"
        if (-not $manifest) { return }
        # A ZIP is eligible only for an existing WinGet portable install owned by
        # this account. Never extract/download it ourselves or run nested setup.
        $types = [regex]::Matches($manifest,'(?im)^[ \t]+Installer Type:[ \t]*([^\r\n]*)\r?$')
        if ($types.Count -eq 1 -and $types[0].Groups[1].Value.Trim() -ieq 'portable (zip)') {
            if ($Check) { $Check.Value = 'Portable ZIP requires separate validation. Check user ownership, version and publisher hash.' }
            if ($Source -ne 'winget' -or $target -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]{0,127}\z' -or
                !($manifest -match '(?im)^Version:\s*([^\s]+)\s*$') -or $Matches[1] -cne $target) { return }
            if (!(Test-ReparoPortableOwner $Id $matchesFound[0].CurrentVersion)) { return }
            $exact = Invoke-ReparoUserPackageProbe "show $selector --version $target --installer-type portable"
            if (!(Test-ReparoPortableManifest $manifest $exact $target)) { return }
            return "portable-zip:$target"
        }
        if ($types.Count -ne 1) { return }
        $type = $types[0].Groups[1].Value.Trim().ToLowerInvariant()
        if ($Check) { $Check.Value = 'Installer type is outside the verified unattended list. Review the publisher package.' }
        if ($Source -eq 'winget' -and $Id -in 'Spotify.Spotify','Plex.Plexamp','OpenAI.ChatGPT','Microsoft.Teams') {
            if ($Check) { $Check.Value='Signed-in app ownership or exact installer manifest did not match the offer.' }
            if (!(Get-Command Test-ReparoInteractiveManifest -CommandType Function -ErrorAction SilentlyContinue)) { return }
            if (!(Test-ReparoInteractiveManifest $Id $type $target $manifest)) { return }
            return "interactive-$($type):$target"
        }
        if ($Source -eq 'msstore' -and $type -eq 'msstore') { return 'msstore' }
        if ($Source -eq 'winget' -and $type -in @('msix','portable')) { return $type }
    } catch { return }
}

function Select-ReparoUserUpdates {
    param([object[]]$Rows,[string]$Source,[string[]]$ExcludedIds)
    foreach ($row in $Rows) {
        # Keep the more specific exclusion and lock reasons in the existing queue.
        if ($row.Id -in @('Microsoft.PowerShell','SST.OpenCodeDesktop')) {
            Add-ReparoSummaryRecord -Bucket Skipped -Software $row.Software -CurrentVersion $row.CurrentVersion -Version $row.Version -Method $row.Method -PackageId $row.Id -Reason 'Runtime host protected. No prompt-free update scheduled.'
            continue
        }
        if ($row.Id -in $ExcludedIds -or (Get-ReparoProtectedPackageExclusion -Id $row.Id -Software $row.Software)) { $row; continue }
        $guard = $null
        $type = Get-ReparoUserInstaller -Id $row.Id -Source $Source -Check ([ref]$guard) -ExpectedVersion $row.Version
        if (-not $type) {
            $reason = "No verified prompt-free user installer. $guard".Trim()
            Add-ReparoSummaryRecord -Bucket Skipped -Software $row.Software -CurrentVersion $row.CurrentVersion -Version $row.Version -Method $row.Method -PackageId $row.Id -Reason $reason
            continue
        }
        $row | Add-Member -NotePropertyName UserInstaller -NotePropertyValue $type -PassThru
    }
}

function Get-ReparoUserInstallerFlags {
    param([string]$Type)
    if ($Type -cmatch '\Aportable-zip:([A-Za-z0-9][A-Za-z0-9._+-]{0,127})\z') {
        return " --scope user --installer-type portable --version $($Matches[1]) --skip-dependencies --authentication-mode silent"
    }
    if ($Type -cmatch '\Ainteractive-(exe|msix|nullsoft):(\d+(?:\.\d+){2,3}(?:\.g[a-f0-9]{7,40})?)\z') {
        return " --scope user --installer-type $($Matches[1]) --version $($Matches[2]) --skip-dependencies --authentication-mode silent"
    }
    if ($Type -cnotin @('msstore','msix','portable')) { throw 'No verified prompt-free installer.' }
    return " --scope user --installer-type $Type --skip-dependencies --authentication-mode silent"
}

# A WinGet package can change installer technology. Never guess a switch from
# a display name, override vendor defaults, or remove desktop files afterward.
function Get-ReparoShortcutOption {
    param([string]$Id)
    if ($Id -notin @('Mozilla.Firefox','Mozilla.Firefox.ESR','Microsoft.VisualStudioCode',
                     'Microsoft.VisualStudioCode.Insiders','Zoom.Zoom')) { return }
    try {
        $details=Invoke-ReparoPackageProbe "show --id $Id --exact --source winget"
        if (!$details) { return }
        $types=[regex]::Matches($details,'(?im)^[ \t]+Installer Type:[ \t]*([^\r\n]*)\r?$')
        if ($types.Count -ne 1) { return }
        $type=$types[0].Groups[1].Value.Trim()
        if ($Id -in @('Mozilla.Firefox','Mozilla.Firefox.ESR')) {
            if ($type -eq 'nullsoft') { return '/DesktopShortcut=false' }
            if ($type -eq 'msi') { return 'DESKTOP_SHORTCUT=false' }
        }
        if ($Id -in @('Microsoft.VisualStudioCode','Microsoft.VisualStudioCode.Insiders') -and $type -eq 'inno') {
            return '/MERGETASKS=!desktopicon'
        }
        if ($Id -eq 'Zoom.Zoom' -and $type -eq 'msi') { return 'zNoDesktopShortCut=True' }
    } catch { return }
}

function New-ReparoWingetUpgradeQueueCommand {
    param(
        [Parameter(Mandatory)][ValidateSet('Winget', 'Winget(msstore)')][string]$Section,
        [string[]]$ExcludedIds = @(),
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$PendingUpdates
    )

    $source = if ($Section -eq 'Winget(msstore)') { 'msstore' } else { 'winget' }
    # These installers can terminate the process tree hosting Reparo or its
    # operator session. Leave them for an intentional update after Reparo and
    # any OpenCode control session have exited.
    $runtimeHostIds = @('Microsoft.PowerShell', 'SST.OpenCodeDesktop')
    $updates = @($PendingUpdates) | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Id) }
    $commands = New-Object System.Collections.Generic.List[string]

    [void]$commands.Add("`$failedPackages = @()")
    [void]$commands.Add("`$manualPackages = @()")
    [void]$commands.Add("`$nonElevatedPackages = @()")
    [void]$commands.Add("`$notApplicablePackages = @()")
    [void]$commands.Add("`$blockedPackages = @()")
    $ordinal=0
    foreach ($update in $updates) {
        $ordinal++
        if ($runtimeHostIds | Where-Object { $_ -ieq $update.Id }) {
            [void]$commands.Add(("Write-Host {0}" -f (ConvertTo-ReparoPowerShellLiteral -Value ("Skipping runtime-host winget package until Reparo exits: {0}" -f $update.Id))))
            continue
        }

        if ($ExcludedIds | Where-Object { $_ -ieq $update.Id }) {
            [void]$commands.Add(("Write-Output {0}" -f (ConvertTo-ReparoPowerShellLiteral -Value ("REPARO-WINGET-SKIP locked {0}" -f $update.Id))))
            continue
        }

        $protectedExclusion = Get-ReparoProtectedPackageExclusion -Id $update.Id -Software $update.Software
        if ($protectedExclusion) {
            [void]$commands.Add(("Write-Host {0}" -f (ConvertTo-ReparoPowerShellLiteral -Value ("Skipping protected package: {0} ({1}). {2}" -f $update.Software, $update.Id, $protectedExclusion.Reason))))
            [void]$commands.Add(("Write-Output {0}" -f (ConvertTo-ReparoPowerShellLiteral -Value ("REPARO-WINGET-SKIP protected {0}" -f $update.Id))))
            continue
        }

        $forceArgument = if (Get-Variable -Name Force -ValueOnly -ErrorAction SilentlyContinue) { ' --force' } else { '' }
        if ($update.PSObject.Properties['UserInstaller']) {
            if ($update.UserInstaller -clike 'portable-zip:*') { $forceArgument = '' }
            $forceArgument += Get-ReparoUserInstallerFlags -Type $update.UserInstaller
        } elseif (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
            if (Get-Variable -Name ReparoUserRun -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
                throw 'Refusing a standard-account upgrade without a verified prompt-free installer.'
            }
            $forceArgument += ' --authentication-mode silent'
            if ($source -eq 'winget' -and !(Get-Variable -Name Preview -ValueOnly -ErrorAction SilentlyContinue)) {
                $option=Get-ReparoShortcutOption -Id $update.Id
                if ($option) {
                    $forceArgument += ' --custom ' + (ConvertTo-ReparoPowerShellLiteral -Value $option)
                    $note='REPARO-SHORTCUT requested '+$update.Id
                    [void]$commands.Add(('Write-Output '+(ConvertTo-ReparoPowerShellLiteral -Value $note)))
                }
            }
        }
        if (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
            $label=([string]$update.Software -replace '[^a-zA-Z0-9 ._()+-]',' ').Trim()
            if (!$label) {$label=$update.Id}
            $note="REPARO-ACTIVITY $ordinal $(@($updates).Count) "+$label.Substring(0,[Math]::Min(80,$label.Length))
            [void]$commands.Add(('Write-Output '+(ConvertTo-ReparoPowerShellLiteral -Value $note)))
        }
        $id = ConvertTo-ReparoPowerShellLiteral -Value $update.Id
        [void]$commands.Add(("`$wingetOutput = @(winget upgrade --id {0} --exact --source {1} --include-unknown --accept-source-agreements --accept-package-agreements --disable-interactivity --silent{2} 2>&1)" -f $id, $source, $forceArgument))
        [void]$commands.Add("`$wingetExitCode = `$LASTEXITCODE")
        [void]$commands.Add("`$wingetOutput | ForEach-Object { Write-Output `$_ }")
        [void]$commands.Add(("if (`$wingetExitCode -ne 0) { if ((`$wingetOutput | Out-String) -match 'install technology is different from the current version installed') { Write-Output ('REPARO-WINGET-SKIP manual ' + " + $id + "); Write-Warning ('Winget package requires manual uninstall/reinstall: ' + " + $id + "); `$manualPackages += " + $id + " } elseif ((`$wingetOutput | Out-String) -match '(?i)installer cannot be run from an administrator context|package installed for user scope cannot be uninstalled when running with administrator privileges|operation is not permitted from an administrator context on packages installed within the user scope') { Write-Output ('REPARO-WINGET-SKIP non-elevated ' + " + $id + "); Write-Warning ('Winget package requires a non-elevated session: ' + " + $id + "); `$nonElevatedPackages += " + $id + " } elseif ((`$wingetOutput | Out-String) -match '(?i)No applicable upgrade found|does not apply to your system or requirements') { Write-Output ('REPARO-WINGET-SKIP not-applicable ' + " + $id + "); Write-Warning ('Winget package is not applicable to this system or its current requirements: ' + " + $id + "); `$notApplicablePackages += " + $id + " } elseif ((`$wingetOutput | Out-String) -match '(?i)(?:remove|rename|move): Access is denied|Access is denied.*Microsoft\\WinGet\\Packages|0x80070020|process cannot access the file because it is being used by another process') { Write-Output ('REPARO-WINGET-SKIP blocked ' + " + $id + "); Write-Warning ('Winget package files are in use or access was denied: ' + " + $id + "); `$blockedPackages += " + $id + " } else { `$failedPackages += " + $id + ' } } else { Write-Output (''REPARO-WINGET-UPDATED '' + ' + $id + ') }'))
    }

    if ($commands.Count -eq 5) {
        [void]$commands.Add("Write-Host 'No eligible winget upgrades found.'")
    }

    [void]$commands.Add("if (`$manualPackages.Count -gt 0) { Write-Warning ('Winget packages pending manual uninstall/reinstall: ' + (`$manualPackages -join ', ')) }")
    [void]$commands.Add("if (`$nonElevatedPackages.Count -gt 0) { Write-Warning ('Winget packages pending a non-elevated session: ' + (`$nonElevatedPackages -join ', ')) }")
    [void]$commands.Add("if (`$notApplicablePackages.Count -gt 0) { Write-Warning ('Winget packages not applicable to this system or its current requirements: ' + (`$notApplicablePackages -join ', ')) }")
    [void]$commands.Add("if (`$blockedPackages.Count -gt 0) { Write-Warning ('Winget packages blocked by files in use or access denied: ' + (`$blockedPackages -join ', ')) }")
    [void]$commands.Add("if (`$failedPackages.Count -gt 0) { Write-Error ('winget upgrades failed: ' + (`$failedPackages -join ', ')); exit 1 }")
    [void]$commands.Add('exit 0')
    return ($commands -join [Environment]::NewLine)
}

function New-ReparoVersionLockRecord {
    param(
        [string]$Method,
        [string]$Id,
        [string]$Software,
        [string]$Version,
        [string]$Source = 'configured'
    )

    if ([string]::IsNullOrWhiteSpace($Id) -and -not [string]::IsNullOrWhiteSpace($Software)) {
        $Id = $Software
    }

    if ([string]::IsNullOrWhiteSpace($Software)) {
        $Software = $Id
    }

    if ([string]::IsNullOrWhiteSpace($Method) -or [string]::IsNullOrWhiteSpace($Id)) {
        return $null
    }

    [pscustomobject]@{
        Method   = $Method.Trim().ToLowerInvariant()
        Id       = $Id.Trim()
        Software = $Software.Trim()
        Version  = if ([string]::IsNullOrWhiteSpace($Version)) { '*' } else { $Version.Trim() }
        Source   = $Source
    }
}

function ConvertFrom-ReparoVersionLockSpec {
    param(
        [Parameter(Mandatory)][string]$Spec,
        [string]$Source = 'parameter'
    )

    $text = $Spec.Trim()
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }

    $match = [regex]::Match($text, '^(?<method>[^:=\s]+)[:=](?<id>[^=]+?)(?:=(?<version>.+))?$')
    if (-not $match.Success) {
        throw "Invalid version lock spec '$Spec'. Use method:id=version, for example winget:Git.Git=2.51.0."
    }

    return (New-ReparoVersionLockRecord -Method $match.Groups['method'].Value -Id $match.Groups['id'].Value -Version $match.Groups['version'].Value -Source $Source)
}

function Get-ReparoVersionLocks {
    $locks = New-Object System.Collections.Generic.List[object]

    if (-not [string]::IsNullOrWhiteSpace($VersionLockPath) -and (Test-Path -LiteralPath $VersionLockPath)) {
        try {
            $json = Get-Content -LiteralPath $VersionLockPath -Raw | ConvertFrom-Json
            if ($json -is [System.Array]) {
                foreach ($row in $json) {
                    $record = New-ReparoVersionLockRecord -Method $row.Method -Id $row.Id -Software $row.Software -Version $row.Version -Source $VersionLockPath
                    if ($record) { [void]$locks.Add($record) }
                }
            }
            elseif ($json.PSObject.Properties.Name -contains 'Method' -and $json.PSObject.Properties.Name -contains 'Id') {
                $record = New-ReparoVersionLockRecord -Method $json.Method -Id $json.Id -Software $json.Software -Version $json.Version -Source $VersionLockPath
                if ($record) { [void]$locks.Add($record) }
            }
            else {
                foreach ($property in $json.PSObject.Properties) {
                    $record = ConvertFrom-ReparoVersionLockSpec -Spec ("{0}={1}" -f $property.Name, $property.Value) -Source $VersionLockPath
                    if ($record) { [void]$locks.Add($record) }
                }
            }
        }
        catch {
            throw "Unable to read version lock file '$VersionLockPath': $($_.Exception.Message)"
        }
    }

    foreach ($spec in @($VersionLock)) {
        if ([string]::IsNullOrWhiteSpace($spec)) { continue }
        $record = ConvertFrom-ReparoVersionLockSpec -Spec $spec -Source 'parameter'
        if ($record) { [void]$locks.Add($record) }
    }

    return $locks.ToArray()
}

function Test-ReparoPackageVersionLocked {
    param(
        [Parameter(Mandatory)][string]$Method,
        [AllowNull()][string]$Id,
        [AllowNull()][string]$Software,
        [AllowNull()][string]$CurrentVersion
    )

    foreach ($lock in @(Get-ReparoVersionLocks)) {
        if ($lock.Method -ne $Method.ToLowerInvariant()) { continue }
        $packageMatches = ($Id -and $lock.Id -ieq $Id) -or ($Software -and (($lock.Id -ieq $Software) -or ($lock.Software -ieq $Software)))
        if (-not $packageMatches) { continue }

        return $lock
    }

    return $null
}

function Get-ReparoProtectedPackageExclusion {
    param(
        [AllowNull()][string]$Id,
        [AllowNull()][string]$Software
    )

    # ScanSnap's vendor updater and package identities vary across client fleets.
    # Reparo must never upgrade it merely because a package manager discovers it.
    foreach ($exclusion in @(
        [pscustomobject]@{ Pattern = '(?i)^HypixelStudios\.Hytale$'; Reason = 'Hytale Launcher updates invoke an interactive uninstall prompt and are excluded from unattended maintenance.' },
        [pscustomobject]@{ Pattern = '(?i)\bScanSnap\b'; Reason = 'ScanSnap is excluded from Reparo-managed updates.' }
    )) {
        if (($Id -and $Id -match $exclusion.Pattern) -or ($Software -and $Software -match $exclusion.Pattern)) {
            return $exclusion
        }
    }

    return $null
}

function Get-ReparoLockedPackageIds {
    param([Parameter(Mandatory)][string]$Method)

    # Include these IDs even if discovery omitted a row. The dedicated
    # 7-Zip, PowerShell and Scoop paths must honor the same locks as WinGet.
    if (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
        foreach ($rule in @(Read-ReparoDesktopRules)) {
            if ($rule.Mode -eq 'Lock' -and $rule.Key.StartsWith($Method + ':', [StringComparison]::OrdinalIgnoreCase)) {
                $rule.Key.Split(':',2)[1]
            }
        }
    }
    @(Get-ReparoVersionLocks) |
        Where-Object { $_.Method -eq $Method.ToLowerInvariant() } |
        ForEach-Object { $_.Id } |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique
}

function New-ReparoInventoryRecord {
    param(
        [string]$Software,
        [string]$Id,
        [string]$Version,
        [string]$AvailableVersion,
        [string]$Method,
        [string]$Source
    )

    $lock = Test-ReparoPackageVersionLocked -Method $Method -Id $Id -Software $Software -CurrentVersion $Version
    $lockSpec = if ($Method -and $Id -and $Version) { "{0}:{1}={2}" -f $Method, $Id, $Version } else { '-' }

    [pscustomobject]@{
        Software         = if ([string]::IsNullOrWhiteSpace($Software)) { $Id } else { $Software }
        Id               = if ([string]::IsNullOrWhiteSpace($Id)) { $Software } else { $Id }
        Version          = if ([string]::IsNullOrWhiteSpace($Version)) { '-' } else { $Version }
        AvailableVersion = if ([string]::IsNullOrWhiteSpace($AvailableVersion)) { '-' } else { $AvailableVersion }
        Method           = $Method
        Source           = if ([string]::IsNullOrWhiteSpace($Source)) { '-' } else { $Source }
        Locked           = [bool]$lock
        LockVersion      = if ($lock) { $lock.Version } else { '-' }
        LockSpec         = $lockSpec
    }
}

function Get-ReparoGlobalTools {
    # NativeCommandError in Windows PowerShell can turn a stderr banner
    # into a terminating error. Keep it separate from the inventory table.
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = (Get-Command dotnet.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $info.Arguments = 'tool list --global'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.EnvironmentVariables['DOTNET_NOLOGO'] = '1'
    $proc = [Diagnostics.Process]::Start($info)
    try {
        $stdout = $proc.StandardOutput.ReadToEndAsync()
        $stderr = $proc.StandardError.ReadToEndAsync()
        if (!$proc.WaitForExit(30000)) {
            if (!$proc.HasExited) { $proc.Kill() }
            throw 'Global .NET tool inventory timed out.'
        }
        if (!$stdout.Wait(2000) -or !$stderr.Wait(2000)) { throw 'Incomplete .NET inventory streams.' }
        if ($stderr.Result.Trim()) { Write-Verbose -Verbose ('dotnet tool list --global stderr: ' + $stderr.Result.Trim()) }
        if ($proc.ExitCode -ne 0) {
            throw ('Global .NET tool inventory failed with exit code ' + $proc.ExitCode + '. Check SDK installation and local stderr.')
        }
        ConvertFrom-ReparoGlobalTools $stdout.Result
    } finally { $proc.Dispose() }
}

function ConvertFrom-ReparoGlobalTools {
    param([string]$Text)
    $body = $false
    foreach ($line in ($Text -split '\r?\n')) {
        if ($line -match '^\s*-{3,}[- ]*\s*$') { $body = $true; continue }
        if (!$body -or !$line.Trim()) { continue }
        if ($line -notmatch '^\s*([A-Za-z0-9][A-Za-z0-9._-]*)\s+([0-9][A-Za-z0-9.+_-]*)\s+\S+.*$') {
            throw 'Unrecognized .NET global tools table. No automatic update attempted.'
        }
        [pscustomobject]@{Id=$Matches[1];Version=$Matches[2]}
    }
    if (!$body) { throw 'Missing .NET global tools table.' }
}

function ConvertFrom-ReparoWingetInventoryTable {
    param([object[]]$Output)

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($item in $Output) {
        $line = ([string]$item).TrimEnd()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^(Name|[-]+)\s+') { continue }
        if ($line -match '^(No installed package found|No packages found)') { continue }

        $match = [regex]::Match($line, '^(?<name>.+?)\s{2,}(?<id>\S+)\s{2,}(?<version>\S+)(?:\s{2,}(?<available>\S+))?(?:\s{2,}(?<source>\S+))?\s*$')
        if (-not $match.Success) { continue }

        $available = $match.Groups['available'].Value.Trim()
        $source = $match.Groups['source'].Value.Trim()
        if ([string]::IsNullOrWhiteSpace($source) -and $available -match '^(winget|msstore)$') {
            $source = $available
            $available = $null
        }

        [void]$rows.Add((New-ReparoInventoryRecord -Software $match.Groups['name'].Value.Trim() -Id $match.Groups['id'].Value.Trim() -Version $match.Groups['version'].Value.Trim() -AvailableVersion $available -Method 'winget' -Source $source))
    }

    return $rows.ToArray()
}

function Get-ReparoForceInventory {
    $items = New-Object System.Collections.Generic.List[object]

    if (Test-ReparoExecutable -Name 'winget' -Arguments @('--version')) {
        foreach ($row in @(ConvertFrom-ReparoWingetInventoryTable -Output @(winget list --accept-source-agreements --disable-interactivity 2>&1))) { [void]$items.Add($row) }
    }

    if (Test-ReparoExecutable -Name 'choco' -Arguments @('--version')) {
        foreach ($package in @(Get-ReparoChocoPackages)) {
            [void]$items.Add((New-ReparoInventoryRecord -Software $package.ChocoId -Id $package.ChocoId -Version $package.Version -Method 'choco' -Source 'choco'))
        }
    }

    if (Test-ReparoExecutable -Name 'scoop' -Arguments @('--version')) {
        $output = @(scoop list 2>&1)
        foreach ($line in $output) {
            $text = ([string]$line).Trim()
            if ([string]::IsNullOrWhiteSpace($text) -or $text -match '^(Installed apps|Name\s+Version|[-]+)') { continue }
            $match = [regex]::Match($text, '^(?<name>\S+)\s+(?<version>\S+)(?:\s+(?<source>\S+))?')
            if ($match.Success) {
                [void]$items.Add((New-ReparoInventoryRecord -Software $match.Groups['name'].Value -Id $match.Groups['name'].Value -Version $match.Groups['version'].Value -Method 'scoop' -Source $match.Groups['source'].Value))
            }
        }
    }

    if (Test-ReparoExecutable -Name 'dotnet' -Arguments @('--version')) {
        foreach ($tool in @(Get-ReparoGlobalTools)) {
            [void]$items.Add((New-ReparoInventoryRecord -Software $tool.Id -Id $tool.Id -Version $tool.Version -Method 'dotnet' -Source 'dotnet-tool'))
        }
    }

    if (Test-ReparoExecutable -Name 'npm' -Arguments @('--version')) {
        $output = @(npm list -g --depth=0 --json 2>&1)
        try {
            $json = ($output -join [Environment]::NewLine) | ConvertFrom-Json
            foreach ($property in $json.dependencies.PSObject.Properties) {
                [void]$items.Add((New-ReparoInventoryRecord -Software $property.Name -Id $property.Name -Version $property.Value.version -Method 'npm' -Source 'npm-global'))
            }
        }
        catch { }
    }

    if (Test-ReparoExecutable -Name 'pipx' -Arguments @('--version')) {
        $output = @(cmd.exe /c 'pipx list --json 2>nul')
        try {
            $json = ($output -join [Environment]::NewLine) | ConvertFrom-Json
            foreach ($property in $json.venvs.PSObject.Properties) {
                [void]$items.Add((New-ReparoInventoryRecord -Software $property.Name -Id $property.Name -Version $property.Value.metadata.main_package.package_version -Method 'pipx' -Source 'pipx'))
            }
        }
        catch { }
    }

    return $items.ToArray()
}

function Show-ReparoSearchResults {
    param([string[]]$Terms)

    $rows = @(Get-ReparoForceInventory)
    foreach ($term in @($Terms)) {
        if ([string]::IsNullOrWhiteSpace($term)) { continue }
        $needle = [regex]::Escape($term.Trim())
        $rows = @($rows | Where-Object { $_.Software -match $needle -or $_.Id -match $needle -or $_.Method -match $needle -or $_.Source -match $needle -or $_.Version -match $needle })
    }

    if (-not $rows -or $rows.Count -eq 0) {
        Write-Warning 'No Reparo-managed applications matched the search.'
        return
    }

    $rows | Sort-Object Method, Software | Select-Object Software, Id, Version, AvailableVersion, Method, Source, Locked, LockVersion, LockSpec
}

function Show-ReparoVersionLocks {
    $locks = @(Get-ReparoVersionLocks)
    if (-not $locks -or $locks.Count -eq 0) {
        Write-Host 'No Reparo version locks are configured.'
        Write-Host "Default lock file: $VersionLockPath"
        return
    }

    $locks | Sort-Object Method, Id | Select-Object Method, Id, Version, Software, Source
}

function Add-ReparoVersionLocksToFile {
    param([Parameter(Mandatory)][string[]]$Specs)

    if ([string]::IsNullOrWhiteSpace($VersionLockPath)) {
        throw 'VersionLockPath cannot be blank when adding persistent locks.'
    }

    $existing = New-Object 'System.Collections.Generic.List[object]'
    if (Test-Path -LiteralPath $VersionLockPath) {
        try {
            $json = Get-Content -LiteralPath $VersionLockPath -Raw | ConvertFrom-Json
            if ($json -is [System.Array]) {
                foreach ($row in $json) {
                    $record = New-ReparoVersionLockRecord -Method $row.Method -Id $row.Id -Software $row.Software -Version $row.Version -Source $VersionLockPath
                    if ($record) { [void]$existing.Add($record) }
                }
            }
            elseif ($json.PSObject.Properties.Name -contains 'Method' -and $json.PSObject.Properties.Name -contains 'Id') {
                $record = New-ReparoVersionLockRecord -Method $json.Method -Id $json.Id -Software $json.Software -Version $json.Version -Source $VersionLockPath
                if ($record) { [void]$existing.Add($record) }
            }
            else {
                foreach ($property in $json.PSObject.Properties) {
                    $record = ConvertFrom-ReparoVersionLockSpec -Spec ("{0}={1}" -f $property.Name, $property.Value) -Source $VersionLockPath
                    if ($record) { [void]$existing.Add($record) }
                }
            }
        }
        catch {
            throw "Unable to read existing version lock file '$VersionLockPath': $($_.Exception.Message)"
        }
    }

    foreach ($spec in @($Specs)) {
        if ([string]::IsNullOrWhiteSpace($spec)) { continue }
        $record = ConvertFrom-ReparoVersionLockSpec -Spec $spec -Source $VersionLockPath
        if (-not $record) { continue }

        $merged = New-Object 'System.Collections.Generic.List[object]'
        foreach ($item in @($existing.ToArray())) {
            if ($item.Method -ieq $record.Method -and $item.Id -ieq $record.Id) { continue }
            [void]$merged.Add($item)
        }
        $existing = $merged
        [void]$existing.Add($record)
    }

    $rows = @(
        $existing |
            Sort-Object Method, Id |
            ForEach-Object {
                [pscustomobject]@{
                    Method   = $_.Method
                    Id       = $_.Id
                    Software = $_.Software
                    Version  = $_.Version
                }
            }
    )

    if ($Preview) {
        Write-Host "Preview: would write $($rows.Count) lock(s) to $VersionLockPath"
        $rows | Select-Object Method, Id, Version, Software
        return
    }

    $parent = Split-Path -Parent $VersionLockPath
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }

    ConvertTo-Json -InputObject @($rows) -Depth 4 | Set-Content -LiteralPath $VersionLockPath -Encoding UTF8
    Write-Host "Saved $($rows.Count) Reparo version lock(s) to $VersionLockPath"
    $rows | Select-Object Method, Id, Version, Software
}

function Add-ReparoSectionUpdates {
    param(
        [string]$Section,
        [object[]]$PendingUpdates
    )

    if ($PendingUpdates -and $PendingUpdates.Count -gt 0) {
        foreach ($update in $PendingUpdates) {
            if ($update.CurrentVersion -and $update.CurrentVersion -ne '-') {
                Write-ReparoLog ("[UPDATED] {0}: {1} -> {2} via {3}" -f $update.Software, $update.CurrentVersion, $update.Version, $update.Method)
            }
            else {
                Write-ReparoLog ("[UPDATED] {0}: -> {1} via {2}" -f $update.Software, $update.Version, $update.Method)
            }

            Add-ReparoSummaryRecord -Bucket Updated -Software $update.Software -CurrentVersion $update.CurrentVersion -Version $update.Version -Method $update.Method -Reason 'updated' -PackageId $(if ($update.PSObject.Properties['Id']) { [string]$update.Id } else { '' })
        }
        return
    }

    # A successful section with no discoverable package rows is ordinary, not a
    # warning. Its command output remains in the run log when details are needed.
}

function Get-ReparoChocoWingetBuiltinMap {
    $map = [ordered]@{
        '7zip'                         = '7zip.7zip'
        '7zip.install'                 = '7zip.7zip'
        'adobereader'                  = 'Adobe.Acrobat.Reader.64-bit'
        'audacity'                     = 'Audacity.Audacity'
        'autohotkey'                   = 'AutoHotkey.AutoHotkey'
        'awscli'                       = 'Amazon.AWSCLI'
        'azure-cli'                    = 'Microsoft.AzureCLI'
        'bitwarden'                    = 'Bitwarden.Bitwarden'
        'brave'                        = 'Brave.Brave'
        'calibre'                      = 'calibre.calibre'
        'bulkrenameutility'            = 'TGRMNSoftware.BulkRenameUtility'
        'discord'                      = 'Discord.Discord'
        'dosbox'                       = 'DOSBox.DOSBox'
        'docker-desktop'               = 'Docker.DockerDesktop'
        'dotnet'                       = 'Microsoft.DotNet.SDK.8'
        'dotnet-10.0-desktopruntime'   = 'Microsoft.DotNet.DesktopRuntime.10'
        'dotnet-5.0-desktopruntime'    = 'Microsoft.DotNet.DesktopRuntime.5'
        'dotnet-8.0-desktopruntime'    = 'Microsoft.DotNet.DesktopRuntime.8'
        'dotnet-desktopruntime'        = 'Microsoft.DotNet.DesktopRuntime.10'
        'dotnet-8.0-sdk'               = 'Microsoft.DotNet.SDK.8'
        'dotnet-9.0-sdk'               = 'Microsoft.DotNet.SDK.9'
        'dropbox'                      = 'Dropbox.Dropbox'
        'dupeguru'                     = 'DupeGuru.DupeGuru'
        'epicgameslauncher'            = 'EpicGames.EpicGamesLauncher'
        'everything'                   = 'voidtools.Everything'
        'firefox'                      = 'Mozilla.Firefox'
        'ffmpeg'                       = 'Gyan.FFmpeg'
        'freecad'                      = 'FreeCAD.FreeCAD'
        'git'                          = 'Git.Git'
        'git.install'                  = 'Git.Git'
        'github-desktop'               = 'GitHub.GitHubDesktop'
        'googlechrome'                 = 'Google.Chrome'
        'googledrive'                  = 'Google.GoogleDrive'
        'googleearthpro'               = 'Google.EarthPro'
        'greenshot'                    = 'Greenshot.Greenshot'
        'handbrake'                    = 'HandBrake.HandBrake'
        'handbrake.install'            = 'HandBrake.HandBrake'
        'httpie'                       = 'HTTPie.HTTPie'
        'itunes'                       = 'Apple.iTunes'
        'javaruntime'                  = 'Oracle.JavaRuntimeEnvironment'
        'jdk8'                         = 'EclipseAdoptium.Temurin.8.JDK'
        'jdk11'                        = 'EclipseAdoptium.Temurin.11.JDK'
        'jdk17'                        = 'EclipseAdoptium.Temurin.17.JDK'
        'jdk21'                        = 'EclipseAdoptium.Temurin.21.JDK'
        'jq'                           = 'jqlang.jq'
        'keepassxc'                    = 'KeePassXCTeam.KeePassXC'
        'krita'                        = 'KDE.Krita'
        'libreoffice-fresh'            = 'TheDocumentFoundation.LibreOffice'
        'microsoft-teams'              = 'Microsoft.Teams'
        'microsoft-windows-terminal'   = 'Microsoft.WindowsTerminal'
        'microsoftazurestorageexplorer' = 'Microsoft.Azure.StorageExplorer'
        'micro'                        = 'zyedidia.micro'
        'mkvtoolnix'                   = 'MoritzBunkus.MKVToolNix'
        'moonlight'                    = 'MoonlightGameStreamingProject.Moonlight'
        'moonlight-qt'                 = 'MoonlightGameStreamingProject.Moonlight'
        'moonlight-qt.install'         = 'MoonlightGameStreamingProject.Moonlight'
        'mouse-jiggler'                = 'ArkaneSystems.MouseJiggler'
        'mp3tag'                       = 'FlorianHeidenreich.Mp3tag'
        'nano'                         = 'okibcn.nano'
        'nano-win'                     = 'okibcn.nano'
        'nodejs'                       = 'OpenJS.NodeJS'
        'nodejs.install'               = 'OpenJS.NodeJS'
        'notepadplusplus'              = 'Notepad++.Notepad++'
        'notepadplusplus.install'      = 'Notepad++.Notepad++'
        'obsidian'                     = 'Obsidian.Obsidian'
        'obs-studio'                   = 'OBSProject.OBSStudio'
        'paint.net'                    = 'dotPDN.PaintDotNet'
        'plex'                         = 'Plex.Plex'
        'plexamp'                      = 'Plex.Plexamp'
        'postman'                      = 'Postman.Postman'
        'powertoys'                    = 'Microsoft.PowerToys'
        'protonvpn'                    = 'Proton.ProtonVPN'
        'python'                       = 'Python.Python.3.14'
        'python3'                      = 'Python.Python.3.14'
        'python313'                    = 'Python.Python.3.13'
        'python314'                    = 'Python.Python.3.14'
        'putty'                        = 'PuTTY.PuTTY'
        'putty.portable'               = 'PuTTY.PuTTY'
        'qflipper'                     = 'FlipperDevicesInc.qFlipper'
        'rufus'                        = 'Rufus.Rufus'
        'signal'                       = 'OpenWhisperSystems.Signal'
        'slack'                        = 'SlackTechnologies.Slack'
        'spotify'                      = 'Spotify.Spotify'
        'steam'                        = 'Valve.Steam'
        'sunshine'                     = 'LizardByte.Sunshine'
        'sysmon'                       = 'Microsoft.Sysinternals.Sysmon'
        'sysinternals'                 = 'Microsoft.Sysinternals'
        'teamviewer'                   = 'TeamViewer.TeamViewer'
        'terraform'                    = 'Hashicorp.Terraform'
        'thunderbird'                  = 'Mozilla.Thunderbird'
        'vivaldi'                      = 'Vivaldi.Vivaldi'
        'vcredist140'                  = 'Microsoft.VCRedist.2015+.x64'
        'vcredist2015'                 = 'Microsoft.VCRedist.2015+.x64'
        'vcredist2017'                 = 'Microsoft.VCRedist.2015+.x64'
        'vlc'                          = 'VideoLAN.VLC'
        'vlc.install'                  = 'VideoLAN.VLC'
        'vscode'                       = 'Microsoft.VisualStudioCode'
        'vscode.install'               = 'Microsoft.VisualStudioCode'
        'vigembus'                     = 'ViGEm.ViGEmBus'
        'whois'                        = 'Microsoft.Sysinternals.Whois'
        'winscp'                       = 'WinSCP.WinSCP'
        'winscp.install'               = 'WinSCP.WinSCP'
        'windirstat'                   = 'WinDirStat.WinDirStat'
        'wireshark'                    = 'WiresharkFoundation.Wireshark'
        'wiztree'                      = 'AntibodySoftware.WizTree'
        'vortex'                       = 'NexusMods.Vortex'
        'zoom'                         = 'Zoom.Zoom'
    }

    return $map
}

function Add-ReparoChocoWingetMapEntry {
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Map,
        [Parameter(Mandatory)][string]$ChocoId,
        [Parameter(Mandatory)][string]$WingetId,
        [string]$Source
    )

    if ([string]::IsNullOrWhiteSpace($ChocoId) -or [string]::IsNullOrWhiteSpace($WingetId)) {
        return
    }

    $key = $ChocoId.Trim().ToLowerInvariant()
    $Map[$key] = [pscustomobject]@{
        WingetId = $WingetId.Trim()
        Source   = if ([string]::IsNullOrWhiteSpace($Source)) { 'winget' } else { $Source.Trim() }
    }
}

function Get-ReparoChocoWingetMap {
    $map = @{}

    foreach ($entry in (Get-ReparoChocoWingetBuiltinMap).GetEnumerator()) {
        Add-ReparoChocoWingetMapEntry -Map $map -ChocoId $entry.Key -WingetId $entry.Value -Source 'winget'
    }

    if ([string]::IsNullOrWhiteSpace($ChocoWingetMapPath)) {
        return $map
    }

    if (-not (Test-Path -LiteralPath $ChocoWingetMapPath)) {
        throw "Choco winget map path not found: $ChocoWingetMapPath"
    }

    $extension = [System.IO.Path]::GetExtension($ChocoWingetMapPath)
    if ($extension -eq '.json') {
        $json = Get-Content -LiteralPath $ChocoWingetMapPath -Raw | ConvertFrom-Json
        if ($json -is [System.Array]) {
            foreach ($row in $json) {
                Add-ReparoChocoWingetMapEntry -Map $map -ChocoId $row.ChocoId -WingetId $row.WingetId -Source $row.Source
            }
        }
        else {
            foreach ($property in $json.PSObject.Properties) {
                if ($property.Value -is [string]) {
                    Add-ReparoChocoWingetMapEntry -Map $map -ChocoId $property.Name -WingetId $property.Value -Source 'winget'
                }
                else {
                    Add-ReparoChocoWingetMapEntry -Map $map -ChocoId $property.Name -WingetId $property.Value.WingetId -Source $property.Value.Source
                }
            }
        }

        return $map
    }

    $rows = Import-Csv -LiteralPath $ChocoWingetMapPath
    foreach ($row in $rows) {
        Add-ReparoChocoWingetMapEntry -Map $map -ChocoId $row.ChocoId -WingetId $row.WingetId -Source $row.Source
    }

    return $map
}

function Get-ReparoChocoPackages {
    if (-not (Test-ReparoExecutable -Name 'choco' -Arguments @('--version'))) {
        throw 'Chocolatey is not available in this context.'
    }

    $output = @(choco list --local-only --limit-output --no-color 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "choco list failed with exit code $LASTEXITCODE"
    }

    $packages = New-Object System.Collections.Generic.List[object]
    foreach ($item in $output) {
        $line = ([string]$item).Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line -notmatch '\|') { continue }

        $parts = $line -split '\|'
        if ($parts.Count -lt 2) { continue }

        [void]$packages.Add([pscustomobject]@{
            ChocoId = $parts[0].Trim()
            Version = $parts[1].Trim()
        })
    }

    return $packages.ToArray()
}

function Test-ReparoWingetPackageAvailable {
    param(
        [Parameter(Mandatory)][string]$WingetId,
        [string]$Source = 'winget'
    )

    $arguments = @('search', '--id', $WingetId, '--exact', '--accept-source-agreements', '--disable-interactivity')
    if (-not [string]::IsNullOrWhiteSpace($Source)) {
        $arguments += @('--source', $Source)
    }

    $output = @(& winget @arguments 2>&1)
    foreach ($line in $output) {
        Write-ReparoLog ("[MIGRATE] winget search: {0}" -f ([string]$line))
    }

    return ($LASTEXITCODE -eq 0 -and (($output -join "`n") -match [regex]::Escape($WingetId)))
}

function Get-ReparoChocolateyRoot {
    if (-not [string]::IsNullOrWhiteSpace($env:ChocolateyInstall)) {
        return $env:ChocolateyInstall
    }

    if ((Test-Path -LiteralPath 'C:\ProgramData\choco') -and -not (Test-Path -LiteralPath 'C:\ProgramData\chocolatey')) {
        return 'C:\ProgramData\choco'
    }

    return 'C:\ProgramData\chocolatey'
}

function Get-ReparoChocoMigrationDefaultExcludes {
    return @(
        'chocolatey',
        'chocolatey-agent',
        'chocolatey-compatibility.extension',
        'chocolatey-core.extension',
        'chocolatey-dotnetfx.extension',
        'chocolatey-fastanswers.extension',
        'chocolatey-font-helpers.extension',
        'chocolatey-misc-helpers.extension',
        'chocolatey-visualstudio.extension',
        'chocolatey-windowsupdate.extension',
        'KB2919355',
        'KB2919442',
        'KB2999226',
        'KB3033929',
        'KB3035131',
        'KB3063858',
        'DotNet4.5',
        'dotnetfx',
        'netfx-4.7.2'
    )
}

function Get-ReparoChocoFinalizeAllowedPackageIds {
    return @(Get-ReparoChocoMigrationDefaultExcludes)
}

function Test-ReparoChocoMigrationClassIsActionable {
    param([Parameter(Mandatory)][string]$MigrationClass)

    return ($MigrationClass -in @('GuiApp', 'DuplicateCluster', 'RuntimeDependency', 'PortablePayload'))
}

function Get-ReparoChocoRuntimePackageIds {
    return @(
        'dotnet-10.0-desktopruntime',
        'dotnet-5.0-desktopruntime',
        'dotnet-8.0-desktopruntime',
        'dotnet-desktopruntime',
        'vcredist140',
        'vcredist2015',
        'vcredist2017'
    )
}

function Get-ReparoChocoPortableCommandMap {
    return @{
        'micro'          = @('micro')
        'nano'           = @('nano')
        'nano-win'       = @('nano')
        'putty.portable' = @('putty', 'plink', 'pscp', 'psftp', 'puttygen', 'pageant')
        'sysmon'         = @('sysmon', 'sysmon64')
        'whois'          = @('whois')
    }
}

function Test-ReparoChocoPayloadIsSignificant {
    param([Parameter(Mandatory)][System.IO.FileInfo]$File)

    $name = $File.Name
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($name)
    $extension = $File.Extension.ToLowerInvariant()

    if ($name -match '^chocolatey(install|uninstall|beforemodify)\.ps1$') { return $false }
    if ($name -match '^(helper|helpers|data|update|install|uninstall|beforemodify)\.ps1$') { return $false }
    if ($extension -in '.html', '.htm') { return $false }
    if ($extension -eq '.ps1' -and $baseName -match '(helper|data|install|uninstall|beforemodify)') { return $false }
    if ($extension -eq '.exe' -and $baseName -match '(setup|installer|install|unins|uninstall)') { return $false }

    return ($extension -in '.exe', '.cmd', '.bat', '.ps1', '.psm1', '.js')
}

function Get-ReparoChocoProgramDataAudit {
    $chocoRoot = Get-ReparoChocolateyRoot
    $libPath = Join-Path $chocoRoot 'lib'
    if (-not (Test-Path -LiteralPath $libPath)) { return @() }

    Get-ChildItem -LiteralPath $libPath -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $packageDir = $_
        $files = @(Get-ChildItem -LiteralPath $packageDir.FullName -Recurse -File -ErrorAction SilentlyContinue)
        $toolPayloads = @($files | Where-Object {
            $_.Extension -in '.exe', '.cmd', '.bat', '.ps1', '.psm1', '.html', '.htm', '.js' -and
            $_.FullName -match '\\tools\\|\\bin\\'
        })
        $nonChocoPayloads = @($toolPayloads | Where-Object { Test-ReparoChocoPayloadIsSignificant -File $_ })

        [pscustomobject]@{
            Package              = $packageDir.Name
            Path                 = $packageDir.FullName
            SizeMB               = [math]::Round((($files | Measure-Object Length -Sum).Sum / 1MB), 2)
            FileCount            = $files.Count
            ToolPayloadCount     = $toolPayloads.Count
            NonChocoPayloadCount = $nonChocoPayloads.Count
            HasNonChocoPayload   = [bool]$nonChocoPayloads
            SamplePayload        = ($nonChocoPayloads | Select-Object -First 5 -ExpandProperty FullName) -join '; '
        }
    }
}

function Get-ReparoChocoPackageDirs {
    $chocoRoot = Get-ReparoChocolateyRoot
    $libPath = Join-Path $chocoRoot 'lib'
    if (-not (Test-Path -LiteralPath $libPath)) { return @() }

    Get-ChildItem -LiteralPath $libPath -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        [pscustomobject]@{
            ChocoId = $_.Name
            Version = '(disk)'
            Path    = $_.FullName
        }
    }
}

function Test-ReparoPathIsUnderRoot {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Root
    )

    $normalizedPath = $Path.Trim().TrimEnd('\')
    $normalizedRoot = $Root.Trim().TrimEnd('\')
    return ($normalizedPath -ieq $normalizedRoot -or $normalizedPath.StartsWith($normalizedRoot + '\', [System.StringComparison]::OrdinalIgnoreCase))
}

function Get-ReparoChocoPathShimAudit {
    $chocoRoot = Get-ReparoChocolateyRoot
    $seen = @{}
    $rows = New-Object System.Collections.Generic.List[object]

    @(Get-Command * -CommandType Application -ErrorAction SilentlyContinue | Where-Object {
        Test-ReparoPathIsUnderRoot -Path $_.Source -Root $chocoRoot
    } | ForEach-Object {
        $key = $_.Source.ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            [void]$rows.Add([pscustomobject]@{
                Name    = $_.Name
                Source  = $_.Source
                Package = $null
            })
        }
    })

    $binPath = Join-Path $chocoRoot 'bin'
    if (Test-Path -LiteralPath $binPath) {
        Get-ChildItem -LiteralPath $binPath -File -ErrorAction SilentlyContinue | Where-Object {
            $_.Extension -in '.exe', '.cmd', '.bat', '.ps1'
        } | ForEach-Object {
            $key = $_.FullName.ToLowerInvariant()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                [void]$rows.Add([pscustomobject]@{
                    Name    = $_.Name
                    Source  = $_.FullName
                    Package = $null
                })
            }
        }
    }

    return @($rows.ToArray() | Sort-Object Name)
}

function Test-ReparoCommandHasNonChocoSource {
    param([Parameter(Mandatory)][string]$CommandName)

    $chocoRoot = Get-ReparoChocolateyRoot
    $hits = @(Get-Command $CommandName -All -ErrorAction SilentlyContinue)
    if ($hits.Count -eq 0) {
        return [pscustomobject]@{
            Command            = $CommandName
            Found              = $false
            HasNonChocoSource  = $false
            Sources            = @()
        }
    }

    return [pscustomobject]@{
        Command            = $CommandName
        Found              = $true
        HasNonChocoSource  = [bool]($hits | Where-Object { -not (Test-ReparoPathIsUnderRoot -Path $_.Source -Root $chocoRoot) })
        Sources            = @($hits.Source)
    }
}

function Get-ReparoWingetInstalledPackage {
    param(
        [Parameter(Mandatory)][string]$WingetId,
        [string]$Source = 'winget'
    )

    $arguments = @('list', '--id', $WingetId, '--exact', '--accept-source-agreements', '--disable-interactivity')
    if (-not [string]::IsNullOrWhiteSpace($Source)) {
        $arguments += @('--source', $Source)
    }

    $output = @(& winget @arguments 2>&1)
    foreach ($line in $output) {
        Write-ReparoLog ("[MIGRATE] winget list: {0}" -f ([string]$line))
    }

    if ($LASTEXITCODE -ne 0) { return $null }
    $packages = @(ConvertFrom-ReparoWingetListTable -Output $output)
    return @($packages | Where-Object { $_.Id -ieq $WingetId } | Select-Object -First 1)[0]
}

function Ensure-ReparoWingetPackageInstalled {
    param(
        [Parameter(Mandatory)][string]$WingetId,
        [string]$Source = 'winget'
    )

    $installed = Get-ReparoWingetInstalledPackage -WingetId $WingetId -Source $Source
    if ($installed -and -not $ForceWingetReinstall) {
        Write-Info "winget target already installed: $WingetId $($installed.Version)"
        Write-ReparoLog ("[MIGRATE] winget target already installed: {0} {1}" -f $WingetId, $installed.Version)
        return [pscustomobject]@{ ExitCode = 0; Action = 'AlreadyInstalled'; Installed = $true; Version = $installed.Version }
    }

    $arguments = @(
        'install',
        '--id', $WingetId,
        '--exact',
        '--source', $Source,
        '--accept-source-agreements',
        '--accept-package-agreements',
        '--disable-interactivity',
        '--silent'
    )
    if ($ForceWingetReinstall) { $arguments += '--force' }

    if ($Preview) {
        Write-Info "Preview: would run winget $($arguments -join ' ')"
        Write-ReparoLog ("[PREVIEW] Would run winget {0}" -f ($arguments -join ' '))
        return [pscustomobject]@{ ExitCode = 0; Action = 'PreviewInstall'; Installed = $false; Version = $null }
    }

    $result = Invoke-ReparoLoggedNativeCommand -FilePath 'winget' -Arguments $arguments -Label 'WINGET-MIGRATE'
    $result | Add-Member -NotePropertyName Action -NotePropertyValue 'Install' -Force
    return $result
}

function Invoke-ReparoChocoDeregisterPackage {
    param([Parameter(Mandatory)][string]$ChocoId)

    $arguments = @('uninstall', $ChocoId, '-y', '--no-progress', '--skip-autouninstaller', '--skip-powershell')
    if ($Preview) {
        Write-Info "Preview: would deregister Chocolatey package record $ChocoId using safe skip flags"
        Write-ReparoLog ("[PREVIEW] Would deregister Chocolatey package record {0} with safe skip flags" -f $ChocoId)
        return [pscustomobject]@{ ExitCode = 0; Preview = $true }
    }

    Invoke-ReparoLoggedNativeCommand -FilePath 'choco' -Arguments $arguments -Label 'CHOCO-DEREGISTER'
}

function Get-ReparoChocoMigrationClass {
    param(
        [Parameter(Mandatory)][string]$ChocoId,
        [bool]$HasMap,
        [bool]$HasProgramDataPayload,
        [int]$DuplicateCount
    )

    $key = $ChocoId.ToLowerInvariant()
    if ($key -eq 'chocolatey' -or $key -like 'chocolatey-*') { return 'ChocolateyInfrastructure' }
    if ((Get-ReparoChocoMigrationDefaultExcludes | ForEach-Object { $_.ToLowerInvariant() }) -contains $key) { return 'WindowsPrerequisite' }
    if ((Get-ReparoChocoRuntimePackageIds | ForEach-Object { $_.ToLowerInvariant() }) -contains $key) { return 'RuntimeDependency' }
    if ($key -eq 'sysmon') { return 'PortablePayload' }
    if ($key -eq 'cyberchef') { return 'ManualReview' }
    if ((Get-ReparoChocoPortableCommandMap).ContainsKey($key) -or $HasProgramDataPayload) { return 'PortablePayload' }
    if (-not $HasMap) { return 'Unsupported' }
    if ($DuplicateCount -gt 1) { return 'DuplicateCluster' }
    return 'GuiApp'
}

function Get-ReparoChocoMigrationRiskLevel {
    param([Parameter(Mandatory)][string]$MigrationClass)

    switch ($MigrationClass) {
        'ChocolateyInfrastructure' { 'Critical' }
        'WindowsPrerequisite'      { 'Critical' }
        'RuntimeDependency'        { 'High' }
        'PortablePayload'          { 'High' }
        'ManualReview'             { 'High' }
        'Unsupported'              { 'High' }
        'DuplicateCluster'         { 'Medium' }
        default                    { 'Low' }
    }
}

function Get-ReparoChocoMigrationPlan {
    param(
        [Parameter(Mandatory)][object[]]$Packages,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Map,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ExcludeSet
    )

    $payloadAudit = @(Get-ReparoChocoProgramDataAudit)
    $shimAudit = @(Get-ReparoChocoPathShimAudit)
    $portableCommandMap = Get-ReparoChocoPortableCommandMap
    $duplicateCounts = @{}

    foreach ($package in $Packages) {
        $key = ([string]$package.ChocoId).ToLowerInvariant()
        if ($Map.ContainsKey($key)) {
            $target = $Map[$key]
            $groupKey = ("{0}|{1}" -f $target.Source, $target.WingetId).ToLowerInvariant()
            if (-not $duplicateCounts.ContainsKey($groupKey)) { $duplicateCounts[$groupKey] = 0 }
            $duplicateCounts[$groupKey]++
        }
    }

    $plan = New-Object System.Collections.Generic.List[object]
    foreach ($package in ($Packages | Sort-Object ChocoId)) {
        $chocoId = [string]$package.ChocoId
        $key = $chocoId.ToLowerInvariant()
        $target = if ($Map.ContainsKey($key)) { $Map[$key] } else { $null }
        $groupKey = if ($target) { ("{0}|{1}" -f $target.Source, $target.WingetId).ToLowerInvariant() } else { $null }
        $payload = @($payloadAudit | Where-Object { $_.Package -ieq $chocoId } | Select-Object -First 1)[0]
        $commands = if ($portableCommandMap.ContainsKey($key)) { @($portableCommandMap[$key]) } else { @() }
        $chocoShimCommands = @($shimAudit | Where-Object {
            $shimName = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
            $commands -contains $shimName -or $_.Name -ieq $chocoId -or $shimName -ieq $chocoId
        } | Select-Object -ExpandProperty Name)
        $commandChecks = @($commands | ForEach-Object { Test-ReparoCommandHasNonChocoSource -CommandName $_ })
        $hasChocolateyOnlyCommand = [bool]($commandChecks | Where-Object { -not $_.HasNonChocoSource })
        $wingetAvailable = $false
        $wingetInstalled = $false
        $wingetInstalledVersion = $null

        if ($target) {
            $wingetAvailable = Test-ReparoWingetPackageAvailable -WingetId $target.WingetId -Source $target.Source
            $installed = Get-ReparoWingetInstalledPackage -WingetId $target.WingetId -Source $target.Source
            if ($installed) {
                $wingetInstalled = $true
                $wingetInstalledVersion = $installed.Version
            }
        }

        $duplicateCount = if ($groupKey -and $duplicateCounts.ContainsKey($groupKey)) { $duplicateCounts[$groupKey] } else { 1 }
        $migrationClass = Get-ReparoChocoMigrationClass -ChocoId $chocoId -HasMap ([bool]$target) -HasProgramDataPayload ([bool]($payload -and $payload.HasNonChocoPayload)) -DuplicateCount $duplicateCount
        $riskLevel = Get-ReparoChocoMigrationRiskLevel -MigrationClass $migrationClass
        $safeToDeregister = $false
        $reason = $null

        if ($ExcludeSet.ContainsKey($key)) {
            $reason = 'excluded from normal migration'
        }
        elseif (-not $target) {
            $reason = 'no winget map'
        }
        elseif (-not $wingetAvailable) {
            $reason = 'winget package not found'
        }
        elseif ($migrationClass -eq 'RuntimeDependency' -and -not $AllowRuntimeDeregister) {
            $reason = 'runtime package requires -AllowRuntimeDeregister'
        }
        elseif ($migrationClass -eq 'PortablePayload' -and -not $AllowPortableDeregister) {
            $reason = 'portable/CLI payload requires -AllowPortableDeregister and command verification'
        }
        elseif ($migrationClass -eq 'PortablePayload' -and $hasChocolateyOnlyCommand) {
            $reason = 'portable/CLI payload requires post-winget non-Chocolatey command verification'
            $safeToDeregister = $true
        }
        elseif ($migrationClass -in @('ChocolateyInfrastructure', 'WindowsPrerequisite', 'Unsupported', 'ManualReview')) {
            $reason = "class $migrationClass requires manual review"
        }
        else {
            $safeToDeregister = $true
            $reason = 'safe after winget verification'
        }

        [void]$plan.Add([pscustomobject]@{
            ChocoId                  = $chocoId
            ChocoVersion             = $package.Version
            WingetId                 = if ($target) { $target.WingetId } else { $null }
            Source                   = if ($target) { $target.Source } else { $null }
            WingetAvailable          = $wingetAvailable
            WingetInstalled          = $wingetInstalled
            WingetInstalledVersion   = $wingetInstalledVersion
            MigrationClass           = $migrationClass
            RiskLevel                = $riskLevel
            DuplicateGroupKey        = $groupKey
            DuplicateCount           = $duplicateCount
            ProgramDataPayload       = [bool]($payload -and $payload.HasNonChocoPayload)
            ProgramDataSizeMB        = if ($payload) { $payload.SizeMB } else { 0 }
            ProgramDataSamplePayload = if ($payload) { $payload.SamplePayload } else { '' }
            ChocoShimCommands        = ($chocoShimCommands -join ';')
            RequiredCommands         = ($commands -join ';')
            ChocolateyOnlyCommands   = (($commandChecks | Where-Object { -not $_.HasNonChocoSource } | Select-Object -ExpandProperty Command) -join ';')
            SafeToDeregister         = $safeToDeregister
            ProposedAction           = if ($target) { if ($safeToDeregister) { 'InstallOrVerifyWingetThenDeregister' } else { 'InstallOrVerifyWingetOnly' } } else { 'ReportOnly' }
            Reason                   = $reason
        })
    }

    return $plan.ToArray()
}

function Export-ReparoChocoMigrationPlan {
    param([Parameter(Mandatory)][object[]]$Plan)

    if ([string]::IsNullOrWhiteSpace($MigrationReportPath)) { return }

    $basePath = $MigrationReportPath
    $extension = [System.IO.Path]::GetExtension($basePath)
    if ($extension -ieq '.csv') {
        $csvPath = $basePath
        $jsonPath = [System.IO.Path]::ChangeExtension($basePath, '.json')
    }
    elseif ($extension -ieq '.json') {
        $jsonPath = $basePath
        $csvPath = [System.IO.Path]::ChangeExtension($basePath, '.csv')
    }
    else {
        $csvPath = "$basePath.csv"
        $jsonPath = "$basePath.json"
    }

    $csvParent = Split-Path -Parent $csvPath
    if (-not [string]::IsNullOrWhiteSpace($csvParent)) {
        New-Item -ItemType Directory -Force -Path $csvParent | Out-Null
    }

    $Plan | Export-Csv -LiteralPath $csvPath -NoTypeInformation
    $Plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $jsonPath -Encoding UTF8
    Write-Done "Exported Chocolatey migration reports: $csvPath and $jsonPath"
    Write-ReparoLog ("[MIGRATE] Exported reports: {0}; {1}" -f $csvPath, $jsonPath)
    Add-ReparoSummaryNote ("Chocolatey migration report exported to $csvPath and $jsonPath")
}

function Get-ReparoChocolateyBackupPath {
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $desktopPath = [Environment]::GetFolderPath('DesktopDirectory')
    if ([string]::IsNullOrWhiteSpace($desktopPath)) {
        $desktopPath = Join-Path $env:USERPROFILE 'Desktop'
    }
    if ([string]::IsNullOrWhiteSpace($desktopPath) -or -not (Test-Path -LiteralPath $desktopPath)) {
        $desktopPath = Join-Path ([System.IO.Path]::GetTempPath()) 'Reparo'
    }

    return (Join-Path $desktopPath ("chocolatey-backup-{0}" -f $timestamp))
}

function Invoke-ReparoFinalizeChocolateyRemoval {
    Write-Step 'Finalize Chocolatey removal'
    Write-ReparoLog '[STEP] Finalize Chocolatey removal'

    $chocoRoot = Get-ReparoChocolateyRoot
    if (-not (Test-Path -LiteralPath $chocoRoot)) {
        Write-Skip "Chocolatey root not found: $chocoRoot"
        Add-ReparoSummaryNote "Chocolatey removal skipped; root not found: $chocoRoot"
        return
    }

    $remainingPackages = New-Object System.Collections.Generic.List[object]
    try {
        @(Get-ReparoChocoPackages) | ForEach-Object { [void]$remainingPackages.Add($_) }
    }
    catch {
        Write-Info "Unable to query Chocolatey package records; falling back to $chocoRoot\lib inventory: $($_.Exception.Message)"
        Write-ReparoLog ("[WARN] choco list unavailable during finalization; using lib inventory: {0}" -f $_.Exception.Message)
    }

    $knownIds = @{}
    foreach ($package in @($remainingPackages.ToArray())) {
        $knownIds[([string]$package.ChocoId).ToLowerInvariant()] = $true
    }
    foreach ($package in @(Get-ReparoChocoPackageDirs)) {
        $key = ([string]$package.ChocoId).ToLowerInvariant()
        if (-not $knownIds.ContainsKey($key)) {
            [void]$remainingPackages.Add($package)
            $knownIds[$key] = $true
        }
    }

    $allowedFinalizePackages = @(Get-ReparoChocoFinalizeAllowedPackageIds | ForEach-Object { $_.ToLowerInvariant() })
    $nonExcludedPackages = @($remainingPackages.ToArray() | Where-Object { $allowedFinalizePackages -notcontains ([string]$_.ChocoId).ToLowerInvariant() })
    if ($nonExcludedPackages.Count -gt 0 -and -not $AllowRemainingChocoPackages) {
        $reason = "remaining non-excluded Chocolatey packages: $($nonExcludedPackages.ChocoId -join ', ')"
        Write-Fail "Blocked Chocolatey removal: $reason"
        Add-ReparoSummaryRecord -Bucket Failed -Software 'Chocolatey' -Version '-' -Method 'choco-finalize' -Reason $reason
        return
    }

    $shimAudit = @(Get-ReparoChocoPathShimAudit | Where-Object { $_.Name -notin @('choco.exe', 'RefreshEnv.cmd') })
    if ($shimAudit.Count -gt 0) {
        $reason = "Chocolatey-only commands remain: $($shimAudit.Name -join ', ')"
        Write-Fail "Blocked Chocolatey removal: $reason"
        Add-ReparoSummaryRecord -Bucket Failed -Software 'Chocolatey' -Version '-' -Method 'choco-finalize' -Reason $reason
        return
    }

    $backupPath = $null
    if (-not $NoChocolateyBackup) {
        $backupPath = Get-ReparoChocolateyBackupPath
        if ($Preview) {
            Write-Info "Preview: would back up $chocoRoot to $backupPath"
            Write-ReparoLog ("[PREVIEW] Would back up {0} to {1}" -f $chocoRoot, $backupPath)
        }
        else {
            $backupParent = Split-Path -Parent $backupPath
            if (-not [string]::IsNullOrWhiteSpace($backupParent)) {
                New-Item -ItemType Directory -Force -Path $backupParent | Out-Null
            }
            Copy-Item -LiteralPath $chocoRoot -Destination $backupPath -Recurse -Force
            Write-Done "Backed up Chocolatey to $backupPath"
            Write-ReparoLog ("[DONE] Backed up Chocolatey to {0}" -f $backupPath)
        }
    }

    if ($Preview) {
        Write-Info "Preview: would remove $chocoRoot, ChocolateyInstall, and Chocolatey PATH entries"
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Chocolatey' -Version '-' -Method 'choco-finalize' -Reason 'preview only'
        return
    }

    Remove-Item -LiteralPath $chocoRoot -Recurse -Force
    [Environment]::SetEnvironmentVariable('ChocolateyInstall', $null, 'Machine')
    [Environment]::SetEnvironmentVariable('ChocolateyInstall', $null, 'User')

    foreach ($target in @('Machine', 'User')) {
        $pathValue = [Environment]::GetEnvironmentVariable('Path', $target)
        if ([string]::IsNullOrWhiteSpace($pathValue)) { continue }
        $newPath = (($pathValue -split ';') | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_) -and -not (Test-ReparoPathIsUnderRoot -Path $_ -Root $chocoRoot)
        }) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, $target)
    }

    Write-Done 'Chocolatey finalized/removed after safety checks.'
    Add-ReparoSummaryRecord -Bucket Updated -Software 'Chocolatey' -Version '-' -Method 'choco-finalize' -Reason 'removed after backup and safety checks'
}

function Invoke-ReparoLoggedNativeCommand {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$Label
    )

    Write-ReparoLog ("[CMD] {0} {1}" -f $FilePath, ($Arguments -join ' '))
    $output = @(& $FilePath @Arguments 2>&1)
    $exitCode = $LASTEXITCODE

    foreach ($line in $output) {
        Write-ReparoLog ("[{0}] {1}" -f $Label, ([string]$line))
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $output
    }
}

function ConvertFrom-ReparoWingetListTable {
    param([object[]]$Output)

    $packages = New-Object System.Collections.Generic.List[object]
    $columns = $null
    foreach ($item in $Output) {
        $line = ([string]$item).TrimEnd()
        $trimmedLine = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($trimmedLine -match '^[\\|/-]$') { continue }
        if ($line -match '^Name\s+Id\s+Version') {
            $columns = @{
                Name      = $line.IndexOf('Name')
                Id        = $line.IndexOf('Id')
                Version   = $line.IndexOf('Version')
                Available = $line.IndexOf('Available')
                Source    = $line.IndexOf('Source')
            }
            continue
        }

        if ($trimmedLine -match '^[-\s]+$') { continue }
        if ($trimmedLine -match '^(No installed package found|No packages found)') { continue }

        $name = $null
        $id = $null
        $version = $null
        $source = $null

        if ($columns -and $columns.Name -ge 0 -and $columns.Id -gt $columns.Name -and $columns.Version -gt $columns.Id) {
            $positions = @($columns.Name, $columns.Id, $columns.Version, $columns.Available, $columns.Source) |
                Where-Object { $_ -ge 0 } |
                Sort-Object -Unique

            $getColumn = {
                param([int]$Start)

                if ($Start -lt 0 -or $Start -ge $line.Length) { return $null }

                $end = $line.Length
                foreach ($position in $positions) {
                    if ($position -gt $Start) {
                        $end = [Math]::Min($position, $line.Length)
                        break
                    }
                }

                return $line.Substring($Start, ($end - $Start)).Trim()
            }

            $name = & $getColumn $columns.Name
            $id = & $getColumn $columns.Id
            $version = & $getColumn $columns.Version
            $source = & $getColumn $columns.Source
        }
        else {
            $match = [regex]::Match($line, '^(?<name>.+?)\s{2,}(?<id>\S+)\s{2,}(?<version>\S+)(?:\s{2,}(?<source>\S+))?\s*$')
            if ($match.Success) {
                $name = $match.Groups['name'].Value.Trim()
                $id = $match.Groups['id'].Value.Trim()
                $version = $match.Groups['version'].Value.Trim()
                $source = $match.Groups['source'].Value.Trim()
            }
            else {
                $tokens = @($line -split '\s+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                if ($columns -and $columns.Available -ge 0 -and $tokens.Count -ge 5) {
                    $source = $tokens[-1]
                    $version = $tokens[-3]
                    $id = $tokens[-4]
                    $name = ($tokens[0..($tokens.Count - 5)] -join ' ')
                }
                elseif ($tokens.Count -ge 4) {
                    $source = $tokens[-1]
                    $version = $tokens[-2]
                    $id = $tokens[-3]
                    $name = ($tokens[0..($tokens.Count - 4)] -join ' ')
                }
                elseif ($tokens.Count -ge 3) {
                    $version = $tokens[-1]
                    $id = $tokens[-2]
                    $name = ($tokens[0..($tokens.Count - 3)] -join ' ')
                }
                else {
                    continue
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($id) -or [string]::IsNullOrWhiteSpace($version)) { continue }

        [void]$packages.Add([pscustomobject]@{
            Name    = $name
            Id      = $id
            Version = $version
            Source  = $source
            Method  = 'winget'
        })
    }

    return $packages.ToArray()
}

function Get-ReparoWingetAppVersion {
    param([Parameter(Mandatory)][string]$App)

    if (-not (Test-ReparoExecutable -Name 'winget' -Arguments @('--version'))) {
        return $null
    }

    $queries = @(
        @('list', '--id', $App, '--exact', '--accept-source-agreements', '--disable-interactivity'),
        @('list', $App, '--accept-source-agreements', '--disable-interactivity')
    )

    foreach ($arguments in $queries) {
        $output = @(& winget @arguments 2>&1)
        foreach ($line in $output) {
            Write-ReparoLog ("[APP] winget {0}: {1}" -f ($arguments -join ' '), ([string]$line))
        }

        if ($LASTEXITCODE -ne 0) { continue }

        $packages = @(ConvertFrom-ReparoWingetListTable -Output $output)
        if ($packages.Count -gt 0) {
            return $packages[0]
        }
    }

    return $null
}

function Get-ReparoChocoAppVersion {
    param([Parameter(Mandatory)][string]$App)

    if (-not (Test-ReparoExecutable -Name 'choco' -Arguments @('--version'))) {
        return $null
    }

    $output = @(choco list --local-only --exact $App --limit-output --no-color 2>&1)
    foreach ($line in $output) {
        Write-ReparoLog ("[APP] choco list: {0}" -f ([string]$line))
    }

    if ($LASTEXITCODE -ne 0) {
        return $null
    }

    foreach ($item in $output) {
        $line = ([string]$item).Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line -notmatch '\|') { continue }
        $parts = $line -split '\|'
        if ($parts.Count -lt 2) { continue }

        return [pscustomobject]@{
            Name    = $parts[0].Trim()
            Id      = $parts[0].Trim()
            Version = $parts[1].Trim()
            Source  = 'chocolatey'
            Method  = 'choco'
        }
    }

    return $null
}

function Get-ReparoAppVersion {
    param(
        [Parameter(Mandatory)][string]$App,
        [ValidateSet('Auto', 'Winget', 'Choco')]
        [string]$Manager = 'Auto'
    )

    $managers = if ($Manager -eq 'Auto') { @('Winget', 'Choco') } else { @($Manager) }
    foreach ($candidate in $managers) {
        $result = switch ($candidate) {
            'Winget' { Get-ReparoWingetAppVersion -App $App }
            'Choco' { Get-ReparoChocoAppVersion -App $App }
        }

        if ($result) {
            return $result
        }
    }

    return $null
}

function Invoke-ReparoCheckAppVersion {
    param(
        [Parameter(Mandatory)][string]$App,
        [ValidateSet('Auto', 'Winget', 'Choco')]
        [string]$Manager = 'Auto'
    )

    Write-Step "Check app version: $App"
    Write-ReparoLog ("[STEP] Check app version: {0} via {1}" -f $App, $Manager)

    $result = Get-ReparoAppVersion -App $App -Manager $Manager
    if (-not $result) {
        Write-Skip "App not found through ${Manager}: $App"
        Write-ReparoLog ("[SKIP] App not found through {0}: {1}" -f $Manager, $App)
        Add-ReparoSummaryRecord -Bucket Skipped -Software $App -Version '-' -Method $Manager -Reason 'app not found'
        return $false
    }

    Write-Done ("{0} ({1}) is installed at {2} via {3}" -f $result.Name, $result.Id, $result.Version, $result.Method)
    Write-ReparoLog ("[APP] {0}|{1}|{2}|{3}" -f $result.Name, $result.Id, $result.Version, $result.Method)
    Add-ReparoSummaryNote ("{0} ({1}) is installed at {2} via {3}." -f $result.Name, $result.Id, $result.Version, $result.Method)
    return $true
}

function Invoke-ReparoLockAppVersion {
    param(
        [Parameter(Mandatory)][string]$App,
        [string]$Version,
        [ValidateSet('Auto', 'Winget', 'Choco')]
        [string]$Manager = 'Auto'
    )

    Write-Step "Lock app version: $App"
    Write-ReparoLog ("[STEP] Lock app version: {0} via {1}" -f $App, $Manager)

    $result = Get-ReparoAppVersion -App $App -Manager $Manager
    if (-not $result) {
        Write-Skip "App not found through ${Manager}: $App"
        Write-ReparoLog ("[SKIP] App not found through {0}: {1}" -f $Manager, $App)
        Add-ReparoSummaryRecord -Bucket Skipped -Software $App -Version '-' -Method $Manager -Reason 'app not found'
        return $false
    }

    $pinVersion = $Version
    if ([string]::IsNullOrWhiteSpace($pinVersion)) {
        $pinVersion = $result.Version
        if ([string]::IsNullOrWhiteSpace($pinVersion) -or $pinVersion -eq 'Unknown') {
            $pinVersion = $null
        }
    }

    $pinDescription = if ([string]::IsNullOrWhiteSpace($pinVersion)) { 'a blocking pin' } else { $pinVersion }

    if ($Preview) {
        Write-Info ("Preview: would lock {0} ({1}) to {2} via {3}" -f $result.Name, $result.Id, $pinDescription, $result.Method)
        Write-ReparoLog ("[PREVIEW] Would lock {0} ({1}) to {2} via {3}" -f $result.Name, $result.Id, $pinDescription, $result.Method)
        Add-ReparoSummaryRecord -Bucket Skipped -Software $result.Name -CurrentVersion $result.Version -Version $pinDescription -Method $result.Method -Reason 'preview only'
        return $true
    }

    switch ($result.Method) {
        'winget' {
            $arguments = @('pin', 'add', '--id', $result.Id, '--exact')
            if (-not [string]::IsNullOrWhiteSpace($result.Source)) {
                $arguments += @('--source', $result.Source)
            }

            if (-not [string]::IsNullOrWhiteSpace($pinVersion)) {
                $arguments += @('--version', $pinVersion)
            }
            else {
                $arguments += '--blocking'
            }

            $pinResult = Invoke-ReparoLoggedNativeCommand -FilePath 'winget' -Arguments $arguments -Label 'WINGET-PIN'
        }
        'choco' {
            $arguments = @('pin', 'add', '--name', $result.Id)
            if (-not [string]::IsNullOrWhiteSpace($pinVersion)) {
                $arguments += @('--version', $pinVersion)
            }

            $pinResult = Invoke-ReparoLoggedNativeCommand -FilePath 'choco' -Arguments $arguments -Label 'CHOCO-PIN'
        }
        default {
            throw "Unsupported package manager for locking: $($result.Method)"
        }
    }

    if ($pinResult.ExitCode -ne 0) {
        Write-Fail ("Failed to lock {0}: exit code {1}" -f $result.Name, $pinResult.ExitCode)
        Add-ReparoSummaryRecord -Bucket Failed -Software $result.Name -CurrentVersion $result.Version -Version $pinVersion -Method $result.Method -Reason "pin exit code $($pinResult.ExitCode)"
        return $false
    }

    Write-Done ("Locked {0} ({1}) to {2} via {3}" -f $result.Name, $result.Id, $pinDescription, $result.Method)
    Write-ReparoLog ("[DONE] Locked {0} ({1}) to {2} via {3}" -f $result.Name, $result.Id, $pinDescription, $result.Method)
    Add-ReparoSummaryRecord -Bucket Updated -Software $result.Name -CurrentVersion $result.Version -Version $pinDescription -Method $result.Method -Reason 'locked'
    return $true
}

function Invoke-ReparoChocoToWingetMigration {
    Write-Step 'Chocolatey to winget migration'
    Write-ReparoLog '[STEP] Chocolatey to winget migration'

    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
    if (-not $hasWinget) {
        $hasWinget = Ensure-ReparoWinget
    }

    if (-not $hasWinget) {
        Write-Skip 'winget not found or could not be repaired; skipping migration'
        Write-ReparoLog '[SKIP] winget not found or could not be repaired; skipping migration'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'ChocoToWinget' -Version '-' -Method 'choco->winget' -Reason 'winget not found or could not be repaired'
        return
    }

    try {
        $packages = @(Get-ReparoChocoPackages)
    }
    catch {
        Write-Fail $_.Exception.Message
        Write-ReparoLog ("[ERROR] {0}" -f $_.Exception.Message)
        Add-ReparoSummaryRecord -Bucket Failed -Software 'ChocoToWinget' -Version '-' -Method 'choco->winget' -Reason $_.Exception.Message
        return
    }

    if (-not $packages -or $packages.Count -eq 0) {
        Write-Skip 'No Chocolatey packages found.'
        Write-ReparoLog '[SKIP] No Chocolatey packages found'
        Add-ReparoSummaryNote 'Chocolatey migration found no local Chocolatey packages.'
        return
    }

    try {
        $map = Get-ReparoChocoWingetMap
    }
    catch {
        Write-Fail $_.Exception.Message
        Write-ReparoLog ("[ERROR] {0}" -f $_.Exception.Message)
        Add-ReparoSummaryRecord -Bucket Failed -Software 'ChocoToWinget' -Version '-' -Method 'choco->winget' -Reason $_.Exception.Message
        return
    }

    $defaultExclude = @(Get-ReparoChocoMigrationDefaultExcludes)
    $excludeSet = @{}
    foreach ($exclude in (@($defaultExclude) + @($MigrateChocoExclude))) {
        if (-not [string]::IsNullOrWhiteSpace($exclude)) {
            $excludeSet[$exclude.Trim().ToLowerInvariant()] = $true
        }
    }

    $plan = @(Get-ReparoChocoMigrationPlan -Packages $packages -Map $map -ExcludeSet $excludeSet)
    Export-ReparoChocoMigrationPlan -Plan $plan

    foreach ($row in $plan) {
        Write-ReparoLog ("[MIGRATE-PLAN] {0}|{1}|{2}|{3}|{4}|Safe={5}|{6}" -f $row.ChocoId, $row.ChocoVersion, $row.WingetId, $row.MigrationClass, $row.RiskLevel, $row.SafeToDeregister, $row.Reason)
    }

    if ($Preview) {
        Write-Info ("Preview: built Chocolatey migration plan for {0} package(s)." -f $plan.Count)
        foreach ($row in $plan) {
            $bucket = if ($row.WingetId -and $row.WingetAvailable -and $row.SafeToDeregister) { 'Updated' } else { 'Skipped' }
            Add-ReparoSummaryRecord -Bucket $bucket -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason ("preview: {0}; {1}" -f $row.MigrationClass, $row.Reason)
        }
        return
    }

    $candidateRows = @($plan | Where-Object {
        $_.WingetId -and
        $_.WingetAvailable -and
        (Test-ReparoChocoMigrationClassIsActionable -MigrationClass $_.MigrationClass)
    })
    $groups = @($candidateRows | Group-Object DuplicateGroupKey)
    foreach ($group in $groups) {
        $groupRows = @($group.Group)
        $target = $groupRows[0]
        Write-ReparoLog ("[MIGRATE] Winget group {0}: {1}" -f $target.DuplicateGroupKey, (($groupRows | Select-Object -ExpandProperty ChocoId) -join ', '))

        $wingetResult = Ensure-ReparoWingetPackageInstalled -WingetId $target.WingetId -Source $target.Source
        if ($wingetResult.ExitCode -ne 0) {
            $reason = "winget install/verify exit code $($wingetResult.ExitCode)"
            foreach ($row in $groupRows) {
                Write-Fail "$($row.ChocoId) migration failed: $reason"
                Add-ReparoSummaryRecord -Bucket Failed -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason $reason
            }
            continue
        }

        foreach ($row in $groupRows) {
            if (-not $row.SafeToDeregister) {
                Write-Skip "Verified winget target for $($row.ChocoId), but not deregistering: $($row.Reason)"
                Add-ReparoSummaryRecord -Bucket Skipped -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason $row.Reason
                continue
            }

            if (-not $ChocoDeregisterOnly) {
                Write-Done "Verified winget target for $($row.ChocoId) -> $($row.WingetId); Chocolatey record left registered."
                Add-ReparoSummaryRecord -Bucket Updated -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason 'winget verified; deregistration not requested'
                continue
            }

            if ($row.MigrationClass -eq 'PortablePayload' -and -not [string]::IsNullOrWhiteSpace($row.RequiredCommands)) {
                $requiredCommands = @($row.RequiredCommands -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                $postInstallCommandChecks = @($requiredCommands | ForEach-Object { Test-ReparoCommandHasNonChocoSource -CommandName $_ })
                $chocoOnlyCommands = @($postInstallCommandChecks | Where-Object { -not $_.HasNonChocoSource } | Select-Object -ExpandProperty Command)
                if ($chocoOnlyCommands.Count -gt 0) {
                    $reason = "portable/CLI commands still resolve only through Chocolatey: $($chocoOnlyCommands -join ', ')"
                    Write-Skip "Verified winget target for $($row.ChocoId), but not deregistering: $reason"
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason $reason
                    continue
                }
            }

            $chocoResult = Invoke-ReparoChocoDeregisterPackage -ChocoId $row.ChocoId
            if ($chocoResult.ExitCode -ne 0) {
                $reason = "choco deregister exit code $($chocoResult.ExitCode)"
                Write-Fail "$($row.ChocoId) winget verified but Chocolatey deregistration failed: $reason"
                Add-ReparoSummaryRecord -Bucket Failed -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason $reason
                continue
            }

            Write-Done "Migrated $($row.ChocoId) -> $($row.WingetId); deregistered Chocolatey package record."
            Add-ReparoSummaryRecord -Bucket Updated -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason 'winget verified; Chocolatey record deregistered'
        }
    }

    foreach ($row in @($plan | Where-Object { -not ($_.WingetId -and $_.WingetAvailable) })) {
        Write-Skip "Skipping $($row.ChocoId): $($row.Reason)"
        Add-ReparoSummaryRecord -Bucket Skipped -Software $row.ChocoId -CurrentVersion $row.ChocoVersion -Version $row.WingetId -Method 'choco->winget' -Reason $row.Reason
    }
}

function Write-ReparoSummaryTable {
    param(
        [string]$Title,
        [object[]]$Rows,
        [switch]$IncludeReason
    )

    if (-not $Rows -or $Rows.Count -eq 0) {
        Write-ReparoLog ("[SUMMARY] {0}: none" -f $Title)
        return
    }

    Write-Host ''
    Write-ReparoHeading ("{0} ({1})" -f $Title, $Rows.Count)
    Write-ReparoLog ("[SUMMARY] {0} ({1})" -f $Title, $Rows.Count)
    foreach ($row in $Rows) {
        $versionDetail = if ($row.CurrentVersion -ne '-' -or $row.Version -ne '-') {
            " $($row.CurrentVersion) -> $($row.Version)"
        }
        else { '' }
        $reasonDetail = if ($IncludeReason -and $row.Reason -ne '-') { ": $($row.Reason)" } else { '' }
        $line = "  - $($row.Software)$versionDetail [$($row.Method)]$reasonDetail"
        if (Test-ReparoConsoleColor) {
            Write-ReparoConsole '  - ' -NoNewline
            Write-ReparoConsole $row.Software Red -NoNewline
            Write-ReparoConsole "$versionDetail [$($row.Method)]$reasonDetail"
        }
        else { Write-Host $line }
        Write-ReparoLog ("[SUMMARY] {0}" -f $line.TrimStart())
    }
}

function Get-ReparoNotUpdatedAction {
    param(
        [Parameter(Mandatory)][object]$Row,
        [Parameter(Mandatory)][ValidateSet('SKIPPED', 'FAILED')][string]$Outcome
    )

    $reason = [string]$Row.Reason
    switch -Regex ($reason) {
        '^safe boundary:' { return 'Remaining work was deliberately not started. Rerun the affected section when ready; earlier completed updates remain recorded.' }
        'seeker-offer automation is unsupported|Windows 10 to Windows 11 automation is unverified' { return 'Open Settings > Windows Update; review compatibility and the offered Download & install action. Choose restart timing manually; Reparo did not stage a feature update.' }
        'protected from Reparo-managed updates' { return 'No action required; update it intentionally through its own launcher or installer.' }
        'manual uninstall/reinstall' { return 'Review installed owner, channel and installer technology; any migration needs separate authorization.' }
        'files are in use or access was denied' { return 'Inspect exact access/ownership evidence; do not infer a file lock or stop a service from access denied.' }
        'non-elevated user session' { return 'Run reparo -Include Winget from a normal, non-elevated PowerShell session.' }
        'not applicable to this system' { return 'Check the vendor installer or Winget package requirements; Reparo cannot apply this upgrade automatically.' }
        'version lock' { return 'Keep the pinned version, or remove/change the Reparo version lock before rerunning.' }
        'preview only' { return 'Rerun without -Preview when you want Reparo to make changes.' }
        'not found or cannot run' { return 'Install or repair this package manager only if you expect Reparo to manage it.' }
        'timed out' { return 'Reconcile the worker receipt and active process identity before considering a retry; leave active installers running.' }
    }

    if ($Outcome -eq 'FAILED') {
        return 'Inspect the final log for the exact command output, correct the reported error, and rerun the affected section.'
    }
    return 'No automatic action was taken; review the reason and update manually if this item matters.'
}

function Write-ReparoNotUpdatedReport {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($row in $script:ReparoSummary['Skipped'].ToArray()) {
        [void]$rows.Add([pscustomobject]@{ Outcome = 'SKIPPED'; Row = $row })
    }
    foreach ($row in $script:ReparoSummary['Failed'].ToArray()) {
        [void]$rows.Add([pscustomobject]@{ Outcome = 'FAILED'; Row = $row })
    }
    if ($rows.Count -eq 0) {
        Write-ReparoLog '[SUMMARY] Not updated: none'
        return
    }

    Write-Host ''
    Write-ReparoConsole ("Not updated: reasons and actions ({0})" -f $rows.Count) Magenta
    Write-ReparoLog ("[SUMMARY] Not updated: reasons and actions ({0})" -f $rows.Count)
    foreach ($entry in $rows) {
        $row = $entry.Row
        $versionDetail = if ($row.CurrentVersion -ne '-' -or $row.Version -ne '-') {
            " $($row.CurrentVersion) -> $($row.Version)"
        }
        else { '' }
        $action = Get-ReparoNotUpdatedAction -Row $row -Outcome $entry.Outcome
        $heading = "  - $($row.Software)$versionDetail [$($row.Method)] - $($entry.Outcome)"
        $why = "      Why: $($row.Reason)"
        $next = "      Next: $action"
        if (Test-ReparoConsoleColor) {
            Write-ReparoConsole '  - ' -NoNewline
            Write-ReparoConsole $row.Software Red -NoNewline
            Write-ReparoConsole "$versionDetail [$($row.Method)] - $($entry.Outcome)"
        }
        else { Write-Host $heading }
        Write-Host $why
        Write-Host $next
        Write-ReparoLog ("[SUMMARY] {0}" -f $heading.TrimStart())
        Write-ReparoLog ("[SUMMARY] {0}" -f $why.TrimStart())
        Write-ReparoLog ("[SUMMARY] {0}" -f $next.TrimStart())
    }
}

function Write-ReparoSummaryNextSteps {
    $skipped = @($script:ReparoSummary['Skipped'].ToArray())
    $failed = @($script:ReparoSummary['Failed'].ToArray())
    $nonElevatedWinget = @($skipped | Where-Object { $_.Method -like 'winget*' -and $_.Reason -match 'non-elevated user session' })
    $manualWinget = @($skipped | Where-Object { $_.Method -like 'winget*' -and $_.Reason -match 'manual uninstall/reinstall' })
    $blockedWinget = @($skipped | Where-Object { $_.Method -like 'winget*' -and $_.Reason -match 'files are in use or access was denied' })

    if ($failed.Count -eq 0 -and $nonElevatedWinget.Count -eq 0 -and $manualWinget.Count -eq 0 -and $blockedWinget.Count -eq 0 -and -not $script:ReparoPendingRebootDetected) { return }

    Write-Host ''
    Write-ReparoConsole 'Next steps' Magenta
    Write-ReparoLog '[SUMMARY] Next steps'
    if ($nonElevatedWinget.Count -gt 0) {
        $packages = ($nonElevatedWinget | Select-Object -ExpandProperty Software -Unique) -join ', '
        $message = "Run Winget from a normal, non-elevated PowerShell session for: $packages. Command: reparo -Include Winget"
        Write-Host ("  - {0}" -f $message)
        Write-ReparoLog ("[SUMMARY] NEXT {0}" -f $message)
    }
    if ($manualWinget.Count -gt 0) {
        $packages = ($manualWinget | Select-Object -ExpandProperty Software -Unique) -join ', '
        $message = "Winget requires manual uninstall/reinstall for: $packages. Reparo left the installed software untouched."
        Write-Host ("  - {0}" -f $message)
        Write-ReparoLog ("[SUMMARY] NEXT {0}" -f $message)
    }
    if ($blockedWinget.Count -gt 0) {
        $packages = ($blockedWinget | Select-Object -ExpandProperty Software -Unique) -join ', '
        $message = "Inspect exact access/ownership evidence before separately authorized repair for: $packages. Reparo did not force-kill it."
        Write-Host ("  - {0}" -f $message)
        Write-ReparoLog ("[SUMMARY] NEXT {0}" -f $message)
    }
    if ($failed.Count -gt 0) {
        $sections = ($failed | Select-Object -ExpandProperty Software -Unique) -join ', '
        $message = "Review failed item diagnostics for: $sections. The final log preserves the exact command output when an item fails."
        Write-Host ("  - {0}" -f $message)
        Write-ReparoLog ("[SUMMARY] NEXT {0}" -f $message)
    }
}

function Write-ReparoSummary {
    $updatedCount = $script:ReparoSummary['Updated'].Count
    $skippedCount = $script:ReparoSummary['Skipped'].Count
    $failedCount = $script:ReparoSummary['Failed'].Count
    $pendingCount = if ($script:ReparoSummary.Contains('Pending')) { $script:ReparoSummary['Pending'].Count } else { 0 }
    $result = if ($failedCount -gt 0) { 'FAILED' } elseif ($Preview) { 'PREVIEW' } elseif ($pendingCount -gt 0) { 'PENDING' } else { 'COMPLETE' }
    $resultColor = if ($failedCount -gt 0) { 'Red' } elseif ($Preview -or $pendingCount -gt 0) { 'Yellow' } else { 'Green' }

    Write-Host ''
    Write-ReparoHeading 'REPARO / SUMMARY'
    Write-ReparoLog '[SUMMARY] REPARO summary'
    Write-ReparoConsole ("  Result: {0}" -f $result) $resultColor
    $counts = "  Updated: {0} | Skipped: {1} | Failed: {2}" -f $updatedCount, $skippedCount, $failedCount
    if ($pendingCount -gt 0) { $counts += " | Pending: $pendingCount" }
    Write-Host $counts
    Write-ReparoLog ("[SUMMARY] Result={0} Updated={1} Skipped={2} Failed={3}" -f $result, $updatedCount, $skippedCount, $failedCount)

    Write-ReparoSummaryTable -Title 'Updated software' -Rows $script:ReparoSummary['Updated'].ToArray()
    if ($pendingCount -gt 0) {
        Write-ReparoLog ("[SUMMARY] Pending={0}" -f $pendingCount)
        Write-ReparoSummaryTable -Title 'Pending updates' -Rows $script:ReparoSummary['Pending'].ToArray() -IncludeReason
        if ($script:ReparoSummary['Pending'].Method -like 'steam*') {
            Write-Info 'Steam continues queued/download work after Reparo exits. Check Steam Downloads for unconfirmed requests before retrying.'
        }
    }
    Write-ReparoNotUpdatedReport

    if ($script:ReparoSummary['Notes'].Count -gt 0) {
        Write-Host ''
        Write-ReparoConsole 'Notes' Magenta
        foreach ($note in $script:ReparoSummary['Notes']) {
            Write-Host ("  - {0}" -f $note)
            Write-ReparoLog ("[SUMMARY] NOTE {0}" -f $note)
        }
    }

    Write-ReparoSummaryNextSteps

    Write-Host ''
    Write-ReparoConsole ("Working log: {0}" -f $script:ReparoLogPath) Cyan
    Write-ReparoLog ("[SUMMARY] Working log: {0}" -f $script:ReparoLogPath)
}

function ConvertTo-ReparoNinjaActivityRow {
    param([Parameter(Mandatory)][object]$Row)

    $versionDetail = if ($Row.CurrentVersion -ne '-' -or $Row.Version -ne '-') {
        " $($Row.CurrentVersion) -> $($Row.Version)"
    }
    else { '' }
    $reasonDetail = if ($Row.Reason -ne '-') { ": $($Row.Reason)" } else { '' }
    return (("- {0}{1} [{2}]{3}" -f $Row.Software, $versionDetail, $Row.Method, $reasonDetail) -replace '\s+', ' ').Trim()
}

function Write-ReparoNinjaMaintenanceActivity {
    param(
        [Parameter(Mandatory)][string]$Mode,
        [Parameter(Mandatory)][ValidateSet('COMPLETE', 'FAILED', 'PREVIEW')][string]$Status,
        [int]$MaximumRowsPerBucket = 25
    )

    if (-not (Test-ReparoNinjaContext)) { return }

    $updated = @($script:ReparoSummary['Updated'].ToArray())
    $skipped = @($script:ReparoSummary['Skipped'].ToArray())
    $failed = @($script:ReparoSummary['Failed'].ToArray())
    $pending = @()
    if ($script:ReparoSummary.Contains('Pending')) { $pending = @($script:ReparoSummary['Pending'].ToArray()) }

    Write-ReparoNinjaActivityLine ''
    Write-ReparoNinjaActivityLine 'REPARO MAINTENANCE ACTIVITY'
    Write-ReparoNinjaActivityLine ("Status: {0}" -f $Status)
    Write-ReparoNinjaActivityLine ("Version: {0}" -f $script:ReparoVersion)
    Write-ReparoNinjaActivityLine ("Mode: {0}" -f $Mode)
    Write-ReparoNinjaActivityLine ("Updated: {0} | Skipped: {1} | Failed: {2}" -f $updated.Count, $skipped.Count, $failed.Count)
    if ($pending.Count -gt 0) { Write-ReparoNinjaActivityLine ("Pending updates: {0}; Steam completion not yet verified" -f $pending.Count) }

    foreach ($bucket in @(
        [pscustomobject]@{ Name = 'Updated software'; Rows = $updated },
        [pscustomobject]@{ Name = 'Skipped items'; Rows = $skipped },
        [pscustomobject]@{ Name = 'Failed items'; Rows = $failed },
        [pscustomobject]@{ Name = 'Pending updates'; Rows = $pending }
    )) {
        if ($bucket.Rows.Count -eq 0) { continue }
        Write-ReparoNinjaActivityLine ("{0}:" -f $bucket.Name)
        foreach ($row in @($bucket.Rows | Select-Object -First $MaximumRowsPerBucket)) {
            Write-ReparoNinjaActivityLine (ConvertTo-ReparoNinjaActivityRow -Row $row)
        }
        if ($bucket.Rows.Count -gt $MaximumRowsPerBucket) {
            Write-ReparoNinjaActivityLine ("- ... {0} more; see the Reparo log." -f ($bucket.Rows.Count - $MaximumRowsPerBucket))
        }
    }

    if ($updated.Count -eq 0 -and $skipped.Count -eq 0 -and $failed.Count -eq 0 -and $pending.Count -eq 0) {
        Write-ReparoNinjaActivityLine 'No package changes or failures were reported.'
    }
    Write-ReparoNinjaActivityLine ("Log: {0}" -f $script:ReparoLogPath)
}

function Test-ReparoInteractiveSkip {
    # Never poll redirected input, RMM, ISE, or a headless host.
    try {
        return ([Environment]::UserInteractive -and $Host.Name -eq 'ConsoleHost' -and
            -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected)
    }
    catch { return $false }
}

function Read-ReparoSkipKey {
    if (-not (Test-ReparoInteractiveSkip)) { return $false }
    try {
        $requested = $false
        $count = 0
        while ([Console]::KeyAvailable -and $count -lt 32) {
            if ([Console]::ReadKey($true).Key -eq [ConsoleKey]::Escape) { $requested = $true }
            $count++
        }
        return $requested
    }
    catch { return $false }
}

function New-ReparoWindowsUpdateCommand {
    param([switch]$AutoReboot, [switch]$DirectOnWsus)
    $template = @'
$ErrorActionPreference = 'Stop'
Import-Module PSWindowsUpdate -ErrorAction Stop
function Write-ReparoWUStatus {
    param([string]$Text)
    # Write explicitly, not [string]COMObject or a buffered formatting table.
    Write-ReparoChildOutput -Value $Text
}
function Write-ReparoWUObject {
    param($Record, [string]$Phase)
    if ($Record -is [System.Management.Automation.VerboseRecord]) {
        Write-ReparoWUStatus ("[WU] {0}" -f $Record.Message)
        return
    }
    $title = [string]$Record.Title
    if ($title) {
        $title = $title -replace '[\r\n\x00-\x1f]', ' '
        Write-ReparoWUStatus ("[WU-{0}] {1} | KB={2} | backendSize(metadata)={3} | result={4} | HRESULT={5}" -f $Phase, $title, $Record.KB, $Record.Size, $Record.Result, $Record.HResult)
    }
}
function Write-ReparoWUFailure {
    param($Failure, [string]$Stage)
    $code = '-'
    $errorObject = $Failure.Exception
    while ($errorObject) {
        if ($errorObject -is [Runtime.InteropServices.COMException]) {
            $code = $errorObject.HResult.ToString('X8')
            break
        }
        if ($errorObject.Message -match '(?i)\b0x([89A-F][0-9A-F]{7})\b') { $code = $matches[1].ToUpperInvariant(); break }
        $errorObject = $errorObject.InnerException
    }
    Write-ReparoWUStatus "REPARO-WU-ISSUE $Stage $code"
}
function Write-ReparoWUReceipt {
    param([string]$Title, [string]$Outcome, [string]$Reason)
    $receipt = @{ Software = $Title; Outcome = $Outcome; Reason = $Reason; UpdateId = $id; NativeCode = $nativeCode } | ConvertTo-Json -Compress
    Write-ReparoWUStatus "REPARO-WU-RESULT $receipt"
}

Stop-ReparoAtSafeBoundary 'before Windows Update scan'
# A per-operation source selection. Never edit policy, change the default
# update service or call WSUS to determine whether it is healthy.
$sourceArgs = @{}
$scanArgs = @{}
$sourceLabel = 'configured service'
if (__DIRECT_ON_WSUS__) {
    $policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    try {
        $wu = if (Test-Path -LiteralPath $policy -ErrorAction Stop) { Get-ItemProperty -LiteralPath $policy -ErrorAction Stop }
        $au = if (Test-Path -LiteralPath "$policy\AU" -ErrorAction Stop) { Get-ItemProperty -LiteralPath "$policy\AU" -ErrorAction Stop }
    }
    catch {
        Write-ReparoWUStatus 'REPARO-WU-SOURCE Could not read Windows Update policy. No scan attempted.'
        throw
    }
    if ($au.UseWUServer -eq 1 -or $wu.WUServer -or $wu.SetPolicyDrivenUpdateSourceForQualityUpdates -eq 1) {
        if ($wu.DoNotConnectToWindowsUpdateInternetLocations -eq 1 -or $wu.DisableWindowsUpdateAccess -eq 1) {
            Write-ReparoWUStatus 'REPARO-WU-SOURCE Policy blocks a direct Windows Update scan. Ask the administrator to allow public Windows Update. WSUS was not contacted.'
            throw 'Windows Update source override blocked by policy.'
        }
        $sourceArgs = @{ WindowsUpdate = $true; WarningAction = 'Stop' }
        # Limit the public catalog to assigned software, excluding optional offers.
        $scanArgs = @{ Criteria = "IsInstalled=0 and IsHidden=0 and Type='Software' and IsAssigned=1 and BrowseOnly=0" }
        $sourceLabel = 'public Windows Update'
        Write-ReparoWUStatus 'REPARO-WU-SOURCE Force requested public Windows Update directly for this pass. No WSUS scan or policy changes.'
    }
}
Write-ReparoWUStatus "[WU-PHASE] Scanning $sourceLabel; percentage unavailable. No installation has started."
function Expand-ReparoWURecord {
    param($Record)
    if ($Record -is [array]) { foreach ($item in $Record) { Expand-ReparoWURecord $item }; return }
    if ($Record -is [System.Management.Automation.VerboseRecord]) { $Record; return }
    if ($Record.Title -is [array]) {
        for ($index=0; $index -lt $Record.Title.Count; $index++) {
            $logical = [ordered]@{}
            foreach ($property in $Record.PSObject.Properties) {
                $logical[$property.Name] = if ($property.Value -is [array]) {
                    if ($index -lt $property.Value.Count) { $property.Value[$index] } else { $null }
                } else { $property.Value }
            }
            [pscustomobject]$logical
        }
        return
    }
    $Record
}
try {
    $updates = @(Get-WindowsUpdate @sourceArgs @scanArgs -ErrorAction Stop -Verbose 4>&1 | ForEach-Object { Expand-ReparoWURecord $_ } | ForEach-Object {
        Write-ReparoWUObject -Record $_ -Phase 'FOUND'
        if ($_ -isnot [System.Management.Automation.VerboseRecord] -and $_.Title) { $_ }
    })
}
catch {
    Write-ReparoWUFailure $_ scan
    if ($sourceArgs.WindowsUpdate) {
        Write-ReparoWUStatus 'REPARO-WU-SOURCE Public Windows Update scan failed. Check Internet access and Windows Update source policies. No retry through WSUS.'
    }
    throw
}
Write-ReparoWUStatus ("[WU-SCAN] Applicable updates: {0}" -f $updates.Count)
Stop-ReparoAtSafeBoundary 'after scan, before download/install'
if ($updates.Count -eq 0) {
    Write-ReparoWUStatus "REPARO-WU-EMPTY No applicable Windows updates were returned by the $sourceLabel."
}
$failed = $false
$index = 0
foreach ($update in $updates) {
    Stop-ReparoAtSafeBoundary 'between Windows updates'
    $index++
    $id = [string]$update.Identity.UpdateID
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { throw 'An update has no valid identity; refusing an unscoped installation.' }
    $title = ([string]$update.Title) -replace '[\r\n\x00-\x1f]', ' '
    Write-ReparoWUStatus ("[WU-PHASE] Download {0}/{1}: {2}; percentage unavailable unless the backend reports it." -f $index, $updates.Count, $title)
    $nativeCode = $null
    $downloadTerminal = $false
    $downloadFailed = $false
    try {
        Get-WindowsUpdate @sourceArgs -UpdateID $id -AcceptAll -Download -IgnoreReboot -ErrorAction Stop -Verbose 4>&1 | ForEach-Object { Expand-ReparoWURecord $_ } | ForEach-Object {
            Write-ReparoWUObject -Record $_ -Phase 'DOWNLOAD'
            if ($_ -isnot [System.Management.Automation.VerboseRecord] -and [string]$_.Result -eq 'Downloaded') { $downloadTerminal = $true }
            if ($_.PSObject.Properties['HResult']) { $nativeCode = $_.HResult }
            if ($_ -isnot [System.Management.Automation.VerboseRecord] -and [string]$_.Result -match 'Failed|Aborted|Error') { $downloadFailed = $true }
        }
    } catch {
        Write-ReparoWUFailure $_ download
        Write-ReparoWUReceipt -Title $title -Outcome Failed -Reason 'Download interrupted. Check the Windows Update event log before retrying.'
        throw
    }
    if ($downloadFailed) {
        Write-ReparoWUReceipt -Title $title -Outcome Failed -Reason 'download failed or aborted; no installation requested'
        $failed = $true
        continue
    }
    if (-not $downloadTerminal) { Write-ReparoWUReceipt -Title $title -Outcome Pending -Reason 'download terminal result unavailable; installation not started'; continue }
    Stop-ReparoAtSafeBoundary 'after download, before installation'
    Write-ReparoWUStatus ("[WU-PHASE] Install {0}/{1}: {2}; Esc cannot interrupt this indivisible installer, only request the next safe boundary." -f $index, $updates.Count, $title)
    $terminalResult = ''
    $installHadFailure = $false
    $installArguments = @{ UpdateID = $id; AcceptAll = $true; Install = $true; ErrorAction = 'Stop'; Verbose = $true }
    __REBOOT_ARGUMENT__
    try {
        Get-WindowsUpdate @sourceArgs @installArguments 4>&1 | ForEach-Object { Expand-ReparoWURecord $_ } | ForEach-Object {
            Write-ReparoWUObject -Record $_ -Phase 'INSTALL'
            if ($_.PSObject.Properties['HResult']) { $nativeCode = $_.HResult }
            if ($_ -isnot [System.Management.Automation.VerboseRecord] -and [string]$_.Result -match '^(Installed|Failed|Aborted|InstalledWithErrors)$') { $terminalResult = [string]$_.Result }
            if ($_ -isnot [System.Management.Automation.VerboseRecord] -and [string]$_.Result -match 'Failed|Aborted|Error') { $installHadFailure = $true }
        }
    } catch {
        Write-ReparoWUFailure $_ install
        Write-ReparoWUReceipt -Title $title -Outcome Failed -Reason 'Install interrupted. Check Windows Update history and pending reboot before retrying.'
        throw
    }
    if ($terminalResult -eq 'Installed' -and -not $installHadFailure) {
        Write-ReparoWUReceipt -Title $title -Outcome Updated -Reason 'PSWindowsUpdate reported Installed'
    }
    else {
        $failed = $true
        if ($installHadFailure) { $terminalResult = 'one or more installation results failed/aborted or contained errors; inspect per-update output' }
        if (-not $terminalResult) { $terminalResult = 'no terminal per-update installation result returned; verify Windows Update history' }
        Write-ReparoWUReceipt -Title $title -Outcome Failed -Reason $terminalResult
    }
}
Write-ReparoWUStatus '[WU-PHASE] Finished requested updates; reboot state is checked by the parent runner.'
if ($failed) { exit 1 }
$global:LASTEXITCODE = 0
'@
    $rebootArgument = if ($AutoReboot) { '$installArguments.AutoReboot = $true' } else { '$installArguments.IgnoreReboot = $true' }
    $template.Replace('__REBOOT_ARGUMENT__', $rebootArgument).Replace('__DIRECT_ON_WSUS__', ('$' + [bool]$DirectOnWsus))
}

function Add-ReparoWindowsUpdateReceipts {
    param([string[]]$Output)
    foreach ($line in $Output) {
        if ($line -match '^REPARO-WU-RESULT (?<Json>.+)$') {
            try {
                $receipt = $matches.Json | ConvertFrom-Json -ErrorAction Stop
                if ($receipt.Outcome -notin @('Updated', 'Failed', 'Skipped', 'Pending') -or [string]::IsNullOrWhiteSpace($receipt.Software)) { throw 'Invalid Windows Update receipt.' }
                Add-ReparoSummaryRecord -Bucket $receipt.Outcome -Software $receipt.Software -Version '-' -Method 'PSWindowsUpdate' -Reason $receipt.Reason
                if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) {
                    $outcome = if ($receipt.Outcome -eq 'Updated') { 'command-success' } elseif ($receipt.Outcome -eq 'Pending') { 'pending' } elseif ($receipt.Reason -match 'no terminal') { 'unknown' } else { 'failed' }
                    $code = if ($receipt.PSObject.Properties['NativeCode']) { $receipt.NativeCode } else { $null }
                    Add-ReparoOutcome -Backend PSWindowsUpdate -Package $receipt.Software -Outcome $outcome -Reason $receipt.Reason -ExitCode $code
                }
            }
            catch { throw "Invalid Windows Update receipt: $($_.Exception.Message)" }
        }
        elseif ($line -match '^REPARO-WU-ISSUE (scan|download|install) (-|[0-9a-f]{8})$') {
            $step = $matches[1]
            $native = if ($matches[2] -ne '-') { [Convert]::ToInt64($matches[2],16) } else { $null }
            $reason = "Windows Update $step failed."
            if ($null -ne $native) { $reason += ' HRESULT 0x{0:X8}.' -f $native }
            $reason += ' Check Windows Update history and the WindowsUpdateClient Operational log for this run.'
            Add-ReparoSummaryNote $reason
            if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) {
                $phase = if ($step -eq 'scan') { 'discovery' } elseif ($step -eq 'download') { 'worker' } else { 'package' }
                Add-ReparoOutcome -Backend WindowsUpdate -Package "Windows Update $step" -Phase $phase -Outcome failed -Reason $reason -ExitCode $native -CodeKind hresult
            }
        }
        elseif ($line -match '^REPARO-WU-(?:SOURCE|EMPTY) (.+)$') {
            $note=$matches[1]
            Add-ReparoSummaryNote $note
            if ($note -match '^(Policy blocks|Could not read Windows Update policy)' -and (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue)) {
                Add-ReparoOutcome -Backend WindowsUpdate -Package 'Windows Update policy' -Phase discovery -Outcome blocked -Reason $note
            }
        }
    }
}

function Invoke-ReparoTimedCommand {
    param([Parameter(Mandatory)][string]$ShellPath, [Parameter(Mandatory)][string]$Command,
          [Parameter(Mandatory)][string]$Section, [int]$TimeoutSeconds = 0, [switch]$IgnoreTimeouts, [switch]$WslCleanupProbe)
    if ($WslCleanupProbe -and $Section -ne 'WslControl') { throw 'Cleanup interpretation is restricted to the WSL control probe.' }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $key = [guid]::NewGuid().ToString('N')
    $safe = ConvertTo-ReparoSafeFileName $Section
    $base = Join-Path $LogRoot ($script:ReparoLogBaseName + '_' + $safe + '_' + $key)
    $commandScriptPath = $base + '.command.ps1'
    $skipRequestPath = $base + '.skip'
    $commandOutputPath = $base + '.stdout.raw'
    $errorPath = $base + '.stderr.raw'
    $receipt = [ordered]@{
        schema = 'reparo-command/1'; state = 'planned'; id = $key; section = $Section; command = $Command
        argv = @($ShellPath, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $commandScriptPath)
        pid = $null; created_utc = $null; started_utc = [DateTime]::UtcNow.ToString('o'); ended_utc = $null
        exit_code = $null; launch_error = $null; launch_code = $null; capture_health = 'complete'; capture_errors = @()
        stdout = $commandOutputPath; stderr = $errorPath; decoder = 'UTF-8 host stream; raw bytes retained'
        control_context = $(if ($WslCleanupProbe) { 'wsl-cleanup-probe' } else { $null }); control_outcome = $null
    }
    $output = New-Object 'System.Collections.Generic.List[string]'
    $process = $null; $exitCode = $null; $skipRequested = $false; $skipIntent = $false; $deadlineReported = $false; $heartbeatAt = [DateTime]::UtcNow.AddSeconds(60)
    # Pipe readers never write the display log. A failed spool keeps draining so
    # neither a full disk nor a contended renderer can deadlock the child.
    if (-not ('ReparoRawCaptureV1448' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Threading.Tasks;
public sealed class ReparoRawCaptureV1448 {
    public string Error;
    public readonly MemoryStream Retained = new MemoryStream();
    public Task Completion;
    public static ReparoRawCaptureV1448 Start(Stream input, string path) {
        var capture = new ReparoRawCaptureV1448();
        capture.Completion = Task.Run(() => {
            FileStream file = null;
            try { file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.Read); }
            catch (Exception e) { capture.Error = e.Message; }
            var buffer = new byte[8192];
            try {
                int n;
                while ((n = input.Read(buffer, 0, buffer.Length)) > 0) {
                    if (capture.Retained.Length < 16 * 1024 * 1024)
                        capture.Retained.Write(buffer, 0, Math.Min(n, 16 * 1024 * 1024 - (int)capture.Retained.Length));
                    if (file != null) {
                        try { file.Write(buffer, 0, n); }
                        catch (Exception e) { capture.Error = e.Message; file.Dispose(); file = null; }
                    }
                }
                if (file != null) file.Flush(true);
            } catch (Exception e) { capture.Error = e.Message; }
            finally { if (file != null) file.Dispose(); }
        });
        return capture;
    }
}
'@
    }
    $scriptText = @(
        '$ErrorActionPreference = ''Continue'''
        '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)'
        '$OutputEncoding = [Console]::OutputEncoding'
        'function Write-ReparoChildOutput { param($Value) [Console]::Out.WriteLine([string]$Value) }'
        ('$skipRequestPath = {0}' -f (ConvertTo-ReparoPowerShellLiteral $skipRequestPath))
        'function Stop-ReparoAtSafeBoundary { param($Boundary) if (Test-Path -LiteralPath $skipRequestPath) { Write-ReparoChildOutput ("REPARO-STEP-SKIPPED safe boundary: {0}; remaining work not started" -f $Boundary); exit 130 } }'
        'try {'
        '  $global:LASTEXITCODE = 0'
        '  & {'
        '    Stop-ReparoAtSafeBoundary ''before starting the section'''
        $Command
        '  } | ForEach-Object { Write-ReparoChildOutput $_ }'
        '  exit $global:LASTEXITCODE'
        '} catch {'
        '  $failure = $_; $exception = $_.Exception'
        '  while ($null -ne $exception) { [Console]::Error.WriteLine(("[WORKER-ERROR] {0}: {1} (HRESULT 0x{2:X8})" -f $exception.GetType().FullName, $exception.Message, $exception.HResult)); $exception = $exception.InnerException }'
        '  [Console]::Error.WriteLine(("[WORKER-ERROR-ID] {0}" -f $failure.FullyQualifiedErrorId))'
        '  [Console]::Error.WriteLine($failure.InvocationInfo.PositionMessage)'
        '  [Console]::Error.WriteLine($failure.ScriptStackTrace)'
        '  exit 1'
        '}'
    )
    try {
        Set-Content -LiteralPath $commandScriptPath -Value $scriptText -Encoding UTF8 -ErrorAction Stop
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $ShellPath
        $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $commandScriptPath + '"'
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        if (Get-Command Save-ReparoReceipt -ErrorAction SilentlyContinue) { [void](Save-ReparoReceipt -Name ('planned-' + $key) -Value $receipt) }
        $process = New-Object Diagnostics.Process
        $process.StartInfo = $psi
        if (-not $process.Start()) { throw 'Child process did not start.' }
        # Keep the native handle alive even if the process exits before the first poll.
        $handle = $process.Handle
        $receipt.pid = $process.Id; $receipt.created_utc = $process.StartTime.ToUniversalTime().ToString('o')
        $receipt.state = 'running'
        if (Get-Command Save-ReparoReceipt -ErrorAction SilentlyContinue) { [void](Save-ReparoReceipt -Name ('started-' + $key) -Value $receipt) }

        if ($Section -like 'Winget*' -and (Get-Command Write-ReparoActivity -CommandType Function -ErrorAction SilentlyContinue)) {
            Write-ReparoActivity 'Running' $Section ([IO.Path]::GetFileName($commandOutputPath))
        }
        $stdout = [ReparoRawCaptureV1448]::Start($process.StandardOutput.BaseStream, $commandOutputPath)
        $stderr = [ReparoRawCaptureV1448]::Start($process.StandardError.BaseStream, $errorPath)
        while (-not $process.WaitForExit(250)) {
            if ([DateTime]::UtcNow -ge $heartbeatAt) {
                try { if ($Section -eq 'WindowsUpdate') { Write-Info ("WindowsUpdate is still active (elapsed {0}). Windows Update can be quiet while it scans, downloads, or stages an install." -f $watch.Elapsed) } else { Write-Info ("{0} remains active; elapsed {1}. Waiting without killing its worker." -f $Section,$watch.Elapsed) } }
                catch { $receipt.capture_errors += $_.Exception.Message }
                $heartbeatAt = [DateTime]::UtcNow.AddSeconds(60)
            }
            if (-not $skipRequested -and (Read-ReparoSkipKey)) { $skipIntent = $true }
            if (-not $IgnoreTimeouts -and $TimeoutSeconds -gt 0 -and $watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                $skipIntent = $true
                if (-not $deadlineReported) {
                    $deadlineReported = $true
                    try { Write-Info 'Deadline reached; waiting for completion or a supported safe boundary. No installer is killed.' } catch { $receipt.capture_errors += $_.Exception.Message }
                }
            }
            if ($skipIntent -and -not (Test-Path -LiteralPath $skipRequestPath)) {
                try { Set-Content -LiteralPath $skipRequestPath -Value 'safe boundary requested' -ErrorAction Stop; $skipRequested = $true }
                catch { $receipt.capture_errors += $_.Exception.Message }
            }
        }
        $process.WaitForExit()
        $exitCode = $process.ExitCode
        $receipt.exit_code = $exitCode
        $receipt.state = 'terminal'
        $receipt.ended_utc = [DateTime]::UtcNow.ToString('o')
        # Preserve the actual exit BEFORE draining/rendering/publishing can fail.
        if (Get-Command Save-ReparoReceipt -ErrorAction SilentlyContinue) { [void](Save-ReparoReceipt -Name ('command-' + $key) -Value $receipt) }
        foreach ($capture in @(@{Value=$stdout; Path=$commandOutputPath; Label='STDOUT'}, @{Value=$stderr; Path=$errorPath; Label='STDERR'})) {
            $capture.Value.Completion.GetAwaiter().GetResult()
            if ($capture.Value.Error) { $receipt.capture_errors += $capture.Value.Error }
            $bytes = if (-not $capture.Value.Error) { [IO.File]::ReadAllBytes($capture.Path) } else { $capture.Value.Retained.ToArray() }
            $text = ConvertFrom-ReparoCapturedBytes -Bytes $bytes
            foreach ($line in ($text -split '\r?\n')) {
                if (-not [string]::IsNullOrWhiteSpace($line)) {
                    $display = if ($capture.Label -eq 'STDERR') { '[CHILD-STDERR] ' + $line } else { $line }
                    [void]$output.Add($display)
                }
            }
        }
    }
    catch {
        $receipt.launch_error = $_.Exception.Message
        $exception = $_.Exception
        while ($exception) {
            if ($exception -is [ComponentModel.Win32Exception]) { $receipt.launch_code = @{ kind='win32'; value=$exception.NativeErrorCode; hresult=$exception.HResult }; break }
            $exception = $exception.InnerException
        }

        [void]$output.Add('[LAUNCH/CAPTURE-ERROR] ' + $_.Exception.Message)
    }
    finally {
        $receipt.ended_utc = [DateTime]::UtcNow.ToString('o')
        if ($receipt.capture_errors.Count -or $receipt.launch_error) { $receipt.capture_health = 'degraded' }
        if (Get-Command Save-ReparoReceipt -ErrorAction SilentlyContinue) {
            $ledger = Get-ReparoOutcomeLedger
            if ($WslCleanupProbe -and $exitCode -eq 3) { $receipt.control_outcome = 'workload-preserved' }
            $ledger.commands[$key] = $receipt
            Add-ReparoOutcome -Id ('command-' + $key) -Backend $Section -Package $Section -Phase command -Outcome $(if ($receipt.control_outcome -eq 'workload-preserved') { 'coverage' } elseif ($null -eq $exitCode) { 'unknown' } elseif ($exitCode -eq 0) { 'command-success' } elseif ($exitCode -eq 130) { 'blocked' } else { 'failed' }) -Reason $(if ($receipt.control_outcome -eq 'workload-preserved') { 'WSL cleanup deferred to preserve new workload; probe exit 3 is expected.' } elseif ($null -eq $exitCode) { 'Native child exit unavailable; inspect launch/capture receipt.' } else { 'Child host exited ' + $exitCode + '; package effects recorded separately.' }) -ExitCode $exitCode -Evidence @([IO.Path]::GetFileName($commandOutputPath),[IO.Path]::GetFileName($errorPath))

            [void](Save-ReparoReceipt -Name ('command-' + $key) -Value $receipt)
            if ($receipt.capture_health -ne 'complete') {
                Add-ReparoOutcome -Id $key -Backend $Section -Package $Section -Phase capture -Outcome unknown -Reason (($receipt.capture_errors + @($receipt.launch_error)) -join '; ') -ExitCode $exitCode -CaptureHealth $receipt.capture_health -Evidence @($commandOutputPath,$errorPath)
            }
        }
        if ($process) { $process.Dispose() }
        Remove-Item -LiteralPath $skipRequestPath -Force -ErrorAction SilentlyContinue
    }
    foreach ($line in $output) {
        try { Write-Host $line; Write-ReparoLog ("[CMD-OUT] {0}: {1}" -f $Section, $line) }
        catch { $receipt.capture_health = 'degraded'; $receipt.capture_errors += $_.Exception.Message }
    }
    try { Write-ReparoLog ("[CMD-END] {0} exit={1} elapsed={2}" -f $Section, $exitCode, $watch.Elapsed) } catch { $receipt.capture_health = 'degraded'; $receipt.capture_errors += $_.Exception.Message }
    if (Get-Command Save-ReparoReceipt -ErrorAction SilentlyContinue) { [void](Save-ReparoReceipt -Name ('command-' + $key) -Value $receipt) }
    if ($receipt.capture_health -ne 'complete' -and (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue)) {
        Add-ReparoOutcome -Id ('capture-' + $key) -Backend $Section -Package $Section -Phase capture -Outcome unknown -Reason ($receipt.capture_errors -join '; ') -ExitCode $exitCode -CaptureHealth degraded -Evidence @([IO.Path]::GetFileName($commandOutputPath),[IO.Path]::GetFileName($errorPath))
    }
    return [pscustomobject]@{ TimedOut=$false; ExitCode=$exitCode; Output=$output.ToArray(); Elapsed=$watch.Elapsed; SkipRequested=$skipRequested; CaptureHealth=$receipt.capture_health; Receipt=$receipt }
}

function ConvertFrom-ReparoCapturedBytes {
    param([byte[]]$Bytes)
    if ($null -eq $Bytes -or $Bytes.Count -eq 0) { return '' }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 255 -and $Bytes[1] -eq 254) { return [Text.Encoding]::Unicode.GetString($Bytes,2,$Bytes.Length-2) }
    if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 254 -and $Bytes[1] -eq 255) { return [Text.Encoding]::BigEndianUnicode.GetString($Bytes,2,$Bytes.Length-2) }
    $pairs = [Math]::Floor([Math]::Min(1024,$Bytes.Length)/2)
    $oddZeros = 0
    for ($i=0; $i -lt $pairs; $i++) { if ($Bytes[$i*2+1] -eq 0) { $oddZeros++ } }
    if ($pairs -ge 2 -and $oddZeros -gt $pairs/2) { return [Text.Encoding]::Unicode.GetString($Bytes) }
    # WSL can concatenate UTF-16 ASCII fragments with UTF-8 native output. Only
    # normalize ASCII/NUL pairs in the display; the retained raw file is untouched.
    $text = [Text.Encoding]::UTF8.GetString($Bytes)
    return ($text -replace '(?<=[\x01-\x7F])\x00', '')
}

function Test-ReparoIgnorableCommandOutputLine {
    param(
        [Parameter(Mandatory)][string]$Section,
        [AllowNull()][string]$Line
    )

    $text = ([string]$Line)
    $text = $text -replace '\x1B\[[0-?]*[ -/]*[@-~]', ''
    $text = $text -replace '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', ''
    $text = $text.Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $true
    }

    if ($text -match '^[\|/\\\-]+$') {
        return $true
    }

    if ($Section -eq 'Apt') {
        if ($text -match '^\(Reading database') {
            return $true
        }
    }

    # PSWindowsUpdate sometimes writes raw Windows Update COM objects directly to
    # the host. They carry no operator-useful status and render as this noise.
    if ($Section -eq 'WindowsUpdate' -and $text -eq 'System.__ComObject') {
        return $true
    }

    return $false
}

function Sync-ReparoCommandOutputLog {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][ref]$LineCount,
        [Parameter(Mandatory)]$Output,
        [Parameter(Mandatory)][string]$Section
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    try {
        $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop)
    }
    catch {
        return
    }

    if ($lines.Count -le $LineCount.Value) {
        return
    }

    if ($LineCount.Value -le 0) {
        $newLines = $lines
    }
    else {
        $newLines = $lines[$LineCount.Value..($lines.Count - 1)]
    }

    foreach ($line in $newLines) {
        if (-not (Test-ReparoIgnorableCommandOutputLine -Section $Section -Line ([string]$line))) {
            [void]$Output.Add([string]$line)
            Write-Host ([string]$line)
            Write-ReparoLog ("[CMD-OUT] {0}: {1}" -f $Section, [string]$line)
        }
    }

    $LineCount.Value = $lines.Count
}

function New-ReparoWingetWorkerScript {
    param([string]$Id, [string]$Source, [string]$WorkerId, [string]$StatusPath,
          [string]$FallbackPath, [string]$WorkerRoot, [int]$ParentId = 0,
          [string]$ParentCreatedUtc, [int]$WaitSeconds = 3600, [string]$UserInstaller)
    $expectedSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $expectedSession = (Get-Process -Id $PID -ErrorAction Stop).SessionId
    $definitions = foreach ($name in @('ConvertTo-ReparoSafeFileName','ConvertTo-ReparoPowerShellLiteral',
        'Get-ReparoOutcomeLedger','Get-ReparoOutcomeId','Write-ReparoAtomicJson','Save-ReparoReceipt',
        'Add-ReparoOutcome','ConvertFrom-ReparoCapturedBytes','Invoke-ReparoTimedCommand')) {
        (Get-Command $name -CommandType Function -ErrorAction Stop).ScriptBlock.ToString().Insert(0, "function $name {") + "`n}"
    }
    $userFlags = if ($UserInstaller) { Get-ReparoUserInstallerFlags -Type $UserInstaller } else { '' }
    $command = '& winget upgrade --id ' + (ConvertTo-ReparoPowerShellLiteral $Id) + ' --exact --source ' + (ConvertTo-ReparoPowerShellLiteral $Source) + ' --include-unknown --accept-source-agreements --accept-package-agreements --disable-interactivity --silent' + $userFlags + $(if ($UserInstaller -cnotlike 'portable-zip:*' -and $UserInstaller -cnotlike 'interactive-*' -and (Get-Variable -Name Force -ValueOnly -ErrorAction SilentlyContinue)) { ' --force' }) + '; exit $LASTEXITCODE'
    $launcher = (Get-Command Start-ReparoProcessWithExplorerToken -CommandType Function).ScriptBlock.Ast
    $identityType = $launcher.Find({param($node) $node -is [Management.Automation.Language.StringConstantExpressionAst] -and $node.Value -like '*public static class ReparoExplorerTokenLauncherV1448*'}, $true).Value
    $settings = @{
        Id=$WorkerId; Status=$StatusPath; Fallback=$FallbackPath; Root=$WorkerRoot
        ParentId=$ParentId; ParentCreated=$ParentCreatedUtc; WaitSeconds=$WaitSeconds
        ExpectedSid=$expectedSid; ExpectedSession=$expectedSession; Command=$command
    } | ConvertTo-Json -Compress
    $template = @'
$ErrorActionPreference = 'Stop'
__DEFINITIONS__
$settings = __SETTINGS__ | ConvertFrom-Json
Add-Type -TypeDefinition __IDENTITY_TYPE__
$LogRoot = Split-Path -Parent $settings.Root
$script:ReparoLogBaseName = [IO.Path]::GetFileName($settings.Root)
$script:ReparoVersion = __VERSION__
$script:ReparoSourcePath = $null
function Read-ReparoSkipKey { return $false }
function Write-Info { param($Message) }
function Write-ReparoLog { param($Message) }
function Write-Host { param($Object) }
$status = [ordered]@{ schema='reparo-worker/1'; worker_id=$settings.Id; state='terminal'; ExitCode=$null; reason='Worker did not reach package execution; cause unknown'; capture_health='complete'; pid=$PID; created_utc=(Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o'); command=$settings.Command }
try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not [ReparoExplorerTokenLauncherV1448]::CurrentIdentityMatches($settings.ExpectedSid, $settings.ExpectedSession)) { throw 'Worker SID/session/integrity/elevation mismatch; no package operation started.' }
    $status['identity'] = @{ sid=$identity.User.Value; session=(Get-Process -Id $PID).SessionId; integrity='S-1-16-8192'; elevated=$false; verified=$true }
    $deadline = [DateTime]::UtcNow.AddSeconds($settings.WaitSeconds)
    if ($settings.ParentId -gt 0) {
        while ($true) {
            $parent = Get-Process -Id $settings.ParentId -ErrorAction SilentlyContinue
            if (-not $parent) { break }
            if (-not $settings.ParentCreated) { throw 'Parent creation identity unavailable; package operation not started.' }
            if ($parent.StartTime.ToUniversalTime().Ticks -ne ([datetime]$settings.ParentCreated).ToUniversalTime().Ticks) { break }
            if ([DateTime]::UtcNow -ge $deadline) { throw 'Parent wait deadline reached; package operation not started.' }
            Start-Sleep -Milliseconds 250
        }
    }
    [void][IO.Directory]::CreateDirectory($LogRoot)
    $shell = (Get-Process -Id $PID).Path
    $result = Invoke-ReparoTimedCommand -ShellPath $shell -Command $settings.Command -Section WingetWorker -IgnoreTimeouts
    $status.ExitCode = $result.ExitCode
    $status.capture_health = $result.CaptureHealth
    $status.reason = if ($result.Receipt.launch_error) {
        'Package command could not start: ' + $result.Receipt.launch_error
    } elseif ($null -eq $result.ExitCode) {
        'Package command exit unavailable; inspect command receipt.'
    } elseif ($result.ExitCode -eq 0 -and $result.Output -match 'restart the application to complete') {
        'Restart the application to complete the upgrade.'
    } elseif ($result.ExitCode -ne 0 -and $result.Output -match '0x80070020|being used by another process') {
        'The process cannot access the file because it is being used by another process.'
    } elseif ($result.ExitCode -ne 0 -and $result.Output -match '(?:remove|rename|move): Access is denied|Access is denied.*Microsoft\\WinGet\\Packages') {
        'WinGet package replacement: Access is denied.'
    } elseif ($result.ExitCode -ne 0 -and $result.Output -match 'installer hash does not match|0x8a150011') {
        'Installer SHA-256 mismatch (HRESULT 0x8A150011). WinGet rejected the download. Wait for a corrected package.'
    } else {
        'Package command exited ' + $result.ExitCode + '; package version delta unverified.'
    }
    $status['receipt'] = $result.Receipt
} catch { $status.reason = $_.Exception.Message }
finally {
    $status['ended_utc'] = [DateTime]::UtcNow.ToString('o')
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $settings.Status))
        [void](Write-ReparoAtomicJson -Path $settings.Status -Value $status)
    } catch {
        $status.capture_health = 'degraded'
        try {
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $settings.Fallback))
            [void](Write-ReparoAtomicJson -Path $settings.Fallback -Value $status)
        }
        catch { [Console]::Error.WriteLine('Worker terminal receipt unavailable: ' + $_.Exception.Message) }
    }
}
'@
    return $template.Replace('__IDENTITY_TYPE__', (ConvertTo-ReparoPowerShellLiteral $identityType)).Replace('__DEFINITIONS__', ($definitions -join "`n")).Replace('__SETTINGS__', (ConvertTo-ReparoPowerShellLiteral $settings)).Replace('__VERSION__', (ConvertTo-ReparoPowerShellLiteral $script:ReparoVersion))
}

function Start-ReparoWingetWorker {
    param([string]$Id, [string]$Source = 'winget', [int]$ParentId = 0, [int]$WaitSeconds = 3600, [string]$ExpectedVersion)
    if ($Id -eq 'Microsoft.PowerShell') {
        Add-ReparoOutcome -Backend winget -Package $Id -Phase worker -Outcome blocked -Reason 'PowerShell owner/channel/technology requires refreshed registration evidence; generic deferred upgrade not started. Preserve the active runtime and LTS channel.'
        $blocked = [InvalidOperationException]::new('PowerShell deferred upgrade blocked: owner/channel/technology is unverified; no automatic reinstall or migration.')
        $blocked.Data['ReparoWorkerOutcome'] = 'blocked'
        throw $blocked
    }
    if ([string]::IsNullOrWhiteSpace($Source)) { $Source = 'winget' }
    $userInstaller = $null
    if (Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue) {
        $guard = $null
        $userInstaller = Get-ReparoUserInstaller -Id $Id -Source $Source -Check ([ref]$guard) -ExpectedVersion $ExpectedVersion
        if (-not $userInstaller) {
            $blocked = [InvalidOperationException]::new("No verified prompt-free user installer. $guard".Trim())
            $blocked.Data['ReparoWorkerOutcome'] = 'prompt-free'
            throw $blocked
        }
    }
    $workerId = Get-ReparoOutcomeId "winget|$Id|current-context|worker"
    $ledger = Get-ReparoOutcomeLedger
    if ($ledger.workers.ContainsKey($workerId)) { throw 'This package already has a worker receipt in the run; reconcile it instead of launching again.' }
    $root = Join-Path $LogRoot ($ledger.run_id + '_worker-' + $workerId)
    # The launch script stays in the protected log root. The standard-user worker
    # creates its own command files, raw streams and terminal receipt.
    $instance = [guid]::NewGuid().ToString('N')
    $workerDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('Reparo\Workers\' + $instance)
    $workPrefix = Join-Path $workerDirectory 'child'
    $fallbackRoot = Join-Path ([IO.Path]::GetTempPath()) ('Reparo-worker-' + $instance)
    $statusPath = Join-Path $workerDirectory 'status.json'
    $fallbackPath = Join-Path $fallbackRoot 'status.json'
    $created = if ($ParentId) { (Get-Process -Id $ParentId -ErrorAction Stop).StartTime.ToUniversalTime().ToString('o') } else { '' }
    Add-ReparoOutcome -Id $workerId -Backend winget -Package $Id -Phase worker -Outcome pending -Reason 'Await terminal worker receipt; cause unknown.' -Evidence @($statusPath)
    $worker = @{ id=$workerId; package=$Id; status_path=$statusPath; fallback_path=$fallbackPath; pid=$null; created_utc=$null; expected_sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value; expected_session=(Get-Process -Id $PID).SessionId }
    $ledger.workers[$workerId] = $worker
    [void](Save-ReparoReceipt -Name ('worker-' + $workerId) -Value $worker)
    try {
        $shell = Resolve-ReparoCommand -Name powershell
        if (-not $shell) { throw 'Windows PowerShell unavailable; worker not started.' }
        $text = New-ReparoWingetWorkerScript -Id $Id -Source $Source -WorkerId $workerId -StatusPath $statusPath -FallbackPath $fallbackPath -WorkerRoot $workPrefix -ParentId $ParentId -ParentCreatedUtc $created -WaitSeconds $WaitSeconds -UserInstaller $userInstaller
        $scriptPath = $root + '.ps1'
        Set-Content -LiteralPath $scriptPath -Value $text -Encoding UTF8 -ErrorAction Stop
        $launched = Start-ReparoProcessWithExplorerToken -ApplicationPath $shell.Source -Arguments ('-NoProfile -ExecutionPolicy Bypass -File "' + $scriptPath + '"')
        $worker.pid = $launched.Id; $worker.created_utc = $launched.CreatedUtc
        [void](Save-ReparoReceipt -Name ('worker-' + $workerId) -Value $worker)
    }
    catch {
        $ledger.workers.Remove($workerId)
        Add-ReparoOutcome -Id $workerId -Backend winget -Package $Id -Phase worker -Outcome blocked -Reason ('Worker launch blocked; cause unknown: ' + $_.Exception.Message)
        throw
    }
    return [pscustomobject]@{ StatusPath=$statusPath; FallbackPath=$fallbackPath; Worker=$worker }
}

function Invoke-ReparoNonElevatedWingetUpdate {
    param([Parameter(Mandatory)][string]$Id, [string]$Source='winget',
          [ValidateSet('upgrade','install')][string]$Action='upgrade', [string]$InstallerOverride, [int]$TimeoutSeconds=0, [string]$ExpectedVersion)
    if ($Action -ne 'upgrade' -or $InstallerOverride) { throw 'Automatic reinstall/installer override is unavailable in the reliability worker; review package ownership first.' }
    try { $worker = Start-ReparoWingetWorker -Id $Id -Source $Source -ExpectedVersion $ExpectedVersion }
    catch {
        if ($_.Exception.Data['ReparoWorkerOutcome'] -ne 'prompt-free') { throw }
        return [pscustomobject]@{ ExitCode=$null; Output=@($_.Exception.Message); Elapsed=[TimeSpan]::Zero; SkippedBeforeLaunch=$true }
    }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-Path -LiteralPath $worker.StatusPath) -and -not (Test-Path -LiteralPath $worker.FallbackPath)) {
        $process = Get-Process -Id $worker.Worker.pid -ErrorAction SilentlyContinue
        if (-not $process -or ($worker.Worker.created_utc -and $process.StartTime.ToUniversalTime().Ticks -ne ([datetime]$worker.Worker.created_utc).ToUniversalTime().Ticks)) {
            # Receipt publication can race the first two reads and the process exit.
            if ((Test-Path -LiteralPath $worker.StatusPath) -or (Test-Path -LiteralPath $worker.FallbackPath)) { break }
            return [pscustomobject]@{ ExitCode=$null; Output=@('Worker ended without a terminal receipt.'); Elapsed=$watch.Elapsed }
        }
        if ($TimeoutSeconds -gt 0 -and -not $IgnoreTimeouts -and $watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            return [pscustomobject]@{ ExitCode=$null; Output=@('Worker remains unresolved after wait deadline; do not duplicate it.'); Elapsed=$watch.Elapsed }
        }
        Start-Sleep -Milliseconds 250
    }
    $path = if (Test-Path -LiteralPath $worker.StatusPath) { $worker.StatusPath } else { $worker.FallbackPath }
    try { $status = Read-ReparoWorkerStatus -Worker ([pscustomobject]$worker.Worker) -Path $path }
    catch { return [pscustomobject]@{ ExitCode=$null; Output=@('Terminal worker receipt unverified: ' + $_.Exception.Message); Elapsed=$watch.Elapsed } }
    return [pscustomobject]@{ ExitCode=$status.ExitCode; Output=@($status.reason); Elapsed=$watch.Elapsed }
}

function Invoke-ReparoDeferredWingetUpdate {
    param([Parameter(Mandatory)][string]$Id, [string]$Source='winget', [Parameter(Mandatory)][int]$WaitForProcessId, [int]$TimeoutSeconds=0)
    $wait = if ($TimeoutSeconds -gt 0) { $TimeoutSeconds } else { 3600 }
    return Start-ReparoWingetWorker -Id $Id -Source $Source -ParentId $WaitForProcessId -WaitSeconds $wait
}

function Get-ReparoShortcutSnapshot($Row) {
    # Only track previously absent, exact publisher shortcuts.
    $known=@{
        'Discord.Discord'=@('Discord','Discord.exe')
        'Spotify.Spotify'=@('Spotify','Spotify.exe')
        'Microsoft.Edge'=@('Microsoft Edge','msedge.exe')
        'Microsoft.VisualStudioCode'=@('Visual Studio Code','Code.exe')
        'Google.Chrome'=@('Google Chrome','chrome.exe')
        'Mozilla.Firefox'=@('Firefox','firefox.exe')
        'EpicGames.EpicGamesLauncher'=@('Epic Games Launcher','EpicGamesLauncher.exe')
        'Zoom.Zoom'=@('Zoom Workplace','Zoom.exe')
        'VideoLAN.VLC'=@('VLC media player','vlc.exe')
    }
    if (!$known.ContainsKey($Row.Id)) { return }
    foreach ($folder in 'DesktopDirectory','CommonDesktopDirectory') {
        try {
            $dir=[Environment]::GetFolderPath($folder)
            if (!$dir -or ![IO.Directory]::Exists($dir)) { continue }
            $path=Join-Path $dir ($known[$Row.Id][0]+'.lnk')
            if (!(Test-Path -LiteralPath $path -ErrorAction Stop)) {
                [pscustomobject]@{Path=$path;Exe=$known[$Row.Id][1];Start=[datetime]::UtcNow.AddSeconds(-1);Id=$Row.Id}
            }
        } catch {}
    }
}

function Save-ReparoNewShortcut($Candidate) {
    try {
        if (!$Candidate -or ![IO.File]::Exists($Candidate.Path)) { return }
        $file=Get-Item -Force -LiteralPath $Candidate.Path -ErrorAction Stop
        if ($file.CreationTimeUtc -lt $Candidate.Start -or $file.Length -gt 128KB -or
            ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Extension -ne '.lnk') { return }
        $shell=New-Object -ComObject WScript.Shell
        $link=$shell.CreateShortcut($file.FullName)
        $target=$link.TargetPath
        if (!$target -or $target -notmatch '^[a-zA-Z]:\\' -or ![IO.File]::Exists($target)) { return }
        $local=[Environment]::GetFolderPath('LocalApplicationData')
        if ($Candidate.Id -eq 'Discord.Discord' -and $target -eq (Join-Path $local 'Discord\Update.exe')) {
            if ($link.Arguments -notmatch '^(?:--processStart|-processStart)\s+"?Discord\.exe"?\s*$') { return }
        } else {
            if ([IO.Path]::GetFileName($target) -ne $Candidate.Exe -or $link.Arguments) { return }
            if (!(@($local,$env:ProgramFiles,[Environment]::GetFolderPath('ProgramFilesX86')) | Where-Object { $_ -and $target.StartsWith(($_+'\'),[StringComparison]::OrdinalIgnoreCase) })) { return }
        }
        $dir=Join-Path $local 'Reparo\Shortcut backups'
        [void][IO.Directory]::CreateDirectory($dir)
        if ((Get-Item -LiteralPath $dir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
        $name=[guid]::NewGuid().ToString('N')+'-'+$file.Name
        [IO.File]::Move($file.FullName,(Join-Path $dir $name))
        Write-ReparoLog "[SHORTCUT] $($Candidate.Id) created a new desktop shortcut. Backed up as $name"
    } catch { Write-ReparoLog "[SHORTCUT] Could not isolate a new shortcut for $($Candidate.Id). Review the desktop." }
}

function Get-ReparoInstallerCode($OutputLines) {
    $match=[regex]::Match(($OutputLines -join [Environment]::NewLine),'(?i)\binstaller (?:failed with (?:an? )?(?:exit |error )?code|returned(?: exit code)?)\s*[:=]?\s*(?<number>-?\d{1,10})\b')
    if ($match.Success) { return [long]$match.Groups['number'].Value }
}

function Get-ReparoWingetVersionEvidence {
    param($Row, [switch]$UserScope)
    $id = [string]$Row.Id
    $source = [string]$Row.Source
    if ($id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]{0,159}\z' -or $source -notin 'winget','msstore') { return }
    if ($id -eq 'Discord.Discord' -and $source -eq 'winget') {
        $registered=[Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall\Discord','DisplayVersion','')
        if ($registered -match '^\d+(\.\d+){2,3}$') { return [string]$registered }
    }
    if ($id -eq 'Microsoft.Teams' -and $source -eq 'winget') {
        $teams = @(Get-AppxPackage -Name MSTeams -ErrorAction Stop |
            Where-Object { $_.PackageFamilyName -eq 'MSTeams_8wekyb3d8bbwe' -and $_.Status -eq 'Ok' })
        if ($teams.Count -eq 1) { return [string]$teams[0].Version }
        return
    }
    if ($UserScope -and $source -eq 'winget' -and (Test-ReparoPortableOwner $id $Row.Version)) {
        return [string]$Row.Version
    }
    $argsText = "list --id $id --exact --source $source"
    if ($UserScope) { $argsText += ' --scope user' }
    $text = Invoke-ReparoPackageProbe $argsText
    if (!$text) { return }
    $rows = @(ConvertFrom-ReparoWingetListTable -Output ($text -split '\r?\n') |
        Where-Object { $_.Id -ieq $id -and (!$_.Source -or $_.Source -ieq $source) })
    if ($rows.Count -eq 1) { return $rows[0].Version }
}

function Complete-ReparoWingetPackage {
    param($Row,[switch]$UserScope,[switch]$Activation,$InstallerCode=$null)
    $record = @{Software=$Row.Software; CurrentVersion=$Row.CurrentVersion; Version=$Row.Version; Method=$Row.Method; PackageId=$Row.Id}
    $installed = $null
    $tracking=Get-Variable -Name ReparoPackageChecks -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    # A detached updater may return before the profile registration changes.
    # Read existing registration only. A failed hash or timed-out command never gets here.
    $delays=if ($Row.Id -eq 'Discord.Discord') { @(0,1,2,3,5,8,10,10,10,10) }
        elseif ($Row.Id -in 'Logitech.OptionsPlus','Microsoft.Teams','Spotify.Spotify','Microsoft.Edge') { @(0,1,3,6,12) }
        else { @(0,1,2) }
    $pass=0
    foreach ($delay in $delays) {
        if ($delay) { Start-Sleep -Seconds $delay }
        $pass++
        try { $installed = Get-ReparoWingetVersionEvidence -Row $Row -UserScope:$UserScope }
        catch { $installed = $null }
        if ($null -ne $tracking) {
            $tracking[$Row.Id]=@{observed=$installed;checks=$pass;installer=$InstallerCode;user=[bool]$UserScope}
        }
        if ($installed -and $installed -cnotin @('-','Unknown') -and $installed -cnotmatch '\s|…|\.\.\.' -and
            $installed -ceq $Row.Version -and $installed -cne $Row.CurrentVersion) {
            Write-ReparoLog ("[UPDATED] {0}: verified {1} -> {2}" -f $Row.Id,$Row.CurrentVersion,$installed)
            $why='Installed version verified'
            if ($null -ne $InstallerCode) { $why+=" after installer exit $InstallerCode" }
            if ($pass -gt 1) { $why+=" (verification attempt $pass)" }
            if ($UserScope) { $why+=' in the user session' }
            Add-ReparoOutcome -Backend $Row.Method -Package $Row.Software -Identity $Row.Id -Outcome changed -Reason $why -OldVersion $Row.CurrentVersion -NewVersion $installed -Effect version-change -ExitCode $InstallerCode
            Add-ReparoSummaryRecord @record -Bucket Updated -Reason $why -OutcomeAlreadyRecorded
            return
        }
    }
    if ($null -ne $InstallerCode) {
        $reason="Installer exited $InstallerCode. Expected $($Row.Version), observed $(if ($installed) {$installed} else {'unknown'}) after $pass checks."
        Add-ReparoOutcome -Backend $Row.Method -Package $Row.Software -Identity $Row.Id -Outcome failed -Reason $reason -OldVersion $Row.CurrentVersion -ExitCode $InstallerCode
        Add-ReparoSummaryRecord @record -Bucket Failed -Reason $reason -OutcomeAlreadyRecorded
        return
    }
    if ($Activation) {
        (Get-ReparoOutcomeLedger).consequences.app_activation = 'pending'
        $reason = 'Application restart required. Fully quit and reopen the app, then check again.'
    } else {
        $observed=if ($installed) {$installed} else {'unknown'}
        $reason = "Installed version unverified. Expected $($Row.Version), observed $observed after $pass checks."
        if ($installed -and $installed -ne $Row.CurrentVersion) {
            $reason="Partial update. Expected $($Row.Version), observed $observed. Check the publisher package before retrying."
        }
    }
    Write-ReparoLog ("[VERIFY] {0} expected {1}, observed {2}. {3}" -f $Row.Id,$Row.Version,$installed,$reason)
    Add-ReparoSummaryRecord @record -Bucket Pending -Reason $reason
}

function Invoke-ReparoWingetPackageQueue {
    param(
        [Parameter(Mandatory)][ValidateSet('Winget', 'Winget(msstore)')][string]$Section,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$PendingUpdates,
        [string[]]$ExcludedIds = @(),
        [int]$TimeoutSeconds = 0
    )

    $queueOutput = New-Object System.Collections.Generic.List[string]
    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
    foreach ($update in @($PendingUpdates) | Where-Object { $null -ne $_ -and -not [string]::IsNullOrWhiteSpace([string]$_.Id) }) {
        $packageCommand = New-ReparoWingetUpgradeQueueCommand -Section $Section -ExcludedIds $ExcludedIds -PendingUpdates @($update)
        $packageSection = "{0}:{1}" -f $Section, $update.Id
        $desktopRun = Get-Variable -Name ReparoDesktopPreview -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        # Route an owned portable directly to the standard worker. Do not
        # first ask an elevated WinGet to replace files in the user's profile.
        if ($desktopRun -and !$Preview -and $Section -eq 'Winget' -and !$script:ReparoUserRun -and
            $update.Id -notin $ExcludedIds -and $update.Id -notin @('Microsoft.PowerShell','SST.OpenCodeDesktop') -and
            (Test-ReparoPortableOwner $update.Id $update.CurrentVersion) -and
            !(Get-ReparoProtectedPackageExclusion -Id $update.Id -Software $update.Software)) {
            [void]$queueOutput.Add("REPARO-WINGET-SKIP non-elevated $($update.Id)")
            Write-ReparoLog "[USER] $($update.Id) requires the signed-in portable worker."
            continue
        }
        $shortcuts=@()
        try {
        if ($Force -and -not $Preview -and $update.Id -notin $ExcludedIds -and $update.Id -notin @('Microsoft.PowerShell','SST.OpenCodeDesktop') -and
            -not (Get-ReparoProtectedPackageExclusion -Id $update.Id -Software $update.Software)) {
            Close-ReparoDesktopPackage -PackageId $update.Id -Software $update.Software
        }
        if ($desktopRun -and !$Preview -and (Get-Command Get-ReparoShortcutSnapshot -CommandType Function -ErrorAction SilentlyContinue)) {
            $shortcuts=@(Get-ReparoShortcutSnapshot $update)
        }
        $packageResult = Invoke-ReparoTimedCommand -ShellPath (Resolve-ReparoShell) -Command $packageCommand -Section $packageSection -TimeoutSeconds $TimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
        foreach ($line in @($packageResult.Output)) { [void]$queueOutput.Add([string]$line) }
        $success = @($packageResult.Output | Where-Object { $_ -match '^REPARO-WINGET-UPDATED\s+' })
        if ($success.Count -and !$packageResult.TimedOut -and $packageResult.ExitCode -eq 0) {
            if ($desktopRun) {
                $activate = [bool]($packageResult.Output -match 'restart the application to complete|0x80073D02|staged.*not.*registered')
                Complete-ReparoWingetPackage -Row $update -UserScope:([bool]$script:ReparoUserRun) -Activation:$activate
            } else { Add-ReparoSectionUpdates -Section $Section -PendingUpdates @($update) }
        }


        if ($packageResult.TimedOut) {
            [void]$queueOutput.Add("REPARO-WINGET-FAILED timeout $($update.Id)")
        }
        elseif ($packageResult.ExitCode -ne 0 -and
            ($packageResult.Output -match '(?i)installer hash does not match|package hash verification failed|0x8a150011\b')) {
            [void]$queueOutput.Add("REPARO-WINGET-FAILED hash $($update.Id)")
        }
        elseif ($packageResult.ExitCode -ne 0) {
            $nativeCode=$null
            if ($desktopRun -and (Get-Command Get-ReparoInstallerCode -CommandType Function -ErrorAction SilentlyContinue)) {
                $nativeCode=Get-ReparoInstallerCode $packageResult.Output
            }
            if ($null -ne $nativeCode -and $nativeCode -ne 0) {
                Write-ReparoLog "[VERIFY] $($update.Id) installer exited $nativeCode. Checking installed state without reinstalling."
                Complete-ReparoWingetPackage -Row $update -UserScope:([bool]$script:ReparoUserRun) -InstallerCode $nativeCode
                [void]$queueOutput.Add("REPARO-WINGET-RECONCILED $($update.Id)")
            } else {
                [void]$queueOutput.Add("REPARO-WINGET-FAILED exit-code $($update.Id) $($packageResult.ExitCode)")
            }
        }
        } catch {
            [void]$queueOutput.Add("REPARO-WINGET-FAILED launch $($update.Id)")
            Add-ReparoSummaryRecord -Bucket Failed -Software $update.Software -CurrentVersion $update.CurrentVersion -Version $update.Version -Method $update.Method -PackageId $update.Id -Reason ('launch failed; cause unknown: ' + $_.Exception.Message)
        } finally {
            foreach ($candidate in $shortcuts) { Save-ReparoNewShortcut $candidate }
        }
    }
    $stopwatch.Stop()

    [pscustomobject]@{
        TimedOut = $false
        ExitCode = 0
        Output   = $queueOutput.ToArray()
        Elapsed  = $stopwatch.Elapsed
    }
}

# Steam desktop game updates use the signed-in Steam client, never SteamCMD.
# Steam controls downloads; completed updates require fresh manifest evidence.
function Read-ReparoStableText {
    param([Parameter(Mandatory)][string]$Path, [ValidateRange(1,5)][int]$Attempts=3)
    $failures = [System.Collections.Generic.List[string]]::new()
    for ($attempt=1; $attempt -le $Attempts; $attempt++) {
        try {
            $before = Get-Item -LiteralPath $Path -ErrorAction Stop
            $length=$before.Length; $stamp=$before.LastWriteTimeUtc
            $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            try {
                if ($stream.Length -gt 4MB) { throw 'Manifest exceeds bounded read size.' }
                $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8, $true)
                try { $text=$reader.ReadToEnd() } finally { $reader.Dispose() }
            } finally { $stream.Dispose() }
            $after=Get-Item -LiteralPath $Path -ErrorAction Stop
            if ($length -ne $after.Length -or $stamp -ne $after.LastWriteTimeUtc) { throw 'Manifest changed during read.' }
            if ($text -notmatch '"AppState"\s*\{' -or $text -notmatch '"StateFlags"\s+"\d+"' -or $text.TrimEnd() -notmatch '\}$') { throw 'Manifest snapshot incomplete or invalid.' }
            return $text
        }
        catch { [void]$failures.Add($_.Exception.Message); if ($attempt -lt $Attempts) { Start-Sleep -Milliseconds 40 } }
    }
    throw ('Manifest remains unverified after bounded non-mutating reads; cause unknown: ' + ($failures -join '; '))
}

function Get-ReparoToolCapability {
    param([string]$Name)
    try {
        $resolved = Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1
        return [pscustomobject]@{ State='resolved'; Path=$resolved.Source; Reason='Executable resolved; backend capability and owner still require validation.' }
    }
    catch [Management.Automation.CommandNotFoundException] { return [pscustomobject]@{State='absent';Path=$null;Reason='Optional executable absent in this context.'} }
    catch { return [pscustomobject]@{State='unverified';Path=$null;Reason=$_.Exception.Message} }
}

function Get-ReparoConsumerDecision {
    param([Parameter(Mandatory)][string]$PackagePath, [AllowEmptyCollection()][object[]]$Processes, [bool]$VisibilityComplete=$true)
    if (-not $VisibilityComplete -or [string]::IsNullOrWhiteSpace($PackagePath)) { return 'blocked: active-consumer visibility or owning package path is unverified' }
    foreach ($process in $Processes) {
        $command = [string]$process.CommandLine
        $executable = [string]$process.ExecutablePath
        if ($command.IndexOf($PackagePath,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $executable.IndexOf($PackagePath,[StringComparison]::OrdinalIgnoreCase) -ge 0) {
            return 'blocked: active consumer uses the owning package tree; leave its process/service running'
        }
    }
    return 'ready'
}

function Write-ReparoCapabilityPlan {
    param([string[]]$Sections)
    $elevated = Test-ReparoCurrentProcessElevated
    $session = (Get-Process -Id $PID).SessionId
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $ledger = Get-ReparoOutcomeLedger
    $ledger['identity'] = @{ sid=$sid; session=$session; elevated=$elevated }
    $ledger.coverage = @(@('WindowsUpdate','WindowsFeatureUpdate','PowerShell7','Winget','Winget(msstore)','Scoop','Choco','Pip','Pipx','Npm','Opencode','Pnpm','Yarn','DotNet','Rust','CargoBins','Conda','Gem','Composer','Wsl','WslApt','Steam') | ForEach-Object {
        @{ backend=$_; state=$(if (Test-ReparoSectionSelected $_) { 'selected' } else { 'excluded' }) }
    })

    $machine = @($Sections | Where-Object { $_ -in @('WindowsUpdate','PowerShell7') })
    Write-Info ('Readiness: context SID={0}; session={1}; elevated={2}. Selected machine lanes={3}. User-owned work requires the same verified owner/session; no cross-session broker.' -f $sid,$session,$elevated,($machine -join ','))
    if ($machine.Count -and -not $elevated) {
        Write-Info 'Selected machine lanes require elevation. They will be blocked in this invocation; use one separately chosen elevated invocation. Reparo will not automate consent.'
    }
}

function Read-ReparoSteamManifestState {
    param([Parameter(Mandatory)][string]$Path)
    $data = Read-ReparoStableText -Path $Path
    $values = @{}
    foreach ($key in @('name','StateFlags','buildid','LastUpdated','AutoUpdateBehavior','installdir','BytesDownloaded','BytesToDownload')) {
        $match = [regex]::Match($data, '(?m)^\s*"' + $key + '"\s+"(?<Value>[^"]*)"')
        $values[$key] = if ($match.Success) { $match.Groups['Value'].Value } else { '' }
    }
    $flags = [int64]0; $updated = [int64]0; $downloaded = [int64]0; $downloadSize = [int64]0
    [void][int64]::TryParse($values.StateFlags, [ref]$flags)
    [void][int64]::TryParse($values.LastUpdated, [ref]$updated)
    [void][int64]::TryParse($values.BytesDownloaded, [ref]$downloaded)
    [void][int64]::TryParse($values.BytesToDownload, [ref]$downloadSize)
    [pscustomobject]@{ Name=$values.name; StateFlags=$flags; UpdateFlagged=(($flags -band 2) -ne 0); FullyInstalled=(($flags -band 4) -ne 0); BuildId=$values.buildid; LastUpdated=$updated; AutoUpdateBehavior=$values.AutoUpdateBehavior; InstallDir=$values.installdir; BytesDownloaded=$downloaded; BytesToDownload=$downloadSize }
}

function Test-ReparoSteamInputDesktop {
    if (-not ('ReparoSteamInputDesktop' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class ReparoSteamInputDesktop {
    [DllImport("user32.dll", SetLastError=true)] static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool GetUserObjectInformation(IntPtr handle, int index, StringBuilder text, int length, out int needed);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr handle);
    public static bool IsDefault() {
        IntPtr handle=OpenInputDesktop(0, false, 1);
        if (handle==IntPtr.Zero) return false;
        try { var name=new StringBuilder(256); int needed; return GetUserObjectInformation(handle, 2, name, 512, out needed) && name.ToString()=="Default"; }
        finally { CloseDesktop(handle); }
    }
}
'@
    }
    return [ReparoSteamInputDesktop]::IsDefault()
}

function Get-ReparoSteamDesktopContext {
    $sessions = @(Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object SessionId -GT 0 | Select-Object -ExpandProperty SessionId -Unique)
    if ($sessions.Count -ne 1) {
        return [pscustomobject]@{ Available=$false; Reason=$(if ($sessions.Count) { 'multiple desktop sessions; ambiguous owner' } else { 'no desktop user session' }); SessionId=-1; Sid='' }
    }
    try {
        $explorer = Get-CimInstance Win32_Process -Filter ("Name='explorer.exe' AND SessionId=" + [int]$sessions[0]) -ErrorAction Stop | Select-Object -First 1
        $owner = Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid -ErrorAction Stop
        if ($owner.ReturnValue -ne 0 -or $owner.Sid -notmatch '^S-1-5-') { throw 'Desktop owner SID unavailable.' }
        return [pscustomobject]@{ Available=$true; Reason=''; SessionId=[int]$sessions[0]; Sid=[string]$owner.Sid }
    } catch { return [pscustomobject]@{ Available=$false; Reason='desktop owner could not be verified'; SessionId=-1; Sid='' } }
}

function Test-ReparoSteamAppRunning {
    param([Parameter(Mandatory)]$Game)
    if (-not $Game.InstallDirectory) { return $false }
    $prefix = $Game.InstallDirectory.TrimEnd('\') + '\'
    return @((Get-CimInstance Win32_Process -ErrorAction Stop) | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
}

function Initialize-ReparoSteamAutomation {
    if ('ReparoSteamNative.Client' -as [type]) { return }
    # Use native UIA8: the Windows PowerShell managed UIA4 tree omits modern Steam controls.
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

// Stable native UI Automation ABI from Microsoft's UIAutomationClient.h.
// The reserved methods preserve vtable positions; they are never invoked.
namespace ReparoSteamNative {
    [ComImport,Guid("352ffba8-0973-437c-a61f-f64cafd81df9"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ICondition { }
    [ComImport,Guid("b32a92b5-bc25-4078-9c08-d7ee95c48e03"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ICache { void AddProperty(int id); }
    [ComImport,Guid("14314595-b4bc-4055-95f2-58f2e42c9855"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IElements { int Length { get; } IElement GetElement(int index); }
    [ComImport,Guid("fb377fbe-8ea6-46d5-9c73-6499642d3059"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IInvoke { void Invoke(); }
    [ComImport,Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IElement {
        void ReservedSetFocus(); void ReservedRuntimeId(); void ReservedFindFirst(); void ReservedFindAll(); void ReservedFindFirstBuildCache();
        IElements FindAllBuildCache(int scope,ICondition condition,ICache cache);
        void ReservedBuildUpdatedCache();
        [return:MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValue(int id);
        void ReservedCurrentPropertyEx();
        [return:MarshalAs(UnmanagedType.Struct)] object GetCachedPropertyValue(int id);
        void ReservedCachedPropertyEx(); void ReservedCurrentPatternAs(); void ReservedCachedPatternAs();
        [return:MarshalAs(UnmanagedType.IUnknown)] object GetCurrentPattern(int id);
    }
    [ComImport,Guid("30cbe57d-d9d0-452a-ab13-7ac5ac4825ee"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAutomation {
        void ReservedCompareElements(); void ReservedCompareRuntimeIds(); void ReservedRootElement();
        IElement ElementFromHandle(IntPtr window);
        void ReservedElementFromPoint(); void ReservedFocusedElement(); void ReservedRootBuildCache(); void ReservedHandleBuildCache();
        void ReservedPointBuildCache(); void ReservedFocusedBuildCache(); void ReservedCreateTreeWalker();
        void ReservedControlWalker(); void ReservedContentWalker(); void ReservedRawWalker();
        void ReservedRawCondition(); void ReservedControlCondition(); void ReservedContentCondition();
        ICache CreateCacheRequest();
        void ReservedTrueCondition(); void ReservedFalseCondition();
        ICondition CreatePropertyCondition(int id,[MarshalAs(UnmanagedType.Struct)] object value);
    }
    public sealed class WindowInfo { public long Handle; public int ProcessId; }
    public sealed class Node {
        internal IElement Element;
        internal Client Owner;
        public string Name;
        public bool Enabled;
        public bool Offscreen;
        public int Kind;
        public string Rectangle;
        internal Node(Client owner,IElement element,bool cached) {
            Owner=owner; Element=element;
            Func<int,object> read=id=>cached?element.GetCachedPropertyValue(id):element.GetCurrentPropertyValue(id);
            Name=Convert.ToString(read(30005),CultureInfo.InvariantCulture);
            Enabled=Convert.ToBoolean(read(30010),CultureInfo.InvariantCulture);
            Offscreen=Convert.ToBoolean(read(30022),CultureInfo.InvariantCulture);
            Kind=Convert.ToInt32(read(30003),CultureInfo.InvariantCulture);
            var rect=read(30001) as double[];
            Rectangle=rect==null||rect.Length!=4||rect[2]<=0||rect[3]<=0?"Empty":String.Join(",",Array.ConvertAll(rect,x=>x.ToString("R",CultureInfo.InvariantCulture)));
        }
        public Node[] FindNamed(string name) { return Owner.Find(Element,30005,name); }
        public void Invoke() { ((IInvoke)Element.GetCurrentPattern(10000)).Invoke(); }
    }
    public sealed class Client {
        IAutomation automation;
        ICache cache;
        public Client() {
            automation=(IAutomation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("e22ad333-b25f-460c-83d0-0581107395c9")));
            cache=automation.CreateCacheRequest();
            foreach(int id in new[]{30005,30010,30022,30003,30001})cache.AddProperty(id);
        }
        public Node Window(long handle) { return new Node(this,automation.ElementFromHandle(new IntPtr(handle)),false); }
        public Node[] Buttons(Node window) { return Find(window.Element,30003,50000); }
        internal Node[] Find(IElement element,int property,object value) {
            var collection=element.FindAllBuildCache(4,automation.CreatePropertyCondition(property,value),cache);
            var nodes=new List<Node>();
            for(int i=0;i<collection.Length;i++) {
                try { nodes.Add(new Node(this,collection.GetElement(i),true)); }
                catch(COMException) { }
            }
            return nodes.ToArray();
        }
        delegate bool EnumProc(IntPtr window,IntPtr data);
        [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc callback,IntPtr data);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr window,StringBuilder title,int count);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window,out uint pid);
        public static WindowInfo[] SteamWindows() {
            var windows=new List<WindowInfo>();
            EnumProc callback=(window,data)=>{
                if(IsWindowVisible(window)) {
                    var title=new StringBuilder(256); GetWindowText(window,title,title.Capacity);
                    if(title.ToString()=="Steam") { uint pid;GetWindowThreadProcessId(window,out pid);windows.Add(new WindowInfo{Handle=window.ToInt64(),ProcessId=(int)pid}); }
                }
                return true;
            };
            EnumWindows(callback,IntPtr.Zero); GC.KeepAlive(callback);
            return windows.ToArray();
        }
    }
}
'@
}

function Get-ReparoSteamAutomationSnapshot {
    param([Parameter(Mandatory)][string]$SteamPath, [Parameter(Mandatory)][int]$SessionId)
    Initialize-ReparoSteamAutomation
    $client = [ReparoSteamNative.Client]::new()
    $trusted = @()
    $steamRoot = (Split-Path -Parent $SteamPath).TrimEnd('\') + '\'
    foreach ($window in [ReparoSteamNative.Client]::SteamWindows()) {
        try {
            $process = Get-Process -Id $window.ProcessId -ErrorAction Stop
            if ($process.SessionId -ne $SessionId -or $process.Name -notin @('steam','steamwebhelper')) { continue }
            if (-not $process.Path.StartsWith($steamRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $trusted += $window
        } catch { continue }
    }
    if ($trusted.Count -ne 1) { return $null }
    $root = $client.Window($trusted[0].Handle)
    $rows = @(foreach ($button in $client.Buttons($root)) {
        [pscustomobject]@{ Name=$button.Name; Enabled=$button.Enabled; Offscreen=$button.Offscreen; Rectangle=$button.Rectangle; Element=$button }
    })
    return [pscustomobject]@{ Window=$root; Rows=$rows }
}

function Find-ReparoSteamQueueRow {
    param([Parameter(Mandatory)]$Snapshot, [Parameter(Mandatory)][string]$Name)
    $pattern = '^' + [regex]::Escape($Name) + '\s+[0-9]+(?:[.,][0-9]+)?\s*(?:B|KB|MB|GB|TB) Scheduled for .+ Download now$'
    $rows = @($Snapshot.Rows | Where-Object { $_.Enabled -and $_.Name -cmatch $pattern })
    if (-not $rows.Count) { return $null }
    # Chromium can expose duplicate accessibility trees. Distinct rows remain ambiguous.
    $distinct = @($rows | Group-Object Name,Rectangle)
    if ($distinct.Count -ne 1) { throw 'Steam exposes multiple distinct download rows for this game; refusing an ambiguous request.' }
    return $rows[0]
}

function Invoke-ReparoSteamQueueButton {
    param([Parameter(Mandatory)]$Row)
    $targets = @($Row.Element.FindNamed('Download now') | Where-Object { $_.Kind -eq 50000 -and $_.Enabled })
    if ($targets.Count -ne 1) { throw 'Steam download button was unavailable or ambiguous.' }
    $targets[0].Invoke()
}

function Get-ReparoSteamRequestOutcome {
    param([Parameter(Mandatory)]$Before, [Parameter(Mandatory)]$After, [bool]$Accepted)
    if ($Before.UpdateFlagged -and $After.FullyInstalled -and -not $After.UpdateFlagged -and ($After.BuildId -ne $Before.BuildId -or $After.LastUpdated -gt $Before.LastUpdated)) { return 'Completed' }
    if ($After.BytesDownloaded -gt $Before.BytesDownloaded) { return 'Downloading' }
    if ($Accepted) { return 'Queued' }
    return 'Unconfirmed'
}

function Invoke-ReparoSteamDesktopQueue {
    param([Parameter(Mandatory)]$Config)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $sessionId = (Get-Process -Id $PID).SessionId
    $result = [ordered]@{ RunId=$Config.RunId; Done=$true; Status='Blocked'; Reason=''; Sid=$identity.User.Value; SessionId=$sessionId; WorkerPID=$PID; Results=@() }
    if ($identity.User.Value -ne $Config.Sid -or $sessionId -ne $Config.SessionId) { $result.Reason='desktop worker identity or session mismatch'; return [pscustomobject]$result }
    if (-not (Test-ReparoSteamInputDesktop)) { $result.Reason='desktop locked or unavailable; unlock the desktop'; return [pscustomobject]$result }
    $mutex = [Threading.Mutex]::new($false, ('Local\ReparoSteamQueue-' + $Config.Sid))
    $held = $false
    try {
        $held = $mutex.WaitOne(0)
        if (-not $held) { $result.Reason='another Steam queue request is active'; return [pscustomobject]$result }
        $snapshot = Get-ReparoSteamAutomationSnapshot -SteamPath $Config.SteamPath -SessionId $sessionId
        if (-not $snapshot -or -not @($snapshot.Rows | Where-Object Name -Match ' Scheduled for .+ Download now$').Count) {
            # Explorer owns the GUI launch, rather than the maintenance task's process job.
            if (-not (Test-ReparoSteamInputDesktop) -or ($Config.CancelPath -and (Test-Path -LiteralPath $Config.CancelPath))) { $result.Reason='desktop unavailable or cancellation requested before navigation'; return [pscustomobject]$result }
            $shell = New-Object -ComObject Shell.Application
            $shell.ShellExecute($Config.SteamPath, '-- "steam://open/downloads"', (Split-Path -Parent $Config.SteamPath), 'open', 1)
            $deadline = (Get-Date).AddSeconds(20)
            do {
                Start-Sleep -Milliseconds 500
                if (-not (Test-ReparoSteamInputDesktop) -or ($Config.CancelPath -and (Test-Path -LiteralPath $Config.CancelPath))) { $result.Reason='desktop unavailable or cancellation requested during navigation'; return [pscustomobject]$result }
                $snapshot = Get-ReparoSteamAutomationSnapshot -SteamPath $Config.SteamPath -SessionId $sessionId
            } while ((-not $snapshot -or -not @($snapshot.Rows | Where-Object Name -Match ' Scheduled for .+ Download now$').Count) -and (Get-Date) -lt $deadline)
        }
        if (-not $snapshot) { $result.Reason='Steam desktop window unavailable; sign in to Steam manually'; return [pscustomobject]$result }
        if (-not @($snapshot.Rows | Where-Object Name -Match ' Scheduled for .+ Download now$').Count) {
            $navigation = $snapshot.Window.FindNamed('Manage Downloads')
            $visible = @($navigation | Where-Object { $_.Kind -eq 50000 -and $_.Enabled -and -not $_.Offscreen })
            if (-not $visible.Count) { $result.Reason='Steam Downloads controls unavailable; sign in or use a supported client UI language'; return [pscustomobject]$result }
            if (-not (Test-ReparoSteamInputDesktop)) { $result.Reason='desktop became unavailable'; return [pscustomobject]$result }
            $visible[0].Invoke()
            Start-Sleep -Milliseconds 250
        }
        $queueDeadline = (Get-Date).AddSeconds(180)
        foreach ($game in $Config.Games) {
            $item = [pscustomobject]@{ AppId=$game.AppId; Name=$game.Name; Status='Blocked'; Reason=''; Accepted=$false; Before=$null; After=$null }
            $result.Results += $item
            if ((Get-Date) -gt $queueDeadline -or ($Config.CancelPath -and (Test-Path -LiteralPath $Config.CancelPath))) { $item.Reason='queue request deadline or cancellation reached'; continue }
            if (-not (Test-ReparoSteamInputDesktop)) { $item.Reason='desktop locked or unavailable'; continue }
            try {
                $item.Before = Read-ReparoSteamManifestState -Path $game.ManifestPath
                if (-not $item.Before.UpdateFlagged) { $item.Status='Skipped'; $item.Reason='no longer locally update-required'; continue }
                if ($item.Before.AutoUpdateBehavior -eq '1') { $item.Status='Skipped'; $item.Reason='Steam policy updates this game only on launch'; continue }
                if (Test-ReparoSteamAppRunning -Game $game) { $item.Status='Skipped'; $item.Reason='game is running; no request made'; continue }
                $snapshot = Get-ReparoSteamAutomationSnapshot -SteamPath $Config.SteamPath -SessionId $sessionId
                if (-not $snapshot) { throw 'Steam window unavailable or ambiguous.' }
                $row = Find-ReparoSteamQueueRow -Snapshot $snapshot -Name $game.Name
                if (-not $row) { $item.Reason='no matching scheduled download control; game may already be queued or client UI is unsupported'; continue }
                if (-not (Test-ReparoSteamInputDesktop) -or ($Config.CancelPath -and (Test-Path -LiteralPath $Config.CancelPath))) { $item.Reason='desktop unavailable or cancellation requested before input'; continue }
                Invoke-ReparoSteamQueueButton -Row $row
                Start-Sleep -Milliseconds 250
                $item.After = Read-ReparoSteamManifestState -Path $game.ManifestPath
                $snapshot = Get-ReparoSteamAutomationSnapshot -SteamPath $Config.SteamPath -SessionId $sessionId
                $item.Accepted = $snapshot -and -not (Find-ReparoSteamQueueRow -Snapshot $snapshot -Name $game.Name)
                $item.Status = Get-ReparoSteamRequestOutcome -Before $item.Before -After $item.After -Accepted $item.Accepted
                $item.Reason = if ($item.Status -eq 'Unconfirmed') { 'request sent; Steam acknowledgment not observed within the wait window' } else { 'requested through Steam Downloads; persistent update policy unchanged' }
            } catch { $item.Status=if ($_.Exception.Message -match '^Manifest remains unverified') { 'Unverified' } else { 'Failed' }; $item.Reason=$_.Exception.Message }
        }
        $verifyDeadline = (Get-Date).AddSeconds([int]$Config.WaitSeconds)
        do {
            $queueSnapshot = $null
            if (@($result.Results | Where-Object { $_.Before -and $_.Status -eq 'Unconfirmed' }).Count -and (Test-ReparoSteamInputDesktop)) {
                try { $queueSnapshot = Get-ReparoSteamAutomationSnapshot -SteamPath $Config.SteamPath -SessionId $sessionId } catch { }
            }
            foreach ($item in @($result.Results | Where-Object { $_.Before -and $_.Status -in @('Queued','Downloading','Unconfirmed') })) {
                if ($item.Status -eq 'Unconfirmed' -and $queueSnapshot) {
                    try {
                        if (-not (Find-ReparoSteamQueueRow -Snapshot $queueSnapshot -Name $item.Name)) {
                            $item.Accepted = $true
                            $item.Reason = 'Steam acknowledged the request after a delayed Downloads refresh'
                        }
                    } catch { }
                }
                $game = @($Config.Games | Where-Object AppId -EQ $item.AppId)[0]
                try { $item.After=Read-ReparoSteamManifestState -Path $game.ManifestPath; $item.Status=Get-ReparoSteamRequestOutcome -Before $item.Before -After $item.After -Accepted $item.Accepted } catch { }
            }
            if ((Get-Date) -ge $verifyDeadline -or -not @($result.Results | Where-Object Status -In @('Queued','Downloading','Unconfirmed')).Count) { break }
            Start-Sleep -Seconds 1
        } while (-not ($Config.CancelPath -and (Test-Path -LiteralPath $Config.CancelPath)))
        $result.Status='Processed'
        return [pscustomobject]$result
    } finally { if ($held) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
}

function New-ReparoSteamQueueWorker {
    $names = @('Read-ReparoStableText','Read-ReparoSteamManifestState','Test-ReparoSteamInputDesktop','Test-ReparoSteamAppRunning','Initialize-ReparoSteamAutomation','Get-ReparoSteamAutomationSnapshot','Find-ReparoSteamQueueRow','Invoke-ReparoSteamQueueButton','Get-ReparoSteamRequestOutcome','Invoke-ReparoSteamDesktopQueue')
    $definitions = foreach ($name in $names) { "function $name {`n" + (Get-Command $name -CommandType Function -ErrorAction Stop).Definition + "`n}" }
    return @'
param([Parameter(Mandatory)][string]$InputPath,[Parameter(Mandatory)][string]$ResultPath)
$ErrorActionPreference='Stop'
'@ + "`n" + ($definitions -join "`n") + "`n" + @'
$config=Get-Content -LiteralPath $InputPath -Raw -Encoding UTF8|ConvertFrom-Json
try { $receipt=Invoke-ReparoSteamDesktopQueue -Config $config }
catch { $receipt=[pscustomobject]@{RunId=$config.RunId;Done=$true;Status='Failed';Reason=$_.Exception.Message;Sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;SessionId=(Get-Process -Id $PID).SessionId;WorkerPID=$PID;Results=@()} }
$receipt|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $ResultPath -Encoding UTF8
'@
}

function Invoke-ReparoSteamQueue {
    param([Parameter(Mandatory)][string]$SteamPath,[Parameter(Mandatory)][object[]]$Games,[Parameter(Mandatory)]$Desktop,[int]$WaitSeconds=15,[ValidateRange(1,600)][int]$RequestTimeoutSeconds=240)
    $config = [pscustomobject]@{ RunId=[guid]::NewGuid().ToString('N'); SteamPath=$SteamPath; Games=$Games; Sid=$Desktop.Sid; SessionId=$Desktop.SessionId; WaitSeconds=$WaitSeconds; CancelPath='' }
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    if ($identity.User.Value -eq $Desktop.Sid -and (Get-Process -Id $PID).SessionId -eq $Desktop.SessionId) { return Invoke-ReparoSteamDesktopQueue -Config $config }
    if (-not (Test-ReparoCurrentProcessElevated)) { return [pscustomobject]@{ Status='Blocked'; Reason='remote Steam queue control requires an elevated parent and a logged-in desktop'; Results=@() } }
    $background=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo\Reparo.Background.exe'
    if ($InstallRoot.TrimEnd('\') -ne (Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo') -or
        ![IO.File]::Exists($background) -or ([IO.File]::GetAttributes($background) -band [IO.FileAttributes]::ReparsePoint)) {
        return [pscustomobject]@{Status='Blocked';Reason='Run the Steam queue in its desktop session or install the Reparo background launcher with the standard data folder.';Results=@()}
    }
    $runRoot=Join-Path (Join-Path $InstallRoot 'SteamQueue') $config.RunId
    $receiptRoot=Join-Path $runRoot 'Receipt'
    New-Item -ItemType Directory -Path $runRoot,$receiptRoot -Force|Out-Null
    # The desktop user can read the worker, and can write only its receipt directory.
    foreach ($directory in @($runRoot,$receiptRoot)) {
        $acl=[Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true,$false)
        foreach ($rule in @(@('S-1-5-18','FullControl'),@('S-1-5-32-544','FullControl'),@($Desktop.Sid,$(if($directory -eq $receiptRoot){'Modify'}else{'ReadAndExecute'})))) {
            $sid=[Security.Principal.SecurityIdentifier]::new([string]$rule[0])
            $access=[Security.AccessControl.FileSystemAccessRule]::new($sid,[Security.AccessControl.FileSystemRights]$rule[1],[Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($access)
        }
        Set-Acl -LiteralPath $directory -AclObject $acl
    }
    $workerPath=Join-Path $runRoot 'worker.ps1';$inputPath=Join-Path $runRoot 'input.json';$resultPath=Join-Path $receiptRoot 'result.json'
    $config.CancelPath=Join-Path $runRoot 'cancel.requested'
    New-ReparoSteamQueueWorker|Set-Content -LiteralPath $workerPath -Encoding UTF8
    $config|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $inputPath -Encoding UTF8
    $taskName='Reparo-SteamQueue-'+$config.RunId
    $action=New-ScheduledTaskAction -Execute $background -Argument ('Steam '+$config.RunId) -WorkingDirectory ([Environment]::SystemDirectory)
    $principal=New-ScheduledTaskPrincipal -UserId $Desktop.Sid -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $done=$false
    try {
        Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $settings -ErrorAction Stop|Out-Null
        Write-ReparoLog ("[STEAM-QUEUE] DesktopTask={0}; Session={1}; RunId={2}; Receipt={3}" -f $taskName,$Desktop.SessionId,$config.RunId,$resultPath)
        Start-ScheduledTask -TaskName $taskName -ErrorAction Stop
        $deadline=(Get-Date).AddSeconds($RequestTimeoutSeconds+$WaitSeconds)
        do {
            if (Test-Path -LiteralPath $resultPath) {
                try {
                    $receipt=Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8|ConvertFrom-Json
                    if ($receipt.Done -and $receipt.RunId -eq $config.RunId -and $receipt.Sid -eq $Desktop.Sid -and $receipt.SessionId -eq $Desktop.SessionId) {
                        $done=$true
                        if (@($receipt.Results | Where-Object { $_.AppId -notin @($Games.AppId) }).Count) { return [pscustomobject]@{Status='Failed';Reason='desktop worker returned an unexpected AppID';Results=@()} }
                        return $receipt
                    }
                } catch { }
            }
            Start-Sleep -Milliseconds 250
        } while ((Get-Date) -lt $deadline)
        Set-Content -LiteralPath $config.CancelPath -Value 'Parent wait expired; do not issue another request.' -Encoding ASCII
        return [pscustomobject]@{Status='Blocked';Reason='desktop worker timed out; cancellation requested, last in-flight action may still finish; inspect '+$resultPath;Results=@()}
    } finally { if ($done) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } }
}

function Get-ReparoSteamClientPath {
    if (-not $script:ReparoIsWindows) { return $null }
    $candidates = @()
    foreach ($proc in @(Get-Process -Name steam -ErrorAction SilentlyContinue)) {
        try { if ($proc.Path) { $candidates += [string]$proc.Path } } catch { }
    }
    foreach ($keyPath in @('HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam','HKCU:\SOFTWARE\Valve\Steam')) {
        try {
            $key = Get-ItemProperty -Path $keyPath -ErrorAction Stop
            foreach ($property in @('InstallPath','SteamPath')) {
                if ($key.$property) { $candidates += (Join-Path ([string]$key.$property) 'steam.exe') }
            }
        } catch { }
    }
    foreach ($root in @([Environment]::GetEnvironmentVariable('ProgramFiles(x86)'),$env:ProgramFiles)) {
        if ($root) { $candidates += (Join-Path $root 'Steam\steam.exe') }
    }
    foreach ($exe in $candidates) {
        if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    }
    return $null
}

function Get-ReparoSteamGameInventory {
    param([Parameter(Mandatory)][string]$SteamRoot)
    $libraries = @($SteamRoot)
    $folderFile = Join-Path (Join-Path $SteamRoot 'steamapps') 'libraryfolders.vdf'
    if (Test-Path -LiteralPath $folderFile -PathType Leaf) {
        try {
            foreach ($line in @(Get-Content -LiteralPath $folderFile -Encoding UTF8 -ErrorAction Stop)) {
                if ($line -match '^\s*"path"\s+"(?<Path>[^"]+)"') {
                    $library = $matches['Path'].Replace('\\','\')
                    if ([IO.Path]::IsPathRooted($library)) { $libraries += $library }
                }
            }
        } catch { Write-ReparoLog ("[STEAM] libraryfolders.vdf unreadable: {0}" -f $_.Exception.Message) }
    }
    $seen = @{}
    foreach ($library in $libraries) {
        $apps = Join-Path $library 'steamapps'
        if (-not (Test-Path -LiteralPath $apps -PathType Container)) { continue }
        foreach ($manifest in @(Get-ChildItem -LiteralPath $apps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            if ($manifest.Name -notmatch '^appmanifest_(?<Id>[0-9]+)\.acf$') { continue }
            $id = $matches['Id']
            if ($seen.ContainsKey($id)) { continue }
            try {
                $state = Read-ReparoSteamManifestState -Path $manifest.FullName
                $name = if ($state.Name) { $state.Name } else { "App $id" }
                $installDirectory = ''
                $common = [IO.Path]::GetFullPath((Join-Path $apps 'common')).TrimEnd('\') + '\'
                if ($state.InstallDir -and -not [IO.Path]::IsPathRooted($state.InstallDir)) {
                    $candidate = [IO.Path]::GetFullPath((Join-Path $common $state.InstallDir))
                    if ($candidate.StartsWith($common, [StringComparison]::OrdinalIgnoreCase)) { $installDirectory = $candidate }
                }
                $seen[$id] = $true
                [pscustomobject]@{ AppId=$id; Name=$name; StateFlags=$state.StateFlags; UpdateFlagged=$state.UpdateFlagged; FullyInstalled=$state.FullyInstalled; BuildId=$state.BuildId; LastUpdated=$state.LastUpdated; AutoUpdateBehavior=$state.AutoUpdateBehavior; BytesDownloaded=$state.BytesDownloaded; BytesToDownload=$state.BytesToDownload; ManifestPath=$manifest.FullName; LibraryPath=$library; InstallDirectory=$installDirectory }
            } catch {
                if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) { Add-ReparoOutcome -Backend Steam -Package $id -Phase inventory -Outcome unknown -Reason $_.Exception.Message -CaptureHealth degraded -Evidence @($manifest.FullName) }
                Write-ReparoLog ("[STEAM] manifest unreadable: {0}" -f $manifest.FullName)
            }
        }
    }
}

function Select-ReparoSteamQueueGames {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Games, [string[]]$AppIds)
    $eligible = @(); $skipped = @()
    foreach ($game in $Games) {
        if ($AppIds -and $game.AppId -notin $AppIds) { continue }
        if (-not $game.UpdateFlagged) {
            if ($AppIds) { $skipped += [pscustomobject]@{AppId=$game.AppId;Name=$game.Name;Reason='no locally update-required flag; remote version not checked'} }
            continue
        }
        $reason = ''
        if (-not $game.FullyInstalled -or -not $game.InstallDirectory -or -not (Test-Path -LiteralPath $game.InstallDirectory -PathType Container)) { $reason='installed game directory could not be verified; no new installation requested' }
        elseif ($game.AutoUpdateBehavior -eq '1') { $reason='Steam policy updates this game only on launch' }
        elseif (@($Games | Where-Object { $_.Name -eq $game.Name -and $_.AppId -ne $game.AppId }).Count) { $reason='duplicate Steam game names; UI cannot safely disambiguate AppIDs' }
        if ($reason) { $skipped += [pscustomobject]@{AppId=$game.AppId;Name=$game.Name;Reason=$reason} } else { $eligible += $game }
    }
    $installedIds = @($Games | ForEach-Object { $_.AppId })
    foreach ($id in $AppIds) { if ($id -notin $installedIds) { $skipped += [pscustomobject]@{AppId=$id;Name="App $id";Reason='AppID is not installed; no new installation requested'} } }
    return [pscustomobject]@{Eligible=$eligible;Skipped=$skipped}
}

function Invoke-ReparoSteamGameUpdates {
    if (-not (Test-ReparoSectionSelected 'Steam')) { return }
    if (-not $script:ReparoIsWindows) {
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason 'Windows only'
        return
    }
    Write-Step 'Steam game updates (desktop client)'
    $exe = Get-ReparoSteamClientPath
    if (-not $exe) {
        Write-Skip 'Steam desktop client not found.'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason 'not installed'
        return
    }
    $games = @(Get-ReparoSteamGameInventory -SteamRoot (Split-Path -Parent $exe))
    $flagged = @($games | Where-Object { $_.UpdateFlagged })
    Write-Info ("Steam inventory: {0} installed manifests; {1} locally update-required." -f $games.Count,$flagged.Count)
    Write-ReparoLog ("[STEAM] Inventory={0}; update-required flags={1}; path={2}" -f $games.Count,$flagged.Count,$exe)
    foreach ($game in $flagged) {
        Write-ReparoLog ("[STEAM] update-required flag: {0} ({1}) state={2}" -f $game.Name,$game.AppId,$game.StateFlags)
    }
    if ($Preview) {
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason 'preview: no changes'
        return
    }
    if ($games.Count -eq 0) {
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason 'no installed games discovered'
        return
    }
    $selection = Select-ReparoSteamQueueGames -Games $games -AppIds $SteamAppId
    foreach ($item in $selection.Skipped) { Add-ReparoSummaryRecord -Bucket Skipped -Software ($item.Name + ' (Steam ' + $item.AppId + ')') -Method 'Steam client' -Reason $item.Reason }
    if (-not $selection.Eligible.Count) {
        if (-not $selection.Skipped.Count) { Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason 'no locally update-required games; remote versions not checked' }
        return
    }
    $desktop = Get-ReparoSteamDesktopContext
    if (-not $desktop.Available) { Add-ReparoSummaryRecord -Bucket Skipped -Software 'Steam games' -Method 'Steam client' -Reason $desktop.Reason; return }
    try { $receipt = Invoke-ReparoSteamQueue -SteamPath $exe -Games @($selection.Eligible) -Desktop $desktop -WaitSeconds $SteamWaitSeconds }
    catch { Add-ReparoSummaryRecord -Bucket Failed -Software 'Steam games' -Method 'Steam client' -Reason ('queue worker failed: ' + $_.Exception.Message); return }
    if ($receipt.Status -ne 'Processed') {
        $bucket = if ($receipt.Status -eq 'Failed') { 'Failed' } else { 'Skipped' }
        Add-ReparoSummaryRecord -Bucket $bucket -Software 'Steam games' -Method 'Steam client' -Reason $receipt.Reason
        return
    }
    foreach ($item in $receipt.Results) {
        Write-Info ("Steam {0}: {1} ({2})" -f $item.Status,$item.Name,$item.AppId)
        Write-ReparoLog ("[STEAM-QUEUE] AppId={0}; Status={1}; Accepted={2}; Reason={3}" -f $item.AppId,$item.Status,$item.Accepted,$item.Reason)
        $bucket = if ($item.Status -eq 'Completed') { 'Updated' } elseif ($item.Status -in @('Queued','Downloading','Unconfirmed','Unverified')) { 'Pending' } elseif ($item.Status -eq 'Failed') { 'Failed' } else { 'Skipped' }
        $reason = if ($item.Status -in @('Queued','Downloading')) { $item.Status.ToLowerInvariant() + '; Steam continues processing; completion not verified' } elseif ($item.Status -eq 'Completed') { 'Steam manifest confirms the update completed' } else { $item.Reason }
        Add-ReparoSummaryRecord -Bucket $bucket -Software ($item.Name + ' (Steam ' + $item.AppId + ')') -Method 'Steam client' -Reason $reason
    }
}

function Get-ReparoPackageWarnings {
    param([string[]]$Output)
    # npm repeats EBADENGINE on every line of one warning. Fold complete blocks
    # in the repair view only; unrecognized formats and captured streams survive.
    $prefix = '(?:\[CHILD-STDERR\] )?npm warn EBADENGINE[ \t]+'
    $pattern = '(?im)^' + $prefix + 'Unsupported engine \{[ \t]*(?<details>(?:\r?\n' + $prefix + '(?:package|required|current):[^\r\n]*)+)\r?\n' + $prefix + '\}[ \t]*$'
    $folded = [regex]::Replace(($Output -join "`n"), $pattern, {
        param($m)
        'npm warn EBADENGINE Unsupported engine: ' + (($m.Groups['details'].Value -replace ('(?i)\r?\n' + $prefix), ' ').Trim())
    })
    $folded -split '\r?\n' | Where-Object { $_ -match '(?i)EBADENGINE|blocked.*script|allow-scripts|blocked active consumer' }
}

function Invoke-ReparoCommandStep {
    param(
        [string]$Section,
        [string]$PresenceCmd,
        [string]$Command,
        [int]$TimeoutSeconds = 0,
        [object[]]$PendingUpdates,
        [string[]]$WingetExcludedIds = @()
    )

    if (-not (Test-ReparoSectionSelected $Section)) { return }
    if ((Get-Variable -Name ReparoUserRun -Scope Script -ValueOnly -ErrorAction SilentlyContinue) -and
        $Section -in @('PowerShell7','Choco','Wsl','7Zip','Scoop')) {
        $reason = if ($Section -eq 'Scoop') { 'No verified prompt-free installer for Scoop scripts.' }
                  else { 'Administrator privileges required for this Reparo action.' }
        Write-Skip "$Section skipped. $reason"
        Add-ReparoSummaryRecord -Bucket Skipped -Software $Section -Version '-' -Method $Section -Reason $reason
        return
    }
    Write-ReparoDebug ("Invoke-ReparoCommandStep: {0} timeout={1} preview={2} debug={3}" -f $Section, $TimeoutSeconds, $Preview, $script:ReparoDebug)

    if ($Section -eq 'DotNet' -and $PresenceCmd -eq 'dotnet') {
        $hostCmd=Resolve-ReparoCommand -Name 'dotnet'
        if ($hostCmd -and $hostCmd.Source -and [IO.File]::Exists($hostCmd.Source)) {
            try {
                $sdks=@(& $hostCmd.Source --list-sdks 2>&1)
                if ($LASTEXITCODE -eq 0 -and -not ($sdks -join '').Trim()) {
                    $reason='Optional .NET SDK absent. Global tools require an SDK. Installed runtimes remain eligible for updates.'
                    Write-ReparoLog "[SKIP] $reason"
                    Add-ReparoSummaryRecord -Bucket Skipped -Software '.NET global tools' -Version '-' -Method DotNet -Reason $reason
                    return
                }
            } catch { Write-ReparoLog '[CHECK] Could not enumerate SDKs. Checking the tool command.' }
        }
    }
    if ($PresenceCmd -and -not (Test-ReparoSectionTool -Section $Section -PresenceCmd $PresenceCmd)) {
        Write-Skip "$Section not found or cannot run in this context; skipping"
        Write-ReparoLog "[SKIP] $Section not found or cannot run in this context; skipping"
        $reason = "$PresenceCmd not found or cannot run"
        if (Get-Command Get-ReparoToolCapability -ErrorAction SilentlyContinue) {
            $capability = Get-ReparoToolCapability -Name $PresenceCmd
            $reason = if ($capability.State -eq 'absent') { 'optional executable absent in this context' } else { 'blocked: executable/capability probe is unverified in this context; inspect resolved path and probe output' }
        }
        Add-ReparoSummaryRecord -Bucket Skipped -Software $Section -Version '-' -Method $Section -Reason $reason
        return
    }

    Write-Step $Section
    if (Get-Command Write-ReparoActivity -CommandType Function -ErrorAction SilentlyContinue) { Write-ReparoActivity 'Running' $Section }
    Write-ReparoLog "[STEP] $Section"
    Write-ReparoLog ("[CMD] {0}" -f $Command)
    # Do not assign the result of this if-expression. In Windows PowerShell
    # 5.1, a branch that emits an empty @() is unrolled and the outer
    # assignment becomes $null, which then fails mandatory array binding in
    # the Winget package queue.
    if ($PSBoundParameters.ContainsKey('PendingUpdates')) {
        $pendingUpdates = @($PendingUpdates | Where-Object { $null -ne $_ -and (($Section -notin @('Winget', 'Winget(msstore)')) -or -not [string]::IsNullOrWhiteSpace([string]$_.Id)) })
    }
    else {
        $pendingUpdates = @(Get-ReparoPendingUpdates -Section $Section)
    }
    $deferredWingetUpdates = @()
    if ($Section -eq 'Winget' -and -not (Get-Variable -Name ReparoUserRun -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) {
        $deferredWingetUpdates = @($pendingUpdates | Where-Object { $_.Id -in @('Microsoft.PowerShell', 'SST.OpenCodeDesktop') })
    }

    if ($Preview) {
        Write-ReparoLog ("[DRY-RUN] {0}" -f $Command)
        Write-Skip "$Section (preview only)"
        Add-ReparoSummaryRecord -Bucket Skipped -Software $Section -Version '-' -Method $Section -Reason 'preview only'
        return
    }

    try {
        $shell = Resolve-ReparoShell
        $result = if ($Section -in @('Winget', 'Winget(msstore)')) {
            Invoke-ReparoWingetPackageQueue -Section $Section -PendingUpdates $pendingUpdates -ExcludedIds $WingetExcludedIds -TimeoutSeconds $TimeoutSeconds
        }
        else {
            Invoke-ReparoTimedCommand -ShellPath $shell -Command $Command -Section $Section -TimeoutSeconds $TimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
        }
        $output = @($result.Output)
        $exitCode = $result.ExitCode

        if ($Section -eq 'Scoop' -and $exitCode -ne 0 -and (($output -join [Environment]::NewLine) -match "(?i)term 'Get-FileHash' is not recognized")) {
            Write-Warning 'Scoop lost Get-FileHash while updating itself; repairing in a clean PowerShell worker and retrying once.'
            Write-ReparoLog '[SCOOP-SELF-HEAL] Get-FileHash was unavailable after Scoop self-update; refreshing Scoop before one retry.'
            Add-ReparoSummaryNote 'Scoop self-healed a missing Get-FileHash command after its updater replaced itself; update queue retried once.'

            $recoveryShell = Resolve-ReparoScoopRecoveryShell
            $recovery = Invoke-ReparoTimedCommand -ShellPath $recoveryShell -Command 'Import-Module Microsoft.PowerShell.Utility -Force -ErrorAction Stop; scoop update' -Section 'Scoop(self-heal)' -TimeoutSeconds $TimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
            if ($recovery.ExitCode -eq 0) {
                Write-Info 'Scoop self-heal completed; retrying the update queue once.'
                $retry = Invoke-ReparoTimedCommand -ShellPath $recoveryShell -Command $Command -Section 'Scoop(retry)' -TimeoutSeconds $TimeoutSeconds -IgnoreTimeouts:$IgnoreTimeouts
                $output = @($retry.Output)
                $exitCode = $retry.ExitCode
            }
            else {
                Write-Warning ("Scoop self-heal failed with exit code {0}; preserving the original failure." -f $recovery.ExitCode)
                Write-ReparoLog ("[SCOOP-SELF-HEAL] Recovery failed with exit code {0}." -f $recovery.ExitCode)
            }
        }
        Write-ReparoDebug ("{0} output lines captured: {1}" -f $Section, $output.Count)
        if (Get-Command Add-ReparoOutcome -ErrorAction SilentlyContinue) {
            $activation = @($output | Where-Object { $_ -match '(?i)restart the application to complete|0x80073D02|staged.*not.*registered' })
            if ($activation.Count -and !($script:ReparoDesktopPreview -and $Section -in 'Winget','Winget(msstore)')) {
                (Get-ReparoOutcomeLedger).consequences.app_activation = 'pending'
                Add-ReparoOutcome -Backend $Section -Package $Section -Phase activation -Outcome staged -Reason ($activation -join '; ') -ExitCode $exitCode -Effect staged
            }
            if (@($output | Where-Object { $_ -eq 'REPARO-CONSEQUENCE installer-restart required code=3010' }).Count) {
                (Get-ReparoOutcomeLedger).consequences.installer_restart = 'required'
                Add-ReparoOutcome -Backend $Section -Package $Section -Phase restart -Outcome staged -Reason 'Installer reported success requiring restart; no restart performed.' -ExitCode 3010 -Effect installed-restart-required
            }
        }

        if ($Section -in @('Npm','Opencode')) {
            foreach ($warning in @(Get-ReparoPackageWarnings -Output $output)) {
                Add-ReparoOutcome -Id (Get-ReparoOutcomeId ("$Section|warning|$warning")) -Backend $Section -Package $Section -Phase warning -Outcome $(if ($warning -match 'blocked active consumer') { 'blocked' } else { 'warning' }) -Reason $warning
            }
        }


        if ($Section -eq 'WindowsUpdate') {
            Add-ReparoWindowsUpdateReceipts -Output $output
            if ($script:ReparoDesktopPreview -and ($output -match '^REPARO-WU-(EMPTY|RESULT) ')) {
                $script:ReparoDesktopSources += 'windows'
            }
        }
        if ($exitCode -eq 130 -and @($output | Where-Object { $_ -match '^REPARO-STEP-SKIPPED safe boundary:' }).Count -gt 0) {
            $skipDetail = ($output | Where-Object { $_ -match '^REPARO-STEP-SKIPPED safe boundary:' } | Select-Object -Last 1) -replace '^REPARO-STEP-SKIPPED ', ''
            Write-Skip "${Section}: $skipDetail"
            Write-ReparoLog ("[SKIPPED] {0}: {1}" -f $Section, $skipDetail)
            Add-ReparoSummaryRecord -Bucket Skipped -Software $Section -Version '-' -Method $Section -Reason $skipDetail
            return
        }

        if ($Section -eq 'Npm') {
            foreach ($line in $output) {
                if ($line -match '^\[SKIP\] Npm link: ([a-z0-9@._~/-]+)\. (.+)$') {
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $Matches[1] -Method 'npm' -PackageId $Matches[1] -Reason $Matches[2]
                }
            }
        }
        if ($Section -eq 'Opencode' -and $exitCode -eq 0) {
            if ($output -match '^\[OWNER\] OpenCode .+ belongs to WinGet') {
                Add-ReparoSummaryNote 'The active OpenCode CLI is managed by WinGet (Anomaly.OpenCode).'
                if ($script:ReparoDesktopPreview) { Update-ReparoNpmOpenCode -Locks $lockedNpmIds }
                return
            }
            $opencodeSkip = @($output | ForEach-Object {
                if ([string]$_ -match '^\[SKIP\] Opencode: (?<Reason>.+)$') { $matches.Reason }
            })
            if ($opencodeSkip.Count -gt 0) {
                Add-ReparoSummaryRecord -Bucket Skipped -Software 'Opencode' -Version '-' -Method 'Opencode' -Reason ($opencodeSkip -join '; ')
                return
            }
        }

        $manualWingetReason = Get-ReparoWingetManualInterventionReason -Output $output
        $manualWingetPackageIds = @(
            $output |
            ForEach-Object { [regex]::Match([string]$_, '(?:Winget package requires manual uninstall/reinstall:|REPARO-WINGET-SKIP manual)\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $nonElevatedWingetReason = Get-ReparoWingetNonElevatedSessionReason -Output $output
        $nonElevatedWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, '(?:Winget package requires a non-elevated session:|REPARO-WINGET-SKIP non-elevated)\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $notApplicableWingetReason = Get-ReparoWingetNotApplicableReason -Output $output
        $notApplicableWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-SKIP not-applicable\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $blockedWingetReason = Get-ReparoWingetBlockedReason -Output $output
        $blockedWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-SKIP blocked\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $lockedWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-SKIP locked\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $protectedWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-SKIP protected\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $updatedWingetPackageIds = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-UPDATED\s*(?<Id>\S+)') } |
                Where-Object { $_.Success } |
                ForEach-Object { $_.Groups['Id'].Value } |
                Select-Object -Unique
        )
        $reconciled=@($output | ForEach-Object { if ($_ -match '^REPARO-WINGET-RECONCILED (\S+)$') { $Matches[1] } })
        if ($reconciled.Count) { $pendingUpdates=@($pendingUpdates | Where-Object { $_.Id -notin $reconciled }) }
        $failedWingetReceipts = @(
            $output |
                ForEach-Object { [regex]::Match([string]$_, 'REPARO-WINGET-FAILED\s+(?<Reason>timeout|exit-code|launch|hash)\s+(?<Id>\S+)(?:\s+(?<ExitCode>-?\d+))?') } |
                Where-Object { $_.Success }
        )
        $failedWingetPackageIds = @($failedWingetReceipts | ForEach-Object { $_.Groups['Id'].Value } | Select-Object -Unique)
        foreach ($receipt in $failedWingetReceipts) {
            $packageId = $receipt.Groups['Id'].Value
            $failedUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
            if ($failedUpdate.Count -eq 0) { continue }
            # The queue already recorded the actual exception at launch.
            if ($receipt.Groups['Reason'].Value -eq 'launch') { continue }
            $reason = if ($receipt.Groups['Reason'].Value -eq 'hash') {
                'Installer SHA-256 mismatch (HRESULT 0x8A150011). WinGet rejected the download. Wait for a corrected package.'
            } elseif ($receipt.Groups['Reason'].Value -eq 'timeout') {
                "package timed out after ${TimeoutSeconds}s"
            }
            else {
                "package command exited $($receipt.Groups['ExitCode'].Value)"
            }
            Add-ReparoSummaryRecord -Bucket Failed -Software $failedUpdate[0].Software -CurrentVersion $failedUpdate[0].CurrentVersion -Version $failedUpdate[0].Version -Method $failedUpdate[0].Method -PackageId $packageId -Reason $reason
        }
        $pendingUpdates = @($pendingUpdates | Where-Object { $failedWingetPackageIds -notcontains $_.Id })
        if ($manualWingetReason) {
            Write-Warning $manualWingetReason
            Write-ReparoLog ("[WARN] {0}" -f $manualWingetReason)
            Add-ReparoSummaryNote $manualWingetReason
            foreach ($packageId in $manualWingetPackageIds) {
                $manualUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
                if ($manualUpdate.Count -gt 0) {
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $manualUpdate[0].Software -CurrentVersion $manualUpdate[0].CurrentVersion -Version $manualUpdate[0].Version -Method $manualUpdate[0].Method -PackageId $packageId -Reason 'manual uninstall/reinstall required by winget'
                }
            }
            $pendingUpdates = @($pendingUpdates | Where-Object { $manualWingetPackageIds -notcontains $_.Id })
        }

        if ($nonElevatedWingetPackageIds.Count -and !$nonElevatedWingetReason) {
            $nonElevatedWingetReason = 'Processing user packages in the signed-in desktop session.'
        }
        if ($nonElevatedWingetReason) {
            Write-Warning $nonElevatedWingetReason
            Write-ReparoLog ("[WARN] {0}" -f $nonElevatedWingetReason)
            Add-ReparoSummaryNote $nonElevatedWingetReason
            foreach ($packageId in $nonElevatedWingetPackageIds) {
                $nonElevatedUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
                if ($nonElevatedUpdate.Count -gt 0) {
                    if (-not (Test-ReparoCurrentProcessElevated)) {
                        Add-ReparoSummaryRecord -Bucket Skipped -Software $nonElevatedUpdate[0].Software -Method $nonElevatedUpdate[0].Method -PackageId $packageId -Reason 'User-scope request was already non-elevated. Inspect installer requirements before retrying.'
                        continue
                    }
                    $nonElevatedResult = Invoke-ReparoNonElevatedWingetUpdate -Id $packageId -Source $nonElevatedUpdate[0].Source -TimeoutSeconds $WingetTimeoutSeconds -ExpectedVersion $nonElevatedUpdate[0].Version
                    if ($null -eq $nonElevatedResult.ExitCode -and -not $nonElevatedResult.PSObject.Properties['SkippedBeforeLaunch']) {
                        $workerReason = Get-ReparoWingetWorkerFailureReason -Result $nonElevatedResult
                        Add-ReparoSummaryRecord -Bucket Pending -Software $nonElevatedUpdate[0].Software -CurrentVersion $nonElevatedUpdate[0].CurrentVersion -Version $nonElevatedUpdate[0].Version -Method $nonElevatedUpdate[0].Method -PackageId $packageId -Reason $workerReason -OutcomeAlreadyRecorded
                        continue
                    }
                    if ($null -ne $nonElevatedResult.ExitCode -and $nonElevatedResult.ExitCode -eq 0) {
                        if ($script:ReparoDesktopPreview) {
                            Complete-ReparoWingetPackage -Row $nonElevatedUpdate[0] -UserScope -Activation:([bool]($nonElevatedResult.Output -match "restart the application"))
                        } else {
                            Add-ReparoSummaryRecord -Bucket Updated -Software $nonElevatedUpdate[0].Software -CurrentVersion $nonElevatedUpdate[0].CurrentVersion -Version $nonElevatedUpdate[0].Version -Method $nonElevatedUpdate[0].Method -PackageId $packageId -Reason 'updated by non-elevated Explorer-shell worker'
                        }
                    }
                    else {
                        $workerReason = Get-ReparoWingetWorkerFailureReason -Result $nonElevatedResult
                        $workerBucket = if ($null -eq $nonElevatedResult.ExitCode -or
                            $workerReason -match 'files are in use|access was denied|privileges required|not applicable|manual uninstall|non-elevated user session required') {
                            'Skipped'
                        } else { 'Failed' }
                        Add-ReparoSummaryRecord -Bucket $workerBucket -Software $nonElevatedUpdate[0].Software -CurrentVersion $nonElevatedUpdate[0].CurrentVersion -Version $nonElevatedUpdate[0].Version -Method $nonElevatedUpdate[0].Method -PackageId $packageId -Reason $workerReason
                    }
                }
            }
            $pendingUpdates = @($pendingUpdates | Where-Object { $nonElevatedWingetPackageIds -notcontains $_.Id })
        }

        if ($notApplicableWingetReason) {
            Write-Warning $notApplicableWingetReason
            Write-ReparoLog ("[WARN] {0}" -f $notApplicableWingetReason)
            Add-ReparoSummaryNote $notApplicableWingetReason
            foreach ($packageId in $notApplicableWingetPackageIds) {
                $notApplicableUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
                if ($notApplicableUpdate.Count -gt 0) {
                    if (Test-ReparoCurrentProcessElevated) {
                        $script:ReparoPackageChecks[$packageId]=@{observed=$null;checks=0;installer=$null;user=$true}
                        Write-ReparoLog "[RECOVERY] $packageId checking the exact user-scope upgrade after WinGet rejected this installer."
                        $nonElevatedResult = Invoke-ReparoNonElevatedWingetUpdate -Id $packageId -Source $notApplicableUpdate[0].Source -TimeoutSeconds $WingetTimeoutSeconds -ExpectedVersion $notApplicableUpdate[0].Version
                        if ($null -eq $nonElevatedResult.ExitCode -and -not $nonElevatedResult.PSObject.Properties['SkippedBeforeLaunch']) {
                            $workerReason = Get-ReparoWingetWorkerFailureReason -Result $nonElevatedResult
                            Add-ReparoSummaryRecord -Bucket Pending -Software $notApplicableUpdate[0].Software -CurrentVersion $notApplicableUpdate[0].CurrentVersion -Version $notApplicableUpdate[0].Version -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason $workerReason -OutcomeAlreadyRecorded
                            continue
                        }
                        if ($null -ne $nonElevatedResult.ExitCode -and $nonElevatedResult.ExitCode -eq 0) {
                            if ($script:ReparoDesktopPreview) {
                                Complete-ReparoWingetPackage -Row $notApplicableUpdate[0] -UserScope -Activation:([bool]($nonElevatedResult.Output -match "restart the application"))
                            } else {
                                Add-ReparoSummaryRecord -Bucket Updated -Software $notApplicableUpdate[0].Software -CurrentVersion $notApplicableUpdate[0].CurrentVersion -Version $notApplicableUpdate[0].Version -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason 'updated by non-elevated Explorer-shell worker after elevated applicability retry'
                            }
                            $updatedWingetPackageIds += $packageId
                            continue
                        }
                        if ($packageId -eq 'EpicGames.EpicGamesLauncher' -and
                            ($nonElevatedResult.PSObject.Properties['SkippedBeforeLaunch'] -or (Get-ReparoWingetNotApplicableReason -Output $nonElevatedResult.Output))) {
                            $reason='Blocked by an incompatible WinGet offer. No compatible user installer was verified. Open Epic Games Launcher and use its built-in updater. The existing installation was preserved.'
                            Add-ReparoSummaryRecord -Bucket Skipped -Software $notApplicableUpdate[0].Software -CurrentVersion $notApplicableUpdate[0].CurrentVersion -Version $notApplicableUpdate[0].Version -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason $reason
                            continue
                        }
                        if (-not (Get-ReparoWingetNotApplicableReason -Output $nonElevatedResult.Output)) {
                            $workerReason = Get-ReparoWingetWorkerFailureReason -Result $nonElevatedResult
                            $workerBucket = if ($null -eq $nonElevatedResult.ExitCode -or
                                $workerReason -match 'files are in use|access was denied|privileges required|not applicable|manual uninstall|non-elevated user session required') {
                                'Skipped'
                            } else { 'Failed' }
                            Add-ReparoSummaryRecord -Bucket $workerBucket -Software $notApplicableUpdate[0].Software -CurrentVersion $notApplicableUpdate[0].CurrentVersion -Version $notApplicableUpdate[0].Version -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason $workerReason
                            continue
                        }
                        Add-ReparoSummaryRecord -Bucket Skipped -Software $notApplicableUpdate[0].Software -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason 'blocked: upgrade not applicable; inspect owner/channel before a separately authorized repair'
                        continue
                    }
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $notApplicableUpdate[0].Software -CurrentVersion $notApplicableUpdate[0].CurrentVersion -Version $notApplicableUpdate[0].Version -Method $notApplicableUpdate[0].Method -PackageId $packageId -Reason 'not applicable to this system or its current requirements'
                }
            }
            $pendingUpdates = @($pendingUpdates | Where-Object { $notApplicableWingetPackageIds -notcontains $_.Id })
        }

        if ($blockedWingetReason) {
            Write-Warning $blockedWingetReason
            Write-ReparoLog ("[WARN] {0}" -f $blockedWingetReason)
            foreach ($packageId in $blockedWingetPackageIds) {
                $blockedUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
                if ($blockedUpdate.Count -gt 0) {
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $blockedUpdate[0].Software -CurrentVersion $blockedUpdate[0].CurrentVersion -Version $blockedUpdate[0].Version -Method $blockedUpdate[0].Method -PackageId $packageId -Reason 'installed files are in use or access was denied'
                }
            }
            $pendingUpdates = @($pendingUpdates | Where-Object { $blockedWingetPackageIds -notcontains $_.Id })
        }

        foreach ($packageId in $lockedWingetPackageIds) {
            $lockedUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
            if ($lockedUpdate.Count -gt 0) {
                Add-ReparoSummaryRecord -Bucket Skipped -Software $lockedUpdate[0].Software -CurrentVersion $lockedUpdate[0].CurrentVersion -Version $lockedUpdate[0].Version -Method $lockedUpdate[0].Method -PackageId $packageId -Reason 'Reparo version lock configured' -Excluded
            }
        }
        $pendingUpdates = @($pendingUpdates | Where-Object { $lockedWingetPackageIds -notcontains $_.Id })

        foreach ($packageId in $protectedWingetPackageIds) {
            $protectedUpdate = @($pendingUpdates | Where-Object { $_.Id -ieq $packageId } | Select-Object -First 1)
            if ($protectedUpdate.Count -gt 0) {
                Add-ReparoSummaryRecord -Bucket Skipped -Software $protectedUpdate[0].Software -CurrentVersion $protectedUpdate[0].CurrentVersion -Version $protectedUpdate[0].Version -Method $protectedUpdate[0].Method -PackageId $packageId -Reason 'protected from Reparo-managed updates' -Excluded
            }
        }
        $pendingUpdates = @($pendingUpdates | Where-Object { $protectedWingetPackageIds -notcontains $_.Id })

        if ($Section -in @('Winget', 'Winget(msstore)')) {
            $deferredWingetPackageIds = @($deferredWingetUpdates | Select-Object -ExpandProperty Id)
            $unaccountedWingetUpdates = @($pendingUpdates | Where-Object {
                $updatedWingetPackageIds -notcontains $_.Id -and $deferredWingetPackageIds -notcontains $_.Id
            })
            foreach ($unaccountedUpdate in $unaccountedWingetUpdates) {
                $reason = 'no Winget execution receipt was returned; inspect the section log'
                Write-Warning ("Winget returned no update or skip receipt for {0} ({1})." -f $unaccountedUpdate.Software, $unaccountedUpdate.Id)
                Write-ReparoLog ("[WARN] Winget returned no execution receipt for {0} ({1})." -f $unaccountedUpdate.Software, $unaccountedUpdate.Id)
                Add-ReparoSummaryRecord -Bucket Failed -Software $unaccountedUpdate.Software -CurrentVersion $unaccountedUpdate.CurrentVersion -Version $unaccountedUpdate.Version -Method $unaccountedUpdate.Method -PackageId $unaccountedUpdate.Id -Reason $reason
            }
        }

        if ($Section -in @('Winget', 'Winget(msstore)')) {
            $pendingUpdates = @($pendingUpdates | Where-Object { $updatedWingetPackageIds -contains $_.Id })
        }

        if ($result.TimedOut) {
            Write-Fail "$Section timed out after $($result.Elapsed)"
            Write-ReparoLog ("[ERROR] {0} timed out after {1}" -f $Section, $result.Elapsed)
            Add-ReparoSummaryRecord -Bucket Failed -Software $Section -Version '-' -Method $Section -Reason "timeout after $($result.Elapsed)"
            return
        }

        if ($exitCode -ne 0) {
            if (Test-ReparoBenignExit -Section $Section -ExitCode $exitCode -Output $output) {
                Write-Done "$Section complete (nothing to update)"
                Write-ReparoLog ("[DONE] {0} complete (benign winget exit code {1}; nothing to update)" -f $Section, $exitCode)
                Add-ReparoSummaryNote ("{0} completed with nothing to update." -f $Section)
                return
            }

            Write-Fail "$Section failed with exit code $exitCode"
            Write-ReparoLog ("[ERROR] {0} failed with exit code {1}" -f $Section, $exitCode)
            $failureReason = "exit code $exitCode"
            $workerError = @($output | Where-Object { $_ -match '^(?:\[CHILD-STDERR\]\s*)?\[WORKER-ERROR\]' } | Select-Object -Last 1)
            if ($workerError.Count) { $failureReason += '; ' + ($workerError[0] -replace '^(?:\[CHILD-STDERR\]\s*)?\[WORKER-ERROR\] ', '') }
            if ($Section -eq 'WindowsUpdate' -and ($output -join "`n") -match '(?i)0x80070005|E_ACCESSDENIED') {
                $failureReason += '; Windows Update denied this caller. From SSH/WinRM, rerun locally with reparo -Include WindowsUpdate -Headless; inspect the detached worker log for completion.'
            }
            Add-ReparoSummaryRecord -Bucket Failed -Software $Section -Version '-' -Method $Section -Reason $failureReason
            return
        }

        # A successful Scoop process can still report individual skips.
        if ($Section -eq 'Scoop' -and ($output -join ' ') -match '(?i)still running|running process detected|skip updating') {
            $warnings = @($output | Where-Object { $_ -match '(?i)still running|running process detected|skip updating' })
            foreach ($item in $pendingUpdates) {
                $pattern = '(?<![\w.-])' + [regex]::Escape($item.Software) + '(?![\w.-])'
                $message = @($warnings | Where-Object { $_ -match $pattern } | Select-Object -First 1)
                $bucket = if ($message.Count) { 'Skipped' } else { 'Pending' }
                $why = if ($message.Count) { [string]$message[0] } else { 'Mixed Scoop result. Verify the installed version before retrying.' }
                Add-ReparoSummaryRecord -Bucket $bucket -Software $item.Software -CurrentVersion $item.CurrentVersion -Version $item.Version -Method $item.Method -Reason $why
            }
            $pendingUpdates = @()
        }
        if (!($script:ReparoDesktopPreview -and $Section -in 'Winget','Winget(msstore)')) {
            Add-ReparoSectionUpdates -Section $Section -PendingUpdates $pendingUpdates
        }
        foreach ($deferredUpdate in $deferredWingetUpdates) {
            try {
                $deferredResult = Invoke-ReparoDeferredWingetUpdate -Id $deferredUpdate.Id -Source $deferredUpdate.Source -WaitForProcessId $PID -TimeoutSeconds $WingetTimeoutSeconds
            }
            catch {
                if ($_.Exception.Data['ReparoWorkerOutcome'] -eq 'prompt-free') {
                    Add-ReparoSummaryRecord -Bucket Skipped -Software $deferredUpdate.Software -CurrentVersion $deferredUpdate.CurrentVersion -Version $deferredUpdate.Version -Method $deferredUpdate.Method -PackageId $deferredUpdate.Id -Reason $_.Exception.Message
                    continue
                }
                if ($_.Exception.Data['ReparoWorkerOutcome'] -ne 'blocked') { throw }
                # The guard already recorded the exact package outcome. Avoid a
                # generic section failure and keep processing the rest of the queue.
                Write-Warning $_.Exception.Message
                Write-ReparoLog ("[BLOCKED] WinGet {0}: {1}" -f $deferredUpdate.Id, $_.Exception.Message)
                Add-ReparoSummaryRecord -Bucket Failed -Software $deferredUpdate.Software -CurrentVersion $deferredUpdate.CurrentVersion -Version $deferredUpdate.Version -Method $deferredUpdate.Method -PackageId $deferredUpdate.Id -Reason $_.Exception.Message -OutcomeAlreadyRecorded
                continue
            }
            Add-ReparoSummaryRecord -Bucket Skipped -Software $deferredUpdate.Software -CurrentVersion $deferredUpdate.CurrentVersion -Version $deferredUpdate.Version -Method $deferredUpdate.Method -Reason ("deferred until Reparo exits; worker status: {0}" -f $deferredResult.StatusPath)
        }

        Write-Done "$Section complete"
        Write-ReparoLog "[DONE] $Section complete"
        if (!($script:ReparoDesktopPreview -and $Section -in 'Winget','Winget(msstore)')) {
            Add-ReparoSectionUpdates -Section $Section -PendingUpdates $pendingUpdates
        }
    }
    catch {
        $message = $_.Exception.Message
        if ([string]::IsNullOrWhiteSpace($message)) {
            $message = ($_ | Out-String).Trim()
        }
        if ([string]::IsNullOrWhiteSpace($message)) {
            $message = 'No exception message was provided.'
        }

        Write-Fail "$Section failed: $message"
        Write-ReparoLog ("[ERROR] {0}: {1}" -f $Section, $message)
        Add-ReparoSummaryRecord -Bucket Failed -Software $Section -Version '-' -Method $Section -Reason $message
    }
}

if ($ListVersionLocks) {
    Show-ReparoVersionLocks
    return
}

if ($AddVersionLock) {
    Add-ReparoVersionLocksToFile -Specs $AddVersionLock
    return
}

if ($Search) {
    Show-ReparoSearchResults -Terms $RemainingInclude
    return
}

if ($CheckApp -or $LockApp) {
    $appMode = if ($LockApp) { 'LOCK APP' } else { 'CHECK APP' }
    if ($Preview) { $appMode = "$appMode + PREVIEW" }

    Write-ReparoHeading ("REPARO / {0} / {1}" -f $script:ReparoHostName, $appMode)
    Write-ReparoLog ("=== reparo start: {0} on {1} (PID {2}) ===" -f (Get-Date), $script:ReparoHostName, $PID)
    Write-ReparoLog ("[FLAGS] Bound parameters: {0}" -f ((($PSBoundParameters.Keys | Sort-Object) -join ', ')))
    Write-ReparoParameterBlock

    $appSucceeded = $true
    if ($CheckApp) {
        $appSucceeded = (Invoke-ReparoCheckAppVersion -App $CheckApp -Manager $PackageManager) -and $appSucceeded
    }

    if ($LockApp) {
        $appSucceeded = (Invoke-ReparoLockAppVersion -App $LockApp -Version $LockVersion -Manager $PackageManager) -and $appSucceeded
    }

    Write-ReparoSummary
    Write-ReparoLog ("=== reparo end: {0} ===" -f (Get-Date))
    if ($script:ReparoSummary['Failed'].Count -gt 0 -or -not $appSucceeded) {
        $script:ReparoFinalStatus = 'FAILED'
    }
    elseif ($Preview) {
        $script:ReparoFinalStatus = 'PREVIEW'
    }
    else {
        $script:ReparoFinalStatus = 'COMPLETE'
    }

    Finalize-ReparoLogFile -Status $script:ReparoFinalStatus
    Write-ReparoNinjaMaintenanceActivity -Mode $appMode -Status $script:ReparoFinalStatus
    return
}

if ($MigrateChocoToWinget -and $FinalizeChocolateyRemoval) {
    $mode = 'MIGRATE CHOCO TO WINGET + FINALIZE CHOCOLATEY REMOVAL'
}
elseif ($App -or $ThirdParty) {
    $mode = if ($App) { 'SELECTED APPS' } else { 'THIRD PARTY' }
    if ($Force) { $mode += ' + FORCE' }
}
elseif ($WindowsUpdate -and $Include.Count -eq 1 -and $Include[0] -eq 'WindowsUpdate') {
    $mode = 'WINDOWSUPDATE'
}
elseif ($Force) {
    $mode = 'FORCE'
}
elseif ($Update) {
    $mode = 'UPDATE'
}
elseif ($MigrateChocoToWinget) {
    $mode = 'MIGRATE CHOCO TO WINGET'
}
elseif ($FinalizeChocolateyRemoval) {
    $mode = 'FINALIZE CHOCOLATEY REMOVAL'
}
elseif ($WindowsFeatureUpdate) {
    $mode = 'WINDOWS FEATURE UPDATE'
}
elseif ($Include) {
    $mode = "INCLUDE: {0}" -f ($Include -join ',')
}
else {
    $mode = 'WINDOWSUPDATE'
}

if ($Preview) { $mode = "$mode + PREVIEW" }
$script:ReparoUserRun = $script:ReparoDesktopPreview -and -not $Preview -and -not (Test-ReparoCurrentProcessElevated)
if ($script:ReparoDesktopPreview) {
    $script:ReparoActivity=[ordered]@{
        schema=1; pid=$PID; start=[Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime().Ticks.ToString()
        at=$null; trace=[guid]::NewGuid().ToString(); stage='Starting'; label=''; worker=''; history=@()
        Updated=0;Skipped=0;Failed=0;Pending=0
    }
    Write-ReparoActivity 'Discovery' 'Checking requirements and pending restarts'
}
Write-ReparoCapabilityPlan -Sections $Include
$script:ReparoRebootProbeFailed = $false
$rebootBefore = [bool](Test-ReparoPendingReboot)

Write-ReparoHeading ("REPARO / {0} / {1}" -f $script:ReparoHostName, $mode)
$script:ReparoRegistryRunClock = [Diagnostics.Stopwatch]::StartNew()
Invoke-ReparoRegistry -EventType run -Operation @{ previous_version = $null; current_version = $script:ReparoVersion; outcome = 'running'; attempted_at = $null; duration_ms = $null; failure_stage = $null; source = 'unknown'; maintenance = $null }
Write-ReparoLog ("=== reparo start: {0} on {1} (PID {2}) ===" -f (Get-Date), $script:ReparoHostName, $PID)
Write-ReparoLog ("[FLAGS] Bound parameters: {0}" -f ((($PSBoundParameters.Keys | Sort-Object) -join ', ')))
Write-ReparoParameterBlock
Write-ReparoDebug ("Timeouts: Winget={0}s WingetDiscovery={1}s WindowsUpdate={2}s WslApt={3}s Snap={4}s IgnoreTimeouts={5}" -f $WingetTimeoutSeconds, $WingetDiscoveryTimeoutSeconds, $WindowsUpdateTimeoutSeconds, $WslAptTimeoutSeconds, $SnapTimeoutSeconds, $IgnoreTimeouts)
if ($script:ReparoIsWindows) {
    Write-ReparoDebug ("Process identity: {0}" -f (Get-ReparoIdentityName))
}
else {
    Write-ReparoDebug ("Process identity: {0}" -f (Get-ReparoIdentityName))
}
Write-ReparoDebug ("PowerShell version: {0}" -f $PSVersionTable.PSVersion)

$configuredVersionLocks = @(Get-ReparoVersionLocks)
if ($configuredVersionLocks.Count -gt 0) {
    Write-ReparoLog ("[LOCK] Loaded {0} Reparo version lock(s)." -f $configuredVersionLocks.Count)
    $supportedLockMethods = @('winget', 'choco', 'scoop', 'npm', 'dotnet')
    foreach ($lock in $configuredVersionLocks) {
        Write-ReparoLog ("[LOCK] {0}:{1}={2} ({3})" -f $lock.Method, $lock.Id, $lock.Version, $lock.Source)
        if ($supportedLockMethods -notcontains $lock.Method) {
            Add-ReparoSummaryNote ("Version lock configured for {0}:{1}, but automatic skipping is not implemented for that method yet." -f $lock.Method, $lock.Id)
        }
    }
}
Write-ReparoEventLog -EventId 1000 -EntryType Information -Message @"
Reparo run started.

Computer: $env:COMPUTERNAME
PID: $PID
Version: $script:ReparoVersion
Mode: $mode
Preview: $Preview
User: $(Get-ReparoIdentityName)
PowerShell: $($PSVersionTable.PSVersion)
Log: $script:ReparoLogPath
"@

if ($MigrateChocoToWinget) {
    Invoke-ReparoChocoToWingetMigration
}

if ($FinalizeChocolateyRemoval) {
    Invoke-ReparoFinalizeChocolateyRemoval
}

$script:ReparoManagedShellHandled = $false
if ($script:ReparoDesktopPreview) {
    . (Join-Path $PSScriptRoot 'ManagedApps.ps1')
}
$runWingetSections = (Test-ReparoSectionSelected 'Winget') -or (Test-ReparoSectionSelected 'Winget(msstore)') -or $Winget -or $WingetDiscover
if ($runWingetSections -and (Test-ReparoWingetUnsupportedWindows)) {
    $legacyWingetDetail = 'WinGet/App Installer is unsupported on Windows 8.1, Windows Server 2012 R2, and older Windows builds.'
    Set-ReparoWingetHealth -Status OLD -Detail $legacyWingetDetail
    Write-Skip $legacyWingetDetail
    Write-ReparoLog ("[SKIP] {0}" -f $legacyWingetDetail)
    Add-ReparoSummaryRecord -Bucket Skipped -Software 'Winget' -Version '-' -Method 'Winget' -Reason 'unsupported legacy Windows build'
    Add-ReparoSummaryRecord -Bucket Skipped -Software 'Winget(msstore)' -Version '-' -Method 'Winget(msstore)' -Reason 'unsupported legacy Windows build'
    $runWingetSections = $false
}
if ($runWingetSections) {
    $desktopRules = @(Read-ReparoDesktopRules)
    if ($script:ReparoDesktopPreview) {
        # One "skip next update" covers all passes of the same Catch Up job.
        $jobRoot = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo Maintenance'
        $jobFile = Join-Path $jobRoot 'catchup.json'
        if ($LogRoot -eq (Join-Path $jobRoot 'Logs') -and [IO.File]::Exists($jobFile)) {
            $running = [IO.File]::ReadAllText($jobFile) | ConvertFrom-Json -ErrorAction Stop
            if ($running.State -eq 'Running' -and $running.Owner -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
                foreach ($step in $running.History) {
                    foreach ($held in $step.SkippedOnce) {
                        $desktopRules += [pscustomobject]@{ Key=$held; Mode='Always' }
                    }
                }
            }
        }
    }
    $hasWinget = Test-ReparoExecutable -Name winget -Arguments @('--version')
    if (-not $hasWinget -and -not $Preview -and -not $App) { $hasWinget = Initialize-ReparoRegisteredWingetPath }
    Write-ReparoLog ("[CHECK] winget present: {0}" -f $hasWinget)

    if (-not $hasWinget -and -not $App -and -not $script:ReparoUserRun) {
        $hasWinget = Ensure-ReparoWinget
    }

    if ($hasWinget) {
        Set-ReparoWingetHealth -Status OK -Detail 'winget is available and runnable.'
        if ($Winget -or $WingetDiscover) {
            Invoke-ReparoWingetDiscovery -PreviewOnly:$Preview
        }

        if (-not $WingetDiscover) {
            $lockedWingetIds = @(Get-ReparoLockedPackageIds -Method 'winget')
            # Never use `winget upgrade --all` here: WinGet 1.29 ignores a
            # blocking PowerShell pin when --force is set. An explicit queue
            # makes exclusions and version locks reliable. Runtime hosts such
            # as PowerShell 7 and OpenCode must be updated after Reparo and its
            # operator session have exited.
            $wingetPendingUpdates = @()
            $wingetStorePendingUpdates = @()
            if (Test-ReparoSectionSelected 'Winget') {
                Write-ReparoActivity 'Discovery' 'Looking for application updates'
                $filteredRows = @(Select-ReparoDesktopRows -Source winget -Rules $desktopRules -Explicit:([bool]$script:ReparoTargets) -Rows @(Get-ReparoPendingUpdates -Section 'Winget'))
                $wingetPendingUpdates = @(Select-ReparoTargetUpdates -Source winget -Rows $filteredRows -Targets $script:ReparoTargets -ExcludedIds $lockedWingetIds -ForcePublisher:$Force)
            }
            if (Test-ReparoSectionSelected 'Winget(msstore)') {
                Write-ReparoActivity 'Discovery' 'Checking Microsoft Store updates'
                $filteredRows = @(Select-ReparoDesktopRows -Source msstore -Rules $desktopRules -Explicit:([bool]$script:ReparoTargets) -Rows @(Get-ReparoPendingUpdates -Section 'Winget(msstore)'))
                $wingetStorePendingUpdates = @(Select-ReparoTargetUpdates -Source msstore -Rows $filteredRows -Targets $script:ReparoTargets -ExcludedIds $lockedWingetIds)
            }
            if ($script:ReparoDesktopPreview -and $wingetPendingUpdates.Count) {
                $wingetPendingUpdates = @(Select-ReparoManagedUpdates -Rows $wingetPendingUpdates -Locks $lockedWingetIds)
            }
            if ($script:ReparoDesktopPreview -and $wingetPendingUpdates.Count) {
                $adapters=Join-Path $PSScriptRoot 'Publisher.ps1'
                if (Test-Path -LiteralPath $adapters -PathType Leaf) {
                    . $adapters
                    $wingetPendingUpdates=@(Select-ReparoInteractiveUpdates -Rows $wingetPendingUpdates -ExcludedIds $lockedWingetIds -ForceUpdate:$Force -PreviewOnly:$Preview)
                    $wingetPendingUpdates=@(Select-ReparoPublisherUpdates -Rows $wingetPendingUpdates -Explicit:([bool]$script:ReparoTargets) -ForceUpdate:$Force -PreviewOnly:$Preview -ExcludedIds $lockedWingetIds)
                } elseif (@($wingetPendingUpdates | Where-Object { $_.Id -in 'Parsec.Parsec','Microsoft.Edge','Spotify.Spotify','Plex.Plexamp','OpenAI.ChatGPT','Microsoft.Teams' }).Count) {
                    throw 'Publisher adapter missing. Repair the desktop installation.'
                }
            }
            if ($script:ReparoUserRun) {
                $wingetPendingUpdates = @(Select-ReparoUserUpdates -Rows $wingetPendingUpdates -Source winget -ExcludedIds $lockedWingetIds)
                $wingetStorePendingUpdates = @(Select-ReparoUserUpdates -Rows $wingetStorePendingUpdates -Source msstore -ExcludedIds $lockedWingetIds)
            }
            $wingetCommand = New-ReparoWingetUpgradeQueueCommand -Section 'Winget' -ExcludedIds $lockedWingetIds -PendingUpdates $wingetPendingUpdates
            $wingetStoreCommand = New-ReparoWingetUpgradeQueueCommand -Section 'Winget(msstore)' -ExcludedIds $lockedWingetIds -PendingUpdates $wingetStorePendingUpdates
            Invoke-ReparoCommandStep -Section 'Winget' -PresenceCmd 'winget' -Command $wingetCommand -TimeoutSeconds $WingetTimeoutSeconds -PendingUpdates $wingetPendingUpdates -WingetExcludedIds $lockedWingetIds
            Invoke-ReparoCommandStep -Section 'Winget(msstore)' -PresenceCmd 'winget' -Command $wingetStoreCommand -TimeoutSeconds $WingetTimeoutSeconds -PendingUpdates $wingetStorePendingUpdates -WingetExcludedIds $lockedWingetIds
        }
        else {
            Write-Skip 'WingetDiscover requested; skipping live winget upgrade commands.'
            Write-ReparoLog '[SKIP] WingetDiscover requested; skipping live winget upgrade commands'
            Add-ReparoSummaryNote 'WingetDiscover completed discovery only; live winget upgrades were skipped.'
        }
    }
    else {
        if ($script:ReparoWingetHealthStatus -notin @('USER', 'OK')) {
            Set-ReparoWingetHealth -Status FAIL -Detail 'winget was not found or could not be repaired.'
        }
        Write-Skip 'winget not found or could not be repaired; skipping Winget sections'
        Write-ReparoLog '[SKIP] winget not found or could not be repaired; skipping Winget sections'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Winget' -Version '-' -Method 'Winget' -Reason 'winget not found or could not be repaired'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Winget(msstore)' -Version '-' -Method 'Winget(msstore)' -Reason 'winget not found or could not be repaired'
    }
}

if ((Test-ReparoSectionSelected '7Zip') -and '7zip.7zip' -notin $script:ReparoDesktopSkipped) {
    $sevenZipWingetId = '7zip.7zip'
    $sevenZipLocked = @(Get-ReparoLockedPackageIds -Method 'winget') | Where-Object { $_ -ieq $sevenZipWingetId }
    if ($sevenZipLocked.Count -gt 0) {
        Write-Skip "7-Zip is version-locked: $sevenZipWingetId"
        Write-ReparoLog "[SKIP] 7-Zip is version-locked: $sevenZipWingetId"
        Add-ReparoSummaryRecord -Bucket Skipped -Software '7-Zip' -Version '-' -Method 'Winget' -Reason 'version lock' -Excluded
    }
    else {
        $sevenZipCommand = Get-Command 7z -ErrorAction SilentlyContinue
        $sevenZipAction = if ($sevenZipCommand) { 'upgrade' } else { 'install' }
        $sevenZipCommandText = "winget $sevenZipAction --id $sevenZipWingetId --exact --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --silent"

        Write-ReparoLog ("[CHECK] 7z present: {0}; action: {1}" -f [bool]$sevenZipCommand, $sevenZipAction)
        Invoke-ReparoCommandStep -Section '7Zip' -PresenceCmd 'winget' -Command $sevenZipCommandText -TimeoutSeconds $WingetTimeoutSeconds
    }
}

$lockedPowerShell7Ids = @(Get-ReparoLockedPackageIds -Method 'winget') | Where-Object { $_ -ieq 'Microsoft.PowerShell' }
if ('Microsoft.PowerShell' -in $script:ReparoDesktopSkipped) { $lockedPowerShell7Ids = @('Microsoft.PowerShell') }
$powerShell7LockLiteral = '@({0})' -f ((@($lockedPowerShell7Ids | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ', '))
if ($lockedPowerShell7Ids.Count -gt 0) {
    Add-ReparoSummaryNote 'PowerShell 7 winget version lock active; skipping dedicated PowerShell7 section.'
}

# A matching desktop row already used the dedicated, hash-verified runtime installer.
if (-not $script:ReparoManagedShellHandled) {
$powerShell7WorkerFunctions = Get-ReparoPowerShell7WorkerFunctions
Invoke-ReparoCommandStep -Section 'PowerShell7' -Command @"
`$ErrorActionPreference = 'Stop'
$powerShell7WorkerFunctions
`$lockedPackages = $powerShell7LockLiteral
if (`$lockedPackages | Where-Object { `$_ -ieq 'Microsoft.PowerShell' }) {
    Write-Host 'Skipping locked PowerShell 7 package: Microsoft.PowerShell'
    exit 0
}

`$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
`$principal = New-Object Security.Principal.WindowsPrincipal(`$identity)
if (-not `$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'The PowerShell7 section requires an elevated Administrator or SYSTEM context.'
}

`$programFilesRoot = if (`$env:ProgramW6432) { `$env:ProgramW6432 } else { `$env:ProgramFiles }
`$stablePwsh = Join-Path `$programFilesRoot 'PowerShell\7\pwsh.exe'
if ([Net.ServicePointManager]::SecurityProtocol -band [Net.SecurityProtocolType]::Tls12) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}
else {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}

`$architecture = if (`$env:PROCESSOR_ARCHITEW6432) {
    `$env:PROCESSOR_ARCHITEW6432
}
else {
    `$env:PROCESSOR_ARCHITECTURE
}
`$assetArchitecture = switch (`$architecture) {
    'ARM64' { 'arm64' }
    'AMD64' { 'x64' }
    default { throw "Unsupported Windows architecture: `$architecture" }
}
`$expectedDisplayName = "PowerShell 7-`$assetArchitecture"
`$target = Get-ReparoPowerShell7Target -Architecture `$assetArchitecture
`$latestVersionText = `$target.VersionText
`$latestVersion = `$target.Version
`$assetName = `$target.AssetName
`$asset = `$target.Asset
Write-Host "PowerShell 7 machine-wide target: `$(`$target.Channel) `$latestVersionText (`$assetArchitecture, `$(`$target.PackageType))"

`$currentVersion = `$null
`$executablePresent = Test-Path -LiteralPath `$stablePwsh -PathType Leaf
if (`$executablePresent) {
    `$currentVersion = Get-ReparoPowerShell7ProductVersion -Path `$stablePwsh
}

`$uninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
`$registeredVersions = @(`$uninstallRoots |
    ForEach-Object { Get-ItemProperty -Path `$_ -ErrorAction SilentlyContinue } |
    Where-Object { `$_.WindowsInstaller -eq 1 -and `$_.DisplayName -eq `$expectedDisplayName } |
    ForEach-Object {
        `$registeredVersion = `$null
        if (-not [version]::TryParse([string]`$_.DisplayVersion, [ref]`$registeredVersion)) {
            throw 'An existing PowerShell MSI registration has an unreadable version. It was left unchanged to avoid an unintended downgrade.'
        }
        `$registeredVersion
    })

`$action = Get-ReparoPowerShell7MsiAction -TargetVersion `$latestVersion -CurrentVersion `$currentVersion -RegisteredVersions `$registeredVersions -ExecutablePresent `$executablePresent
if (`$action -eq 'Current') {
    Write-Host "PowerShell 7 machine-wide MSI is current or newer: `$currentVersion (stable target: `$latestVersionText)"
    exit 0
}

if (`$target.PackageType -eq 'zip') {
    `$managedPwsh = Install-ReparoPowerShell7Zip -Target `$target
    Write-Host "PowerShell 7 machine-wide ZIP ready: `$managedPwsh"
    Write-Host 'Activation: refresh the process environment to use the updated machine PATH. Existing sessions and explicit SSH, task, service, or shortcut paths retain their configured runtime.'
    exit 0
}

`$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('reparo-pwsh-' + [guid]::NewGuid().ToString('N'))
`$msiPath = Join-Path `$tempRoot `$assetName
New-Item -ItemType Directory -Path `$tempRoot -Force | Out-Null
try {
    Write-Host "Installing PowerShell 7 machine-wide MSI: `$latestVersionText"
    Invoke-WebRequest -Uri `$asset.browser_download_url -OutFile `$msiPath -UseBasicParsing

    `$signature = Get-AuthenticodeSignature -FilePath `$msiPath
    if (`$signature.Status -ne 'Valid' -or
        -not `$signature.SignerCertificate -or
        `$signature.SignerCertificate.Subject -notmatch '(^|,\s*)CN=Microsoft Corporation(,|$)') {
        `$signer = if (`$signature.SignerCertificate) { `$signature.SignerCertificate.Subject } else { '<none>' }
        throw "PowerShell MSI signature is not a valid Microsoft Authenticode signature: status `$(`$signature.Status), signer `$signer."
    }

    `$msiArguments = @('/i', ('"{0}"' -f `$msiPath), '/quiet', '/norestart', 'ADD_PATH=1', 'REGISTER_MANIFEST=1', 'USE_MU=1', 'ENABLE_MU=1')
    `$msiProcess = Start-Process -FilePath (Join-Path `$env:SystemRoot 'System32\msiexec.exe') -ArgumentList `$msiArguments -Wait -PassThru
    `$msiExitCode = `$msiProcess.ExitCode
if (`$msiExitCode -eq 3010) { Write-Output 'REPARO-CONSEQUENCE installer-restart required code=3010' }
    if (`$msiExitCode -notin @(0, 3010)) {
        throw "PowerShell MSI installation failed with exit code `$msiExitCode."
    }
}
finally {
    Remove-Item -LiteralPath `$tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if (-not (Test-Path -LiteralPath `$stablePwsh -PathType Leaf)) {
    throw "PowerShell MSI completed but the stable executable was not found: `$stablePwsh"
}

`$installedMsiRegistration = `$null -ne (`$uninstallRoots |
    ForEach-Object { Get-ItemProperty -Path `$_ -ErrorAction SilentlyContinue } |
    Where-Object {
        `$registeredVersion = `$null
        `$_.WindowsInstaller -eq 1 -and
            `$_.DisplayName -eq `$expectedDisplayName -and
            [version]::TryParse([string]`$_.DisplayVersion, [ref]`$registeredVersion) -and
            `$registeredVersion -ge `$latestVersion
    } |
    Select-Object -First 1)
if (-not `$installedMsiRegistration) {
    throw 'PowerShell MSI completed but Windows Installer registration was not found.'
}
`$installedVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo(`$stablePwsh).ProductVersion
Write-Host "PowerShell 7 machine-wide MSI ready: `$stablePwsh (`$installedVersion)"
"@ -TimeoutSeconds $WingetTimeoutSeconds
}
$desktopCloseSetup = ''
$chocoCloseApp = ''
$scoopCloseApp = ''
if ($Force -and -not $Preview -and $script:ReparoIsWindows) {
    $definitions = foreach ($name in 'Get-ReparoDesktopPackageImages','Close-ReparoDesktopProcesses','Close-ReparoDesktopPackage','Get-ReparoProtectedProcessIds') {
        (Get-Command $name -CommandType Function).Definition.Insert(0, "function $name {") + [Environment]::NewLine + '}'
    }
    $desktopCloseSetup = (@('$Force=$true; $Preview=$false; $script:ReparoIsWindows=$true',
        'function Write-ReparoLog { param($Message) Write-Output $Message }',
        'function Write-Info { param($Message) Write-Output $Message }') + $definitions) -join [Environment]::NewLine
    $scoopCloseApp = 'Close-ReparoDesktopPackage -PackageId $app -Software $app'
    $chocoCloseApp = 'Close-ReparoDesktopPackage -PackageId $packageId -Software $packageId'
}
$lockedScoopIds = @(Get-ReparoLockedPackageIds -Method 'scoop')
if ($script:ReparoDesktopPreview -and ((Test-ReparoSectionSelected 'Scoop') -or $script:ReparoTargets -contains 'scoop:beszel-agent')) {
    # Never allow a service-managed agent to fall through to update * or app-closing logic.
    if (Invoke-ReparoScoopAgent -Locks $lockedScoopIds) { $lockedScoopIds += 'beszel-agent' }
}
if ($lockedScoopIds.Count -gt 0 -or $scoopCloseApp) {
    $scoopLockLiteral = '@({0})' -f ((@($lockedScoopIds | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ', '))
    $scoopCommand = @"
$desktopCloseSetup
scoop update
`$lockedPackages = $scoopLockLiteral
`$status = @(scoop status 2>`$null)
foreach (`$line in `$status) {
    if (`$line.PSObject.Properties['Name'] -and `$line.PSObject.Properties['Latest Version']) {
        if (`$line.PSObject.Properties['Info'] -and [string]`$line.Info -match '(?i)\bheld\b') { continue }
        `$app = [string]`$line.Name
    } elseif ([string]`$line -match '^\s*([\w.-]+)\s+(?:v?\d\S*|nightly|latest)\s+(?:v?\d\S*|nightly|latest)(?:\s|$)' -and [string]`$line -notmatch '(?i)\bheld\b') {
        `$app = `$matches[1]
    } else { continue }
    if (`$app -notmatch '^[\w.-]+$') { continue }
    if (`$lockedPackages -contains `$app) {
        Write-Host "Skipping locked Scoop package: `$app"
        continue
    }
    $scoopCloseApp
    if (`$lockedPackages.Count -eq 0) { continue }
    scoop update `$app
    if (`$LASTEXITCODE -ne 0) { throw "Failed updating Scoop package: `$app" }
}
if (`$lockedPackages.Count -eq 0) { scoop update * }
"@
    if ($lockedScoopIds.Count) { Add-ReparoSummaryNote ("Scoop version locks active; excluding: {0}" -f ($lockedScoopIds -join ', ')) }
}
else {
    $scoopCommand = 'scoop update; scoop update *'
}
Invoke-ReparoCommandStep -Section 'Scoop' -PresenceCmd 'scoop' -Command $scoopCommand

$lockedChocoIds = @(Get-ReparoLockedPackageIds -Method 'choco')
$chocoLockLiteral = '@({0})' -f ((@($lockedChocoIds | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ', '))
$protectedChocoPatternLiteral = ConvertTo-ReparoPowerShellLiteral -Value '(?i)\bScanSnap\b'
$chocoCommand = @"
$desktopCloseSetup
`$lockedPackages = $chocoLockLiteral
`$protectedPackagePattern = $protectedChocoPatternLiteral
`$outdated = @(choco outdated --limit-output --no-color 2>&1)
`$chocoOutdatedExitCode = `$LASTEXITCODE
# Chocolatey's enhanced exit codes use 2 to say that updates are available.
if (`$chocoOutdatedExitCode -notin @(0, 2)) {
    `$chocoOutdatedDetail = (`$outdated | ForEach-Object { [string]`$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace(`$_) }) -join '; '
    throw "Chocolatey outdated query failed with exit code `$chocoOutdatedExitCode. Output: `$chocoOutdatedDetail"
}
`$eligiblePackages = 0
foreach (`$line in `$outdated) {
    if (`$line -notmatch '\|') { continue }
    `$packageId = (`$line -split '\|')[0].Trim()
    if ([string]::IsNullOrWhiteSpace(`$packageId)) { continue }
    if (`$lockedPackages -contains `$packageId) {
        Write-Host "Skipping locked Chocolatey package: `$packageId"
        continue
    }
    if (`$packageId -match `$protectedPackagePattern) {
        Write-Host "Skipping protected ScanSnap Chocolatey package: `$packageId"
        continue
    }

    `$eligiblePackages++
    $chocoCloseApp
    choco upgrade `$packageId -y --no-progress
    if (`$LASTEXITCODE -ne 0) { throw "Failed upgrading Chocolatey package: `$packageId" }
}
if (`$eligiblePackages -eq 0) { Write-Host 'No eligible Chocolatey upgrades found.' }
"@
if ($lockedChocoIds.Count -gt 0) {
    Add-ReparoSummaryNote ("Chocolatey version locks active; excluding: {0}" -f ($lockedChocoIds -join ', '))
}
Invoke-ReparoCommandStep -Section 'Choco' -PresenceCmd 'choco' -Command $chocoCommand

if (Test-ReparoSectionSelected 'Apt') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'apt-get') -and (Test-Cmd 'bash')) {
        $aptCommand = @'
$aptScript = 'if [ "$(id -u)" -eq 0 ]; then export DEBIAN_FRONTEND=noninteractive; apt-get update && apt-get -y upgrade && apt-get -y autoremove; else command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1 && sudo -n env DEBIAN_FRONTEND=noninteractive apt-get update && sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -y upgrade && sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -y autoremove; fi'
bash -lc $aptScript
if ($LASTEXITCODE -ne 0) { throw "apt-get update/upgrade failed with exit code $LASTEXITCODE. If sudo requires a password, run elevated/root or configure passwordless sudo for maintenance." }
'@
        Invoke-ReparoCommandStep -Section 'Apt' -PresenceCmd '' -Command $aptCommand -TimeoutSeconds $WslAptTimeoutSeconds
    }
    else {
        Write-Skip 'apt-get not found or not running on Linux; skipping Apt'
        Write-ReparoLog '[SKIP] apt-get not found or not running on Linux; skipping Apt'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Apt' -Version '-' -Method 'apt' -Reason 'apt-get not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Dnf') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'dnf') -and (Test-Cmd 'bash')) {
        $dnfCommand = @'
$dnfScript = 'if [ "$(id -u)" -eq 0 ]; then dnf -y upgrade && dnf -y autoremove; else command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1 && sudo -n dnf -y upgrade && sudo -n dnf -y autoremove; fi'
bash -lc $dnfScript
if ($LASTEXITCODE -ne 0) { throw "dnf upgrade failed with exit code $LASTEXITCODE. If sudo requires a password, run elevated/root or configure passwordless sudo for maintenance." }
'@
        Invoke-ReparoCommandStep -Section 'Dnf' -PresenceCmd '' -Command $dnfCommand -TimeoutSeconds $WslAptTimeoutSeconds
    }
    else {
        Write-Skip 'dnf not found or not running on Linux; skipping Dnf'
        Write-ReparoLog '[SKIP] dnf not found or not running on Linux; skipping Dnf'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Dnf' -Version '-' -Method 'dnf' -Reason 'dnf not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Pacman') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'pacman') -and (Test-Cmd 'bash')) {
        $pacmanCommand = @'
$pacmanScript = 'if [ "$(id -u)" -eq 0 ]; then pacman -Syu --noconfirm; else command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1 && sudo -n pacman -Syu --noconfirm; fi'
bash -lc $pacmanScript
if ($LASTEXITCODE -ne 0) { throw "pacman upgrade failed with exit code $LASTEXITCODE. If sudo requires a password, run elevated/root or configure passwordless sudo for maintenance." }
'@
        Invoke-ReparoCommandStep -Section 'Pacman' -PresenceCmd '' -Command $pacmanCommand -TimeoutSeconds $WslAptTimeoutSeconds
    }
    else {
        Write-Skip 'pacman not found or not running on Linux; skipping Pacman'
        Write-ReparoLog '[SKIP] pacman not found or not running on Linux; skipping Pacman'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Pacman' -Version '-' -Method 'pacman' -Reason 'pacman not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Zypper') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'zypper') -and (Test-Cmd 'bash')) {
        $zypperCommand = @'
$zypperScript = 'if [ "$(id -u)" -eq 0 ]; then zypper --non-interactive refresh && zypper --non-interactive update; else command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1 && sudo -n zypper --non-interactive refresh && sudo -n zypper --non-interactive update; fi'
bash -lc $zypperScript
if ($LASTEXITCODE -ne 0) { throw "zypper update failed with exit code $LASTEXITCODE. If sudo requires a password, run elevated/root or configure passwordless sudo for maintenance." }
'@
        Invoke-ReparoCommandStep -Section 'Zypper' -PresenceCmd '' -Command $zypperCommand -TimeoutSeconds $WslAptTimeoutSeconds
    }
    else {
        Write-Skip 'zypper not found or not running on Linux; skipping Zypper'
        Write-ReparoLog '[SKIP] zypper not found or not running on Linux; skipping Zypper'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Zypper' -Version '-' -Method 'zypper' -Reason 'zypper not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Flatpak') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'flatpak')) {
        Invoke-ReparoCommandStep -Section 'Flatpak' -PresenceCmd 'flatpak' -Command 'flatpak update -y' -TimeoutSeconds $WslAptTimeoutSeconds
    }
    else {
        Write-Skip 'flatpak not found or not running on Linux; skipping Flatpak'
        Write-ReparoLog '[SKIP] flatpak not found or not running on Linux; skipping Flatpak'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Flatpak' -Version '-' -Method 'flatpak' -Reason 'flatpak not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Snap') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'snap')) {
        if ((Test-Cmd 'bash')) {
            $snapCanRunOutput = @(bash -lc 'if [ "$(id -u)" -eq 0 ]; then exit 0; fi; command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1' 2>&1)
            $snapCanRunExit = $LASTEXITCODE
            foreach ($line in $snapCanRunOutput) {
                if (-not [string]::IsNullOrWhiteSpace([string]$line)) {
                    Write-ReparoLog ("[CHECK] snap sudo: {0}" -f [string]$line)
                }
            }

            if ($snapCanRunExit -ne 0) {
                Write-Skip 'snap refresh requires root or passwordless sudo; skipping Snap'
                Write-ReparoLog '[SKIP] snap refresh requires root or passwordless sudo; skipping Snap'
                Add-ReparoSummaryRecord -Bucket Skipped -Software 'Snap' -Version '-' -Method 'snap' -Reason 'requires root or passwordless sudo'
            }
            else {
                $snapCommand = @"
`$snapScript = @'
set -o pipefail

if ! command -v timeout >/dev/null 2>&1; then
    echo 'snap refresh requires the timeout command for safe change cancellation.' >&2
    exit 127
fi

run_snap() {
    if [ "`$(id -u)" -eq 0 ]; then
        snap "`$@"
    else
        sudo -n snap "`$@"
    fi
}

change_id="`$(run_snap refresh --no-wait)"
refresh_exit=`$?
printf '%s\n' "`$change_id"
if [ `$refresh_exit -ne 0 ]; then
    exit `$refresh_exit
fi

if ! printf '%s' "`$change_id" | grep -Eq '^[0-9]+$'; then
    echo "Could not determine Snap change ID from refresh output: `$change_id" >&2
    exit 1
fi

if [ "`$(id -u)" -eq 0 ]; then
    timeout --foreground --signal=TERM --kill-after=30s ${SnapTimeoutSeconds}s snap watch "`$change_id"
else
    timeout --foreground --signal=TERM --kill-after=30s ${SnapTimeoutSeconds}s sudo -n snap watch "`$change_id"
fi
watch_exit=`$?

if [ `$watch_exit -eq 124 ]; then
    echo "Snap change `$change_id exceeded ${SnapTimeoutSeconds}s; aborting it."
    run_snap abort "`$change_id"
    abort_exit=`$?
    if [ `$abort_exit -ne 0 ]; then
        echo "snap abort `$change_id failed with exit code `$abort_exit" >&2
    fi
    exit 124
fi

exit `$watch_exit
'@
bash -lc `$snapScript
if (`$LASTEXITCODE -ne 0) { throw "snap refresh failed with exit code `$LASTEXITCODE" }
"@
                # Snap owns refresh changes asynchronously, so its wrapper always enforces
                # and cleans up this timeout even when -Force enables -IgnoreTimeouts.
                Invoke-ReparoCommandStep -Section 'Snap' -PresenceCmd 'snap' -Command $snapCommand
            }
        }
        else {
            Invoke-ReparoCommandStep -Section 'Snap' -PresenceCmd 'snap' -Command 'snap refresh' -TimeoutSeconds $WslAptTimeoutSeconds
        }
    }
    else {
        Write-Skip 'snap not found or not running on Linux; skipping Snap'
        Write-ReparoLog '[SKIP] snap not found or not running on Linux; skipping Snap'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Snap' -Version '-' -Method 'snap' -Reason 'snap not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Fwupd') {
    if ($script:ReparoIsLinux -and (Test-Cmd 'fwupdmgr')) {
        $fwupdCommand = @'
fwupdmgr refresh --force
if ($LASTEXITCODE -ne 0) { throw "fwupdmgr refresh failed with exit code $LASTEXITCODE" }
$getUpdatesOutput = @(fwupdmgr get-updates 2>&1)
$getUpdatesExit = $LASTEXITCODE
foreach ($line in $getUpdatesOutput) { Write-Host ([string]$line) }
$getUpdatesText = $getUpdatesOutput -join [Environment]::NewLine
if ($getUpdatesExit -eq 2 -and $getUpdatesText -match '(?i)No updatable devices|No devices are updatable|No updates available') {
    Write-Host 'fwupd reports no updatable devices; skipping firmware update step.'
    exit 0
}
if ($getUpdatesExit -ne 0) { throw "fwupdmgr get-updates failed with exit code $getUpdatesExit" }
fwupdmgr update --assume-yes
if ($LASTEXITCODE -eq 2) {
    Write-Host 'fwupd reports no firmware updates to apply.'
    exit 0
}
if ($LASTEXITCODE -ne 0) { throw "fwupdmgr update failed with exit code $LASTEXITCODE" }
'@
        Invoke-ReparoCommandStep -Section 'Fwupd' -PresenceCmd 'fwupdmgr' -Command $fwupdCommand -TimeoutSeconds $WslAptTimeoutSeconds
        Add-ReparoSummaryNote 'Firmware updates may require a reboot or power-cycle to complete.'
    }
    else {
        Write-Skip 'fwupdmgr not found or not running on Linux; skipping Fwupd'
        Write-ReparoLog '[SKIP] fwupdmgr not found or not running on Linux; skipping Fwupd'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Fwupd' -Version '-' -Method 'fwupd' -Reason 'fwupdmgr not found or not Linux'
    }
}

if (Test-ReparoSectionSelected 'Pip') {
    if ($script:ReparoIsLinux -and -not $env:VIRTUAL_ENV) {
        Write-Skip 'system pip is externally managed on Linux; skipping Pip'
        Write-ReparoLog '[SKIP] system pip is externally managed on Linux; skipping Pip. Use pipx or a venv for Python apps.'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Pip' -Version '-' -Method 'pip' -Reason 'externally managed system Python; use pipx or venv'
    }
    else {
    $ranPip = $false
    $seenPipSources = @{}
    foreach ($pipName in @('pip', 'pip3')) {
        if (Test-Cmd $pipName) {
            $pipCommand = Get-Command $pipName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            $pipSourceKey = if ($pipCommand -and $pipCommand.Source) { [string]$pipCommand.Source } else { $pipName }
            if ($seenPipSources.ContainsKey($pipSourceKey)) {
                continue
            }
            $seenPipSources[$pipSourceKey] = $true

            Invoke-ReparoCommandStep -Section 'Pip' -PresenceCmd '' -Command @"
`$ErrorActionPreference = 'Continue'
if (`$IsLinux -and -not `$env:VIRTUAL_ENV) {
    Write-Host 'System Python is externally managed on modern Linux distros; skipping global pip upgrades. Use pipx or a venv for Python apps.'
    exit 0
}
`$pipName = '$pipName'
`$pipCommand = Get-Command `$pipName -CommandType Application -ErrorAction Stop | Select-Object -First 1
`$pythonCommand = `$null
if (`$pipCommand.Source) {
    `$pipScripts = Split-Path -Parent `$pipCommand.Source
    `$pipRoot = Split-Path -Parent `$pipScripts
    `$candidate = Join-Path `$pipRoot 'python.exe'
    if (Test-Path -LiteralPath `$candidate) {
        `$pythonCommand = `$candidate
    }
}
if (-not `$pythonCommand) {
    `$pythonCommandInfo = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (`$pythonCommandInfo) {
        `$pythonCommand = `$pythonCommandInfo.Source
    }
}
function Invoke-ReparoPipCommand {
    param([Parameter(Mandatory)][string[]]`$Arguments)

    # Avoid resolving unrelated restricted PATH mounts for an advisory warning.
    # Use the explicit flag: pip's negative environment-option boolean is inverted.
    if (`$Arguments[0] -eq 'install') { `$Arguments += '--no-warn-script-location' }
    if (`$pythonCommand) {
        `$output = @(& `$pythonCommand -m pip @Arguments 2>&1)
        `$exitCode = `$LASTEXITCODE
    }
    else {
        `$output = @(& `$pipName @Arguments 2>&1)
        `$exitCode = `$LASTEXITCODE
    }

    foreach (`$line in `$output) {
        Write-Host ([string]`$line)
    }

    [pscustomobject]@{
        ExitCode = `$exitCode
        Output = `$output
    }
}

`$pipUpdate = Invoke-ReparoPipCommand -Arguments @('install', '--upgrade', 'pip')
if (`$pipUpdate.ExitCode -ne 0) {
    `$pipUpdateText = (`$pipUpdate.Output | Out-String)
    `$repairVersionMatch = [regex]::Match(`$pipUpdateText, '(?im)pip install\s+--ignore-installed\s+--no-deps\s+pip==(?<Version>[0-9][A-Za-z0-9.!+_-]*)')
    if (`$pipUpdateText -match '(?i)(uninstall-no-record-file|no RECORD file)' -and `$repairVersionMatch.Success) {
        `$repairVersion = `$repairVersionMatch.Groups['Version'].Value
        `$repairArguments = @('install', '--ignore-installed', '--no-deps')

        if (`$pythonCommand) {
            `$userSite = (& `$pythonCommand -m site --user-site 2>`$null | Select-Object -First 1)
            if (-not [string]::IsNullOrWhiteSpace(`$userSite)) {
                `$damagedUserMetadata = Join-Path `$userSite.Trim() ("pip-{0}.dist-info" -f `$repairVersion)
                if (Test-Path -LiteralPath `$damagedUserMetadata) {
                    `$repairArguments += '--user'
                }
            }
        }

        `$repairArguments += "pip==`$repairVersion"
        Write-Host "Pip metadata is missing RECORD; reinstalling pip `$repairVersion in the same scope before retrying the upgrade."
        `$pipRepair = Invoke-ReparoPipCommand -Arguments `$repairArguments
        if (`$pipRepair.ExitCode -eq 0) {
            `$pipUpdate = Invoke-ReparoPipCommand -Arguments @('install', '--upgrade', 'pip')
        }
    }
}
if (`$pipUpdate.ExitCode -ne 0) {
    throw 'Failed upgrading pip package: pip'
}
`$outdated = & `$pipName list --outdated --format=json | Out-String
if (-not [string]::IsNullOrWhiteSpace(`$outdated)) {
    `$packages = `$outdated | ConvertFrom-Json
    foreach (`$pkg in `$packages) {
        Stop-ReparoAtSafeBoundary 'between pip package updates'
        if (`$pkg.name) {
            if ([string]`$pkg.name -ieq 'pip') {
                continue
            }
            `$packageUpdate = Invoke-ReparoPipCommand -Arguments @('install', '--upgrade', `$pkg.name)
            if (`$packageUpdate.ExitCode -ne 0) {
                throw "Failed upgrading pip package: `$(`$pkg.name)"
            }
        }
    }
}
"@
            $ranPip = $true
            break
        }
    }

    if (-not $ranPip) {
        Write-Skip 'pip not found; skipping'
        Write-ReparoLog '[SKIP] pip not found; skipping'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'Pip' -Version '-' -Method 'pip' -Reason 'pip not found'
    }
    }
}

Invoke-ReparoCommandStep -Section 'Pipx' -PresenceCmd 'pipx' -Command 'pipx upgrade-all'

function New-ReparoNpmUpdateCommand {
    param([string[]]$LockedPackages = @())

    $npmLockLiteral = '@({0})' -f ((@($LockedPackages | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ', '))

@"
`$ErrorActionPreference = 'Continue'
`$lockedPackages = $npmLockLiteral
function Add-ReparoNpmPrefixToPath {
    # Drain the native producer before selecting a line; early pipeline disposal
    # can turn a valid native result into exit -1 in Windows PowerShell.
    `$prefixOutput = @(& npm config get prefix 2>`$null)
    `$prefixExit = `$LASTEXITCODE
    `$prefix = (`$prefixOutput | Select-Object -First 1)
    if (`$prefixExit -ne 0 -or [string]::IsNullOrWhiteSpace(`$prefix)) { return `$null }

    `$prefix = `$prefix.Trim()
    `$prefixBin = if (`$env:OS -eq 'Windows_NT') { `$prefix } else { Join-Path `$prefix 'bin' }
    if (-not (Test-Path -LiteralPath `$prefixBin)) { return `$null }

    `$pathParts = @((`$env:PATH -split [IO.Path]::PathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace(`$_) })
    if (`$pathParts -notcontains `$prefixBin) {
        `$env:PATH = (`@(`$prefixBin) + `$pathParts) -join [IO.Path]::PathSeparator
        Write-Host "Added npm global bin to PATH for this run: `$prefixBin"
    }

    return `$prefixBin
}

function Invoke-ReparoNpmSelfUpdate {
    if (`$lockedPackages -contains 'npm') {
        Write-Host 'Skipping locked npm package: npm'
        return `$false
    }

    `$nodeVersionText = (& node --version 2>`$null)
    `$nodeVersion = `$null
    if (`$nodeVersionText -match 'v?(\d+)\.(\d+)\.(\d+)') {
        `$nodeVersion = [version]("{0}.{1}.{2}" -f `$matches[1], `$matches[2], `$matches[3])
    }

    if (`$nodeVersion -and ((`$nodeVersion.Major -ge 26) -or (`$nodeVersion.Major -eq 24 -and `$nodeVersion -ge [version]'24.15.0') -or (`$nodeVersion.Major -eq 22 -and `$nodeVersion -ge [version]'22.22.2'))) {
        `$targets = @('npm@latest', 'npm@12', 'npm@11', 'npm@10')
    }
    elseif (`$nodeVersion -and ((`$nodeVersion.Major -eq 22) -or (`$nodeVersion.Major -eq 20 -and `$nodeVersion -ge [version]'20.17.0'))) {
        `$targets = @('npm@11', 'npm@10')
    }
    else {
        `$targets = @('npm@10')
    }

    foreach (`$target in `$targets) {
        Write-Host "Updating npm itself: `$target"
        npm install -g `$target
        if (`$LASTEXITCODE -eq 0 -or `$null -eq `$LASTEXITCODE) {
            Add-ReparoNpmPrefixToPath
            `$activeNpm = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            `$activeVersionOutput = @(& npm --version 2>`$null)
            `$activeVersion = (`$activeVersionOutput | Select-Object -First 1)
            if (`$activeNpm) { Write-Host "Active npm for this run: `$(`$activeNpm.Source) `$activeVersion" }
            return `$true
        }

        Write-Host "npm self-update target `$target failed with exit code `$LASTEXITCODE; trying next compatible target."
    }

    throw 'npm self-update exhausted compatible targets; inspect retained command results.'
}

if (`$env:OS -eq 'Windows_NT' -and [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq 'S-1-5-18') { throw 'User npm ownership is unverified under SYSTEM; no mutation started.' }
Add-ReparoNpmPrefixToPath
`$npmSelfUpdated = Invoke-ReparoNpmSelfUpdate
`$outdatedOutput = @(npm outdated -g --json 2>`$null)
`$outdatedExit = `$LASTEXITCODE
`$jsonText = (`$outdatedOutput | Out-String)
if (`$outdatedExit -notin 0, 1) {
    throw "npm outdated failed with exit code `$outdatedExit"
}

if (-not [string]::IsNullOrWhiteSpace(`$jsonText)) {
    try { `$outdated = `$jsonText | ConvertFrom-Json -ErrorAction Stop } catch { throw "npm discovery returned invalid JSON: `$(`$_.Exception.Message)" }
    if (`$outdated) {
        foreach (`$property in `$outdated.PSObject.Properties) {
            if (Get-Command Stop-ReparoAtSafeBoundary -ErrorAction SilentlyContinue) { Stop-ReparoAtSafeBoundary 'between npm package updates' }
            if (`$property.Name -eq 'npm') {
                if (`$npmSelfUpdated) {
                    Write-Host 'Skipping npm during global package update; npm self-update already handled the compatible target.'
                }
                else {
                    Write-Host 'Skipping npm during global package update; npm requires dedicated compatibility handling.'
                }
                continue
            }

            if (`$lockedPackages -contains `$property.Name) {
                Write-Host "Skipping locked npm package: `$(`$property.Name)"
                continue
            }

            if (`$property.Name -in @('opencode-ai', '@opencode/cli')) {
                Write-Host "Skipping `$(`$property.Name) during npm updates; use the dedicated Opencode section for ownership and running-process checks."
                continue
            }

            `$rootOutput = @(& npm root -g 2>`$null)
            `$rootExit = `$LASTEXITCODE
            `$root = (`$rootOutput | Select-Object -First 1)
            if (`$rootExit -ne 0 -or [string]::IsNullOrWhiteSpace(`$root)) { throw 'npm owning root is unverified; update blocked.' }
            if (`$property.Name -notmatch '^(?:@[a-z0-9._~-]+/)?[a-z0-9][a-z0-9._~-]*`$') { throw 'Invalid global npm package identity.' }
            `$packagePath = Join-Path `$root `$property.Name
            `$packageItem = Get-Item -LiteralPath `$packagePath -Force -ErrorAction SilentlyContinue
            if (`$packageItem -and (`$packageItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                Write-Host "[SKIP] Npm link: `$(`$property.Name). Linked workspace or missing target. Repair the original link before updating."
                continue
            }
            if (`$env:OS -eq 'Windows_NT') {
                try { `$consumers = @(Get-CimInstance Win32_Process -ErrorAction Stop) } catch { throw 'Process visibility unavailable; npm mutation blocked.' }
                if (@(`$consumers | Where-Object { `$_.Name -match '^(node|npm|codex|opencode)(\.exe)?$' -and -not `$_.CommandLine }).Count) { throw 'Relevant process ownership is inaccessible; npm mutation blocked.' }
                `$active = @(`$consumers | Where-Object { (`$_.CommandLine -and `$_.CommandLine.IndexOf(`$packagePath, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or (`$_.ExecutablePath -and `$_.ExecutablePath.IndexOf(`$packagePath, [StringComparison]::OrdinalIgnoreCase) -ge 0) })
                if (`$active.Count) { Write-Host "[SKIP] Npm: blocked active consumer for `$(`$property.Name); leave its process/service running."; continue }
            }
            Write-Host "Updating npm package: `$(`$property.Name)"
            npm update -g `$property.Name
            if (`$LASTEXITCODE -ne 0) { throw "Failed updating npm package: `$(`$property.Name)" }
        }
    }
}
else {
    Write-Host 'npm outdated returned no JSON; skipping broad npm update -g to avoid incompatible npm self-upgrades.'
}

exit 0
"@
}


function New-ReparoOpencodeUpdateCommand {
    param([string[]]$LockedPackages = @())
    $lockedLiteral = '@({0})' -f (($LockedPackages | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { "'{0}'" -f $_.Replace("'", "''") }) -join ', ')
    $template = @'
$ErrorActionPreference = 'Stop'
$lockedPackages = __LOCKED_PACKAGES__
function Invoke-ReparoOpencodeNative {
    param([string]$FilePath, [string[]]$Arguments)
    # Windows PowerShell converts redirected native stderr to ErrorRecord objects.
    # npm warnings must remain visible without terminating before LASTEXITCODE.
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        $global:LASTEXITCODE = 1
        & $FilePath @Arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { Write-Host ([string]$_) }
            else { $_ }
        }
        $nativeExit = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $previousPreference }
    $global:LASTEXITCODE = $nativeExit
}
function Add-ReparoNpmPrefixToPathForOpencode {
    $npm = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $npm) { return }

    $prefixOutput = @(Invoke-ReparoOpencodeNative -FilePath $npm.Source -Arguments @('config', 'get', 'prefix'))
    $prefix = $prefixOutput | Select-Object -First 1
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($prefix)) { throw 'Cannot determine the npm global prefix.' }

    $prefix = $prefix.Trim()
    $prefixBin = if ($env:OS -eq 'Windows_NT') { $prefix } else { Join-Path $prefix 'bin' }
    if (-not (Test-Path -LiteralPath $prefixBin)) { return }

    $pathParts = @(($env:PATH -split [IO.Path]::PathSeparator) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($pathParts -notcontains $prefixBin) {
        $env:PATH = (@($prefixBin) + $pathParts) -join [IO.Path]::PathSeparator
        Write-Host "Added npm global bin to PATH for this run: $prefixBin"
    }
}

if (-not (Get-Command opencode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)) {
    Add-ReparoNpmPrefixToPathForOpencode
}
$npm = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$opencode = Get-Command opencode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $npm) {
    Write-Host '[SKIP] Opencode: npm not found; use the installer or package manager that owns OpenCode.'
    exit 0
}
if (Get-Process -Name opencode,opencode2 -ErrorAction SilentlyContinue) {
    Write-Host '[SKIP] Opencode: OpenCode is running (client or background service). Close clients and stop the service, then rerun; Reparo will not terminate sessions.'
    exit 0
}

$package = '@opencode/cli'
if ($opencode) {
    # Only update an npm installation proven to own the active shim. Never force
    # npm onto a standalone, curl, or another package manager's executable.
    $commandDir = Split-Path -Parent $opencode.Source
    if ($env:OS -eq 'Windows_NT') {
        $source='Microsoft.Winget.Source_8wekyb3d8bbwe'
        $leaf="Anomaly.OpenCode_$source"
        $known=Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages\$leaf\opencode.exe"
        if ($opencode.Source -ieq $known) {
            $entry=Get-ItemProperty -LiteralPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$leaf" -ErrorAction SilentlyContinue
            if ($entry.WinGetSourceIdentifier -eq $source -and $entry.WinGetInstallerType -eq 'portable' -and
                $entry.DisplayVersion -match '^\d+\.\d+\.\d+$') {
                Write-Host "[OWNER] OpenCode $($entry.DisplayVersion) belongs to WinGet (Anomaly.OpenCode). Use the WinGet package result. No npm replacement."
                exit 0
            }
        }
    }
    $prefix = if ($env:OS -eq 'Windows_NT') { $commandDir } else { Split-Path -Parent $commandDir }
    $moduleRoot = if ($env:OS -eq 'Windows_NT') { Join-Path $prefix 'node_modules' } else { Join-Path $prefix 'lib/node_modules' }
    $shim = if ($opencode.Source -match '\.(cmd|ps1)$') { Get-Content -LiteralPath $opencode.Source -Raw } else { '' }
    $target = (Get-Item -LiteralPath $opencode.Source).Target
    $owner = $null
    foreach ($candidate in @('@opencode/cli', 'opencode-ai')) {
        $packageDir = Join-Path $moduleRoot $candidate
        $marker = 'node_modules[\\/]' + [regex]::Escape($candidate).Replace('/', '[\\/]') + '[\\/]'
        if ((Test-Path -LiteralPath (Join-Path $packageDir 'package.json')) -and
            ($shim -match $marker -or ($target -and [string]$target -match $marker))) {
            $owner = $candidate
            break
        }
    }
    if (-not $owner) {
        Write-Host "[SKIP] Opencode: $($opencode.Source) is not a recognized npm-owned command; update it through its owning installer or package manager."
        exit 0
    }
    $package = $owner
    Write-Host "Active opencode before update: $($opencode.Source)"
}
else {
    $prefixOutput = @(Invoke-ReparoOpencodeNative -FilePath $npm.Source -Arguments @('config', 'get', 'prefix'))
    $prefix = $prefixOutput | Select-Object -First 1
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($prefix)) { throw 'Cannot determine the npm global prefix.' }
    $prefix = $prefix.Trim()
    Write-Host '[SKIP] Opencode: absent optional tool; no installation requested.'
    exit 0
}
if ($lockedPackages -contains $package -or $lockedPackages -contains '@opencode/cli') {
    Write-Host "[SKIP] Opencode: locked npm package: $package"
    exit 0
}

if ($package -eq 'opencode-ai') { Write-Host '[SKIP] Opencode: V1 ownership retained; migration requires explicit scope.'; exit 0 }
if ($package -ne 'opencode-ai') {
    Write-Host "Updating $package in owning npm prefix: $prefix"
    Invoke-ReparoOpencodeNative -FilePath $npm.Source -Arguments @('install', '--global', '--prefix', $prefix, "$package@latest", "--allow-scripts=$package", '--ignore-scripts=false')
    if ($LASTEXITCODE -ne 0) { throw "npm install for $package failed with exit code $LASTEXITCODE" }
}
if (-not (Get-Command opencode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)) {
    Add-ReparoNpmPrefixToPathForOpencode
}
$opencode = Get-Command opencode -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $opencode) { throw 'opencode is unavailable after npm installation.' }
$versionOutput = @(Invoke-ReparoOpencodeNative -FilePath $opencode.Source -Arguments @('--version'))
$afterVersion = $versionOutput | Select-Object -First 1
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($afterVersion)) { throw 'opencode --version failed after npm installation.' }
Write-Host "Active opencode after update: $($opencode.Source) $afterVersion"

exit 0
'@
    $template.Replace('__LOCKED_PACKAGES__', $lockedLiteral)
}

$lockedNpmIds = @(Get-ReparoLockedPackageIds -Method 'npm')
$opencodeCommand = New-ReparoOpencodeUpdateCommand -LockedPackages $lockedNpmIds
if ($lockedNpmIds.Count -gt 0) {
    $npmCommand = New-ReparoNpmUpdateCommand -LockedPackages $lockedNpmIds
    Add-ReparoSummaryNote ("npm version locks active; excluding: {0}" -f ($lockedNpmIds -join ', '))
}
else {
    $npmCommand = New-ReparoNpmUpdateCommand
}
Invoke-ReparoCommandStep -Section 'Npm' -PresenceCmd 'npm' -Command $npmCommand
Invoke-ReparoCommandStep -Section 'Opencode' -PresenceCmd '' -Command $opencodeCommand
Invoke-ReparoCommandStep -Section 'Pnpm' -PresenceCmd 'pnpm' -Command 'pnpm add -g pnpm@latest; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; pnpm update -g'
Invoke-ReparoCommandStep -Section 'Yarn' -PresenceCmd 'yarn' -Command 'yarn global upgrade'
$lockedDotNetIds = @(Get-ReparoLockedPackageIds -Method 'dotnet')
$dotNetLockLiteral = '@({0})' -f ((@($lockedDotNetIds | ForEach-Object { ConvertTo-ReparoPowerShellLiteral -Value $_ }) -join ', '))
if ($lockedDotNetIds.Count -gt 0) {
    Add-ReparoSummaryNote (".NET tool version locks active; excluding: {0}" -f ($lockedDotNetIds -join ', '))
}
Invoke-ReparoCommandStep -Section 'DotNet' -PresenceCmd 'dotnet' -Command @"
`$ErrorActionPreference = 'Stop'
`$lockedPackages = $dotNetLockLiteral
function ConvertFrom-ReparoGlobalTools { ${function:ConvertFrom-ReparoGlobalTools} }
function Get-ReparoGlobalTools { ${function:Get-ReparoGlobalTools} }
`$toolIds = @(Get-ReparoGlobalTools | Select-Object -ExpandProperty Id -Unique)
if (-not `$toolIds -or `$toolIds.Count -eq 0) {
    Write-Host 'No global dotnet tools found.'
}
else {
    foreach (`$tool in `$toolIds) {
        Stop-ReparoAtSafeBoundary 'between dotnet tool updates'
        if (`$lockedPackages -contains `$tool) {
            Write-Host "Skipping locked .NET tool: `$tool"
            continue
        }

        dotnet tool update --global `$tool
        if (`$LASTEXITCODE -ne 0) {
            throw "Failed updating dotnet tool: `$tool"
        }
    }
}
"@
Invoke-ReparoCommandStep -Section 'Rust' -PresenceCmd 'rustup' -Command 'rustup update'
Invoke-ReparoCommandStep -Section 'CargoBins' -PresenceCmd 'cargo-install-update' -Command 'cargo-install-update -a'
Invoke-ReparoCommandStep -Section 'Conda' -PresenceCmd 'conda' -Command 'conda update -n base conda -y; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; conda update --all -y'
Invoke-ReparoCommandStep -Section 'Gem' -PresenceCmd 'gem' -Command 'gem update --system; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; gem update'
Invoke-ReparoCommandStep -Section 'Composer' -PresenceCmd 'composer' -Command 'composer self-update; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; composer global update'
Invoke-ReparoCommandStep -Section 'Wsl' -PresenceCmd 'wsl' -Command 'wsl --update'
if (Test-ReparoSectionSelected 'WslApt') { Invoke-ReparoWslApt }

Invoke-ReparoWindowsFeatureUpdate

if (Test-ReparoSectionSelected 'WindowsUpdate') {
    if (-not (Test-Admin)) {
        Write-Skip 'WindowsUpdate requested but shell is not elevated; skipping.'
        Write-ReparoLog '[SKIP] WindowsUpdate requested but shell is not elevated'
        Add-ReparoSummaryRecord -Bucket Skipped -Software 'WindowsUpdate' -Version '-' -Method 'PSWindowsUpdate' -Reason 'Administrator privileges required for Windows Update. The shell is not elevated.'
    }
    else {
        $hasWindowsUpdate = [bool](Get-Command Get-WindowsUpdate -ErrorAction SilentlyContinue)
        Write-ReparoLog ("[CHECK] Get-WindowsUpdate present: {0}" -f $hasWindowsUpdate)

        if (-not $hasWindowsUpdate) {
            Write-ReparoLog '[ACTION] Attempting PSWindowsUpdate bootstrap from PSGallery.'
        }

        if ($hasWindowsUpdate -or (Ensure-ReparoPSWindowsUpdate)) {
            Write-Info 'WindowsUpdate started; update status will print as PSWindowsUpdate reports it. A heartbeat prints every 60 seconds while it is active.'
            Write-ReparoLog '[INFO] WindowsUpdate started; console heartbeat enabled every 60 seconds while active.'
            # Re-evaluate the local role and reboot state only after results are saved.
            if ($AllowReboot) {
                Write-ReparoLog '[INFO] WindowsUpdate reboot deferred to the end of the run.'
                $windowsUpdateCommand = New-ReparoWindowsUpdateCommand -DirectOnWsus:$Force
            }
            else {
                Write-ReparoLog '[INFO] WindowsUpdate reboot handling: defaulting to -IgnoreReboot.'
                $windowsUpdateCommand = New-ReparoWindowsUpdateCommand -DirectOnWsus:$Force
            }

            Invoke-ReparoCommandStep -Section 'WindowsUpdate' -PresenceCmd '' -Command $windowsUpdateCommand -TimeoutSeconds $WindowsUpdateTimeoutSeconds
            if (Test-ReparoPendingReboot) {
                Write-ReparoLog '[WARN] Windows indicates a reboot is pending after WindowsUpdate.'
                $script:ReparoPendingRebootDetected = $true
            }
        }
        else {
            Write-Skip 'PSWindowsUpdate module not found and bootstrap failed; skipping Windows Update.'
            Write-ReparoLog '[SKIP] PSWindowsUpdate module not found and bootstrap failed'
            Add-ReparoSummaryRecord -Bucket Skipped -Software 'WindowsUpdate' -Version '-' -Method 'PSWindowsUpdate' -Reason 'module not found and bootstrap failed'
        }
    }
}

Invoke-ReparoSteamGameUpdates

if (-not $script:ReparoPendingRebootDetected) {
    $script:ReparoPendingRebootDetected = [bool](Test-ReparoPendingReboot)
}

if ($script:ReparoPendingRebootDetected) {
    $pendingRebootMessage = if ($script:ReparoIsWindows) { 'Windows indicates a reboot is pending.' } else { 'Linux indicates a reboot is pending.' }
    Write-Warning $pendingRebootMessage
    Write-ReparoLog ("[WARN] {0}" -f $pendingRebootMessage)
    Add-ReparoSummaryNote $pendingRebootMessage
    Write-ReparoEventLog -EventId 1300 -EntryType Warning -Message @"
Reparo detected a pending reboot.

Computer: $env:COMPUTERNAME
PID: $PID
AllowReboot: $AllowReboot
ForceReboot: $ForceReboot
ForceShutdown: $ForceShutdown
Mode: $mode
Log: $script:ReparoLogPath
"@
}

if ($SignOut) {
    Add-ReparoSummaryNote ("Post-run action: request Windows sign-out for invoking desktop session {0} after reporting; applications are not forced closed." -f $script:ReparoSignOutContext.SessionId)
}
Write-ReparoLog '[MAINTENANCE-RUN] parent execution finished'
Write-ReparoLog ("=== reparo end: {0} ===" -f (Get-Date))
if ($script:ReparoSummary['Failed'].Count -gt 0) {
    $script:ReparoFinalStatus = 'FAILED'
}
elseif ($Preview) {
    $script:ReparoFinalStatus = 'PREVIEW'
}
else {
    $script:ReparoFinalStatus = 'COMPLETE'
}

if ($Preview) {
    Write-Info 'Preview only. Run without -Preview to execute.'
}

Finalize-ReparoLogFile -Status $script:ReparoFinalStatus
$outcomeLedger = Get-ReparoOutcomeLedger
$outcomeLedger.consequences.os_reboot = if ($rebootBefore) { 'pre-existing' } elseif ($script:ReparoPendingRebootDetected) { 'new' } elseif ($script:ReparoRebootProbeFailed) { 'unknown' } else { 'not-observed' }
$script:ReparoPowerFailed=$false
$script:ReparoPowerReceipt=$null
try { Write-ReparoRepairSummary } catch { [Console]::Error.WriteLine('Reparo summary unavailable; inspect durable receipts: ' + $_.Exception.Message) }
Write-ReparoNinjaMaintenanceActivity -Mode $mode -Status $script:ReparoFinalStatus

$eventEntryType = if ($script:ReparoFinalStatus -eq 'FAILED') { 'Error' } elseif ($script:ReparoFinalStatus -eq 'PREVIEW') { 'Warning' } else { 'Information' }
$eventId = if ($script:ReparoFinalStatus -eq 'FAILED') { 1002 } elseif ($script:ReparoFinalStatus -eq 'PREVIEW') { 1003 } else { 1001 }
$failedSummary = if ($script:ReparoSummary['Failed'].Count -gt 0) {
    (($script:ReparoSummary['Failed'] | ForEach-Object { "{0} ({1})" -f $_.Software, $_.Reason }) -join '; ')
}
else {
    'None'
}

Write-ReparoEventLog -EventId $eventId -EntryType $eventEntryType -Message @"
Reparo run finished.

Computer: $env:COMPUTERNAME
PID: $PID
Version: $script:ReparoVersion
Mode: $mode
Status: $script:ReparoFinalStatus
Updated: $($script:ReparoSummary['Updated'].Count)
Skipped: $($script:ReparoSummary['Skipped'].Count)
Failed: $($script:ReparoSummary['Failed'].Count)
Pending: $($script:ReparoSummary['Pending'].Count)
FailedSummary: $failedSummary
Log: $script:ReparoLogPath
"@

if ($Tail) {
    Write-Host ''
    Write-ReparoConsole 'Log tail' Magenta

    if (Test-Path -LiteralPath $script:ReparoLogPath) {
        try {
            Get-Content -LiteralPath $script:ReparoLogPath -Tail $TailLines
        }
        catch {
            Write-Warning "Unable to tail log file '$script:ReparoLogPath': $($_.Exception.Message)"
        }
    }
    else {
        Write-Warning "Log file not found: $script:ReparoLogPath"
    }
}

try {
    if (-not $Preview -and $env:REPARO_REPORT_SKIP -ne '1' -and $env:REPARO_REGISTRY_DISABLE -ne '1') {
        $registryMaintenanceOutcome = if ($script:ReparoFinalStatus -eq 'FAILED') { 'failed' } elseif ($script:ReparoMaintenanceBlocked -or $script:ReparoSummary['Pending'].Count -gt 0) { 'unknown' } elseif ($script:ReparoSummary['Updated'].Count -gt 0) { 'succeeded' } else { 'unchanged' }
        $maintenanceOperation = @{
            previous_version = $null; current_version = $script:ReparoVersion; outcome = $registryMaintenanceOutcome
            attempted_at = $null; duration_ms = $(if ($script:ReparoRegistryRunClock) { [long]$script:ReparoRegistryRunClock.ElapsedMilliseconds } else { $null })
            failure_stage = $(if ($script:ReparoFinalStatus -eq 'FAILED') { 'maintenance' } else { $null }); source = 'unknown'
            maintenance = (Get-ReparoRegistryMaintenance -Summary $script:ReparoSummary)
        }
        if ($script:ReparoMaintenanceDiagnostics -and (Test-ReparoShareDiagnostics)) {
            $maintenanceOperation.diagnostics = $script:ReparoMaintenanceDiagnostics
        }
        Invoke-ReparoRegistry -EventType maintenance -Operation $maintenanceOperation
    }
} catch { } # Collection/serialization itself is optional, not just delivery.
Invoke-ReparoReporting -EventType maintenance_summary -Data @{
    outcome = $(if ($script:ReparoFinalStatus -eq 'FAILED') { 'failed' } elseif ($Preview) { 'preview' } elseif ($script:ReparoMaintenanceBlocked -or $script:ReparoSummary['Pending'].Count -gt 0) { 'unknown' } elseif ($script:ReparoSummary['Updated'].Count -gt 0) { 'succeeded' } else { 'unchanged' })
    updated = $script:ReparoSummary['Updated'].Count; skipped = $script:ReparoSummary['Skipped'].Count; failed = $script:ReparoSummary['Failed'].Count; duration_ms = $null
}
if ($AllowReboot -and !$ForceShutdown -and !$ForceReboot -and !$Preview -and
    ($script:ReparoPendingRebootDetected -or $rebootBefore -or $outcomeLedger.consequences.installer_restart -eq 'required')) {
    $ForceReboot=$true
}
Invoke-ReparoForcedReboot
Invoke-ReparoForcedShutdown
try {
    Invoke-ReparoSignOut
}
catch {
    Write-Fail $_.Exception.Message
    Write-ReparoLog ("[SIGNOUT-FAILED] {0}" -f $_.Exception.Message)
    exit 1
}
if ($script:ReparoFinalStatus -eq 'FAILED' -or $script:ReparoPowerFailed) {
    exit 1
}
