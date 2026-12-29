# Reparo 2.0.1 RC9

## RC9 changes

- Intentional exclusions and version locks stay in the run history with their
  reasons. When a completed run only skipped apps by policy, the tray shows
  current updates or reboot status, or the normal seal when nothing is due.
  An unexpected skip during a selected update still needs attention. Failed
  packages, blocked installers and incomplete results still count.
- Right-click the tray icon and choose **Clear tray status** to dismiss the
  current review alert. This removes the exclamation mark and the review text.
  It leaves update counts, reboot reminders, partial scans, exclusions, logs
  and notification settings intact. The action is available when an alert
  is present and Reparo is idle. A later problem raises a new alert.
- Windows records an Excluded flag on each summary row. Only a skipped row
  can represent an intentional exclusion. Older desktop receipts use the
  original Reparo reasons. Native Linux has no Windows notification area
  and keeps its existing update, reporting and scheduling behavior.
- The RC9 banner pairs a landspeeder with the sandtrooper’s line in
  [the Mos Eisley checkpoint scene](https://www.starwars.com/video/move-along-move-along).

## RC8 changes

- **Save work before locking.** On Windows workstations, an explicit **Update
  and restart** or **Update and shut down** can now finish after you lock
  the PC. The same rule covers the tray, one-time **Always restart** and
  **Shut down** plans, and explicit CLI -Reboot and -Shutdown actions.
- Windows can refuse a normal request with
  [error 1271, ERROR_MACHINE_LOCKED](https://learn.microsoft.com/en-us/windows/win32/debug/system-error-codes--1000-1299-).
  RC7 logged that exit and stopped. RC8 checks again for cancellation, completed
  results, workstation role and installer activity. Only a 1271 refusal can
  trigger one more request. Reparo must verify that the current desktop is
  [still locked](https://learn.microsoft.com/en-us/windows/win32/api/wtsapi32/ns-wtsapi32-wtsinfoex_level1_w)
  and belongs to the caller. A second session, even a disconnected one,
  or an unknown session state prevents the retry.
- The retry uses [InitiateShutdownW with SHUTDOWN_FORCE_SELF](https://learn.microsoft.com/en-us/windows/win32/api/winreg/nf-winreg-initiateshutdownw).
  Windows can close the caller's apps and discard unsaved changes. Reparo
  never requests forced closure of other users' sessions. The caller needs
  the existing local shutdown right. The desktop logs the decision in
  %LOCALAPPDATA%\Reparo\Desktop\power.log and the CLI uses its run log.
  Windows accepting a request does not establish that a reboot finished.
- Daily maintenance, **Restart if pending**, -AllowReboot, Catch Up and Linux
  retain their existing policies. No unlock, stored password or new task is
  needed. The Windows CLI carries the helper in the standalone script. The
  desktop build extracts the same source without running the script.

## RC7 changes

- The Windows task scheduler now starts the GUI-subsystem Reparo.Background.exe
  for the managed heartbeat, update, Catch Up, daily, continuation and automatic
  update actions. A console program can be handed to Terminal before it reads
  its own switches. The launcher starts a fixed child with no console from the
  outset. See [Windows process creation flags](https://learn.microsoft.com/windows/win32/procthread/process-creation-flags)
  and [terminal selection](https://learn.microsoft.com/windows/terminal/group-policy).
  The registry worker already used no-window creation and redirected streams.
  A headless conhost process alone is insufficient evidence of a visible window.
- Use the setup EXE for upgrades. It migrates only known interactive actions for
  the installing account. It retains triggers, disabled state, run level and
  time limits. The MSI alone installs files and does not coordinate external
  tasks. Management enrollment remains opt-in. Unrelated tasks stay untouched.
  Steam's cross-session task requires the launcher and standard data root.
  Same-session Steam maintenance still runs in place. Service workers and one-time
  plans start Windows-subsystem programs. SYSTEM-only jobs run in session zero.
- The weekly stable job keeps its historical Tuesday identifier for compatibility.
  The schedule is Friday at 11 AM local time. A limited user may not see the
  SYSTEM task. Heartbeats leave its facts unknown when it is inaccessible.
- `reparo -n` and `reparo2 -N` print the public build, outcome and elapsed time.
  `reparo -N -Json` preserves the machine receipt. Native Linux retains its
  existing terminal, package and cron behavior. Its -n switch does not use the
  Windows desktop channel.

## One-time updates and power actions

Choose **Plan** in Reparo or right-click the tray icon. Update and restart and
Update and shut down start immediately. Schedule an update once, now,
after 1 minute to 31 days, or at the next occurrence of a local time.
Presets cover 15 minutes through 4 hours. Pick everything, Windows, apps or
the selected app IDs. Force is independent of the final action. It can close
matching apps. Save your work before enabling it.

The service registers one limited interactive wake trigger for the signed-in
user. Stay signed in. Wake starts enabled and depends on Windows power settings.
A missed start expires after 30 minutes. The tray and dashboard show the next
start with Run now, Edit, +15 minutes and Cancel. Existing recurring maintenance
is separate. No recurring power job is created.

Workstations can stay on, restart if needed, always restart, or shut down.
The last two choices apply even after a package failure or with no pending
restart. Reparo waits for a final log and receipt, checks for active installers,
and offers 30 seconds to cancel from the window or tray. Cancel power action
is also available during installation. Cancelling power leaves updates running.
An unfinished worker, mismatched receipt or missing final log prevents a power
action. A server, domain
controller or unknown computer role stays on. The same installer chooses
the role locally. Per-user power decisions go to the desktop power log.

The Windows CLI also checks the finished receipt and active installers before
handing control to Windows. Press Esc in an interactive console during the
30-second countdown to cancel. Reparo counts down locally because Windows
[implies forced closure for a positive shutdown timeout](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/shutdown).
The first request uses a zero timeout without forced closure. Only the
explicit locked-session case described above permits a forced retry.

RC6 reports incomplete WinGet and Microsoft Store inventories, including
unexpected source, duplicate ID and truncated version rows. Only an exact,
unique offer can enter the queue. A failed inventory command queues nothing
from that source. Retry after correcting the source or connection.

Reparo retries registration checks without rerunning an installer. It records
partial versions and native installer exits, reconciles duplicate wrapper
failures and distinguishes missing optional SDK tools from broken runtimes.
Marauder’s Map can request typed package checks from enrolled pilots by trace.
Sensitive command text, paths and raw logs remain local.

The RC8 banner pairs a Y-wing targeting scope with [Gold Five’s line in A New Hope](https://www.starwars.com/news/15-star-wars-quotes-to-use-in-everyday-life).

Windows desktop automation, WinGet validation and the maintenance service
are Windows-only. Native Linux keeps its existing package manager, service,
and power policies. Both runners share the RC9 identity and banner.

## Verified app updates

RC4 verifies the registered version after an update. A zero exit code alone
cannot mark these packages current. Both the CLI and GUI use the same handlers.

* Edge Stable x64 uses Microsoft's enterprise MSI in place. Reparo checks the
  registered client, file signature, applicable Edge policy, WinGet pins, the
  exact version and matching SHA-256 in WinGet and the [Microsoft release feed](https://edgeupdates.microsoft.com/api/products?view=enterprise).
  Setup runs silently with automatic reboot suppressed. Reparo checks the
  registered version and the actual executable. It never removes the browser.
* Spotify and Plexamp use the signed-in account's registered installation,
  matching signed binary and exact user-scoped WinGet manifest. The standard
  worker checks user, session and token integrity. WinGet verifies the hash.
  Separate machine or legacy copies remain in place.
* ChatGPT and Teams use their registered Windows package family. If a newer
  Store release is already staged, Force can finish [registration for the current account](https://learn.microsoft.com/en-us/powershell/module/appx/add-appxpackage?view=windows-11)
  through Windows, after checking the matching signed family, architecture,
  path, version, active desktop and pins. An old or unreadable registration
  remains a failure. The log records the version Windows actually registered.
* Normal runs defer an open app. With Force, save work and end calls first.
  Reparo requests a graceful close, waits five seconds, and can close verified
  remaining processes in the same account and session. This includes the
  ChatGPT Chrome native host identified by its package manifest. Reparo leaves
  the browser and unrelated extensions alone during a ChatGPT-only update.
  It tries to reopen previously running apps even on installation failure.
  A missing relaunch stays visible. A new app window cannot guarantee recovery
  of unsaved work.
* A separate npm OpenCode CLI installation is checked independently of WinGet.
  The user worker validates the npm prefix, shim, manifest and binary. Linked
  global npm workspaces stay outside automatic mutation.
* The desktop reads package counts from the run receipt. Blocked, unverified
  and failed work stays visible. Telemetry warnings remain available in the log.

Reparo checks the user registration, exact WinGet offer and installer metadata
for portable ZIP upgrades. The constrained offer must match its HTTPS ZIP URL,
version and SHA-256. The standard user worker runs the [WinGet upgrade](https://learn.microsoft.com/windows/package-manager/winget/upgrade)
with that exact ID, source, version, user scope and portable type. WinGet owns
archive extraction and hash validation. Even Force leaves those checks in place.
Ambiguous metadata and unsupported installers stay blocked.

After a WinGet command succeeds, Reparo checks the installed version. An
unchanged or unreadable version stays pending. An application restart is
separate from a Windows reboot. Force can close the signed-in user's registered
Teams package after the normal grace period. Save work and finish calls first.
If activation remains pending, fully quit and reopen the affected app.

For a hash mismatch, wait for a matching installer and package manifest.
History excludes integrity failures from quick retry. The private report carries
the numeric WinGet error and category without the package name or raw output.
The .NET tool inventory reads its warning stream separately. Results group
verified WSL dependency changes by distribution and separate absent optional tools.

The WinGet, MSIX, Windows PowerShell and WPF changes apply to the installed
Windows runner. Native Linux retains its package verification and scheduling
paths and shares the version, quote and art. Run Test-ReparoAppOutcomes.ps1
in Windows PowerShell and PowerShell 7, then the desktop viewer checks and
the isolated installer upgrade before deploying.

## Activity and reporting

The activity strip follows a live process and its creation timestamp. Click the
progress bar or Activity for recent steps and a diagnostic ID. The bar counts
completed positions in a known package queue. Unmeasured phases have no
percentage. History can retry failed apps only by matching the source and
package ID and both versions against eligible offers. Retry starts without force or reboot.
Recheck after interruption. Reparo never replays a saved command line.

Local engine debug logging is on by default in Reparo.
Set REPARO_LOCAL_DEBUG_DISABLE=1 to opt out. Sharing diagnostics remains a
separate choice. The private registry receives bounded diagnostic fields,
never the activity file, raw debug transcript or installer output.
With sharing enabled, the first normal launch of each installed build sends a
health check. Its evidence value covers the maintenance service at that time.
Complete means running, degraded means registered but not running, and
unavailable means the status could not be read. The preview field identifies
the compatibility build number (27 for RC9). The reported engine version is 2.0.1.9. A health check
does not prove that an update succeeded. Raw MSI and startup logs stay local.
The optional Windows Reparo.Map module provides the private management
console. Run `mmap -Help` for offline help or `lumos mmap` in CyberShell.
Use `mmap -Blockers -Device Endor` for the latest full maintenance pass
and subsequent scoped checks, then `mmap -Trace <guid>` for one report.
A heartbeat is not a maintenance result. Linux can report to the same
registry but does not install the Windows console. Package identities
stay local. Fixed reason codes distinguish runtime and installer guards,
npm script policy and active consumers.


Reparo for Windows provides one CLI and an optional WPF app. In a fresh
terminal, `reparo -v` and `reparo2 -Version` identify the same 2.0.1.9 engine,
release candidate 9. The second spelling remains a compatibility alias. Older
open shells may need a fresh machine PATH. Use `Get-Command reparo -All` to
check which command wins. The source line should point into Program Files.

## Use the pilot

Run these commands in a signed-in Windows desktop terminal.

~~~powershell
reparo -Version
reparo -Gui
reparo -Tray Status
reparo -Tray Enable
reparo -Tray Disable
reparo -StartWithWindows Enable
reparo -StartWithWindows Disable
reparo -StartWithWindows Status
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
review. With the tray enabled, **Minimize and close to system tray** hides the
dashboard on either action. Click the seal to restore it. With the tray disabled,
minimize uses the taskbar and closing an idle dashboard exits Reparo.
An active update continues if the window closes or the tray is disabled.

Left-click the seal to open the ledger. Right-click to check, update, force,
allow a restart with Force, run Catch Up, limit to Windows or apps, snooze
alerts, view history, edit settings or toggle Start with Windows. Exit until
next sign-in leaves both preferences intact. With startup off it reads Exit
Reparo. Disable system tray persists until you turn it back on. Neither exit
stops a scheduled job or cancels maintenance.

Clicking an update starts it immediately. Restart choices appear inline.
Force starts on in the dashboard
and can discard unsaved work. Windows only follows Force and never requests
an automatic restart. Settings → Updates has separate restart toggles for Catch Up and
Force All. Both start off, even on upgrades from the shared switch. Catch Up
uses its own restart limit in the dashboard and tray. Ordinary updates,
selected apps and the schedule never inherit either toggle. The regular Update and Force update tray actions keep
automatic restarts off. Select the separate reboot action to opt in there.

~~~powershell
reparo -App winget:Mozilla.Firefox -Preview
reparo -App winget:Mozilla.Firefox,msstore:9N0DX20HK701 -Force -Preview
reparo -ThirdParty -Preview
~~~

For live maintenance omit the preview switch. A selected app must still be a
unique match in its exact source. Missing packages, locks, protected apps and
runtime hosts are skipped. WinGet rows requiring explicit selection are excluded
from a bulk run. The third-party shortcut covers WinGet, Microsoft Store,
Chocolatey and Scoop. Update all uses the CLI's wider policy including Windows.
Review the scope before clicking. Dashboard, retry and tray actions use the
same rule. Hover for details. Cancelling Catch Up lets an active installer finish.
If the maintenance service is unavailable, Reparo reports skipped actions inline.
A forced close requests a graceful exit first and waits five seconds before
terminating a verified matching desktop process. The start delay is separate from this grace period.

### WinGet desktop shortcuts

During a 2.0 update, Reparo checks the exact WinGet ID and installer type before
asking the installer to skip creating a desktop shortcut. This applies to normal
and Force runs. The local command log records the request as `REPARO-SHORTCUT requested`.
Existing links are preserved. For known publishers including Discord, newly created
links matching both the package and target move to %LOCALAPPDATA%\Reparo\Shortcut backups.
Other packages, Store apps,
unrecognized manifests and restricted user installers keep their normal options.

| Package | Installer option |
| --- | --- |
| Firefox and Firefox ESR | [Full installer](https://firefox-source-docs.mozilla.org/browser/installer/windows/installer/FullConfig.html) `/DesktopShortcut=false` or [MSI](https://support.mozilla.org/en-US/kb/deploy-firefox-msi-installers) `DESKTOP_SHORTCUT=false` |
| VS Code and VS Code Insiders | [Inno Setup](https://jrsoftware.org/inno-setup/documentation/topic_setupcmdline.htm) `/MERGETASKS=!desktopicon` for the [desktopicon task](https://github.com/microsoft/vscode/blob/main/build/win32/code.iss) |
| Zoom Workplace | [MSI](https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0064484) `zNoDesktopShortCut=True` |

Only [WinGet's additional installer arguments](https://learn.microsoft.com/en-us/windows/package-manager/winget/upgrade)
are used. The publisher controls the outcome. The tray, Windows machine PATH
and WinGet rules apply to Windows only. Native Linux package handling is unchanged.

### Maintenance service

Setup installs **Reparo Maintenance** with the machine
MSI. Approve setup once as the Windows administrator who will use Reparo.
The desktop and tray stay at standard permissions. The service starts with
Windows even when the tray is hidden. Windows UAC policy stays unchanged.

For dashboard and tray updates, Catch Up, cancellations, schedule changes
and matching `reparo` update commands, the service checks the local caller
against the installing account and installed client. It accepts a fixed set
of requests. No caller-supplied script, executable, URL, owner or output path
is accepted. The service uses Task Scheduler to run the installed worker
in that account's interactive session with the account's highest available
permissions. The temporary job has no triggers or stored password. It is
removed after the result is collected. Package managers run in the signed-in
account. User-only installers still use the restricted standard-user path.
Force, Catch Up and restart permissions remain independent.

Reparo continues eligible work with standard permissions if no service
connection can be established. If the service is busy
or the outcome is uncertain, inspect History before retrying. A publisher's
own installer may still have its own prompts. Reboot permission is dropped
on a standard-only run. Standalone scripts, the stable CLI and native Linux
package managers retain their existing privilege models. Linux has no Windows
service, WinGet catalog or corresponding Parsec Windows installer.

### Check for Reparo updates

**Check for Reparo updates** compares the installed Windows desktop with the
manual development feed used by `reparo -n`. A check needs no elevation and
changes nothing. The installed version stays put if the feed is older.
**Install and reopen** appears only for a verified newer version. This is
independent of application updates, scheduled desktop checks and the weekly
stable channel. The Windows CLI engine and Linux release keep their own version.

The service accepts an offer digest and a one-time ticket. It accepts no
download location or command line from the UI. If the service is unavailable,
Reparo shows repair guidance inline. Active jobs
and other desktop sessions block the upgrade. Reparo rechecks both sources
and verifies the package before asking the original dashboard to exit.
Closing the dashboard alone never authorizes installation. Setup preserves
tray preferences and suppresses restarts. History shows the last desktop
attempt. If setup fails, only a verified original or approved installation
can reopen automatically. Use the retained installer for local repair if
verification fails.

The public label is 2.0.1 RC9, Windows FileVersion and CLI are 2.0.1.9,
and the MSI registration uses 2.0.1.9. The compatibility channel uses
`2.0.0-preview.27` because existing updaters validate that exact grammar.
Internal pilot 21 used 2.0.1.3. Build 22 also handles WinGet clients that
return a full pin list even for exact package queries. Matching or unreadable
pins still block that operation. Use build 27 for acceptance testing.
The setup ProductVersion must match the legacy channel version verbatim.
Build verification checks it before generating a manual offer. Build 15 had
an incompatible ProductVersion and must be installed directly or superseded.

RC4 pairs two lightsabers with Ahsoka Tano's line from [StarWars.com](https://www.starwars.com/news/15-star-wars-quotes-to-use-in-everyday-life).
Windows and Linux use the same quote and artwork.

RC3 pairs the magical eye with “Constant vigilance!” from J. K. Rowling,
*Harry Potter and the Goblet of Fire*, chapter 14. [Quote reference](https://www.hp-lexicon.org/thing/constant-vigilance/).

RC2 shows a trail across Hogwarts and “I solemnly swear that I am up to no good” from
J. K. Rowling, *Harry Potter and the Prisoner of Azkaban*, chapter 10.
See the [official map entry](https://www.harrypotter.com/fact-file/objects/the-marauders-map).

Build 17 pairs starlight with Frodo’s greeting, “A star shines on the hour
of our meeting.” from J. R. R. Tolkien, *The Fellowship of the Ring*, Book I, chapter 3.

Build 16 shows the Doors of Durin with “Speak, friend, and enter.” from
J. R. R. Tolkien, *The Fellowship of the Ring*, Book II, chapter 4.

Build 15 pairs a winding road with Bilbo’s “The Road goes ever on and on”
from J. R. R. Tolkien, *The Fellowship of the Ring*, Book I, chapter 1.

The Windows client compiles the user launcher outside the packaged .NET
runtime directory. A running Parsec client can have two processes. The
reviewed 150-105c DLL in the program's verified directory is accepted only
with the same hash, vendor signature and filename as the selected DLL.
A verified live handoff does not trigger a second launch.

### Publisher updates

WinGet lists Parsec but [its manifest](https://github.com/microsoft/winget-pkgs/blob/master/manifests/p/Parsec/Parsec/150.104.1.0/Parsec.Parsec.installer.yaml)
denies upgrades. Select **Parsec** individually or run
`reparo -App winget:Parsec.Parsec`. Add `-Preview` to see the plan.
Ordinary selection checks the signed runtime and virtual drivers. Ordinary
bulk updates skip Parsec. In this development build, select **Force** or run
`reparo -App winget:Parsec.Parsec -Force`. Forced app passes, including
Force All, use the same Windows-only path when the package is offered.

Close Parsec locally first. Any open client in any session blocks setup,
even under Force. A local desktop, working maintenance privileges, healthy
virtual display and USB devices, and a verified machine installation are
required. Package locks and pins still apply. The reviewed transition covers
the 150-103a client with the 104a loader and service to 150-105c. Unrecognized
builds and ambiguous rows are skipped. This path is specific to the Windows
desktop app. The standalone script and native Linux runner have no
equivalent Windows service, client or virtual driver installation.

Reparo checks the installer hash and signature, locks the settings against
writes, and requests only program files with driver installation disabled.
It reopens Parsec as the desktop user. One startup retry is allowed after
exit 2 with the expected signed client selected. Success requires a verified
loaded client, matching settings, unchanged drivers and a running service.
The temporary decoder capability cache is excluded from the final settings
comparison. A failed verification may leave changed program files. Check
the machine locally before retrying. Reparo never closes Parsec, deletes
user data or initiates a second installation as a fallback.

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

The Status column shows pending offers and calls out new ones between two
complete checks in the same session. Hover for the reason. Click a status
with a matching result to open the run. An **Error**, **Skipped** or
**Blocked** badge follows the exact source, package ID, installed version and
offer. A multiplier counts consecutive matching reports among the 32 most
recent finished runs. Other apps, interrupted runs and runtime protections
without a version do not count. A changed
version clears the earlier result. **Check again** means the manager reported
an update and the same offer is still visible. An active exclusion takes priority.

WinGet, Store and the dedicated Scoop Beszel entry support selection.
Other Scoop items remain read-only when a prior report matches local data.
Discovery never runs the bucket or stops services.

Select PowerShell 7 or run reparo -App winget:Microsoft.PowerShell. The
machine MSI must match the offer. Reparo checks the upstream stable ZIP,
digest, Microsoft signature, activation record and machine PATH. Open shells,
the MSI and explicit executable paths stay unchanged. The desktop ignores
the repeated MSI migration offer only while the managed runtime covers it.

Select Beszel or run reparo -App winget:henrygd.beszel-agent or
reparo -App scoop:beszel-agent according to the installed owner. Force
also allows a brief monitoring interruption. This build supports the reviewed
0.21.2 x64 agent with the matching NSSM wrapper. It checks the service and
owner, runs the package manager as the signed-in standard user, then verifies
the version, executable hash and running child. Locks still apply. Unknown
releases, custom service bindings and unsupported installers require review.
Service credentials and arguments are never copied into the report.

**View results** and **History** share a filterable report. Needs attention
includes errors and known blockers. Technical details preserves the original
reasons, notes, recommended actions and report path. Retry rechecks the
eligible version pair and skips blocked items, exclusions and interrupted runs.
If the structured report is missing or invalid, the saved text remains available.
This is a Windows desktop view of existing local data. Native Linux and the
stable CLI keep their text summaries and release identities.

History reads final machine and per-user reports plus protected maintenance
logs. New receipts include installed and offered versions where supplied by
the manager. Reported success and independently confirmed changes remain
distinct. Right-click an app to skip the next matching run, ignore the
offered version, turn off automatic updates or restore them. One skipped run
includes all its Catch Up passes. Settings can restore rules for apps that
are no longer listed. Rules follow the exact WinGet or Store source and ID
for this user across desktop bulk actions. Explicit CLI selection, unrelated
package managers, the stable CLI and vendor self-updaters are separate.
Machine version locks and publisher protections still apply.

### Locking an app

Right-click a listed WinGet, Store or tracked Scoop app and choose **Lock
installed version**. This holds its current version for this Windows account.
The hold survives newer offers, Force, Catch Up and explicit desktop requests.
If another updater changes the version, Reparo shows the mismatch and leaves
the app alone. Reparo never downgrades it. Use **Unlock or restore updates**
or Settings → Exclusions to remove the hold. Independent 1.x commands and
other updaters do not read the desktop rules.

Search by name, ID, source or version. Filter by status, or turn on **Hide
excluded** to remember the choice. **Excluded** and **Locked** can still
reveal those entries. Hidden rows lose their checkmarks. Select all applies
to visible eligible apps. Update all keeps its full scope and respects locks.

For failed Windows scans, downloads and installations, View results includes
the stage and available HRESULT. A policy refusal is a distinct blocker.
The report groups issues by manager, phase, outcome, reason and numeric code
with a trace ID. A hold counts as a skip. App names, addresses, callback
data and the raw log stay local.

## Catch Up

From an elevated Windows terminal in your own signed-in session, run one of
the following. Preview creates no job, task or restart.

~~~powershell
reparo -CatchUp -Preview
reparo -CatchUp
reparo -CatchUp -Force -AllowReboot -MaxReboots 3
reparo -CatchUpStatus
reparo -CancelCatchUp
~~~

Every pass runs the full standard Update or the explicitly selected Force
scope, including Windows and third-party applications. Force has a broader
set of managers. An existing pending reboot can require a restart before the
first pass. When a restart is needed, a temporary task resumes at the same
administrator's next sign-in after a new boot. The task uses an interactive
token. Reparo never stores a password or enables automatic sign-in. It works
independently of the tray and the dashboard startup switch.

Without -AllowReboot restart manually. With permission, the controller offers
a 30-second restart countdown. Cancel there to defer the restart. Cancel Catch
Up in the dashboard asks the service to stop after the active installer pass. A blocked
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
window. The service applies changes and Reparo verifies the saved schedule.
If the service is unavailable, the settings dialog shows a command for an
administrator PowerShell window. Scheduling registers a
separate daily Windows task for the signed-in user. A missed run waits until
the next scheduled time. Each run makes a single full pass. Force and automatic
reboot are two additional opt-ins, both initially off. A running installer
may finish outside the window. Reparo checks the deadline again before
requesting a restart. The schedule operates independently of the system tray.
Turn off scheduling in Settings to remove the task.

## Manual updates

Run `reparo -N` by itself from a fresh elevated Windows terminal to install
or update Reparo. On a 1.x installation without the short switch,
run `reparo -Latest` once to get the Windows bridge first. The updater
checks the manual GitHub pointer against file.thetechnologist.io and
verifies the installer and installed files. Earlier updaters require the
original `-preview.` version and filename format. The legacy URL serves
the same EXE as the numbered installer. The internal installation path
and IDs remain compatible with earlier versions.

Setup adds the command folder to machine PATH. Both Windows launchers
start the same protected engine for maintenance, status, help and configuration.
`-Update` runs the ordinary pass. `-Force` requests full forced maintenance.
`-WindowsUpdate -Force` stays Windows-only. Only full Force also accepts
`-AllowReboot` in this pair of commands. Use `-Preview` to examine a plan.

`-N` checks the manual app channel. Add `-Json` for the original receipt. `-New` refreshes
the standalone CLI from the reviewed release. `-Latest` reads main and
`-Install` installs an offline standalone copy. These three operations cannot
replace the MSI installation in place. They maintain the standalone target.
Setup migrates the recognized weekly task to run the installed Reparo engine
with `-New`. Its target is still the stable standalone payload. Setup archives
the original standard shim in the protected setup log folder. A weekly refresh
leaves the app in charge of both public command names. After removal of the
app the job uses the standalone script on its next run. The automatic app
channel cannot downgrade a verified newer manual build.

## Force on WSUS clients

Run `reparo -WindowsUpdate -Force` for Windows patches alone. In the
dashboard turn Force on and choose **Windows only**, or choose **Force
Windows only** in the tray. For a normal pass use `reparo -WindowsUpdate`
or turn Force off. A full `reparo -Force` also updates apps and developer
tools and can close applications. A forced Catch Up repeats the override
for each Windows pass.

When WSUS settings indicate a managed update source, Force requests
public Windows Update from the first scan, regardless of server health.
It uses PSWindowsUpdate’s `-WindowsUpdate` for that scan and for each
exact update ID downloaded and installed. The direct scan selects
[assigned, non-optional software](https://learn.microsoft.com/en-us/windows/win32/api/wuapi/nf-wuapi-iupdatesearcher-search).
Reparo does not probe WSUS, edit policy, restart services, or retry the
failed scan on a different source. Windows still enforces
[source policies](https://learn.microsoft.com/en-us/windows/deployment/update/wufb-wsus)
and [Internet restrictions](https://learn.microsoft.com/en-us/windows/deployment/update/waas-wu-settings).
Check the Windows Update notes in results for an override or a blocked
request. Other runs use the configured source. Native Linux has no WSUS
client and retains its existing package sources.

Settings → Updates has separate restart controls. Settings → Schedule offers
30, 60, 90, 120 (default), 180, 240 or 360 minutes. The display shows the local
end time including midnight crossings. A running pass finishes after cutoff,
and an automatic restart cannot start late.

## Installer and rollback

Run Reparo-2.0.1-RC9-Setup-x64.exe on Windows x64. Close the app and
exit the seal first. The unsigned EXE requires administrator approval, carries
a self-contained .NET desktop app and installs its embedded MSI. A recognized
unmanaged Preview 2 is backed up before migration. Unknown contents block
migration. A managed preview can upgrade in place. Open a new terminal for
the reparo command, or launch Reparo from Start.
### Moving the Windows app

RC2 moves the managed application, its service image and both command
launchers into %ProgramFiles%\Reparo. Run the setup EXE or use reparo -N
from the previous managed installation. Leave the old directory in place
for Setup to handle. Open a new terminal afterward and check reparo -v.
The script source should be %ProgramFiles%\Reparo\Reparo.ps1.

The MSI retains the upgrade family and private registration key. Setup
retargets the installing user's matching sign-in entry, their recognized
daily task and an existing known enrollment client. Custom entries are
preserved. Active continuation jobs must finish first. Weekly CLI updates
still use ProgramData. Enrolled direct installs can recover their manual
receipt only after an exact check of both authorities and installed bytes.

Older update controllers verify every file using the previous name before
they release update.lock. During that check Setup creates temporary NTFS
hard links to the new files. Once the lock is released the helper verifies
file identities and removes only the names it created. It never traverses
a junction or deletes an unknown directory tree. Direct upgrades without
the old controller skip this step. If a previous location remains, check
readback.error in the latest receipt under %ProgramFiles%\Reparo Setup
and preserve any unfamiliar files for review. Previous logs remain in
their original receipt folders.

### Service startup

Use the EXE for setup. An MSI transaction registers the automatic service.
After commit the EXE verifies its path, image hash, account and owner, then
requests one start and checks for a running service. The raw MSI does not
perform that immediate start. This avoids rolling the desktop back when
Windows times out waiting for the service during installation. A failed
start leaves the desktop installed. Setup shows a warning and returns a
nonzero result even in quiet mode. Check `service-start.log` alongside
`install.log` in the setup receipt folder, then review System and Application
events for Reparo. Resolve the cause before choosing Repair. The installer
never changes machine-wide service timeouts or reboots the PC.

### Weekly schedule

The EXE migrates a recognized weekly `-New` job to Friday at 11 AM local
time. Its historical `Reparo-SelfUpdate-Tuesday-1000` name stays intact
for older clients. Setup checks the action and SYSTEM identity first, keeps
the existing account, settings and enabled state, and records the outcome
in the installer receipt. It does not create a job for a missing CLI,
change a different schedule, or run the job during setup. The raw MSI alone
does not migrate the legacy task. The CLI installer uses Friday for new
default installations and the Linux installer uses the equivalent cron job.
Daily maintenance, automatic desktop checks and release pins stay separate.

Before uninstalling, turn off scheduled maintenance, cancel any Catch Up job,
disable Start with Windows and the tray for each enrolled account, wait for
workers and exit the app. Remove Reparo from Installed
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
path. Native Linux has no Windows GUI or WSUS. Its source installer also schedules
Friday at 11 AM. Published stable bytes stay on the existing release until a
separate promotion. The production manifest stays unchanged. The candidate
manifest pins the CLI source separately.

## Package Reparo

Use the WiX 5.0.2 CLI and an empty output path. Build.ps1 publishes a
self-contained win-x64 application, packages the MSI and embeds it in the EXE.
Use --verify to check the embedded payload without installing. This build
uses internal MSI version 1.99.15 so a future stable 2.0 upgrade remains possible.

~~~powershell
.\deploy\DesktopSetup\Build.ps1 -Output C:\Build\Reparo4 -Wix C:\Tools\wix.exe
~~~
