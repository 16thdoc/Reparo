#Requires -Version 5.1
# No downloads, installer runs, session closure or machine changes.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\Desktop\Publisher.ps1"
function Confirm-Adapter($value,$label) {
    if(!$value){throw "FAIL $label"}
    "PASS $label"
}
$parsec=[pscustomobject]@{ Software='Parsec'; Id='Parsec.Parsec'; Source='winget'; Version='150.104.1.0'; CurrentVersion='< 150.104.1.0' }
$other=[pscustomobject]@{ Id='Other.App'; Source='winget'; Version='1.0' }
$plan=Get-ReparoPublisherPlan winget Parsec.Parsec '150.104.1.0'
Confirm-Adapter ($plan.Supported -and $plan.Signer.Length -eq 40) 'reviewed build'
Confirm-Adapter (!(Get-ReparoPublisherPlan msstore Parsec.Parsec $plan.Version)) 'source required'
Confirm-Adapter (!(Get-ReparoPublisherPlan winget Parsec.ParsecX $plan.Version)) 'exact publisher identity'
function Test-ReparoCurrentProcessElevated { return $false }
$srcPath=$PSCommandPath
function Add-ReparoSummaryRecord { param($Bucket,$Software,$CurrentVersion,$Version,$Method,$PackageId,$Reason)
    $script:result="$Bucket/$Method/$PackageId/$Reason"
}
function Write-ReparoLog {}
$unknown=Get-ReparoPublisherPlan winget Parsec.Parsec '150.999'
Confirm-Adapter ((Invoke-ReparoParsecUpdate $unknown)[1] -match 'review') 'reject unknown build'
$pass=@(Select-ReparoPublisherUpdates -Rows @($other,$parsec))
Confirm-Adapter ($pass.Count -eq 1 -and $pass[0].Id -eq 'Other.App' -and $result -like 'Skipped/publisher/Parsec.Parsec/Select*') 'no silent enrollment'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit -ExcludedIds 'Parsec.Parsec')
Confirm-Adapter (!$pass.Count -and $result -like 'Skipped/*locked*') 'locks honored'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit -PreviewOnly)
Confirm-Adapter (!$pass.Count -and $result -like 'Pending/*') 'preview is read-only'
$pass=@(Select-ReparoPublisherUpdates -Rows $parsec -Explicit)
Confirm-Adapter (!$pass.Count -and $result -like 'Skipped/*maintenance service*') 'unprivileged fallback never reaches WinGet'
function Write-ReparoLog {}
function Test-ReparoCurrentProcessElevated {return $true}
function New-HostFixture([string]$Build='150-103a') {
    [pscustomobject]@{Runtime=$Build;Registered=$Build;Loaded=$false;Service='Running';Drivers='display|0.45;usb|0.3.11';Profile='settings';Launcher='fixture'}
}
function Get-ReparoParsecState {return $script:hostState}
function Test-ReparoParsecIdle {return $script:idle}
function Test-ReparoParsecPinned {return $script:pinned}
function Start-ReparoProcessWithExplorerToken {throw 'Unexpected client launch'}
$script:hostState=New-HostFixture
$script:idle=$false
$script:pinned=$false
$Force=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*Remote access protected*') 'Force protects remote access'
$script:idle=$true
$hostState.Registered='150-104a'
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*Registered 150-104a, selected 150-103a*') 'Registered version alone cannot prove runtime selection'
$script:hostState=New-HostFixture '150-105c'
$hostState.Loaded=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*running build 150-105c*No downgrade*') 'newer Endor runtime protected'
Confirm-Adapter ((Get-ReparoParsecNumber '150-104b') -gt (Get-ReparoParsecNumber '150-104a')) 'letter suffix ordering'
Confirm-Adapter ((Get-ReparoParsecNumber '150-105') -gt (Get-ReparoParsecNumber '150-104z')) 'number ordering'
$bad=$false
try {Get-ReparoParsecNumber '150-103a.dll'} catch {$bad=$true}
Confirm-Adapter $bad 'malformed build refused'
$before=New-HostFixture
$script:hostState=$before
$script:pinned=$true
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*pin*') 'pin or unavailable pin list'
$script:pinned=$false
Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[1] -like '*choose Force*') 'ordinary selection verifies without launching'
$after=New-HostFixture '150-104a'
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $after)[0] -eq 'Skipped') 'selected DLL alone cannot prove success'
$after.Loaded=$true
Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $after)[0] -eq 'Updated') 'loaded newer build and matching host state'
foreach($prop in 'Profile','Drivers','Service') {
    $change=$after.PSObject.Copy()
    $change.$prop='different'
    Confirm-Adapter ((Get-ReparoParsecOutcome $plan $before $change)[0] -eq 'Failed') "fail on changed $prop"
}
& {
    function Get-AuthenticodeSignature { [pscustomobject]@{Status='Valid';SignerCertificate=@{Thumbprint='wrong'}} }
    $rejected=$false
    try { Assert-ReparoParsecFile $srcPath $plan.Signer } catch { $rejected=$_.Exception.Message -eq 'Unknown Parsec signer' }
    Confirm-Adapter $rejected 'wrong signing identity'
}
& {
    function Get-CimInstance {
        param($ClassName,$Filter,$ErrorAction)
        foreach($type in 'Display','USB') {
            if ($type -eq 'USB' -and $script:missing) {continue}
            [pscustomobject]@{DeviceName="Parsec Virtual $type Adapter";DeviceID=$type;DriverVersion='1';IsSigned=$true;Present=$true;Status=$script:health;ConfigManagerErrorCode=0}
        }
    }
    $script:health='OK';$script:missing=$false
    Confirm-Adapter ((Get-ReparoParsecDriverStamp) -eq 'Display|1;USB|1') 'two healthy drivers'
    foreach($case in 'missing','disabled') {
        $script:missing=$case -eq 'missing'
        if (!$script:missing) {$script:health='Error'}
        $rejected=$false
        try {Get-ReparoParsecDriverStamp} catch {$rejected=$true}
        Confirm-Adapter $rejected "refuse $case driver"
    }
}
& {
    # Exercise both desktop routing and the publisher without downloading or
    # launching anything, including on an elevated test host.
    $source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\Reparo.ps1'))
    $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$null)
    $pick=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Select-ReparoTargetUpdates'},$true)
    . ([ScriptBlock]::Create($pick.Extent.Text))
    $script:ReparoDesktopPreview=$true
    $row=$parsec.PSObject.Copy()
    $row|Add-Member NoteProperty ExplicitOnly $true
    $rows=@(Select-ReparoTargetUpdates winget @($row,$other))
    Confirm-Adapter ($rows.Count -eq 1 -and $rows[0].Id -eq 'Other.App') 'ordinary bulk skips Parsec'
    $rows=@(Select-ReparoTargetUpdates winget @($row,$other) -ForcePublisher)
    Confirm-Adapter ($rows.Count -eq 2) 'force passes publisher row to isolated adapter'
    $script:ReparoDesktopPreview=$false
    Confirm-Adapter (@(Select-ReparoTargetUpdates winget @($row) -ForcePublisher).Count -eq 0) 'standalone runner keeps explicit-only boundary'
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate -PreviewOnly)[1] -like '*150-105c*') 'force preview describes verified build'
    $pass=@(Select-ReparoPublisherUpdates -Rows @($row,$row) -ForceUpdate)
    Confirm-Adapter (!$pass.Count -and $script:result -like 'Skipped/*Ambiguous*') 'ambiguous USB match does not reach WinGet or installer'
    $usb=$row.PSObject.Copy()
    $usb.Software='Parsec Virtual USB Adapter'
    $pass=@(Select-ReparoPublisherUpdates -Rows $usb -ForceUpdate)
    Confirm-Adapter (!$pass.Count -and $script:result -like 'Skipped/*Ambiguous*') 'never use a driver-only row as approval'
    $pass=@(Select-ReparoPublisherUpdates -Rows $row -ForceUpdate -ExcludedIds 'Parsec.Parsec')
    Confirm-Adapter (!$pass.Count -and $script:result -like 'Skipped/*locked*') 'force honors version locks'
    $sandbox=Join-Path ([IO.Path]::GetTempPath()) ('reparo-profile-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($sandbox)
    $cfg=Join-Path $sandbox 'config.json'
    try {
        [IO.File]::WriteAllText($cfg,'[1,{"app_channel":"release1"}]')
        $stable=Get-ReparoParsecProfile $sandbox -IgnoreDecoderCache
        $exact=Get-ReparoParsecProfile $sandbox
        [IO.File]::WriteAllText($cfg,'[1,{"app_channel":"release1","client_bad_decoders":[1]}]')
        Confirm-Adapter ($exact -cne (Get-ReparoParsecProfile $sandbox) -and $stable -ceq (Get-ReparoParsecProfile $sandbox -IgnoreDecoderCache)) 'setup exact, runtime decoder cache only'
        [IO.File]::WriteAllText($cfg,'[1,{"app_channel":"release","client_bad_decoders":[1]}]')
        Confirm-Adapter ($stable -cne (Get-ReparoParsecProfile $sandbox -IgnoreDecoderCache)) 'channel change remains a failure'
    } finally {
        [IO.File]::Delete($cfg)
        [IO.Directory]::Delete($sandbox)
    }
    function Get-ReparoParsecPackage { return ,([byte[]](1,2,3)) }
    $reject=$false
    try {Install-ReparoParsecProgram $plan $before} catch {$reject=$_.Exception.Message -like '*Unreviewed Parsec installer*'}
    Confirm-Adapter $reject 'unknown installer hash rejected before staging'
    function Test-ReparoParsecSession {return $script:sessionOk}
    function Test-ReparoParsecSource {return $script:approved}
    function Test-ReparoParsecIdle {$script:idleChecks++;return $script:idleChecks -ne $script:busyAt}
    function Install-ReparoParsecProgram {$script:setups++;return $true}
    function Assert-ReparoParsecStage {$script:verified++}
    function Start-ReparoProcessWithExplorerToken {
        param($ApplicationPath,$Arguments,[switch]$CheckOnly,[switch]$ObserveStartup)
        if ($ApplicationPath -ne 'fixture' -or $Arguments.Trim()) {throw 'wrong launcher'}
        if ($CheckOnly) {return}
        if (!$ObserveStartup) {throw 'unobserved client'}
        $script:started++
        $script:hostState=$script:newClient.PSObject.Copy()
        $script:hostState.Loaded=$script:started -gt 1 -or $script:handoff
        [pscustomobject]@{StartupExit=if($script:started -eq 1){$script:firstExit}else{$null}}
    }
    function Reset-ClientFixture {
        $script:started=0;$script:idleChecks=0;$script:setups=0;$script:verified=0
        $script:handoff=$false;$script:firstExit=2;$script:busyAt=0;$script:approved=$true;$script:sessionOk=$true
        $script:hostState=New-HostFixture
        $script:newClient=New-HostFixture '150-105c'
        $script:newClient|Add-Member NoteProperty Hash $plan.Hash
    }
    Reset-ClientFixture
    $script:sessionOk=$false
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Skipped' -and !$setups) 'session zero blocked'
    Reset-ClientFixture
    $script:approved=$false
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Skipped' -and !$setups) 'unreviewed loader blocked'
    Reset-ClientFixture
    $script:pinned=$true
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[1] -like '*pin*' -and !$setups) 'force honors pin'
    $script:pinned=$false
    foreach($at in 1,2,3,4){
        Reset-ClientFixture
        $script:busyAt=$at
        $out=Invoke-ReparoParsecUpdate $plan -ForceUpdate
        Confirm-Adapter ($out[0] -ne 'Updated' -and ($at -gt 2 -or !$setups) -and $started -eq [int]($at -eq 4)) "client race check $at"
    }
    Reset-ClientFixture
    $script:handoff=$true
    $script:firstExit=0
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Updated' -and $started -eq 1) 'live signed service handoff accepted without relaunch'
    Reset-ClientFixture
    $script:handoff=$true
    $script:newClient.Hash='unreviewed'
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Failed' -and $started -eq 1) 'running service cannot substitute a different DLL'
    Reset-ClientFixture
    $script:firstExit=9
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Failed' -and $started -eq 1) 'no retry of unrelated startup failure'
    Reset-ClientFixture
    $script:newClient.Hash='unreviewed'
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Failed' -and $started -eq 1) 'no retry with mismatched DLL'
    Reset-ClientFixture
    $script:newClient.Drivers='changed'
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan -ForceUpdate)[0] -eq 'Failed') 'changed drivers cannot verify success'
    foreach($explicit in $true,$false) {
        Reset-ClientFixture
        $pass=@(Select-ReparoPublisherUpdates -Rows $rows -ForceUpdate -Explicit:$explicit)
        Confirm-Adapter ($started -eq 2 -and $setups -eq 1 -and $verified -eq 1 -and $pass.Count -eq 1 -and $pass[0].Id -eq 'Other.App' -and $script:result -like 'Updated/publisher/Parsec.Parsec/*') "verified publisher update with explicit=$explicit"
    }
    Confirm-Adapter ($plan.Display -eq '150-104a') 'no force target leaked to regular checks'
}
& {
    function Get-ReparoParsecState {throw 'Fixture access denied'}
    Confirm-Adapter ((Invoke-ReparoParsecUpdate $plan)[0] -eq 'Failed') 'inaccessible inventory stops work'
}

& {
    $dir=Join-Path ([IO.Path]::GetTempPath()) ('Reparo-module-'+[guid]::NewGuid().ToString('N'))
    $sub=[IO.Directory]::CreateDirectory("$dir\verified")
    $app='parsecd-150-105c.dll'
    $sample="$dir\verified\$app"
    try {
        [IO.File]::WriteAllText($sample,'verified')
        $review=[pscustomobject]@{Hash=(Get-FileHash $sample).Hash;Signer='vendor'}
        function Assert-ReparoParsecFile($Path,$Signer){if($Signer -ne 'vendor'){throw 'wrong signer'}}
        Assert-ReparoParsecModule $review $dir "$dir\data" $app $review.Hash $sample
        Confirm-Adapter $true 'exact verified DLL accepted'
        foreach($bad in "$dir\unverified\$app","$dir\verified\other.dll",$sample){
            [IO.File]::WriteAllText($sample,'changed')
            $blocked=$false
            try{Assert-ReparoParsecModule $review $dir "$dir\data" $app $review.Hash $bad}catch{$blocked=$true}
            Confirm-Adapter $blocked 'reject other location, selected name or bytes'
        }
    } finally {
        [IO.File]::Delete($sample)
        [IO.Directory]::Delete($sub.FullName,$false)
        [IO.Directory]::Delete($dir,$false)
    }
}
