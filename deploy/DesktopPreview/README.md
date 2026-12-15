# Windows desktop preview channel

The preview is opt-in per signed-in administrator. The public channel is
https://file.thetechnologist.io/reparo-preview/channel.json. Its independent
review pin is deploy/DesktopPreview/channel.json on the GitHub desktop-preview
branch. The client requires identical metadata from both HTTPS sources. A
development branch push cannot publish an update. Stable Reparo, its Tuesday task,
the native Linux package and the desktop tray switches have independent lifecycles.
The EXE contains an MSI and does not require a network bootstrap.

The updater checks daily at 10:30 local time, with a delayed logon check for an
account that missed that time. It uses Windows Task Scheduler's interactive
token for this account, stores no password and never wakes or restarts the PC.
The protected task runs outside the app's MSI directory. The desktop can be
closed. Open windows and active maintenance defer an upgrade. A tray-only
process can exit gracefully for setup and is then restored. Failed checks retry
at the next trigger. Removing the desktop will not cause it to be reinstalled.

## Desktop self-update in Preview 9

The dashboard checks the manual desktop-edge offer through the installed
Update-ReparoPreview.ps1 in Inspect mode. It does not change enrollment.
The user sees both versions. Only a newer verified offer can be installed.
The service accepts a digest and ticket, never a URL or installer path.
The updater locks out overlapping maintenance, verifies the package, checks
the current offer again and waits for the original client to acknowledge
readiness and exit. A STARTED response alone cannot authorize closing.
Setup permits the direct controller parent and defers for another active CLI.
After setup the updater verifies the payload and records the manual build.
The desktop-action.json record in the protected update directory reports the
latest interactive attempt separately from the automatic last-check.json.
If the pilot is ahead of both channels, leave its verified manual receipt in
place. Never advance a shared release pointer to test a private pilot.

This Windows-only workflow uses MSI, a signed-in desktop and the maintenance
service. It does not change the native Linux installer or stable CLI.

## Enrollment and exit

Install the verified desktop preview first. Place the independently reviewed
Update-ReparoPreview.ps1 in a new protected folder of the same name as below.
Check its SHA-256 against the reviewed source before execution. Run these commands
in Windows PowerShell as the signed-in administrator.

~~~powershell
$client = "$env:ProgramFiles\Reparo Preview Updates\Update-ReparoPreview.ps1"
& $client -Mode VerifyPackage
& $client -Mode Enroll
Start-ScheduledTask -TaskName Reparo-Desktop-Preview-Update
& $client -Mode Status
~~~

Check compares the channel without installing. VerifyPackage also downloads the
exact installer, verifies size, SHA-256, product version and embedded MSI and
then discards the copy. Update manually performs the same guarded upgrade as
the scheduled job. Status reads last-check.json. Use Disable to remove only the
matching preview task before unenrolling or uninstalling. The client never
downloads replacement updater scripts.

## Promoting a tested Windows preview

1. Build a fresh higher numbered preview with a new MSI product code and
   retain build.json, the published app directory, EXE, MSI and launcher
   outside Git. Run the local Windows and Linux profiles, desktop and installer
   checks, including an isolated upgrade. Test the target package on Endor first.
2. Run Python 3.11+ with
   ~~~
   python publish-preview.py prepare BUILD_FOLDER NEW_CHANNEL_JSON
   ~~~
   The payload hash uses ordinal filename order, uppercase SHA-256 and
   LF-separated name=digest lines, with the launcher last and no final LF.
   Review the generated file, including the immutable source commit. Copy it
   to deploy/DesktopPreview/channel.json on the release work branch. Run
   Tests/Test-ReparoPreviewChannel.ps1 on Windows PowerShell and PowerShell 7.
3. Only after explicit promotion approval, fast-forward desktop-preview to the
   reviewed commit and verify the raw GitHub file digest. No stable manifest
   or tag changes. A mismatch between the two servers stops clients safely.
4. Stage only the named installer, channel.json and verified publish-preview.py
   in a new incoming subdirectory on Homelab. From the existing file-server root
   invoke the staged helper with the new GitHub digest and exact previous
   published channel digest (uppercase SHA-256, or none for first publication).
   ~~~
   python3 -B incoming/STAGE/publish-preview.py publish incoming/STAGE --reviewed NEW_SHA --previous OLD_SHA
   ~~~
   This delegates immutable artifact storage to the service's publish.py and
   atomically replaces only the preview pointer. Never expose a build record,
   private files, credentials, logs or test products.
5. Verify both public files independently. Run VerifyPackage on Endor and
   inspect the scheduled check and the tray. Keep the prior installers.
   Roll forward with a higher preview number for corrections. Disable automatic
   checks before an operator-controlled rollback.
