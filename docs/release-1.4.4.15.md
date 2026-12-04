# Reparo 1.4.4.15 candidate

## Latest stable PowerShell 7 installation

The dedicated Windows `-7` section previously selected the global latest
PowerShell release and constructed an MSI filename from its version. PowerShell
7.7 no longer includes MSI packages, so selecting `v7.7.0` failed before download
or installation. Microsoft documents the packaging change in its
[MSI deprecation announcement](https://devblogs.microsoft.com/powershell/powershell-msi-deprecation/).

`Get-ReparoPowerShell7Target` continues to select the official **latest stable**
PowerShell release. It requires a published, non-preview `v7.x.y` tag and exact
x64 or ARM64 package names and official GitHub download URLs. It chooses the MSI
when one is available; when the release has no MSI, it selects the matching ZIP
with its mandatory official SHA-256 digest. This supports PowerShell 7.7 without
pinning the updater to 7.6 LTS. An invalid available MSI fails closed instead of
being concealed by a ZIP fallback. No older-release or MSIX fallback is used.

### Installation and activation

The MSI path retains Microsoft Authenticode verification, Windows Installer
execution, and post-install executable/registration checks. Matching current or
newer installations are skipped. Three-part release versions and four-part MSI
versions ending in zero compare equally. Incomplete newer or unreadable
installation evidence is preserved with an actionable failure; older
installations remain repairable.

The ZIP path verifies its archive SHA-256 and Microsoft-signed executable, then
stages the selected version under
`C:\Program Files\PowerShell\Reparo\<version>-<architecture>`. It preserves the
existing MSI installation. Reparo's resolver selects the verified managed
installation unless a newer legacy installation exists. The machine PATH is
persisted, but processes need a refreshed environment; opening another tab in
an existing terminal may retain its old PATH. Running PowerShell hosts,
OpenSSH `DefaultShell`, scheduled-task actions and other explicit paths are
preserved.

`$PSHOME`-scoped all-users profiles and configuration are not migrated; existing
per-user profile paths remain unchanged. The ZIP is serviced by subsequent
Reparo `-7` runs and is not registered as an MSI or Microsoft Update package.

Existing PowerShell version locks still skip the entire dedicated operation
before release discovery. The bootstrap used by WinGet repair shares the
corrected latest-stable installation path.

## Native Linux boundary and release identity

The native Linux runner continues to reject `-7`, `-PowerShell7`, and
`-PowerShell7Only` as Windows-only before maintenance state is created. Native
package-manager behavior is unchanged. Both runners share version `1.4.4.15`
and matching release flavor.

## Terminal output and self-update

Windows `reparo -n` and `reparo -New` both select the reviewed release.
`-Latest` selects the current main branch explicitly. On Windows and Linux,
self-update shows `UPDATED` after a verified version change. A matching
runtime shows `UP TO DATE`. Windows retains its protected ProgramData
refresh and skips the extra backup when the runtime bytes match.

Terminal headings and status labels are plain ASCII. The release quote and
staff art come from Chirrut Imwe in *Rogue One: A Star Wars Story*.
[StarWars.com](https://www.starwars.com/news/15-rogue-one-quotes-to-use-in-everyday-life)

## Two-minute application close in Force mode

For an eligible pending Windows WinGet, Chocolatey or Scoop desktop update, Force
requests a normal close from the registered application. Processes for that
package share a 120-second grace period. Reparo then terminates only surviving
verified process instances, records the outcome, and continues the update.
It recognizes the Epic Games Launcher and web helper under the registered
installation. Preview, version locks and protected packages keep their existing
behavior. Native Linux package transactions do not identify a matching Windows
desktop executable or use this close path.

## Windows diagnostic corrections

A standard-user WinGet worker now creates its command, captured streams and
terminal receipt in a unique directory under the user's local application data.
The parent keeps its launcher in the protected log directory. A missing exit
stays unknown, and the summary refers to the receipt the reader actually used.
A guarded PowerShell package still records the ownership block and allows later
deferred packages to proceed. Native Windows version probes now retain stderr
diagnostics and use the actual process exit, including with Windows PowerShell
5.1. Native Linux runs its package commands under its existing owner and
evaluates the shell exit directly. Both runners group the lines of an npm engine
mismatch into one warning with the package, required engine and actual engine.

## Candidate staging and verification

This source is staged through a source commit followed by a separate immutable
pin in `deploy/reparo-candidate.json`. The production manifest remains on
`1.4.4.14` until the reviewed candidate is explicitly promoted. Candidate source
publication does not update installed clients or run maintenance.

Retain actual verification receipts for latest-release package selection,
archive validation and activation, no-downgrade behavior, version/flavor parity,
candidate artifact hashes, and the canonical isolated Windows offline install
transaction. Keep native syntax/fixture results and isolated HTTPS installation
results distinct. The package-selection regression uses mocked release metadata
and exercises the generated worker's bindings; it does not claim a live package
installation occurred.

Publish and verify all three immutable distribution artifacts before promoting
the production pin, following [the release workflow](../RELEASE.md) and
[review and pilot gates](review-pilot.md). This release note does not claim those
checks or a live endpoint pilot have completed.
