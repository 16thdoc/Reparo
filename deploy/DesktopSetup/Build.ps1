#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Output,
    [Parameter(Mandatory)][string]$Wix,
    [string]$NugetConfig,
    [switch]$Validation,
    [switch]$PreviousValidation,
    [string]$Published
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
if ($PreviousValidation -and -not $Validation) { throw 'A prior-version fixture requires -Validation.' }
if (-not [Environment]::Is64BitProcess -or $env:OS -ne 'Windows_NT') { throw 'Use 64-bit Windows PowerShell.' }
$source=(Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$icon=Join-Path $source 'Desktop\Artwork\Reparo.ico'
$png=Join-Path $source 'Desktop\Artwork\Reparo.png'
$Wix=(Resolve-Path -LiteralPath $Wix).Path
$versionText=& $Wix --version
if ($LASTEXITCODE -or $versionText -notlike '5.0.2+*') { throw 'Build with the pinned WiX CLI 5.0.2.' }
$work=(New-Item -Path $Output -ItemType Directory -ErrorAction Stop).FullName
$version='2.0.1.9'
$name='Reparo'
$registration='Reparo Desktop Preview'
$cli='reparo2'
$upgrade='{4E25FF81-5956-4243-910C-2B6EC3BC56C0}'
# Registration and the transport ID are contracts with installed updaters.
$displayName='Reparo'
$stem='Reparo-2.0.1-RC9-Setup-x64'
if ($Validation) {
    $registration='Reparo Validation 01a26ec3'
    $name='Reparo Validation RC9 01a26ec3'
    $cli='reparo-validation-01a26ec3'
    $upgrade='{301608CB-C16E-48F3-80FE-E476BCF02F17}'
    $stem='ValidationOnly'
    $displayName=$name
    if ($PreviousValidation) { $version='2.0.1'; $name=$registration; $displayName=$name }
}
$product=([guid]::NewGuid().ToString('B')).ToUpperInvariant()
if (-not $Published) {
    $Published=Join-Path $work 'app'
    $project=Join-Path $source 'Desktop\Reparo.Desktop.csproj'
    $options=@('publish',$project,'-c','Release','-r','win-x64','--self-contained','true','-o',$Published,
        '-p:SatelliteResourceLanguages=en','-p:DebugType=None','-p:DebugSymbols=false','-v:q')
    if ($NugetConfig) { $options+=@('--configfile',$NugetConfig) }
    & dotnet @options
    if ($LASTEXITCODE) { throw 'Desktop publish failed.' }
    $nuget=if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $env:USERPROFILE '.nuget\packages' }
    $deps=Get-Content -LiteralPath "$Published\Reparo.Desktop.deps.json" -Raw|ConvertFrom-Json
    foreach ($part in 'Microsoft.NETCore.App','Microsoft.WindowsDesktop.App') {
        $runtimeId="$part.Runtime.win-x64"
        $lib=@($deps.libraries.PSObject.Properties.Name | Where-Object { $_ -like "*$runtimeId/*" })
        if ($lib.Count -ne 1) { throw "Cannot identify the bundled $part runtime." }
        $folder=Join-Path $nuget ($runtimeId+'\'+$lib[0].Split('/')[-1])
        $licenses=@(Get-ChildItem -LiteralPath $folder -File | Where-Object { $_.Name -match '^(LICENSE|THIRD-PARTY-NOTICES)(\.txt)?$' })
        if (-not $licenses.Count) { throw 'Missing redistribution notices.' }
        foreach ($license in $licenses) {
            Copy-Item -LiteralPath $license.FullName -Destination (Join-Path $Published ($part+'-'+$license.BaseName+'.txt'))
        }
    }
} elseif (-not $Validation) { throw 'Production packages must use a fresh publish.' }
$Published=(Resolve-Path -LiteralPath $Published).Path
if ((Get-FileHash "$source\Reparo.ps1").Hash -ne (Get-FileHash "$Published\Reparo.ps1").Hash) { throw 'CLI source mismatch.' }
if ((Get-FileHash "$source\Desktop\CatchUp.ps1").Hash -ne (Get-FileHash "$Published\CatchUp.ps1").Hash) { throw 'Catch Up controller mismatch.' }
if ((Get-FileHash "$source\deploy\DesktopPreview\Update-ReparoPreview.ps1").Hash -ne (Get-FileHash "$Published\Update-ReparoPreview.ps1").Hash) { throw 'Desktop updater mismatch.' }
if ((Get-FileHash "$source\Desktop\Publisher.ps1").Hash -ne (Get-FileHash "$Published\Publisher.ps1").Hash) { throw 'Publisher adapter mismatch.' }
foreach ($adapter in 'ManagedApps.ps1','BeszelUser.ps1') {
    if ((Get-FileHash "$source\Desktop\$adapter").Hash -ne (Get-FileHash "$Published\$adapter").Hash) { throw "Adapter mismatch $adapter" }
}
if ((Get-Item -LiteralPath "$Published\Reparo.Desktop.exe").VersionInfo.FileVersion -ne '2.0.1.9') { throw 'Unexpected app version.' }
if (Get-ChildItem -LiteralPath $Published -Directory) { throw 'Unexpected nested publish output. Review the package layout.' }
$service='ReparoMaintenancePreview'
if ($Validation) { $service='ReparoMaintenanceValidation01a26ec3' }
$csc=Join-Path ([Environment]::GetFolderPath('Windows')) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$broker=Join-Path $work 'Reparo.Maintenance.exe'
$compile=@('/nologo','/target:winexe','/platform:x64','/optimize+','/warnaserror+','/codepage:65001',
    '/reference:System.ServiceProcess.dll','/reference:System.Management.dll','/reference:Microsoft.CSharp.dll',
    "/out:$broker","$PSScriptRoot\Maintenance.cs")
if ($Validation) { $compile+='/define:VALIDATION' }
if ($PreviousValidation) { $compile+='/define:PREVIOUS' }
& $csc @compile
if ($LASTEXITCODE) { throw 'Maintenance service compilation failed.' }
if (-not (Test-Path "$Published\Reparo.Maintenance.exe")) { Copy-Item -LiteralPath $broker -Destination $Published }
if (-not $Validation -and (Get-FileHash $broker).Hash -ne (Get-FileHash "$Published\Reparo.Maintenance.exe").Hash) { throw 'Unexpected service payload.' }
$launcher=Join-Path $work 'Reparo.Background.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ /warnaserror+ /codepage:65001 "/out:$launcher" "$PSScriptRoot\Background.cs"
if ($LASTEXITCODE) { throw 'Background task launcher compilation failed.' }
Copy-Item -LiteralPath $launcher -Destination $Published -Force
$files=@(Get-ChildItem -LiteralPath $Published -File | Sort-Object Name)
if ($files.Name -notcontains 'coreclr.dll' -or $files.Name -notcontains 'PresentationFramework.dll') { throw 'Self-contained desktop runtime missing.' }
$componentList=foreach($f in $files) {
    if ($f.Name -notmatch '^[A-Za-z0-9_.+-]+$') { throw "Review unexpected output $($f.Name)" }
    if ($f.Name -eq 'Reparo.Maintenance.exe') {
        $entry='<Component Guid="*" Id="CMaintenance" Bitness="always64"><File Id="Maintenance" KeyPath="yes" Source="{0}"/>' +
            '<ServiceInstall Id="MaintenanceService" Name="{1}" DisplayName="{2} Maintenance" Description="Performs approved Reparo actions for the installing Windows account." Type="ownProcess" Start="auto" ErrorControl="normal" Account="LocalSystem" Arguments="--service [UserSID]"/>' +
            '<ServiceControl Id="MaintenanceControl" Name="{1}" Stop="both" Remove="uninstall" Wait="yes"/></Component>'
        $entry -f [Security.SecurityElement]::Escape($broker),$service,$displayName
        continue
    }
    $id=if ($f.Name -eq 'Reparo.Desktop.exe') { 'App' } else { 'F'+[Array]::IndexOf($files,$f) }
    '    <Component Guid="*" Id="C{0}" Bitness="always64"><File Id="{0}" KeyPath="yes" Source="{1}" /></Component>' -f $id,[Security.SecurityElement]::Escape($f.FullName)
}
$utf8=[Text.UTF8Encoding]::new($false)
$generated=Join-Path $work 'Files.wxs'
[IO.File]::WriteAllText($generated,('<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs"><Fragment><ComponentGroup Id="AppFiles" Directory="INSTALLDIR">'+
    ($componentList -join [Environment]::NewLine)+'</ComponentGroup></Fragment></Wix>'),$utf8)
$command=Join-Path $work ($cli+'.cmd')
$route=Join-Path $work $(if ($Validation) {'reparo-route-validation-01a26ec3.cmd'} else {'reparo.cmd'})
$dispatch=@('@echo off','setlocal DisableDelayedExpansion','for %%I in ("%~dp0..\Route.ps1") do set "ReparoRoute=%%~fI"','"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%ReparoRoute%" %*','exit /b %ERRORLEVEL%','')
# reparo2 is a spelling alias. Never let its behavior drift from reparo.
[IO.File]::WriteAllLines($command,$dispatch,[Text.Encoding]::ASCII)
[IO.File]::WriteAllLines($route,$dispatch,[Text.Encoding]::ASCII)
$msi=Join-Path $work ($stem+'.msi')
$wireVersion='2.0.0-preview.27'
$buildNumber=if ($PreviousValidation) {18} else {[int]($wireVersion.Split('.')[-1])}
& $Wix build "$PSScriptRoot\Package.wxs" $generated -arch x64 -pdbtype none -o $msi -d "Name=$name" -d "Registration=$registration" -d "Build=$buildNumber" -d "DisplayName=$displayName" -d "Version=$version" -d "Product=$product" -d "Upgrade=$upgrade" -d "Command=$command" -d "Route=$route" -d "Icon=$icon" -intermediateFolder "$work\obj"
if ($LASTEXITCODE) { throw 'MSI compilation or validation failed.' }
$hash=(Get-FileHash -LiteralPath $msi).Hash
$config=Join-Path $work 'Config.cs'
$serviceHash=(Get-FileHash -LiteralPath $broker).Hash
[IO.File]::WriteAllText($config,("internal static class Config { public const string Product = ""$product"", Name = ""$name"", Registration = ""$registration"", Command = ""$cli"", Service = ""$service"", ServiceHash = ""$serviceHash"", Hash = ""$hash""; }"),$utf8)
$exe=Join-Path $work ($stem+'.exe')
$csc=Join-Path ([Environment]::GetFolderPath('Windows')) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$view=Join-Path $work 'Readback.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ /warnaserror+ /codepage:65001 "/out:$view" $config "$PSScriptRoot\Readback.cs"
if ($LASTEXITCODE) { throw 'Compatibility reader compilation failed.' }
$options=@('/nologo','/target:winexe','/platform:x64','/optimize+','/warnaserror+',"/win32icon:$icon","/win32manifest:$PSScriptRoot\setup.manifest","/out:$exe",
    '/reference:System.Windows.Forms.dll','/reference:System.Drawing.dll','/reference:System.Management.dll','/codepage:65001',
    "/resource:$view,Readback.exe","/resource:$msi,Reparo.msi","/resource:$png,Logo.png",'/reference:Microsoft.CSharp.dll',$config,'/reference:System.ServiceProcess.dll',"$PSScriptRoot\Readiness.cs","$PSScriptRoot\Weekly.cs","$PSScriptRoot\Relocation.cs","$PSScriptRoot\Setup.cs")
if ($Validation) { $options+='/define:VALIDATION' }
& $csc @options
if($LASTEXITCODE){ throw 'Setup compilation failed.' }
# A digest alone cannot make a public setup consumable by older -n clients.
# Confirm-PreviewDownload checks ProductVersion before running --verify.
$identity=(Get-Item -LiteralPath $exe).VersionInfo
$head=git -C $source rev-parse HEAD
if ($identity.ProductVersion -cne $wireVersion -or $identity.FileVersion -cne '2.0.1.9' -or
    (!$Validation -and (Get-Item "$Published\Reparo.Desktop.exe").VersionInfo.ProductVersion -cne ($wireVersion+'+'+$head))) {
    throw 'Installer or application identity would be rejected by the manual desktop updater.'
}
if (-not $Validation) {
    Copy-Item -LiteralPath $exe -Destination (Join-Path $work "Reparo-$wireVersion-Setup-x64.exe")
}
$record=[ordered]@{name=$name;displayName=$displayName;preview=$wireVersion;msiVersion=$version;product=$product;upgrade=$upgrade;validation=[bool]$Validation;
    msi=$msi;msiHash=$hash;setup=$exe;setupHash=(Get-FileHash $exe).Hash;fileCount=$files.Count;wix=$versionText;
    head=(git -C $source rev-parse HEAD);cliHash=(Get-FileHash "$Published\Reparo.ps1").Hash}
$record|ConvertTo-Json|Set-Content -LiteralPath "$work\build.json" -Encoding UTF8
$record|ConvertTo-Json -Compress
