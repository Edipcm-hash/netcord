# ============================================================================
#  NetCord repair  -  rebuild the tunnel config from the recorded state and
#  restart it. This is what the GUI's "Onar" button runs.
#
#    repair.ps1 [-Mode auto|warp|dpi] [-Browser <exe>] [-NoElevate] [-RepoRoot <dir>]
#
#  Exit codes: 0 ok | 2 usage/not installed | 3 admin | 6 config invalid
#              7 runtime failed
# ============================================================================
param(
    [string]$Mode = '',
    [string]$Browser = '',
    [switch]$NoElevate,
    [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Continue'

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

if (-not (Test-NcAdmin) -and -not $NoElevate) {
    Write-Host 'Yonetici haklari gerekiyor, UAC istemi aciliyor...' -ForegroundColor Yellow
    $code = Invoke-NcSelfElevate -ScriptPath $PSCommandPath -Parameters $PSBoundParameters
    exit $code
}
if (-not (Test-NcAdmin)) {
    Write-Host 'Onarim yonetici haklari gerektirir.' -ForegroundColor Red
    exit 3
}

Initialize-NcTls
Write-Host ''
Write-Host '  N E T C O R D   -   onarim' -ForegroundColor Cyan

$state = Get-NcState
if (-not $state) {
    Write-NcLog 'NetCord kurulu degil; onarim icin once baglanin (NetCord.bat)' 'ERROR'
    exit 2
}

function Exit-NcRepair {
    param([int]$Code, [string]$Message = '')
    if ($Message) { Write-NcLog $Message 'ERROR' }
    Write-Host ''
    exit $Code
}

# --------------------------------------------------------------- browser ---
Write-NcSection 'Kapsam'
$browserExe = $Browser
if (-not $browserExe -and $state.browser -and $state.browser.exe) { $browserExe = [string]$state.browser.exe }
if ($browserExe -and -not (Test-Path -LiteralPath $browserExe -PathType Leaf)) {
    Write-NcLog "kayitli tarayici bulunamadi: $browserExe" 'WARN'
    $browserExe = ''
}
$browserRecord = Get-NcDefaultBrowser -Exe $browserExe
if (-not $browserRecord.ok) {
    Exit-NcRepair -Code 4 -Message 'Varsayilan tarayici tespit edilemedi; onarim yapilamaz.'
}
Write-NcLog ("tarayici: {0} ({1})" -f $browserRecord.name, $browserRecord.exe) 'OK'

# ------------------------------------------------------------------ mode ---
$chosenMode = ''
if ($Mode) { $chosenMode = $Mode.ToLowerInvariant() }
if ($chosenMode -and @('auto', 'warp', 'dpi') -notcontains $chosenMode) {
    Exit-NcRepair -Code 2 -Message 'Gecersiz mod: auto|warp|dpi'
}
if (-not $chosenMode) { $chosenMode = [string]$state.mode }
if (-not $chosenMode) { $chosenMode = 'auto' }
if ($chosenMode -eq 'auto') { $chosenMode = 'dpi' }
Write-NcLog ("mod: {0}" -f $chosenMode) 'INFO'

$singBoxInstalled = Join-Path $script:NcInstallDir 'sing-box.exe'
$wintunInstalled = Join-Path $script:NcInstallDir 'wintun.dll'
$fragInstalled = Join-Path $script:NcInstallDir 'warp-frag.exe'
$configInstalled = Join-Path $script:NcInstallDir 'config.json'
$tunnelLog = Join-Path $script:NcInstallDir 'tunnel.log'

# ------------------------------------------------------------ components ---
Write-NcSection 'Bilesenler'
$staging = Join-Path $env:TEMP ('netcord-repair-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $staging | Out-Null
$arch = Get-NcArchitecture
try {
    if (-not (Test-NcSingBoxBinary $singBoxInstalled)) {
        $fresh = Resolve-NcSingBoxBinary -Arch $arch -RepoDir $NetCordRoot -InstallDir $script:NcInstallDir -Staging $staging
        if (-not $fresh) { Exit-NcRepair -Code 5 -Message 'sing-box bulunamadi veya indirilemedi.' }
        Copy-Item $fresh $singBoxInstalled -Force -ErrorAction Stop
        Write-NcLog 'sing-box yenilendi' 'OK'
    } else {
        Write-NcLog 'sing-box yerinde' 'OK'
    }
    if (-not (Test-Path $wintunInstalled)) {
        $freshDll = Resolve-NcWintunBinary -Arch $arch -RepoDir $NetCordRoot -InstallDir $script:NcInstallDir -Staging $staging
        if (-not $freshDll) { Exit-NcRepair -Code 5 -Message 'wintun.dll bulunamadi.' }
        Copy-Item $freshDll $wintunInstalled -Force -ErrorAction Stop
        Write-NcLog 'wintun.dll yenilendi' 'OK'
    } else {
        Write-NcLog 'wintun.dll yerinde' 'OK'
    }
    if (-not (Test-Path $fragInstalled)) {
        $built = Join-Path $staging 'warp-frag.exe'
        $localFrag = Find-NcLocalBinary -Name 'warp-frag.exe' -RepoDir $NetCordRoot -InstallDir $script:NcInstallDir
        $fragReady = $false
        if ($localFrag) {
            Copy-Item $localFrag $built -Force -ErrorAction SilentlyContinue
            $fragReady = Test-Path $built
        }
        if (-not $fragReady) {
            $fragReady = Build-NcFragProxy -SourcePath (Join-Path $EngineDir 'warpfrag\WarpFrag.cs') -OutputPath $built
        }
        if ($fragReady) {
            Copy-Item $built $fragInstalled -Force -ErrorAction Stop
            Write-NcLog 'warp-frag.exe yeniden olusturuldu' 'OK'
        } elseif ($chosenMode -eq 'dpi') {
            Exit-NcRepair -Code 5 -Message 'DPI proxy derlenemedi.'
        }
    } else {
        Write-NcLog 'warp-frag.exe yerinde' 'OK'
    }
} finally {
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue }
}

# ---------------------------------------------------------------- config ---
Write-NcSection 'Config'
$fragPort = 0
if ($chosenMode -eq 'dpi') {
    if ($state.fragPort -and [int]$state.fragPort -gt 0) { $fragPort = [int]$state.fragPort }
    if ($fragPort -le 0) { $fragPort = Get-NcFreeTcpPort -Preferred $script:NcDefaultFragPort }
    $config = New-NcDpiConfig -Browser $browserRecord -FragPort $fragPort -LogPath $tunnelLog
} else {
    $account = $null
    $accountPath = Join-Path $script:NcInstallDir 'account.json'
    if (Test-Path $accountPath) {
        $candidateAccount = Read-NcJsonFile $accountPath
        if ($candidateAccount -and $candidateAccount.PrivateKey -and $candidateAccount.PeerPublicKey) { $account = $candidateAccount }
    }
    if (-not $account) {
        Write-NcLog 'account.json yok; WARP cihazi yeniden kaydediliyor...' 'STEP'
        $account = New-NcRegistration
        if (-not $account) { Exit-NcRepair -Code 6 -Message 'WARP cihazi kaydedilemedi; DPI modunu deneyin.' }
        Write-NcJsonFile $accountPath $account
        Set-NcPrivateAcl $accountPath
    }
    $endpointRecord = $null
    if ($state.endpoint -and $state.endpoint.address) {
        $endpointRecord = [pscustomobject]@{ Address = [string]$state.endpoint.address; Port = [int]$state.endpoint.port; Label = 'kayitli' }
    }
    if (-not $endpointRecord) {
        $candidates = @(Get-NcEndpointCandidates -Account $account -MaxCount 1)
        if ($candidates.Count -gt 0) { $endpointRecord = $candidates[0] }
    }
    if (-not $endpointRecord) { Exit-NcRepair -Code 6 -Message 'WARP uc noktasi belirlenemedi.' }
    $config = New-NcWarpConfig -Account $account -Endpoint $endpointRecord -Browser $browserRecord -LogPath $tunnelLog
}
Write-NcJsonFile $configInstalled $config
$check = Test-NcConfigFile -SingBoxPath $singBoxInstalled -ConfigPath $configInstalled
if (-not $check.Ok) {
    Exit-NcRepair -Code 6 -Message ("config dogrulanamadi: " + $check.Detail)
}
Write-NcLog 'config yeniden uretildi ve dogrulandi' 'OK'
Set-NcPrivateAcl $configInstalled

# ---------------------------------------------------------------- restart --
Write-NcSection 'Yeniden baslatma'
Stop-NcRuntime
if (-not (Find-NcTaskInfo -Name $script:NcTunnelTask)) {
    try {
        Register-NcStartupTask -Name $script:NcTunnelTask -Executable $singBoxInstalled `
            -Arguments ("run -c `"{0}`"" -f $configInstalled) `
            -WorkingDirectory $script:NcInstallDir -Description 'NetCord - browser tunnel'
        Write-NcLog 'tunel gorevi yeniden olusturuldu' 'OK'
    } catch {
        Exit-NcRepair -Code 7 -Message ("tunel gorevi olusturulamadi: " + $_.Exception.Message)
    }
}
if ($chosenMode -eq 'dpi' -and -not (Find-NcTaskInfo -Name $script:NcFragTask)) {
    try {
        Register-NcStartupTask -Name $script:NcFragTask -Executable $fragInstalled `
            -Arguments ("--port {0} --mode tlsrec --delay 3 --log `"{1}`"" -f $fragPort, (Join-Path $script:NcInstallDir 'frag.log')) `
            -WorkingDirectory $script:NcInstallDir -Description 'NetCord - TLS fragmentation proxy'
    } catch {
        Exit-NcRepair -Code 7 -Message ("parcalama gorevi olusturulamadi: " + $_.Exception.Message)
    }
}
Start-NcRuntime
$started = Wait-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxInstalled -TimeoutSeconds 15
$tun = Wait-NcTun -TimeoutSeconds 30

# ---------------------------------------------------------------- verify ---
Write-NcSection 'Dogrulama'
if ($started) { Write-NcLog 'sing-box calisiyor' 'OK' } else { Write-NcLog 'sing-box CALISMIYOR' 'ERROR' }
$fragRunning = $false
if ($chosenMode -eq 'dpi') {
    $fragRunning = @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragInstalled).Count -gt 0
    if (-not $fragRunning) {
        for ($i = 0; $i -lt 60; $i++) { if (Test-NcTcpPort -Port $fragPort -TimeoutMs 200) { $fragRunning = $true; break }; Start-Sleep -Milliseconds 250 }
    }
    if ($fragRunning) { Write-NcLog 'parcalama proxy calisiyor' 'OK' } else { Write-NcLog 'parcalama proxy CALISMIYOR' 'ERROR' }
}
if ($tun.present -and $tun.status -eq 'Up') { Write-NcLog 'TUN calisiyor' 'OK' } else { Write-NcLog 'TUN yok' 'ERROR' }
$dns = Test-NcDns
Write-NcLog ("DNS: " + $dns.Detail) $(if ($dns.Ok) { 'OK' } else { 'WARN' })
$internet = Test-NcInternet
Write-NcLog ("Internet: " + $internet.Detail) $(if ($internet.Ok) { 'OK' } else { 'ERROR' })

$healthy = $started -and $tun.present -and ($tun.status -eq 'Up') -and $internet.Ok
if ($chosenMode -eq 'dpi') { $healthy = $healthy -and $fragRunning }

# ----------------------------------------------------------------- state ---
$newState = [ordered]@{
    version          = $script:NcVersion
    mode             = $chosenMode
    endpoint         = $(if ($chosenMode -eq 'warp' -and $endpointRecord) { [ordered]@{ address = $endpointRecord.Address; port = [int]$endpointRecord.Port } } else { $null })
    fragPort         = $(if ($chosenMode -eq 'dpi') { $fragPort } else { $null })
    browser          = [ordered]@{
        name         = [string]$browserRecord.name
        family       = [string]$browserRecord.family
        exe          = [string]$browserRecord.exe
        progId       = [string]$browserRecord.progId
        processNames = @($browserRecord.processNames)
        pathRegex    = [string]$browserRecord.pathRegex
    }
    installedAt      = $(if ($state.installedAt) { [string]$state.installedAt } else { (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') })
    updatedAt        = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    arch             = $arch
    repoPath         = $NetCordRoot
    replacedWarpCord = [bool]$state.replacedWarpCord
    running          = $healthy
    healEnabled      = [bool]$state.healEnabled
    changedDns       = $false
    singBoxVersion   = $script:NcSingBoxVersion
    wintunVersion    = $script:NcWintunVersion
}
Save-NcState -State $newState

if ($healthy) {
    Write-NcSection 'Sonuc'
    Write-NcLog 'ONARIM BASARILI - tunel yeniden calisiyor' 'OK'
    Write-Host '  Tarayici sekmelerini yenileyin (Ctrl+F5).' -ForegroundColor Yellow
    Write-Host ''
    exit 0
}
Write-NcLog 'ONARIM BASARISIZ - tunel calismiyor' 'ERROR'
if (Test-Path $tunnelLog) {
    Write-NcLog 'son tunel satirlari:' 'INFO'
    try { Get-Content -Path $tunnelLog -Tail 20 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('    ' + $_) -ForegroundColor DarkGray } } catch { }
}
Write-Host ''
exit 7
