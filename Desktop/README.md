# Reparo Desktop 2.0.0-preview.7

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
reparo2 -StartWithWindows Enable
reparo2 -StartWithWindows Disable
reparo2 -StartWithWindows Status
~~~

The tray and Start with Windows are independent per-user settings. Enabling
the tray shows the seal immediately. Start with Windows adds a sign-in entry
for this account. With just startup enabled the dashboard opens at sign-in.
With both enabled the seal starts quietly. Disabling the tray keeps the startup
choice. A matching earlier pilot entry initializes both preferences to on.
Fresh accounts start with both off. Windows may put the icon in its overflow
area. An elevated terminal routes controls through the signed-in user's
standard desktop session. Session zero cannot open the desktop.

On first use choose Manual, Monitor or Automatic. Monitor turns on the tray.
Start with Windows is a separate toggle. Automatic opens the schedule for
review. Closing the dashboard hides it when Close to system tray is on.
An active update continues if the window closes or the tray is disabled.

Left-click the seal to open the ledger. Right-click to check, update, force,
allow a restart with Force, run Catch Up, limit to Windows or apps, snooze
alerts, view history, edit settings or toggle Start with Windows. Exit until
next sign-in leaves both preferences intact. With startup off it reads Exit
Reparo. Disable system tray persists until you turn it back on. Neither exit
stops a scheduled job or cancels maintenance.

Interactive updates ask for confirmation. Force starts on in the dashboard
and can discard unsaved work. Windows only always uses the normal Windows
lane. Settings → Updates has separate restart toggles for Catch Up and
Force All. Both start off, even on upgrades from the shared switch. Catch Up
uses its own restart limit in the dashboard and tray. Ordinary updates,
selected apps and the schedule never inherit either toggle. The regular Update and Force update tray actions keep
automatic restarts off. Select the separate reboot action to opt in there.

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
Review the selected targets and scope before confirming. Updates from the
dashboard and tray run with the signed-in user's current permissions. There is
no automatic elevation. The Reparo confirmation for an interactive action stays.
A forced close requests a graceful exit first and waits five seconds before
terminating a verified matching desktop process. No timer option is enabled.

### Updates without UAC prompts

Open **View results** for skipped work and suggested actions. Windows Update,
Catch Up and cancellation need an administrator. The dashboard shows the
corresponding command without launching a worker. Use an already elevated
terminal for those actions. Standard-account Force runs cannot grant restart
permission. Existing authorized scheduled runs retain their permissions.

The Windows preview checks for an exact user-scoped WinGet upgrade and
installer type before closing an app. It allows portable, MSIX and Store
packages through this path and constrains the upgrade to the verified type
and scope. Unclear results and other installers are left for review.
Dependency installation is disabled for these user upgrades. WinGet cannot fall back to an
unrestricted install. This also applies to retries in a standard-user worker.
The preview skips machine servicing, WinGet repair and unverified Scoop
scripts from a standard account. Check the publisher's requirements before
retrying skipped packages. An already elevated administrator can run
**reparo2 -Update** or select an exact app there.

Windows UAC policy is unchanged. An independent publisher's installer or
custom package script can still have its own prompts. The separate machine
installer requires administrator approval. The stable CLI and native Linux
runner keep their existing permission models.

## Read the seal

Opening Reparo checks once. Automatic checks default to every six hours while running. Choose 1, 3, 6, 12 or 24 hours or turn the timer off. Check now refreshes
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

Both notification toggles default to off. They apply independently when the
tray is enabled. Updates trigger a balloon for the initial positive count or a
count increase. A pending restart triggers one on detection. Repeat checks of
unchanged state stay quiet during that session. Snooze for one hour, four hours, until tomorrow or indefinitely. Resume in Settings or the tray menu. Counts, time and scan status
are local to the user in %LOCALAPPDATA%\Reparo\Desktop\status.json. Preferences
are under HKCU\Software\Reparo\Desktop.

The console lists individual app results by source and groups confirmed WSL
dependency changes by distribution. It distinguishes updater reports from
observed version changes. Failures, skips and pending work remain separate.
Raw receipts keep command diagnostics. The short repair handoff remains available.
An inaccessible result requires inspecting the logs before retrying.

## History and exclusions

History reads final machine and per-user reports plus protected maintenance
logs. New receipts include installed and offered versions where supplied by
the manager. Reported success and independently confirmed changes remain
distinct. Right-click an app to skip the next matching run, ignore the
offered version, turn off automatic updates or restore them. One skipped run
includes all its Catch Up passes. Settings can restore rules for apps that
are no longer listed. Rules follow the exact WinGet or Store source and ID
for this user across preview bulk actions. Explicit CLI selection, unrelated
package managers, the stable CLI and vendor self-updaters are separate.
Machine version locks and publisher protections still apply.

## Catch Up

From an elevated Windows terminal in your own signed-in session, run one of
the following. Preview creates no job, task or restart.

~~~powershell
reparo2 -CatchUp -Preview
reparo2 -CatchUp
reparo2 -CatchUp -Force -AllowReboot -MaxReboots 3
reparo2 -CatchUpStatus
reparo2 -CancelCatchUp
~~~

Every pass runs the full standard Update or the explicitly selected Force
scope, including Windows and third-party applications. Force has a broader
set of managers. An existing pending reboot can require a restart before the
first pass. When a restart is needed, a temporary task resumes at the same
administrator's next sign-in after a new boot. The task uses an interactive
token. Reparo never stores a password or enables automatic sign-in. It works
independently of the tray and the dashboard startup switch.

Without -AllowReboot restart manually. With permission, the controller offers
a 60-second restart warning. Cancel there to defer the restart. Cancel Catch
Up in the dashboard shows the administrator command to stop after an active installer pass. A blocked
restart may need manual action. The default limit is five restarts. Use
-MaxReboots with -AllowReboot for a limit of one to ten. A job stops at ten
passes, expires after 24 hours, checks the installation hashes and refuses to
repeat identical changes. A failed, blocked, unresolved or incomplete receipt
ends the loop for review. A clean pass means no further reported changes in
the checked sources. Review skipped items and partial results in History.
Unrecognized localized source output can require manual review. Check status
and inspect active installers after an interruption before cancelling or
starting another run. Protected checkpoints and pass logs live under
%ProgramFiles%\Reparo Maintenance.

## Daily maintenance

Scheduling starts off. Choose a local start time and a 30-minute to six-hour
window. Changing or removing the schedule shows a command for the same
account's administrator PowerShell window. Run it there, then save again
to verify the change. Reparo does not launch an elevation prompt. Scheduling registers a
separate daily Windows task for the signed-in user. A missed run waits until
the next scheduled time. Each run makes a single full pass. Force and automatic
reboot are two additional opt-ins, both initially off. A running installer
may finish outside the window. Reparo checks the deadline again before
requesting a restart. The schedule operates independently of the system tray.
Turn off scheduling in Settings to remove the task.

## Development builds

Use `reparo -n` in a fresh elevated Windows terminal to explicitly install or
update the development desktop. The installer puts a small command router in
the protected desktop bin directory at the front of machine PATH. It handles
only `-n`, forwarding all other commands to the existing stable CLI. The
scheduled Tuesday task still runs that stable script directly with `-New`.
`reparo2` remains the desktop CLI. A separate scheduled preview check can
recognize the verified manual build without downgrading or following edge.
Uninstalling the MSI removes the router and its PATH entry.

Settings → Updates has separate restart controls. Settings → Schedule offers
30, 60, 90, 120 (default), 180, 240 or 360 minutes. The display shows the local
end time including midnight crossings. A running pass finishes after cutoff,
and an automatic restart cannot start late.

## Installer and rollback

Run Reparo-2.0.0-preview.7-Setup-x64.exe on Windows x64. Close the preview and
exit the seal first. The unsigned EXE requires administrator approval, carries
a self-contained .NET desktop app and installs its embedded MSI. A recognized
unmanaged Preview 2 is backed up before migration. Unknown contents block
migration. A managed preview can upgrade in place. Open a new terminal for
the separate reparo2 command, or launch Reparo Desktop Preview from Start.
The stable reparo command and its Tuesday self-update remain separate.

Before uninstalling, turn off scheduled maintenance, cancel any Catch Up job,
disable Start with Windows and the tray for each enrolled account, wait for
workers and exit the preview. Remove Reparo Desktop Preview from Installed
Apps. Personal settings, logs and migration backups are retained. To return
to an earlier managed preview, uninstall first and use its original installer.

## Build and verify

Use the .NET 10 SDK on Windows x64 from the repository root. These checks render
the real dashboard offscreen with fixture data. They do not show a tray or
request live maintenance.

~~~powershell
dotnet build Tests\Desktop\Reparo.Desktop.Checks.csproj -c Release
.\Tests\Desktop\bin\Release\net10.0-windows\Reparo.Desktop.Checks.exe "$env:TEMP\reparo-preview.png"
powershell.exe -NoProfile -File Tests\Test-ReparoDesktop.ps1
pwsh.exe -NoProfile -File Tests\Test-ReparoDesktop.ps1
powershell.exe -NoProfile -File Tests\Test-ReparoCatchUp.ps1
pwsh.exe -NoProfile -File Tests\Test-ReparoCatchUp.ps1
~~~

Run the Windows and Linux profiles in [local checks](../docs/local-checks.md).
The Windows desktop, Store selection, Explorer session boundary and tray are
Windows-specific. The PowerShell renderer is shared with that runner's Linux
path. The standalone native Linux client, its reporting and cron stay on their
existing release. The production manifest stays unchanged. The candidate
manifest pins the CLI source separately.

## Package the preview

Use the WiX 5.0.2 CLI and an empty output path. Build.ps1 publishes a
self-contained win-x64 application, packages the MSI and embeds it in the EXE.
Use --verify to check the embedded payload without installing. The preview
uses internal MSI version 1.99.7 so a future stable 2.0 upgrade remains possible.

~~~powershell
.\deploy\DesktopSetup\Build.ps1 -Output C:\Build\Reparo4 -Wix C:\Tools\wix.exe
~~~
