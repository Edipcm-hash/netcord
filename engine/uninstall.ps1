# ============================================================================
#  NetCord uninstall  -  remove everything the installer created: both tunnel
#  tasks, the guardian task, the firewall rules and C:\ProgramData\NetCord.
#
#    uninstall.ps1 [-NoElevate] [-RepoRoot <dir>]
#
#  WarpCord's data, tasks, processes and firewall rules are never deleted. Its
#  tasks may have been paused by an install and are re-enabled here.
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
    Write-Host 'Kaldirma yonetici haklari gerektirir.' -ForegroundColor Red
    exit 3
}

Initialize-NcTls
Write-Host ''
Write-Host '  N E T C O R D   -   kaldirma' -ForegroundColor Cyan

# --------------------------------------------------------------- runtime ---
Write-NcSection 'Tunel'
Stop-NcRuntime
$stopped = 0
foreach ($task in @($script:NcFragTask, $script:NcTunnelTask, $script:NcHealTask)) {
    $info = Find-NcTaskInfo -Name $task
    if (-not $info) { continue }
    try { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { }
    try { Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue } catch { }
    try { & schtasks /end /tn "$task" 2>&1 | Out-Null } catch { }
    try { & schtasks /delete /tn "$task" /f 2>&1 | Out-Null } catch { }
    $stopped++
}
Write-NcLog ("{0} gorev durduruldu ve silindi" -f $stopped) 'OK'
$singBoxPath = Join-Path $script:NcInstallDir 'sing-box.exe'
$fragPath = Join-Path $script:NcInstallDir 'warp-frag.exe'
foreach ($own in @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath)) {
    try { Stop-Process -Id $own.Id -Force -ErrorAction SilentlyContinue } catch { }
}
foreach ($own in @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath)) {
    try { Stop-Process -Id $own.Id -Force -ErrorAction SilentlyContinue } catch { }
}
Start-Sleep -Milliseconds 600

# -------------------------------------------------------------- firewall ---
Write-NcSection 'Guvenlik duvari'
$removedRules = Remove-NcFirewallRules
Write-NcLog ("guvenlik duvari kurallari silindi ({0})" -f $removedRules) 'OK'

# --------------------------------------------------------------- restore ---
Write-NcSection 'Geri alma'
# NetCord never changes system DNS (DoH happens inside sing-box), so there is
# no adapter setting to restore. WarpCord tasks paused by the install are
# re-enabled; WarpCord's own guardian starts its tunnel again when it next runs.
$state = Get-NcState
$restoredTasks = 0
if ($state -and $state.disabledWarpCord) {
    $restoredTasks = Restore-NcWarpCordTasks -Names @($state.disabledWarpCord)
}
if ($restoredTasks -gt 0) {
    Write-NcLog ("WarpCord gorevleri geri acildi ({0})" -f $restoredTasks) 'OK'
} else {
    Write-NcLog 'geri alinacak WarpCord gorevi yok' 'INFO'
}

# ----------------------------------------------------------------- files ---
Write-NcSection 'Dosyalar'
if (Test-Path $script:NcInstallDir) {
    $deleted = $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Remove-Item -Path $script:NcInstallDir -Recurse -Force -ErrorAction Stop
            $deleted = $true
            break
        } catch {
            if ($attempt -eq 3) { Write-NcLog ("klasor silinemedi: " + $_.Exception.Message) 'WARN' } else { Start-Sleep -Milliseconds 800 }
        }
    }
    if ($deleted) { Write-NcLog "$script:NcInstallDir silindi" 'OK' }
} else {
    Write-NcLog 'kurulum klasoru zaten yok' 'INFO'
}

Write-NcSection 'Sonuc'
Write-NcLog 'NetCord kaldirildi. Internet normal haline dondu.' 'OK'
Write-Host '  Ayarlar ve arayuz dosyalari %LOCALAPPDATA%\NetCord altinda kalir (uygulama yonetir).' -ForegroundColor DarkGray
Write-Host ''
exit 0
