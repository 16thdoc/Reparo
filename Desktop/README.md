# Reparo Desktop 2.0.0-preview.2

The Windows preview pairs an opt-in WPF application with its own copy of the
CLI engine. The existing **reparo** command and its release channel keep their
original paths. The desktop package has its own build number. The CLI still
prints the 1.4.4.15 base version alongside the preview number.

## Use the pilot

Run these commands in a signed-in Windows desktop terminal.

~~~powershell
reparo2 -Version
reparo2 -Gui
reparo2 -Tray Status
reparo2 -Tray Enable
reparo2 -Tray Disable
~~~

Enable starts the seal and adds a Run entry for the current user. Disable removes
only the matching entry. A tray-free installation doesn't start a resident
process. Opening the window manually checks for updates once. An elevated
terminal delegates desktop controls to its verified standard user in the same
session. Session zero and ambiguous users cannot open a desktop. Status reports
the startup setting. Windows may put the icon in its overflow area.

Left-click the seal to open the ledger. The context menu offers a check, regular
and forced updates, a separate Force action allowing a reboot, Windows only,
third-party only and exit until the next sign-in. Every maintenance action has
a confirmation dialog. The dashboard initially selects Force for selected apps
and Update all. The Windows-only action always uses the ordinary Windows lane.
Force can discard unsaved work. It never grants reboot permission on its own.

~~~powershell
reparo2 -App winget:Mozilla.Firefox -Preview
reparo2 -App winget:Mozilla.Firefox,msstore:9N0DX20HK701 -Force -Preview
reparo2 -ThirdParty -Preview
~~~

For live maintenance omit the preview switch. A selected app must still be a
unique match in its exact source. Missing packages, locks, protected apps and
runtime hosts are skipped. WinGet rows requiring explicit selection are excluded
from a bulk run. The third-party shortcut covers WinGet, Microsoft Store,
Chocolatey and Scoop. Update all uses the CLI's wider policy including Windows.
Review the selected targets and scope before confirming. Machine-wide actions
request Windows elevation. Selected apps start in the signed-in user context.
A forced close requests a graceful exit first and waits five seconds before
terminating a verified matching desktop process. No timer option is enabled.

## Read the seal

The tray checks at launch and every six hours while running. Check now refreshes
immediately. Discovery reads WinGet and Microsoft Store availability, the local
Windows Update cache and the two Windows pending-restart markers used by Reparo.
This is a count of those sources. It excludes development toolchains and WSL.
Unrecognized or incomplete checks display a partial result. A cached Windows
count can lag Microsoft. The tray never installs a package during a check.

The burgundy seal means clear, gold means updates, a traveling sparkle means
checking and a closing seam means updating. Orange indicates a pending restart,
red asks you to review the last result, and a question mark indicates missing
information. An active action takes priority, followed by failures, a restart
and available updates. Hover text keeps both counts and reboot status accessible.

Both notification checkboxes default to off. They apply independently when the
tray is enabled. Updates trigger a balloon for the initial positive count or a
count increase. A pending restart triggers one on detection. Repeat checks of
unchanged state stay quiet during that session. Counts, time and scan status
are local to the user in %LOCALAPPDATA%\Reparo\Desktop\status.json. Preferences
are under HKCU\Software\Reparo\Desktop.

The console lists individual app results by source and groups confirmed WSL
dependency changes by distribution. It distinguishes updater reports from
observed version changes. Failures, skips and pending work remain separate.
Raw receipts keep command diagnostics. The short repair handoff remains available.
An inaccessible result requires inspecting the logs before retrying.

## Build and verify

Use the .NET 10 SDK on Windows x64 from the repository root. These checks render
the real dashboard offscreen with fixture data. They do not show a tray or
request live maintenance.

~~~powershell
dotnet build Tests\Desktop\Reparo.Desktop.Checks.csproj -c Release
.\Tests\Desktop\bin\Release\net10.0-windows\Reparo.Desktop.Checks.exe "$env:TEMP\reparo-preview.png"
powershell.exe -NoProfile -File Tests\Test-ReparoDesktop.ps1
pwsh.exe -NoProfile -File Tests\Test-ReparoDesktop.ps1
~~~

Run the Windows and Linux profiles in [local checks](../docs/local-checks.md).
The Windows desktop, Store selection, Explorer session boundary and tray are
Windows-specific. The PowerShell renderer is shared with that runner's Linux
path. The standalone native Linux client, its reporting and cron stay on their
existing release. The production manifest stays unchanged. The candidate
manifest pins the CLI source separately.

## Isolated installation

The pilot requires an existing stable CLI and the x64 .NET 10 Windows Desktop
Runtime. Package the five files from the desktop build at the root of a ZIP.

~~~powershell
$bin = Resolve-Path Desktop\bin\Release\net10.0-windows
$names = 'Reparo.Desktop.exe','Reparo.Desktop.dll','Reparo.Desktop.runtimeconfig.json','Reparo.Desktop.deps.json','Reparo.ps1'
$files = $names | ForEach-Object { Join-Path $bin $_ }
Compress-Archive -LiteralPath $files -DestinationPath .\preview.zip
Get-FileHash .\preview.zip -Algorithm SHA256
~~~

Use the digest recorded by the trusted build to verify the package at the
destination. Run the following in an elevated Windows PowerShell session.

~~~powershell
.\deploy\Install-ReparoDesktopPreview.ps1 -Archive .\preview.zip -Sha256 $expectedDigest
~~~

The installer refuses occupied targets. It adds Program Files\Reparo Desktop
Preview and a separate reparo2.cmd in the existing stable bin directory. It keeps
a protected install receipt and the verified archive. It does not enable startup.
Use the stable command for installation, scheduling and self-update. The Tuesday
job does not distribute this pilot.

For rollback, disable the tray for each enrolled user, exit the preview and
verify there are no active workers. Check every installed file against the
receipt, then archive the verified preview folder and only its reparo2.cmd shim
outside the command path. Keep user settings, version locks, logs, production
files and scheduled tasks intact. The pilot does not implement an MSI lifecycle.
