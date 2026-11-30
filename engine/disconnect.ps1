# ============================================================================
#  NetCord disconnect  -  stop the tunnel, keep the install.
#
#    disconnect.ps1 [-NoElevate] [-RepoRoot <dir>]
#
#  Stops NetCordTunnel / NetCordFrag / NetCordHeal, disables them so they do
#  not come back at the next boot, and records running=false in state.json.
#  Nothing is deleted. WarpCord tasks that the install paused are re-enabled;
#  WarpCord's own guardian brings its tunnel back on its next run.
#
#  Exit codes: 0 ok | 3 admin required
# ============================================================================
param(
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
. (Join-Path $EngineDir 'netcord-core.ps1')

if (-not (Test-NcAdmin) -and -not $NoElevate) {
    Write-Host 'Yonetici haklari gerekiyor, UAC istemi aciliyor...' -ForegroundColor Yellow
    $code = Invoke-NcSelfElevate -ScriptPath $PSCommandPath -Parameters $PSBoundParameters
    exit $code
}
if (-not (Test-NcAdmin)) {
    Write-Host 'Baglantiyi kesmek yonetici haklari gerektirir.' -ForegroundColor Red
    exit 3
}

Initialize-NcTls
Write-Host ''
Write-Host '  N E T C O R D   -   baglantiyi kes' -ForegroundColor Cyan

if (-not (Test-NcInstalled)) {
    Write-NcSection 'Sonuc'
    Write-NcLog 'NetCord kurulu degil; kesilecek tunel yok' 'OK'
    Write-Host ''
    exit 0
}

Write-NcSection 'Tunel durduruluyor'
Stop-NcRuntime
foreach ($task in @($script:NcTunnelTask, $script:NcFragTask, $script:NcHealTask)) {
    $info = Find-NcTaskInfo -Name $task
    if (-not $info) { continue }
    try { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { }
    [void](Disable-NcTask -Name $task)
}
$singBoxPath = Join-Path $script:NcInstallDir 'sing-box.exe'
$fragPath = Join-Path $script:NcInstallDir 'warp-frag.exe'
$remaining = @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath).Count +
             @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath).Count
if ($remaining -eq 0) {
    Write-NcLog 'tunel ve proxy durduruldu, gorevler devre disi' 'OK'
} else {
    Write-NcLog ("{0} surec hala calisiyor" -f $remaining) 'WARN'
}

$state = Get-NcState
$restoredTasks = 0
if ($state -and $state.disabledWarpCord) {
    $restoredTasks = Restore-NcWarpCordTasks -Names @($state.disabledWarpCord)
}
if ($restoredTasks -gt 0) {
    Write-NcLog ("WarpCord gorevleri geri acildi ({0}); kendi koruyucusu tuneli geri getirir" -f $restoredTasks) 'OK'
}
if ($state) {
    foreach ($pair in @(@('running', $false), @('enabled', $false),
                        @('replacedWarpCord', $false), @('disabledWarpCord', @()),
                        @('updatedAt', (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')))) {
        Add-Member -InputObject $state -NotePropertyName $pair[0] -NotePropertyValue $pair[1] -Force
    }
    Save-NcState -State $state
}
$tun = Get-NcTunState
if ($tun.present -and $tun.status -eq 'Up') {
    Write-NcLog 'TUN adaptoru hala acik; yeniden baslatma sonrasi kapanir' 'WARN'
}

Write-NcSection 'Sonuc'
Write-NcLog 'Baglanti kesildi. Internet normal haline dondu.' 'OK'
Write-Host '  Yeniden baglanmak icin: NetCord.bat' -ForegroundColor Gray
Write-Host ''
exit 0
