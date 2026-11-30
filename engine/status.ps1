# ============================================================================
#  NetCord status  -  read-only health snapshot. No admin, no writes, and it
#  must survive a machine where NetCord was never installed.
#
#    status.ps1 [-Json] [-Fast] [-NoElevate] [-RepoRoot <dir>]
#
#  Exit codes: 0 = healthy (or not installed, or stopped by the user),
#              2 = installed, wanted to run, but not healthy.
# ============================================================================
param(
    [switch]$Json,
    [switch]$Fast,
    [switch]$NoElevate,
    [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Continue'

$EngineDir = $PSScriptRoot
if (-not (Test-Path (Join-Path $EngineDir 'netcord-core.ps1'))) {
    foreach ($candidate in @($RepoRoot, (Join-Path $RepoRoot 'netcord'))) {
        if ($candidate -and (Test-Path (Join-Path $candidate 'engine\netcord-core.ps1'))) {
            $EngineDir = Join-Path $candidate 'engine'
            break
        }
    }
}
. (Join-Path $EngineDir 'netcord-core.ps1')

function Write-NcJsonDocument {
    param($Object)
    [Console]::Out.WriteLine((ConvertTo-Json -InputObject $Object -Depth 10 -Compress))
}

$snapshot = $null
try {
    $snapshot = Get-NcStatusSnapshot -Fast:$Fast
} catch {
    $snapshot = [ordered]@{
        engineVersion = $script:NcVersion
        installed     = $false
        running       = $false
        healthy       = $false
        mode          = ''
        modeLabel     = ''
        error         = $_.Exception.Message
    }
}

$installed = [bool]$snapshot.installed
$healthy = [bool]$snapshot.healthy
$running = [bool]$snapshot.running
$exitCode = 0
# A user who pressed "Baglantiyi Kes" is not an error; only an installed tunnel
# that should be running but is not healthy exits non-zero.
if ($installed -and $running -and -not $healthy) { $exitCode = 2 }

if ($Json) {
    Write-NcJsonDocument -Object $snapshot
    exit $exitCode
}

# ------------------------------------------------------------- human mode --
Write-Host ''
Write-Host '  N E T C O R D   -   durum' -ForegroundColor Cyan
Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray

if (-not $installed) {
    Write-NcValue 'Kurulum' 'yok (NetCord.bat calistirin)' 'Yellow' 14
    $browser = $snapshot.browser
    if ($browser -and $browser.ok) {
        Write-NcValue 'Tarayici' ([string]$browser.name + '  ' + [string]$browser.exe) 'White' 14
    } elseif ($browser) {
        Write-NcValue 'Tarayici' ('bulunamadi (' + [string]$browser.reason + ')') 'Yellow' 14
    }
    if ($snapshot.warpcord -and $snapshot.warpcord.running) {
        Write-NcValue 'WarpCord' 'calisiyor (NetCord baglaninca devralinacak)' 'Yellow' 14
    }
    Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray
    Write-Host '  SONUC: KURULU DEGIL' -ForegroundColor Yellow
    Write-Host ''
    exit 0
}

$state = Get-NcState
$modeLabel = 'DPI'
if ([string]$snapshot.mode -eq 'warp') { $modeLabel = 'WARP' }
Write-NcValue 'Kurulum' ("{0} (surum {1})" -f $(if ($state) { $state.installedAt } else { '' }), $script:NcVersion) 'Gray' 14
$modeText = $modeLabel
if ($snapshot.endpoint) { $modeText = $modeText + ' - ' + $snapshot.endpoint.address + ':' + $snapshot.endpoint.port }
elseif ($snapshot.fragPort) { $modeText = $modeText + ' - port ' + $snapshot.fragPort }
Write-NcValue 'Mod' $modeText 'Cyan' 14

$browser = $snapshot.browser
if ($browser -and $browser.ok) {
    Write-NcValue 'Tarayici' ([string]$browser.name + '  ' + [string]$browser.exe) 'White' 14
} else {
    Write-NcValue 'Tarayici' 'bulunamadi' 'Yellow' 14
}

$singBoxText = 'CALISMIYOR'
if ($snapshot.singBox.running) { $singBoxText = 'calisiyor (pid ' + $snapshot.singBox.pid + ')' }
Write-NcValue 'sing-box' $singBoxText $(if ($snapshot.singBox.running) { 'Green' } else { 'Red' }) 14
if ([string]$snapshot.mode -eq 'dpi') {
    Write-NcValue 'Proxy' $(if ($snapshot.frag.running) { 'calisiyor' } else { 'CALISMIYOR' }) $(if ($snapshot.frag.running) { 'Green' } else { 'Red' }) 14
}
$tunText = 'yok'
if ($snapshot.tun.present) { $tunText = $snapshot.tun.name + ' [' + $snapshot.tun.status + ']' }
if ($snapshot.tun.rxBytes -gt 0 -or $snapshot.tun.txBytes -gt 0) {
    $tunText = $tunText + ('  RX {0:N1} MB / TX {1:N1} MB' -f ($snapshot.tun.rxBytes / 1MB), ($snapshot.tun.txBytes / 1MB))
}
Write-NcValue 'TUN' $tunText $(if ($snapshot.tun.status -eq 'Up') { 'Green' } else { 'Yellow' }) 14

if ($snapshot.Contains('dns') -and $snapshot.dns) {
    Write-NcValue 'DNS' ([string]$snapshot.dns.detail) $(if ($snapshot.dns.ok) { 'Green' } else { 'Red' }) 14
}
if ($snapshot.Contains('internet') -and $snapshot.internet) {
    Write-NcValue 'Internet' ([string]$snapshot.internet.detail) $(if ($snapshot.internet.ok) { 'Green' } else { 'Red' }) 14
}
if ($snapshot.Contains('publicIp') -and $snapshot.publicIp) {
    Write-NcValue 'Dis IP' ([string]$snapshot.publicIp) 'Gray' 14
}
if ($snapshot.Contains('heal') -and $snapshot.heal -and $snapshot.heal.lastRun) {
    $healColor = 'Red'
    if ($snapshot.heal.status -eq 'healthy') { $healColor = 'Green' }
    elseif ($snapshot.heal.status -eq 'repaired') { $healColor = 'Yellow' }
    $healText = [string]$snapshot.heal.lastRun + ' - ' + [string]$snapshot.heal.status
    if ($snapshot.heal.lastRepair) { $healText = $healText + ' (' + [string]$snapshot.heal.lastRepair + ')' }
    Write-NcValue 'Onarim' $healText $healColor 14
}
if ($snapshot.warpcord -and $snapshot.warpcord.running) {
    Write-NcValue 'WarpCord' 'calisiyor' 'Yellow' 14
}
if ($snapshot.conflict) {
    Write-NcLog 'iki tunel ayni anda calisiyor: WarpCord gorevlerini durdurun' 'WARN'
}

Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray
if ($healthy) {
    Write-Host '  SONUC: SAGLIKLI - tarayici tuneli calisiyor.' -ForegroundColor Green
    Write-Host ''
    exit 0
}
Write-Host '  SONUC: SORUN VAR.' -ForegroundColor Red
Write-Host '  Cozum  : netcord\engine\repair.ps1 veya NetCord.bat' -ForegroundColor Yellow
Write-Host ('  Log    : ' + (Join-Path $script:NcInstallDir 'heal.log')) -ForegroundColor DarkGray
Write-Host ''
exit 2
