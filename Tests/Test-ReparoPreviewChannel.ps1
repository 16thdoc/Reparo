#Requires -Version 5.1
# No installation, registry mutation, network, task registration or tray action.
[CmdletBinding()]
param([string]$Source,[switch]$Installed)
if (-not $Source) { $Source=Join-Path $PSScriptRoot '..\deploy\DesktopPreview' }
$ErrorActionPreference='Stop'
$src=Join-Path $Source 'Update-ReparoPreview.ps1'
$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseFile($src,[ref]$null,[ref]$errors)
if ($errors) {throw $errors[0]}
$prefix=$tree.Extent.Text.Split([string[]]@('# Dispatcher.'),[StringSplitOptions]::None)
if ($prefix.Count -ne 2) {throw 'Missing dispatcher boundary.'}
. ([scriptblock]::Create($prefix[0]))
$text=[IO.File]::ReadAllText((Join-Path $Source 'channel.json'))
$script:passed=0
function Expect($Value,$Label) {
    if (-not $Value) {throw "Failed $Label"}
    $script:passed++
    Write-Output "PASS $Label"
}
function Reject([scriptblock]$Action,$Label) {
    $caught=$false
    try {& $Action|Out-Null} catch {$caught=$true}
    Expect $caught $Label
}
$release=Read-PreviewPin $text $text
$number=Get-PreviewNumber $release.version
$current=[pscustomobject]@{Number=$number;Version=$release.version;Product=$release.product;Commit=$release.commit}
Expect ((Get-UpdateDecision $current $release) -eq 'Current') 'Matching release is a no-op'
# A newer direct EXE installation can lack a manual receipt. Only the
# installed build itself may be recorded. Never follow a newer offer.
& {
    $root=Join-Path ([IO.Path]::GetTempPath()) ('reparo-no-state-'+[guid]::NewGuid().ToString('N'))
    function Assert-LocalPath {}
    function Read-DevelopmentBuild {return $release}
    function Confirm-Payload {param($Candidate) $script:validated=$Candidate.commit}
    function Write-LocalJson {param($Target,$Data)
        if ($script:validated -cne $Data.commit){throw 'Unchecked receipt'}
        $script:recorded=$Data.version
    }
    $script:validated=$null
    $script:recorded=$null
    Reject {Get-ManualBaseline @{Number=($number-1);Product='old'}} 'Automatic checks cannot follow a newer manual build'
    Reject {Get-ManualBaseline @{Number=($number+1);Product='new'}} 'No manual downgrade during receipt recovery'
    Expect (!$script:recorded) 'No mismatched receipt persisted'
    $matched=Get-ManualBaseline $current
    Expect ($matched.version -eq $release.version -and $script:recorded -eq $release.version) 'Verified direct installation can recover its own receipt'
    function Confirm-Payload {throw 'Modified payload'}
    Reject {Get-ManualBaseline $current} 'No manual receipt for unverified local files'
}
Reject {Read-PreviewPin $text ($text+' ')} 'Mirrored pin mismatch'
foreach ($pair in @(
    @('version','2.0.0'),@('version','2.0.0-preview.04'),@('version','2.0.0-preview.3'),
    @('channel','stable'),@('platform','linux'),@('commit','main'),@('sha256','a'),@('payloadSha256','A'),
    @('installer','https://example.org/untrusted.exe'),@('installer',($release.installer+'?extra')),@('bytes',-1),
    @('bytes',300MB),@('files',0),@('product','x')
)) {
    $copy=ConvertFrom-Json -InputObject $text
    $copy.($pair[0])=$pair[1]
    $s=$copy|ConvertTo-Json -Compress
    Reject {Read-PreviewPin $s $s} "Malformed $($pair[0]) $($pair[1])"
}
$dup=$text.Replace('{"schema"','{"channel":"stable","schema"')
Reject {Read-PreviewPin $dup $dup} 'Duplicate JSON property'
Reject {Get-UpdateDecision @{Number=($number+1)} $release} 'No downgrade'
Reject {Get-UpdateDecision @{Number=$number;Product=$release.product;Commit='other'} $release} 'No silent replacement'
Reject {Get-UpdateDecision @{Number=($number-1);Product=$release.product} $release} 'No reuse of product code'
$old=@{Number=($number-1);Product='previous'}
Expect ((Get-UpdateDecision $old $release) -eq 'Upgrade') 'Newer preview offered'
& {
    $Mode='Edge'
    Expect ((Get-UpdateDecision $null $release) -eq 'Upgrade') 'Only explicit manual channel can install fresh'
    function Get-ChannelText {param($Address)
        if ($Address -notin @($edgeAuthority,"$channel/$($release.commit)/edge.json")) { throw 'Unexpected route' }
        return $text
    }
    Expect ((Read-DevelopmentBuild).commit -eq $release.commit) 'Development receipt checked at immutable mirror path'
    function Get-ChannelText {param($Address)
        if ($Address -eq $edgeAuthority) { return $text }
        return ($text+' ')
    }
    Reject { Read-DevelopmentBuild } 'Independent development receipt mismatch'
}
& {
    function Test-PreviewTrayEnabled {return $false}
    function Get-PreviewProcesses {return}
    Expect (Test-TrayTransition Disable) 'Legacy stop requires disabled preference and process exit'
    Expect (-not (Test-TrayTransition Enable)) 'Missing tray cannot confirm startup'
    function Get-PreviewProcesses {[pscustomobject]@{SessionId=999;UserName='wrong'}}
    Expect (-not (Test-TrayTransition Disable)) 'A remaining tray blocks replacement'
    function Test-PreviewTrayEnabled {return $true}
    Expect (-not (Test-TrayTransition Enable)) 'Other sessions cannot confirm tray recovery'
}
$now=[datetimeoffset]::new([datetime]::Today.AddHours(12))
Expect (Test-CheckDue $null $now) 'Initial check due'
Expect (-not (Test-CheckDue @{state='Current';checkedUtc=$now.AddMinutes(-30)} $now)) 'Repeat sign-in quiet after successful run'
Expect (Test-CheckDue @{state='Failed';checkedUtc=$now.AddMinutes(-20)} $now) 'Retry failure at next trigger'
Expect (Test-CheckDue @{state='Current';checkedUtc=$now.AddHours(-2)} $now) 'Missed daily check'
Expect (-not (Test-CheckDue @{state='Current';checkedUtc=$now.AddDays(-1)} $now.AddHours(-4))) 'No duplicate morning check'
if ($Installed) {
    $installedInfo=Get-InstalledPreview
    Expect ((Get-UpdateDecision $installedInfo $release) -eq 'Current') 'Real product, source and version'
    Confirm-Payload $release
    Expect $true 'Real app files and launcher'
}
& {
    $script:launched=$false
    function Invoke-PreviewSetup { $script:launched=$true; throw 'Unexpected setup execution' }
    $testPin=@{bytes=([IO.FileInfo]$src).Length;sha256=('0'*64)}
    Reject {Confirm-PreviewDownload $src $testPin} 'Wrong SHA-256'
    Expect (-not $script:launched) 'Bad bytes never execute'
    function Confirm-Payload { $script:validated=$true }
    function Receive-PreviewFile { throw 'Unexpected download' }
    Expect ((Invoke-PreviewCheck $current $release Automatic) -eq 'Current' -and $script:validated) 'No download for same installed version'
    Expect ((Invoke-PreviewCheck $old $release Check) -eq 'Available') 'Check alone never installs'
    function Test-InUse {return $true}
    Expect ((Invoke-PreviewCheck $old $release Automatic) -eq 'Deferred') 'Active maintenance defers before download'
}
& {
    # Replace every effect of an upgrade, including the tray and installer.
    $session=42
    $script:events=@()
    $script:changed=$false
    function Test-InUse {return $false}
    function Get-PreviewProcesses {if ($script:foreground -and -not $script:events.Count) {return $script:foreground}}
    function Get-InstalledPreview {if ($script:changed) {return $current} else {return $old}}
    function Write-LocalJson { $script:events+='checkpoint' }
    function Set-PreviewTray {param($choice) $script:events+=$choice}
    function Resume-PreviewTray { $script:events+='restore' }
    function Invoke-PreviewSetup {
        param($file,$option)
        $script:events+=$option
        if ($script:inject) {throw 'fixture failure'}
        $script:changed=$true
        return 0
    }
    function Confirm-Payload { $script:events+='verify' }
    $script:foreground=[pscustomobject]@{SessionId=$session;UserName=$identity.Name;MainWindowHandle=[IntPtr]1}
    Expect ((Install-PreviewUpgrade fixture $release) -eq 'Deferred' -and -not $script:events) 'Open dashboard stays open'
    $script:foreground=$null
    Expect ((Install-PreviewUpgrade fixture $release) -eq 'Updated' -and ($script:events -join '/') -eq '--quiet/verify') 'Successful change with tray off'
    $script:foreground=[pscustomobject]@{SessionId=$session;UserName=$identity.Name;MainWindowHandle=[IntPtr]::Zero}
    $script:foreground|Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {return $true}
    function Test-PreviewTrayEnabled {return $true}
    $script:changed=$false;$script:events=@()
    Expect ((Install-PreviewUpgrade fixture $release) -eq 'Updated' -and ($script:events -join '/') -eq 'checkpoint/Disable/--quiet/verify/restore') 'Graceful close, update, verify and resume'
    $script:changed=$false;$script:events=@();$script:inject=$true
    Reject {Install-PreviewUpgrade fixture $release} 'Installer failure surfaced'
    Expect (($script:events -join '/') -eq 'checkpoint/Disable/--quiet/restore') 'Failure restores the tray'
}
& {
    $Mode='Desktop'
    $before=@{Number=8;Version='2.0.0-preview.8';Commit=('a'*40);Product='previous'}
    $next=$text|ConvertFrom-Json
    $next.version='2.0.0-preview.9'
    $offer=Get-DesktopOffer $before $next
    $Approval=$offer.approval
    Expect ($offer.state -ceq 'Available' -and $Approval -cmatch '\A[A-F0-9]{64}\z') 'Newer desktop offer and digest'
    Expect ((Get-DesktopOffer $current $release).state -ceq 'Current') 'Current desktop'
    Expect ((Get-DesktopOffer $before $release).state -ceq 'Ahead') 'Local pilot cannot downgrade'
    Reject {Confirm-DesktopOffer $before $release $Approval} 'Older desktop feed refused'
    $drift=$next.PSObject.Copy()
    $drift.payloadSha256='F'*64
    Reject {Confirm-DesktopOffer $before $drift $Approval} 'Same version with changed payload refused'
    $script:after=$false
    $script:ack=$false
    $script:verified=$false
    $script:priorPayload=$before
    $Ticket=[guid]::NewGuid().ToString('N')
    $session=42
    $process=[pscustomobject]@{SessionId=43;UserName=$identity.Name}
    $process|Add-Member ScriptMethod WaitForExit {return $script:ack}
    function Test-InUse {return $false}
    function Get-InstalledPreview {
        if ($script:after) {return @{Number=9;Version=$next.version;Product=$next.product;Commit=$next.commit}}
        return $before
    }
    function Get-PreviewProcesses {if (!$script:ack) {return $process}}
    function Read-DevelopmentBuild {return $next}
    function Save-DesktopBaseline {}
    function Confirm-Payload {param($pin) $script:verified=$pin.version}
    function Invoke-PreviewSetup {param($file,$action)
        if (!$script:ack -or $action -ne '--quiet') {throw 'Missing acknowledgement'}
        $script:after=$true
        return 0
    }
    function Write-DesktopState {param($value)
        if ($value -ne 'Ready') {throw 'Unexpected state'}
        $script:ack=$signal.Set()
    }
    Expect ((Install-PreviewUpgrade fixture $next) -eq 'Deferred' -and !$script:after) 'Other session defers without closing'
    $process.SessionId=$session
    Reject {Install-PreviewUpgrade fixture $next} 'Missing caller event cannot authorize closing'
    Confirm-DesktopRelaunch
    Expect ($script:verified -eq $before.Version -and !$script:after) 'Failed change permits only the verified original'
    $signal=[Threading.EventWaitHandle]::new($false,'AutoReset',('Local\ReparoDesktopRelease-'+$Ticket))
    try {
        Expect ((Install-PreviewUpgrade fixture $next) -eq 'Updated' -and $script:ack -and
            $script:resumeDashboard -and $script:verified -eq $next.version) 'Two-way desktop handoff before verified upgrade'
        $script:verified=$false
        Confirm-DesktopRelaunch
        Expect ($script:verified -eq $next.version) 'Approved new payload verified again before reopen'
        function Confirm-Payload {throw 'Damaged payload'}
        Reject {Confirm-DesktopRelaunch} 'Damaged installation never reopened'
    } finally {$signal.Dispose()}
}
"$script:passed preview channel checks passed"
