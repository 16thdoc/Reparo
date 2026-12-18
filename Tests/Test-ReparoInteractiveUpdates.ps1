# Disposable provider tests. No live installer, user process or registry writes.
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. "$repo\Desktop\Publisher.ps1"
$ast=[Management.Automation.Language.Parser]::ParseFile("$repo\Reparo.ps1",[ref]$null,[ref]$null)
foreach($name in 'Get-ReparoUserInstaller','Get-ReparoUserInstallerFlags','ConvertFrom-ReparoWingetTable') {
    $def=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($def.Extent.Text))
}
function Check($pass,$label){if(!$pass){throw "FAIL $label"}; "PASS $label"}
$hash='A'*64
$version='159.0.4402.70'
$msi=[pscustomobject]@{ArtifactName='msi';Hash=$hash;HashAlgorithm='SHA256';SizeInBytes=300000000;Location='https://msedge.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/ad1ef938-99b0-463b-be82-2374c2cccc55/MicrosoftEdgeEnterpriseX64.msi'}
$release=[pscustomobject]@{Architecture='x64';Platform='Windows';ProductVersion=$version;Artifacts=@($msi)}
$catalog=[pscustomobject]@{Product='Stable';Releases=@($release)}
$manifest=@"
Version: $version
Publisher: Microsoft Corporation
  Installer Type: msi
  Installer SHA256: $hash
"@
Check ((Get-ReparoEdgeArtifact $version $manifest $catalog).Hash -eq $hash) 'exact Microsoft and WinGet match'
foreach($case in 'hash','version','host','architecture','duplicate','type') {
    $copy=$catalog|ConvertTo-Json -Depth 6|ConvertFrom-Json
    $text=$manifest
    switch($case){
        hash { $text=$manifest.Replace($hash,('B'*64)) }
        version { $copy.Releases[0].ProductVersion='159.0.4402.71' }
        host { $copy.Releases[0].Artifacts[0].Location=$msi.Location.Replace('microsoft.com','microsoft.com.example.org') }
        architecture { $copy.Releases[0].Architecture='arm64' }
        duplicate { $copy.Releases+=@($release) }
        type { $text=$manifest.Replace('msi','exe') }
    }
    $refused=$false
    try{$null=Get-ReparoEdgeArtifact $version $text $copy}catch{$refused=$true}
    Check $refused "Edge refuses $case mismatch"
}
$script:current='1.3.13.2972.g6a2b09afd11e'
$script:wanted='1.3.14.3042.gfdd7fef95d9f'
$row=[pscustomobject]@{Id='Spotify.Spotify';Software='Spotify';Source='winget';Method='winget';CurrentVersion=$current;Version=$wanted}
$script:offer=@"
Version: $wanted
Publisher: Spotify AB
  Installer Type: exe
  Installer Url: https://download.scdn.co/SpotifyFullSetupX64.exe
  Installer SHA256: $hash
"@
function Get-ReparoInteractiveState($Id){return @{Version=$script:current;Image='X:\app.exe';Launch='X:\app.exe';Arguments=' ';Helper=$script:helper}}
function Invoke-ReparoUserPackageProbe($Arguments){
    if($Arguments -like 'list *'){return "Spotify  Spotify.Spotify   $script:current   $script:wanted"}
    return $script:offer
}
$plan=Get-ReparoUserInstaller $row.Id winget -ExpectedVersion $wanted
Check ((Get-ReparoUserInstallerFlags $plan) -eq " --scope user --installer-type exe --version $wanted --skip-dependencies --authentication-mode silent") 'pinned user Spotify command'
Check (!(Get-ReparoUserInstaller $row.Id winget -ExpectedVersion '1.3.14.9999')) 'reject offer drift'
foreach ($bad in $offer.Replace('scdn.co','scdn.co.example.org'),$offer.Replace('Spotify AB','Unknown'),$offer.Replace($hash,'invalid'),($offer+[char]10+"  Installer Type: exe")){
    Check (!(Test-ReparoInteractiveManifest $row.Id 'exe' $wanted $bad)) 'do not trust ambiguous Spotify manifest'
}
Check (!(Test-ReparoInteractiveManifest 'Other.App' 'exe' $wanted $offer)) 'no generic EXE permission'
function Write-ReparoLog {}
function Write-ReparoActivity {}
function Get-ReparoProtectedPackageExclusion {}
function Add-ReparoSummaryRecord {param($Bucket,$Reason);$script:bucket=$Bucket}
function Test-ReparoImageRunning($Image,[switch]$AnySession){if($Image -eq 'X:\extension-host.exe'){return $script:hostOpen};return $script:open}
function Test-ReparoCurrentProcessElevated {return $true}
function Start-ReparoProcessWithExplorerToken {param($ApplicationPath,$Arguments,[switch]$CheckWorker);if(!$CheckWorker){throw 'Unexpected launch'}}
function Start-Sleep {}
function Close-ReparoDesktopPackage {
    param($PackageId,$Software,$VerifiedImages,[ref]$WasOpen)
    if($VerifiedImages[0] -eq 'X:\extension-host.exe'){$script:hostOpen=$false;return}
    if($script:open){$script:closed++;$WasOpen.Value=$true;$script:open=$false}
    if($script:activate){$script:current=$script:wanted}
}
function Restart-ReparoInteractiveApp { $script:reopened++;$script:open=$true;if($script:badLaunch){throw 'restart refused'} }
function Invoke-ReparoNonElevatedWingetUpdate {
    param($Id,$Source,$ExpectedVersion,$TimeoutSeconds)
    if($Id -ne $row.Id -or $ExpectedVersion -cne $script:wanted){throw 'wrong user target'}
    $script:worker++
    if($script:advance){$script:current=$script:wanted}
    return [pscustomobject]@{ExitCode=$script:exitCode;Output=@()}
}
$script:closed=$script:reopened=$script:worker=$script:exitCode=0
$script:open=$true
$null=Select-ReparoInteractiveUpdates @($row) -ForceUpdate -ExcludedIds @($row.Id)
Check ($bucket -eq 'Skipped' -and !$closed) 'respect version lock'
$null=Select-ReparoInteractiveUpdates @($row) -ForceUpdate -PreviewOnly
Check ($bucket -eq 'Skipped' -and !$closed) 'preview leaves processes untouched'
$null=Select-ReparoInteractiveUpdates @($row,$row) -ForceUpdate
Check ($bucket -eq 'Skipped' -and !$closed) 'ambiguous identity cannot close an app'
$result=Invoke-ReparoInteractiveUpdate $row
Check ($result.Bucket -eq 'Skipped' -and !$closed -and !$worker) 'normal update leaves open app alone'
if([Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0){
    $script:helper='X:\extension-host.exe'; $script:hostOpen=$true
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Bucket -eq 'Failed' -and !$hostOpen -and $closed -eq 1 -and $reopened -eq 1 -and $worker -eq 1) 'false success is rejected and app restored'
    $script:exitCode=1
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Bucket -eq 'Failed' -and $reopened -eq 2 -and $result.Reason -match '0x00000001') 'native error reported after restore'
    $script:exitCode=0;$script:activate=$true
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Changed -and $reopened -eq 3 -and $worker -eq 2) 'staged update activated without reinstall'
    $script:current=$row.CurrentVersion;$script:activate=$false;$script:advance=$true;$script:badLaunch=$true
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Changed -and $result.Bucket -eq 'Pending' -and $worker -eq 3) 'failed relaunch remains visible'
    $script:current=$row.CurrentVersion;$script:open=$false
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Bucket -eq 'Updated' -and $worker -eq 4 -and $reopened -eq 4) 'closed app stays closed'
}

# Exercise the Store-newer-than-WinGet case without altering the package store.
$before=@{Name='OpenAI.Codex';Family='OpenAI.Codex_2p2nqsd0c76g0';Architecture='X64';SignatureKind='Store';Version='26.1212.4238.0'}
$full='OpenAI.Codex_26.1215.4371.0_x64__2p2nqsd0c76g0'
$staged=[pscustomobject]@{PackageFullName=$full;PackageFamilyName=$before.Family;Architecture='X64'
    Status='Servicing';SignatureKind='Store';PackageUserInformation=@([pscustomobject]@{InstallState='Staged'})
    Version='26.1215.4371.0';InstallLocation=(Join-Path ([Environment]::GetFolderPath('ProgramFiles')) "WindowsApps\$full")}
$requested='26.1215.2850.0'
Check ((Find-ReparoStagedPackage @($staged) $before $requested).Version -ceq $staged.Version) 'newer signed Store release supersedes WinGet'
Check (!(Find-ReparoStagedPackage @($staged) $before '26.1215.5000.0')) 'no stale Store offer'
foreach ($property in @('PackageFamilyName','PackageFullName','InstallLocation','SignatureKind','Architecture','Status')) {
    $copy=$staged.PSObject.Copy()
    $copy.$property='other'
    Check (!(Find-ReparoStagedPackage @($copy) $before $requested)) "reject foreign $property"
}
Check ((Test-ReparoInteractiveVersion 'OpenAI.ChatGPT' $staged.Version $requested) -and
    !(Test-ReparoInteractiveVersion 'Spotify.Spotify' $staged.Version $requested)) 'newer version accepted only for the verified Store family'
if([Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0){
    $row.Id='OpenAI.ChatGPT';$row.CurrentVersion=$before.Version;$row.Version=$requested;$script:wanted=$requested
    $script:current=$row.CurrentVersion
    $script:registered=0;$script:open=$true;$script:badLaunch=$false;$script:worker=0;$script:activate=$false
    function Get-ReparoUserInstaller { return 'interactive-msix:26.1215.2850.0' }
    function Complete-ReparoStagedPackage {
        if($script:worker -gt 0 -or $script:preStaged){
            $script:registered++
            $script:current='26.1215.4371.0'
            return $script:current
        }
    }
    $script:preStaged=$true
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Changed -and !$worker -and $result.Version -eq $staged.Version -and $registered -eq 1) 'register signed staged package before invoking WinGet'
    $script:preStaged=$false;$script:exitCode=-2147024894;$script:advance=$false
    $script:current=$row.CurrentVersion
    $result=Invoke-ReparoInteractiveUpdate $row -ForceUpdate
    Check ($result.Changed -and $worker -eq 1 -and $registered -eq 2 -and $result.Version -eq $staged.Version) 'late Store registration recovered from 0x80070002 and verified'
}

function Invoke-ReparoPackageProbe { return $script:pins }
$script:pins='There are no pins configured.'
Assert-ReparoPinClear 'Microsoft.Edge'
$script:pins=@"
Name            Id                    Version            Source Pin type Pinned version
-------------------------------------------------------------------------------------------
Hytale Launcher HypixelStudios.Hytale 2026.09.28-87cfbb7 winget Gating   2026.09.28-87cfbb7
"@
Assert-ReparoPinClear 'Microsoft.Edge'
Assert-ReparoPinClear 'OpenAI.ChatGPT'
$sample=$script:pins
foreach ($bad in @('', 'WinGet unavailable', $sample.Replace('HypixelStudios.Hytale','Microsoft.Edge       '),
        $sample.Replace('HypixelStudios.Hytale','Microsoft.E...       '),($sample+[char]10+'broken'))) {
    $script:pins=$bad
    $refused=$false
    try { Assert-ReparoPinClear 'Microsoft.Edge' } catch { $refused=$true }
    Check $refused 'block matching or unreadable pin rows'
}
'PASS unrelated gating pin leaves Edge and Store activation eligible'
