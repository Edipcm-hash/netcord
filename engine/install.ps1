# ============================================================================
#  NetCord installer / connect.
#
#  One browser. One tunnel. Everything else stays on the normal route.
#    * warp : Cloudflare WARP (WireGuard), when the line allows it
#    * dpi  : TLS-record fragmentation for ISPs that block WARP but still
#             filter by SNI (Superonline and friends)
#
#    install.ps1 [-Mode auto|warp|dpi] [-Browser <exe>] [-Endpoint IP:PORT]
#                [-Force] [-NoHeal] [-DryRun] [-NoElevate] [-RepoRoot <dir>]
#
#  Exit codes: 0 ok | 2 usage | 3 admin | 4 browser not found
#              5 download/build | 6 config invalid | 7 runtime failed
# ============================================================================
param(
    [string]$Mode = 'auto',
    [string]$Browser = '',
    [string]$Endpoint = '',
    [switch]$Force,
    [switch]$NoHeal,
    [switch]$DryRun,
    [switch]$NoElevate,
    [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Continue'

# ------------------------------------------------------------- bootstrap ---
$EngineDir = $PSScriptRoot
if (-not (Test-Path (Join-Path $EngineDir 'netcord-core.ps1'))) {
    foreach ($candidate in @($RepoRoot, $(if ($RepoRoot) { Join-Path $RepoRoot 'netcord' } else { '' }))) {
        if ($candidate -and (Test-Path (Join-Path $candidate 'engine\netcord-core.ps1'))) {
            $EngineDir = Join-Path $candidate 'engine'
            break
        }
    }
}
$NetCordRoot = Split-Path -Parent $EngineDir
if ($RepoRoot) {
    foreach ($candidate in @($RepoRoot, $(if ($RepoRoot) { Join-Path $RepoRoot 'netcord' } else { '' }))) {
        if ($candidate -and (Test-Path (Join-Path $candidate 'engine\netcord-core.ps1'))) { $NetCordRoot = $candidate; break }
    }
}
. (Join-Path $EngineDir 'netcord-core.ps1')

$script:StagingDir = $null
$script:Failed = $false

function Exit-NcInstall {
    param([int]$Code, [string]$Message = '')
    if ($Message) {
        Write-NcLog $Message 'ERROR'
        $hint = Get-NcErrorHint -Message $Message
        if ($hint) { Write-NcLog "Ipucu: $hint" 'WARN' }
    }
    if ($script:StagingDir -and (Test-Path $script:StagingDir)) {
        Remove-Item $script:StagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host ''
    exit $Code
}

# ------------------------------------------------------------ entry rules --
$Mode = ([string]$Mode).ToLowerInvariant()
if (@('auto', 'warp', 'dpi') -notcontains $Mode) {
    Write-Host 'Kullanim: install.ps1 [-Mode auto|warp|dpi] [-Browser <exe>] [-Endpoint IP:PORT] [-Force] [-NoHeal] [-DryRun] [-NoElevate] [-RepoRoot <dir>]' -ForegroundColor Yellow
    exit 2
}
$isDryRun = [bool]$DryRun

if (-not $isDryRun) {
    if (-not (Test-NcAdmin) -and -not $NoElevate) {
        Write-Host 'Yonetici haklari gerekiyor, UAC istemi aciliyor...' -ForegroundColor Yellow
        $code = Invoke-NcSelfElevate -ScriptPath $PSCommandPath -Parameters $PSBoundParameters
        exit $code
    }
    if (-not (Test-NcAdmin)) {
        Write-Host 'Kurulum yonetici haklari gerektirir.' -ForegroundColor Red
        exit 3
    }
}

Initialize-NcTls

# ------------------------------------------------------------------ banner -
Write-Host ''
Write-Host '  N E T C O R D' -ForegroundColor Cyan
if ($isDryRun) {
    Write-Host "  Tarayiciya ozel tunel  v$script:NcVersion  -  KURU CALISTIRMA (sistem degismez)" -ForegroundColor DarkGray
} else {
    Write-Host "  Tarayiciya ozel tunel  v$script:NcVersion  -  Windows 10/11" -ForegroundColor DarkGray
}

if ($isDryRun) {
    Initialize-NcLog -Path ''
} else {
    if (-not (Test-Path $script:NcInstallDir)) { New-Item -ItemType Directory -Force -Path $script:NcInstallDir | Out-Null }
    Initialize-NcLog -Path (Join-Path $script:NcInstallDir 'install.log') -Title 'NetCord install'
}

# ------------------------------------------------------------- preflight ---
Write-NcSection 'Sistem hazirligi'
if (Test-NcConstrainedLanguage) {
    Write-NcLog 'PowerShell kisitli dil modunda (ConstrainedLanguage): betikler calismaz.' 'ERROR'
    Exit-NcInstall -Code 5
}
$arch = Get-NcArchitecture
Write-NcLog ("PowerShell {0} | mimari {1} | yonetici {2}" -f $PSVersionTable.PSVersion, $arch, (Test-NcAdmin)) 'INFO'
if ($arch -ne 'amd64' -and $arch -ne 'arm64') {
    Exit-NcInstall -Code 5 -Message "desteklenmeyen mimari: $arch"
}

# -------------------------------------------------------------- browser ----
Write-NcSection 'Tarayici'
if ($Browser) {
    if (-not (Test-Path -LiteralPath $Browser -PathType Leaf)) {
        Write-NcLog "belirtilen tarayici bulunamadi: $Browser" 'WARN'
        Exit-NcInstall -Code 4 -Message 'Tarayici bulunamadi. Ayarlardan tarayici secin veya yolu kontrol edin.'
    }
}
$browserInfo = Get-NcDefaultBrowser -Exe $Browser
if (-not $browserInfo.ok) {
    Write-NcLog ("tarayici tespit edilemedi: " + [string]$browserInfo.detail) 'WARN'
    Exit-NcInstall -Code 4 -Message 'Varsayilan tarayici tespit edilemedi. Ayarlardan tarayici secin.'
}
$browserRecord = $browserInfo
Write-NcLog ("tarayici: {0} ({1})" -f $browserRecord.name, $browserRecord.exe) 'OK'
Write-NcLog ("kapsam: {0} | {1}" -f (@($browserRecord.processNames) -join ', '), $browserRecord.pathRegex) 'INFO'

# --------------------------------------------------------------- staging ---
if ($isDryRun) {
    $script:StagingDir = Join-Path $env:TEMP ('netcord-dryrun-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
} else {
    $script:StagingDir = Join-Path $env:TEMP ('netcord-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
}
New-Item -ItemType Directory -Force -Path $script:StagingDir | Out-Null
$staging = $script:StagingDir

# ------------------------------------------------------------ components ---
Write-NcSection 'Bilesenler'
$installDirForLookup = $script:NcInstallDir
$ownSingBox = Find-NcLocalBinary -Name 'sing-box.exe' -RepoDir $NetCordRoot -InstallDir $installDirForLookup
if ($ownSingBox -and -not (Test-NcSingBoxBinary $ownSingBox)) { $ownSingBox = '' }
$ownWintun = Find-NcLocalBinary -Name 'wintun.dll' -RepoDir $NetCordRoot -InstallDir $installDirForLookup

$singBoxPath = ''
$wintunPath = ''
if ($isDryRun) {
    # Dry run never downloads: it only needs a config validator. The WarpCord
    # reference binary is executed read-only ("check") and never copied.
    $validators = @()
    if ($ownSingBox) { $validators += $ownSingBox }
    $validators += $script:NcWarpCordSingBox
    foreach ($candidate in $validators) {
        if ($candidate -and (Test-NcSingBoxBinary $candidate)) { $singBoxPath = $candidate; break }
    }
    if (-not $singBoxPath) {
        Exit-NcInstall -Code 5 -Message 'sing-box dogrulayicisi bulunamadi (config dogrulanamaz).'
    }
    if ($singBoxPath -ieq $script:NcWarpCordSingBox) {
        Write-NcLog "dogrulayici: $singBoxPath (yalnizca check, kopyalanmaz)" 'INFO'
    } else {
        Write-NcLog "sing-box: $singBoxPath" 'OK'
    }
    if ($ownWintun) { $wintunPath = $ownWintun }
} else {
    $singBoxPath = Resolve-NcSingBoxBinary -Arch $arch -RepoDir $NetCordRoot -InstallDir $script:NcInstallDir -Staging $staging
    if (-not $singBoxPath) { Exit-NcInstall -Code 5 -Message 'sing-box indirilemedi. Internet baglantisini kontrol edin.' }
    $wintunPath = Resolve-NcWintunBinary -Arch $arch -RepoDir $NetCordRoot -InstallDir $script:NcInstallDir -Staging $staging
    if (-not $wintunPath) { Exit-NcInstall -Code 5 -Message 'wintun.dll olmadan TUN acilamaz.' }
}

$fragSource = Join-Path $EngineDir 'warpfrag\WarpFrag.cs'
$stagedFrag = Join-Path $staging 'warp-frag.exe'
$fragOk = $false
$localFrag = Find-NcLocalBinary -Name 'warp-frag.exe' -RepoDir $NetCordRoot -InstallDir $installDirForLookup
if ($localFrag) {
    Copy-Item -LiteralPath $localFrag -Destination $stagedFrag -Force -ErrorAction SilentlyContinue
    $fragOk = Test-Path $stagedFrag
    if ($fragOk) { Write-NcLog "warp-frag.exe hazir kopyadan: $localFrag" 'OK' }
}
if (-not $fragOk) {
    Write-NcLog 'DPI proxy derleniyor (TLS parcalama)...' 'INFO'
    $fragOk = Build-NcFragProxy -SourcePath $fragSource -OutputPath $stagedFrag
}
if ($fragOk) {
    Write-NcLog 'parcalama proxy hazir (warp-frag.exe)' 'OK'
} else {
    Write-NcLog 'parcalama proxy derlenemedi (DPI modu kullanilamaz)' 'WARN'
}

# --------------------------------------------------------------- account ---
$account = $null
$accountPath = Join-Path $script:NcInstallDir 'account.json'
if ($Mode -ne 'dpi') {
    Write-NcSection 'WARP hesabi'
    if (-not $Force -and (Test-Path $accountPath)) {
        $existing = Read-NcJsonFile $accountPath
        if ($existing -and $existing.PrivateKey -and $existing.PeerPublicKey) {
            $account = $existing
            Write-NcLog "mevcut WARP cihazi kullaniliyor ($($account.AddressV4))" 'OK'
        }
    }
    if (-not $account) {
        if ($isDryRun) {
            Write-NcLog 'WARP cihazi kaydediliyor (kuru calistirma, diske yazilmaz)...' 'STEP'
            $account = New-NcRegistration -TimeoutSec 20 -Quiet
            if (-not $account) {
                $account = New-NcPlaceholderAccount
                if ($account) { Write-NcLog 'kayit yapilamadi; gecici anahtarla config dogrulanacak' 'WARN' }
            }
        } else {
            Write-NcLog 'ucretsiz WARP cihazi kaydediliyor...' 'STEP'
            $account = New-NcRegistration
            if (-not $account -and $fragOk) {
                Write-NcLog 'kayit dogrudan yapilamadi, DPI proxy uzerinden deneniyor...' 'WARN'
                $registrationPort = Get-NcFreeTcpPort
                $registrationProcess = $null
                try {
                    $registrationProcess = Start-Process -FilePath $stagedFrag -ArgumentList @('--port', "$registrationPort", '--mode', 'tlsrec') -PassThru -WindowStyle Hidden
                    for ($i = 0; $i -lt 40; $i++) { if (Test-NcTcpPort -Port $registrationPort -TimeoutMs 200) { break }; Start-Sleep -Milliseconds 100 }
                    $account = New-NcRegistration -Proxy ("http://127.0.0.1:$registrationPort")
                } finally {
                    if ($registrationProcess -and -not $registrationProcess.HasExited) {
                        try { $registrationProcess.Kill(); [void]$registrationProcess.WaitForExit(2000) } catch { }
                    }
                }
            }
            if (-not $account) { Write-NcLog 'WARP cihazi kaydedilemedi; DPI moduna gecilecek.' 'WARN' }
        }
    }
}

# ------------------------------------------------------------------ mode ---
Write-NcSection 'Mod secimi'
$chosenMode = $Mode
$endpointRecord = $null
if ($Mode -eq 'auto') {
    # Probe with the binary that will actually run the tunnel: a fresh machine has
    # no local copy yet, the download in $staging is the real one.
    if ($account -and $singBoxPath) {
        $endpointRecord = Select-NcEndpoint -SingBoxPath $singBoxPath -Account $account -WorkDir $staging `
            -BudgetSeconds 60 -MaxProbes 10 -Override $Endpoint
    }
    if ($endpointRecord) {
        $chosenMode = 'warp'
    } else {
        $chosenMode = 'dpi'
        if ($account -and $singBoxPath) {
            Write-NcLog 'WARP bu hatta TLS tasimiyor; DPI motoruna geciliyor' 'WARN'
        } elseif ($account) {
            Write-NcLog 'WARP sondasi yapilmadi; DPI motoru kullanilacak' 'INFO'
        } else {
            Write-NcLog 'WARP hesabi yok; DPI motoru kullanilacak' 'INFO'
        }
    }
}

if ($chosenMode -eq 'warp') {
    if (-not $account) {
        Exit-NcInstall -Code 6 -Message 'WARP modu icin cihaz kaydi gerekiyor (-Mode dpi deneyin).'
    }
    if (-not $endpointRecord) {
        if ($Endpoint) {
            $parts = $Endpoint.Split(':')
            if ($parts.Count -lt 2) { Exit-NcInstall -Code 2 -Message 'Endpoint bicimi IP:PORT olmali.' }
            $endpointRecord = [pscustomobject]@{ Address = $parts[0]; Port = [int]$parts[1]; Label = 'manual' }
        } else {
            # Forced WARP is a promise: do not hand the user a tunnel that cannot
            # carry TLS. Probe exactly like auto mode and fail honestly.
            $endpointRecord = Select-NcEndpoint -SingBoxPath $singBoxPath -Account $account -WorkDir $staging `
                -BudgetSeconds 60 -MaxProbes 10
            if (-not $endpointRecord) {
                Exit-NcInstall -Code 7 -Message 'WARP bu hatta TLS tasimiyor. -Mode dpi kullanin veya -Endpoint ile elle uc verin.'
            }
        }
    }
    if (-not $endpointRecord) {
        Exit-NcInstall -Code 6 -Message 'WARP uc noktasi belirlenemedi.'
    }
    Write-NcLog ("mod: WARP tuneli -> {0}:{1}" -f $endpointRecord.Address, $endpointRecord.Port) 'STEP'
} else {
    if (-not $fragOk) {
        Exit-NcInstall -Code 5 -Message 'DPI modu secildi ama parcalama proxy derlenemedi.'
    }
}

# ---------------------------------------------------------------- config ---
$fragPort = 0
if ($chosenMode -eq 'dpi') {
    $fragPort = Get-NcFreeTcpPort -Preferred $script:NcDefaultFragPort
    Write-NcLog ("mod: DPI (TLS parcalama) - proxy port {0}" -f $fragPort) 'STEP'
}

$tunnelLog = Join-Path $script:NcInstallDir 'tunnel.log'
$configPath = Join-Path $staging 'config.json'
if ($chosenMode -eq 'warp') {
    $config = New-NcWarpConfig -Account $account -Endpoint $endpointRecord -Browser $browserRecord -LogPath $tunnelLog
} else {
    $config = New-NcDpiConfig -Browser $browserRecord -FragPort $fragPort -LogPath $tunnelLog
}
Write-NcJsonFile $configPath $config
$check = Test-NcConfigFile -SingBoxPath $singBoxPath -ConfigPath $configPath
if (-not $check.Ok) {
    Exit-NcInstall -Code 6 -Message ("config dogrulanamadi: " + $check.Detail)
}
Write-NcLog 'config dogrulandi (sing-box check)' 'OK'

# ----------------------------------------------------------- dry run exit --
if ($isDryRun) {
    Write-NcSection 'Kuru calistirma sonucu'
    Write-NcLog ("config: " + $configPath) 'OK'
    Write-NcLog ("kural ozeti: " + (Get-NcConfigRuleSummary -Config $config)) 'INFO'
    foreach ($line in @(Format-NcConfigSummary -Config $config -Mode $chosenMode)) {
        Write-Host ('  ' + $line) -ForegroundColor DarkGray
    }
    Write-NcLog ("config-json: " + (ConvertTo-Json -InputObject $config -Depth 12 -Compress)) 'INFO'
    Write-NcLog ("dogrulayici: {0} -> OK" -f $singBoxPath) 'OK'
    Write-NcLog ("tarayici kapsami: {0} | {1}" -f (@($browserRecord.processNames) -join ', '), $browserRecord.pathRegex) 'OK'
    Write-NcLog 'sistem degismedi (kuru calistirma)' 'OK'
    $script:StagingDir = $null
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host ''
    exit 0
}

# ------------------------------------------------------- WarpCord takeover --
Write-NcSection 'WarpCord devralma'
$replacedWarpCord = $false
$disabledWarpCordTasks = @()
$warpCordInfo = Get-NcWarpCordInfo
if ($warpCordInfo.running) {
    Write-NcLog 'WarpCord tuneli calisiyor; iki otomatik yonlendirmeli TUN ayni anda olamaz' 'INFO'
}
if ($warpCordInfo.running -or $warpCordInfo.installed -or @($warpCordInfo.tasks).Count -gt 0) {
    # Two auto-route TUNs cannot coexist, and WarpCordHeal would revive its own
    # tunnel within five minutes. Pause WarpCord's tasks for the duration of the
    # NetCord install; disconnect/uninstall re-enables them.
    if (Stop-NcWarpCord) {
        $replacedWarpCord = $true
        $disabledWarpCordTasks = @($script:NcWarpCordTasks)
        Write-NcLog 'WarpCord gorevleri NetCord sirasinda devre disi (kesince geri acilir)' 'OK'
    }
} else {
    Write-NcLog 'devralinacak WarpCord tuneli yok' 'INFO'
}

# --------------------------------------------------------------- install ---
Write-NcSection 'Kurulum'
Stop-NcRuntime
$installedSingBox = Join-Path $script:NcInstallDir 'sing-box.exe'
$installedWintun = Join-Path $script:NcInstallDir 'wintun.dll'
$installedFrag = Join-Path $script:NcInstallDir 'warp-frag.exe'
$installedConfig = Join-Path $script:NcInstallDir 'config.json'
$copied = $false
for ($attempt = 1; $attempt -le 5; $attempt++) {
    try {
        if ([IO.Path]::GetFullPath($singBoxPath) -ne [IO.Path]::GetFullPath($installedSingBox)) {
            Copy-Item $singBoxPath $installedSingBox -Force -ErrorAction Stop
        }
        if ([IO.Path]::GetFullPath($wintunPath) -ne [IO.Path]::GetFullPath($installedWintun)) {
            Copy-Item $wintunPath $installedWintun -Force -ErrorAction Stop
        }
        if ($fragOk -and [IO.Path]::GetFullPath($stagedFrag) -ne [IO.Path]::GetFullPath($installedFrag)) {
            Copy-Item $stagedFrag $installedFrag -Force -ErrorAction Stop
        }
        $copied = $true
        break
    } catch {
        if ($attempt -eq 5) { Exit-NcInstall -Code 5 -Message ("dosyalar kopyalanamadi: " + $_.Exception.Message) }
        Start-Sleep -Seconds 1
    }
}
if (-not $copied) { Exit-NcInstall -Code 5 -Message 'dosyalar kopyalanamadi.' }
Write-NcLog 'ikili dosyalar kuruldu (sing-box + wintun + DPI proxy)' 'OK'

# The config that lands in ProgramData must point at the installed binaries.
if ($fragPort -gt 0) {
    $config = New-NcDpiConfig -Browser $browserRecord -FragPort $fragPort -LogPath $tunnelLog
}
Write-NcJsonFile $installedConfig $config
$installedCheck = Test-NcConfigFile -SingBoxPath $installedSingBox -ConfigPath $installedConfig
if (-not $installedCheck.Ok) {
    Exit-NcInstall -Code 6 -Message ("config dogrulanamadi: " + $installedCheck.Detail)
}
Write-NcLog 'config yazildi ve dogrulandi' 'OK'
Set-NcPrivateAcl $installedConfig
if ($account) {
    Write-NcJsonFile $accountPath $account
    Set-NcPrivateAcl $accountPath
    Write-NcLog 'WARP hesabi kaydedildi' 'OK'
}

# ------------------------------------------------------ DPI proxy test -----
if ($chosenMode -eq 'dpi') {
    $fragTest = Test-NcFragProxy -FragPath $installedFrag -Port $fragPort -LogPath (Join-Path $script:NcInstallDir 'frag-test.log')
    if (-not $fragTest.Ok) {
        Exit-NcInstall -Code 6 -Message ("DPI modu testi basarisiz: " + $fragTest.Detail)
    }
    Write-NcLog ("parcalama proxy testi OK ({0} ms)" -f $fragTest.Ms) 'OK'
}

# ------------------------------------------------------------ firewall -----
Write-NcSection 'Guvenlik duvari'
[void](Remove-NcFirewallRules)
$ruleCount = Add-NcFirewallRules -Programs @($installedSingBox, $installedFrag)
Write-NcLog ("guvenlik duvari izinleri eklendi ({0})" -f $ruleCount) 'OK'

# --------------------------------------------------------------- tasks -----
Write-NcSection 'Gorevler'
foreach ($task in @($script:NcTunnelTask, $script:NcFragTask, $script:NcHealTask)) {
    try { Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue } catch { }
}
if ($chosenMode -eq 'dpi') {
    try {
        Register-NcStartupTask -Name $script:NcFragTask -Executable $installedFrag `
            -Arguments ("--port {0} --mode tlsrec --delay 3 --log `"{1}`"" -f $fragPort, (Join-Path $script:NcInstallDir 'frag.log')) `
            -WorkingDirectory $script:NcInstallDir -Description 'NetCord - TLS fragmentation proxy'
        Write-NcLog 'parcalama gorevi olusturuldu' 'OK'
    } catch {
        Exit-NcInstall -Code 7 -Message ("parcalama gorevi olusturulamadi: " + $_.Exception.Message)
    }
}
try {
    Register-NcStartupTask -Name $script:NcTunnelTask -Executable $installedSingBox `
        -Arguments ("run -c `"{0}`"" -f $installedConfig) `
        -WorkingDirectory $script:NcInstallDir -Description 'NetCord - browser tunnel'
    Write-NcLog 'tunel gorevi olusturuldu (SYSTEM, acilista)' 'OK'
} catch {
    Exit-NcInstall -Code 7 -Message ("tunel gorevi olusturulamadi: " + $_.Exception.Message)
}

# --------------------------------------------------------------- guardian --
$healInstalled = $false
if (-not $NoHeal) {
    $toolsDir = Join-Path $script:NcInstallDir 'tools'
    New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
    $coreSource = Join-Path $EngineDir 'netcord-core.ps1'
    $healSource = Join-Path $EngineDir 'heal.ps1'
    $coreTarget = Join-Path $toolsDir 'netcord-core.ps1'
    $healTarget = Join-Path $toolsDir $script:NcHealScriptName
    if ((Test-Path $coreSource) -and (Test-Path $healSource)) {
        Copy-Item -LiteralPath $coreSource -Destination $coreTarget -Force
        Copy-Item -LiteralPath $healSource -Destination $healTarget -Force
        # The guardian must be able to rebuild the DPI proxy with no repository
        # present, so the C# source travels with it.
        if (Test-Path $fragSource) {
            $fragToolDir = Join-Path $toolsDir 'warpfrag'
            New-Item -ItemType Directory -Force -Path $fragToolDir | Out-Null
            Copy-Item -LiteralPath $fragSource -Destination (Join-Path $fragToolDir 'WarpFrag.cs') -Force
        }
        try {
            Register-NcHealTask -ScriptPath $healTarget -WorkingDirectory $script:NcInstallDir
            $healInstalled = $true
            Write-NcLog ("koruyucu gorev kuruldu: {0} (her {1} dakika)" -f $script:NcHealTask, $script:NcHealEveryMinutes) 'OK'
        } catch {
            Write-NcLog ("koruyucu gorev kurulamadi: " + $_.Exception.Message) 'WARN'
        }
    } else {
        Write-NcLog 'heal.ps1 bulunamadi; koruyucu kurulmadi' 'WARN'
    }
} else {
    Write-NcLog 'koruyucu atlandi (-NoHeal)' 'INFO'
}

# ------------------------------------------------------------- start up ----
Write-NcSection 'Baslatma'
Start-NcRuntime
$started = Wait-NcOwnProcess -ImageName 'sing-box' -Executable $installedSingBox -TimeoutSeconds 15
if (-not $started) { Write-NcLog 'sing-box baslamadi' 'WARN' }
if ($chosenMode -eq 'dpi') {
    for ($i = 0; $i -lt 40; $i++) { if (Test-NcTcpPort -Port $fragPort -TimeoutMs 200) { break }; Start-Sleep -Milliseconds 250 }
}
$tun = Wait-NcTun -TimeoutSeconds 30
if ($tun.present -and $tun.status -eq 'Up') {
    Write-NcLog ("TUN hazir: {0} [{1}]" -f $tun.name, $tun.status) 'OK'
} else {
    Write-NcLog 'TUN adaptoru 30 saniye icinde acilmadi' 'WARN'
}

# ----------------------------------------------------------------- state ---
$state = [ordered]@{
    version           = $script:NcVersion
    mode              = $chosenMode
    endpoint          = $(if ($chosenMode -eq 'warp' -and $endpointRecord) { [ordered]@{ address = $endpointRecord.Address; port = [int]$endpointRecord.Port } } else { $null })
    fragPort          = $(if ($chosenMode -eq 'dpi') { $fragPort } else { $null })
    browser           = [ordered]@{
        name         = [string]$browserRecord.name
        family       = [string]$browserRecord.family
        exe          = [string]$browserRecord.exe
        progId       = [string]$browserRecord.progId
        processNames = @($browserRecord.processNames)
        pathRegex    = [string]$browserRecord.pathRegex
    }
    installedAt       = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    updatedAt         = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    arch              = $arch
    repoPath          = $NetCordRoot
    replacedWarpCord  = $replacedWarpCord
    disabledWarpCord  = @($disabledWarpCordTasks)
    running           = $true
    healEnabled       = $healInstalled
    changedDns        = $false
    singBoxVersion    = $script:NcSingBoxVersion
    wintunVersion     = $script:NcWintunVersion
}
Save-NcState -State $state

# ---------------------------------------------------------------- verify ---
Write-NcSection 'Dogrulama'
Start-Sleep -Seconds 1
$singBoxRunning = @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $installedSingBox).Count -gt 0
$fragRunning = @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $installedFrag).Count -gt 0
$tun = Get-NcTunState
if ($singBoxRunning) { Write-NcLog 'sing-box calisiyor' 'OK' } else { Write-NcLog 'sing-box CALISMIYOR' 'ERROR' }
if ($chosenMode -eq 'dpi') {
    if ($fragRunning) { Write-NcLog 'parcalama proxy calisiyor' 'OK' } else { Write-NcLog 'parcalama proxy CALISMIYOR' 'ERROR' }
}
if ($tun.present -and $tun.status -eq 'Up') { Write-NcLog 'TUN calisiyor' 'OK' } else { Write-NcLog 'TUN yok' 'ERROR' }
$dns = Test-NcDns
Write-NcLog ("DNS: " + $dns.Detail) $(if ($dns.Ok) { 'OK' } else { 'WARN' })
$internet = Test-NcInternet
Write-NcLog ("Internet: " + $internet.Detail) $(if ($internet.Ok) { 'OK' } else { 'ERROR' })

$healthy = $singBoxRunning -and $tun.present -and ($tun.status -eq 'Up')
if ($chosenMode -eq 'dpi') { $healthy = $healthy -and $fragRunning }

if ($healthy) {
    if ($healInstalled) {
        $healScript = Join-Path (Join-Path $script:NcInstallDir 'tools') $script:NcHealScriptName
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $healScript -NoElevate -Quiet 2>&1 | Out-Null
        Write-NcLog 'koruyucu ilk kontrol calistirildi' 'INFO'
    }
    Write-NcSection 'Sonuc'
    $modeLabel = 'DPI (TLS parcalama)'
    if ($chosenMode -eq 'warp') { $modeLabel = "WARP tuneli ($($endpointRecord.Address):$($endpointRecord.Port))" }
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue }
    $script:StagingDir = $null
    Write-NcLog "KURULUM BASARILI - $modeLabel" 'OK'
    Write-Host ''
    Write-Host '  Simdi tarayici sekmelerini yenileyin (Ctrl+F5).' -ForegroundColor Yellow
    Write-Host '  Tunel yalnizca bu tarayiciyi kapsar; diger uygulamalar dogrudan gider.' -ForegroundColor Gray
    Write-Host ''
    Write-Host ('  Durum : ' + (Join-Path $EngineDir 'status.ps1')) -ForegroundColor DarkGray
    Write-Host ('  Log   : ' + $tunnelLog) -ForegroundColor DarkGray
    Write-Host ''
    exit 0
}

Write-NcLog 'KURULUM TAMAMLANMADI - dogrulama basarisiz' 'ERROR'
Stop-NcRuntime
# Do not leave a task that would start a broken tunnel on the next boot; the
# data dir stays so the user can read the logs and retry.
foreach ($task in @($script:NcFragTask, $script:NcTunnelTask)) {
    if (Find-NcTaskInfo -Name $task) { [void](Disable-NcTask -Name $task) }
}
[void](Remove-NcFirewallRules)
if (Test-Path $tunnelLog) {
    Write-NcLog 'son tunel satirlari:' 'INFO'
    try { Get-Content -Path $tunnelLog -Tail 20 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('    ' + $_) -ForegroundColor DarkGray } } catch { }
}
Exit-NcInstall -Code 7 -Message 'Tunel baslatilamadi; ayrintilar icin tunnel.log dosyasina bakin.'
