# This script is only a per-user package manager client. Never execute a
# user-owned bucket, shim or App Installer alias with an administrator token.
param([Parameter(Mandatory)][ValidateSet('winget','scoop')][string]$Owner,
      [Parameter(Mandatory)][ValidateSet('Check','Upgrade','Recover')][string]$Mode)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if ($identity.IsSystem -or
    ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 10 }
$hash='34fd3ee015009fb511eb32c155082b03f76c50da71ca9a7daed161925894e0e0'
$url='https://github.com/henrygd/beszel/releases/download/v0.21.2/beszel-agent_windows_amd64.zip'
try {
    if ($Owner -eq 'winget') {
        $local=[Environment]::GetFolderPath('LocalApplicationData')
        $file="$local\Microsoft\WinGet\Packages\henrygd.beszel-agent_Microsoft.Winget.Source_8wekyb3d8bbwe\beszel-agent.exe"
        $link="$local\Microsoft\WinGet\Links\beszel-agent.exe"
        $cache="$local\Reparo\Beszel"
        $previous="$cache\0.21.0.exe"
        $priorHash='49F5D9A977A445531D24EF673CE0E30F4846587B7D42ABE91C51CFAF27361953'
        if ($Mode -eq 'Recover') {
            # A failed upgrade can remove the alias. Only restore missing files,
            # never overwrite an existing file, link or package registration.
            if ([IO.File]::Exists($link)) { exit 0 }
            if ([IO.File]::Exists($file) -and (Get-FileHash -LiteralPath $file).Hash -eq '7F1BC04EB05669E9ECB07C3CF8282C1951C3A904246F7B9549E957EF23F67B84') {
                [IO.File]::Copy($file,$link,$false)
            } elseif ((Get-FileHash -LiteralPath $previous).Hash -eq $priorHash) {
                [IO.File]::Copy($previous,$link,$false)
            } else { exit 24 }
            exit 0
        }
        $client=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft\WindowsApps\winget.exe'
        $selector=@('--id','henrygd.beszel-agent','--exact','--source','winget','--scope','user','--disable-interactivity','--authentication-mode','silent')
        if ($Mode -eq 'Check') {
            if ((Get-FileHash -LiteralPath $file).Hash -ne $priorHash) { exit 23 }
            [void][IO.Directory]::CreateDirectory($cache)
            if (![IO.File]::Exists($previous)) { [IO.File]::Copy($file,$previous,$false) }
            if ((Get-FileHash -LiteralPath $previous).Hash -ne $priorHash) { exit 24 }
            $show=(& $client show @selector --version 0.21.2 | Out-String)
            if ($LASTEXITCODE -ne 0 -or $show -notmatch '(?im)^\s*Installer Type:\s*portable \(zip\)\s*$' -or
                $show -notmatch ('(?im)^\s*Installer SHA256:\s*'+$hash+'\s*$') -or
                $show -cnotmatch ('(?m)^\s*Installer Url:\s*'+[regex]::Escape($url)+'\s*$')) { exit 21 }
            $list=(& $client list @selector --upgrade-available | Out-String)
            if ($LASTEXITCODE -ne 0 -or [regex]::Matches($list,'(?im)\s+henrygd\.beszel-agent\s+\d+\.\d+\.\d+\s+0\.21\.2(?:\s+winget)?\s*$').Count -ne 1) { exit 22 }
            exit 0
        }
        & $client upgrade @selector --version 0.21.2 --silent --skip-dependencies | Out-Null
        exit $LASTEXITCODE
    }
    $root=Join-Path ([Environment]::GetFolderPath('UserProfile')) 'scoop'
    if ($env:SCOOP -and $env:SCOOP.TrimEnd('\') -ne $root) { exit 31 }
    if ($Mode -eq 'Recover') { exit 35 }
    $app="$root\apps\beszel-agent\current"
    $record=if ([IO.File]::Exists("$app\scoop-install.json")) { "$app\scoop-install.json" } else { "$app\install.json" }
    $install=Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
    $manifest=Get-Content -LiteralPath "$root\buckets\beszel\beszel-agent.json" -Raw | ConvertFrom-Json
    $arch=$manifest.architecture.'64bit'
    if ($install.hold -or $install.bucket -cne 'beszel' -or $install.architecture -ne '64bit' -or
        $manifest.version -cne '0.21.2' -or $arch.url -cne $url -or $arch.hash -ne $hash -or
        @($arch.bin).Count -ne 1 -or $arch.bin[0] -cne 'beszel-agent.exe' -or
        @($manifest.PSObject.Properties.Name | Where-Object { $_ -notin 'version','architecture','description','homepage','license' }).Count -or
        @($arch.PSObject.Properties.Name | Where-Object { $_ -notin 'url','hash','bin' }).Count) { exit 32 }
    $scoop="$root\apps\scoop\current\bin\scoop.ps1"
    if (!(Test-Path -LiteralPath $scoop -PathType Leaf)) { exit 33 }
    if ($Mode -eq 'Check') { exit 0 }
    & $scoop update beszel-agent --independent --quiet | Out-Null
    exit $LASTEXITCODE
} catch { exit 40 }
