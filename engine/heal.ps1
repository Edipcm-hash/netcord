# ============================================================================
#  NetCord guardian  -  watches the browser tunnel and repairs it on its own.
#
#  Runs every 5 minutes from the "NetCordHeal" scheduled task as SYSTEM, and
#  can be run by hand (GUI "Onar" button / repair.ps1). It is copied to
#  C:\ProgramData\NetCord\tools\netcord-heal.ps1 at install time together with
#  a copy of netcord-core.ps1, so it works with no repository present.
#
#  Explicitly disconnected (state.json running=false) means "off": the guardian
#  does nothing, so a user who switches back to WarpCord is not fought.
#
#    heal.ps1 [-InstallDir <dir>] [-Quiet] [-NoElevate] [-WaitSeconds 20]
#
#  Exit codes: 0 healthy | 1 repaired | 2 failed/not installed | 3 admin
# ============================================================================
param(
    [string]$InstallDir = '',
    [switch]$Quiet,
    [switch]$NoElevate,
    [int]$WaitSeconds = 20,
    [string]$RepoRoot = ''
)

$ErrorActionPreference = 'Continue'

$EngineDir = $PSScriptRoot
$corePath = Join-Path $EngineDir 'netcord-core.ps1'
if (-not (Test-Path $corePath)) {
    $candidates = @()
    if ($RepoRoot) {
        $candidates += (Join-Path $RepoRoot 'engine')
        $candidates += (Join-Path $RepoRoot 'netcord\engine')
    }
    foreach ($candidate in $candidates) {
        if (Test-Path (Join-Path $candidate 'netcord-core.ps1')) { $EngineDir = $candidate; $corePath = Join-Path $candidate 'netcord-core.ps1'; break }
    }
}
if (-not (Test-Path $corePath)) {
    Write-Host 'netcord-core.ps1 bulunamadi; NetCord motoru eksik.' -ForegroundColor Red
    exit 2
}
. $corePath

if ($InstallDir -and $InstallDir.TrimEnd('\') -ne $script:NcInstallDir) {
    $script:NcInstallDir = $InstallDir.TrimEnd('\')
}

$healLogPath = Join-Path $script:NcInstallDir 'heal.log'
$healStatePath = Join-Path $script:NcInstallDir 'heal-state.json'
$singBoxPath = Join-Path $script:NcInstallDir 'sing-box.exe'
$wintunPath = Join-Path $script:NcInstallDir 'wintun.dll'
$fragPath = Join-Path $script:NcInstallDir 'warp-frag.exe'
$configPath = Join-Path $script:NcInstallDir 'config.json'
$tunnelLogPath = Join-Path $script:NcInstallDir 'tunnel.log'

if (-not (Test-Path $script:NcInstallDir)) {
    Write-Host 'NetCord kurulu degil (C:\ProgramData\NetCord yok).' -ForegroundColor Yellow
    exit 2
}

# ------------------------------------------------------------- elevation ---
if (-not (Test-NcAdmin)) {
    if ($NoElevate) {
        Write-Host 'Onarim icin yonetici haklari gerekiyor.' -ForegroundColor Red
        exit 3
    }
    $code = Invoke-NcSelfElevate -ScriptPath $PSCommandPath -Parameters $PSBoundParameters
    exit $code
}

# ------------------------------------------------------------------- log ---
function Initialize-NcHealLog {
    if (Test-Path $healLogPath) {
        $size = (Get-Item $healLogPath -ErrorAction SilentlyContinue).Length
        if ($size -gt 2MB) {
            $old = "$healLogPath.old"
            Remove-Item $old -Force -ErrorAction SilentlyContinue
            Move-Item $healLogPath $old -Force -ErrorAction SilentlyContinue
        }
    }
    $script:NcLogPath = $healLogPath
    try {
        Add-Content -Path $healLogPath -Encoding UTF8 -Value ("`r`n=== guardian {0} (v{1}) ===" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $script:NcVersion)
    } catch { }
}

$script:Problems = New-Object System.Collections.ArrayList
$script:Fixes = New-Object System.Collections.ArrayList

function Add-NcProblem {
    param([string]$Text)
    [void]$script:Problems.Add($Text)
    Write-NcLog $Text 'WARN'
}

function Add-NcFix {
    param([string]$Text)
    [void]$script:Fixes.Add($Text)
    Write-NcLog $Text 'STEP'
}

function Save-NcHealState {
    param([string]$Status, [string]$Detail = '')
    $state = $null
    try { $state = Get-NcState } catch { }
    $pidValue = $null
    $own = @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath)
    if (@($own).Count -gt 0) { $pidValue = [int]@($own)[0].Id }
    $tun = Get-NcTunState
    $lastRepair = ''
    if ($script:Fixes.Count -gt 0) { $lastRepair = [string]$script:Fixes[$script:Fixes.Count - 1] }
    $data = [ordered]@{
        lastRun    = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        status     = $Status
        lastRepair = $lastRepair
        detail     = $Detail
        version    = $script:NcVersion
        mode       = $(if ($state) { [string]$state.mode } else { '' })
        pid        = $pidValue
        tun        = [bool]($tun.present -and $tun.status -eq 'Up')
        problems   = @($script:Problems)
        repairs    = @($script:Fixes)
    }
    try { Write-NcJsonFile $healStatePath $data } catch { }
}

function Write-NcTunnelEvidence {
    if (-not (Test-Path $tunnelLogPath)) { return }
    $tail = @(Get-Content $tunnelLogPath -Tail 6 -ErrorAction SilentlyContinue)
    if ($tail.Count -eq 0) { return }
    try {
        foreach ($line in $tail) {
            $short = [string]$line
            if ($short.Length -gt 300) { $short = $short.Substring(0, 300) + '...' }
            Add-Content -Path $healLogPath -Encoding UTF8 -Value ('  | ' + $short)
        }
    } catch { }
}

function Wait-NcCondition {
    param([scriptblock]$Test, [int]$Seconds = 15)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt $Seconds) {
        if (& $Test) { return $true }
        Start-Sleep -Milliseconds 400
    }
    return $false
}

Initialize-NcHealLog
Initialize-NcTls
Write-NcSection 'Koruyucu kontrol'

$state = Get-NcState
if (-not $state) {
    Write-NcLog 'state.json yok: kurulum kaydi bulunamadi' 'ERROR'
    Save-NcHealState -Status 'failed' -Detail 'state.json yok'
    exit 2
}
$mode = [string]$state.mode
$fragPort = 0
if ($state.fragPort -and [int]$state.fragPort -gt 0) { $fragPort = [int]$state.fragPort }
Write-NcLog ("mod={0}, kurulum={1}, surum={2}" -f $mode, $state.installedAt, $state.version) 'INFO'

# The user pressed "Baglantiyi Kes": a guardian run must not undo that.
if ($null -ne $state.running -and -not [bool]$state.running) {
    Write-NcLog 'tunel kapali (kullanici kapatti); yapilacak islem yok' 'INFO'
    Save-NcHealState -Status 'healthy' -Detail 'tunel kapali'
    if ($Quiet) { exit 0 }
    exit 0
}

$restarts = 0

# ------------------------------------------------------------- 1. binaries --
if (-not (Test-NcSingBoxBinary $singBoxPath)) {
    Add-NcProblem 'sing-box.exe eksik veya calismiyor'
    $staging = Join-Path $env:TEMP ('netcord-heal-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $staging | Out-Null
    try {
        $fresh = Resolve-NcSingBoxBinary -Arch (Get-NcArchitecture) -RepoDir '' -InstallDir $script:NcInstallDir -Staging $staging
        $localCopy = Find-NcLocalBinary -Name 'sing-box.exe' -RepoDir '' -InstallDir $script:NcInstallDir
        if (-not $fresh) { $fresh = $localCopy }
        if ($fresh -and (Test-NcSingBoxBinary $fresh) -and [IO.Path]::GetFullPath($fresh) -ne [IO.Path]::GetFullPath($singBoxPath)) {
            Copy-Item $fresh $singBoxPath -Force -ErrorAction Stop
        }
        if (Test-NcSingBoxBinary $singBoxPath) { Add-NcFix 'sing-box.exe geri getirildi' }
    } catch {
        Write-NcLog ("sing-box onarimi basarisiz: " + $_.Exception.Message) 'ERROR'
    } finally {
        if (Test-Path $staging) { Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
if (-not (Test-Path $wintunPath)) {
    Add-NcProblem 'wintun.dll eksik'
    $staging = Join-Path $env:TEMP ('netcord-heal-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $staging | Out-Null
    try {
        $freshDll = Resolve-NcWintunBinary -Arch (Get-NcArchitecture) -RepoDir '' -InstallDir $script:NcInstallDir -Staging $staging
        if ($freshDll -and [IO.Path]::GetFullPath($freshDll) -ne [IO.Path]::GetFullPath($wintunPath)) {
            Copy-Item $freshDll $wintunPath -Force -ErrorAction Stop
            Add-NcFix 'wintun.dll geri getirildi'
        }
    } catch {
        Write-NcLog ("wintun onarimi basarisiz: " + $_.Exception.Message) 'ERROR'
    } finally {
        if (Test-Path $staging) { Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
if ($mode -eq 'dpi' -and -not (Test-Path $fragPath)) {
    Add-NcProblem 'warp-frag.exe eksik (DPI modu calisamaz)'
    $toolCore = Join-Path (Join-Path $script:NcInstallDir 'tools') 'warpfrag\WarpFrag.cs'
    $sourcePath = $toolCore
    if (-not (Test-Path $sourcePath)) { $sourcePath = Join-Path $EngineDir 'warpfrag\WarpFrag.cs' }
    if (Test-Path $sourcePath) {
        if (Build-NcFragProxy -SourcePath $sourcePath -OutputPath $fragPath) { Add-NcFix 'warp-frag.exe yeniden derlendi' }
    }
}
if (-not (Test-NcSingBoxBinary $singBoxPath)) {
    Write-NcLog 'sing-box olmadan onarim yapilamaz' 'ERROR'
    Save-NcHealState -Status 'failed' -Detail 'sing-box yok'
    exit 2
}

# ---------------------------------------------------------------- 2. tasks --
$tunnelTask = Find-NcTaskInfo -Name $script:NcTunnelTask
if (-not $tunnelTask) {
    Add-NcProblem ("gorev yok: {0}" -f $script:NcTunnelTask)
    try {
        Register-NcStartupTask -Name $script:NcTunnelTask -Executable $singBoxPath `
            -Arguments ("run -c `"{0}`"" -f $configPath) `
            -WorkingDirectory $script:NcInstallDir -Description 'NetCord - browser tunnel'
        Add-NcFix 'tunel gorevi yeniden olusturuldu'
    } catch { Write-NcLog ("tunel gorevi olusturulamadi: " + $_.Exception.Message) 'ERROR' }
} elseif ([string]$tunnelTask.State -eq 'Disabled') {
    Add-NcProblem 'tunel gorevi devre disi'
    if (Enable-NcTask -Name $script:NcTunnelTask) { Add-NcFix 'tunel gorevi etkinlestirildi' }
}
if ($mode -eq 'dpi') {
    $fragTask = Find-NcTaskInfo -Name $script:NcFragTask
    if (-not $fragTask) {
        Add-NcProblem 'parcalama gorevi yok'
        try {
            Register-NcStartupTask -Name $script:NcFragTask -Executable $fragPath `
                -Arguments ("--port {0} --mode tlsrec --delay 3 --log `"{1}`"" -f $fragPort, (Join-Path $script:NcInstallDir 'frag.log')) `
                -WorkingDirectory $script:NcInstallDir -Description 'NetCord - TLS fragmentation proxy'
            Add-NcFix 'parcalama gorevi yeniden olusturuldu'
        } catch { Write-NcLog ("parcalama gorevi olusturulamadi: " + $_.Exception.Message) 'ERROR' }
    }
}

# --------------------------------------------------------------- 3. config --
function Repair-NcConfigFile {
    $browser = $null
    if ($state.browser -and $state.browser.exe) {
        $candidate = [string]$state.browser.exe
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $browser = $state.browser }
    }
    if (-not $browser) {
        $detected = Get-NcDefaultBrowser
        if ($detected.ok) { $browser = $detected }
    }
    if (-not $browser) {
        Write-NcLog 'tarayici kapsami yeniden uretilemedi' 'ERROR'
        return $false
    }
    try {
        if ($mode -eq 'dpi') {
            if ($fragPort -le 0) {
                $fragPort = Get-NcFreeTcpPort -Preferred $script:NcDefaultFragPort
                $script:NcHealFragPort = $fragPort
            }
            $config = New-NcDpiConfig -Browser $browser -FragPort $fragPort -LogPath $tunnelLogPath
        } else {
            $account = Read-NcJsonFile (Join-Path $script:NcInstallDir 'account.json')
            if (-not $account) { Write-NcLog 'account.json yok: WARP config uretilemiyor' 'ERROR'; return $false }
            $endpointRecord = $null
            if ($state.endpoint -and $state.endpoint.address) {
                $endpointRecord = [pscustomobject]@{ Address = [string]$state.endpoint.address; Port = [int]$state.endpoint.port }
            }
            if (-not $endpointRecord) {
                $candidates = @(Get-NcEndpointCandidates -Account $account -MaxCount 1)
                if ($candidates.Count -gt 0) { $endpointRecord = $candidates[0] }
            }
            if (-not $endpointRecord) { Write-NcLog 'WARP uc noktasi yok' 'ERROR'; return $false }
            $config = New-NcWarpConfig -Account $account -Endpoint $endpointRecord -Browser $browser -LogPath $tunnelLogPath
        }
        Write-NcJsonFile $configPath $config
        Set-NcPrivateAcl $configPath
        $check = Test-NcConfigFile -SingBoxPath $singBoxPath -ConfigPath $configPath
        if ($check.Ok) { return $true }
        Write-NcLog ("config dogrulanamadi: " + $check.Detail) 'ERROR'
        return $false
    } catch {
        Write-NcLog ("config onarimi basarisiz: " + $_.Exception.Message) 'ERROR'
        return $false
    }
}

$script:NcHealFragPort = 0
if (-not (Test-Path $configPath)) {
    Add-NcProblem 'config.json yok'
    if (Repair-NcConfigFile) { Add-NcFix 'config.json yeniden uretildi' }
} else {
    $check = Test-NcConfigFile -SingBoxPath $singBoxPath -ConfigPath $configPath
    if (-not $check.Ok) {
        Add-NcProblem 'config.json gecersiz (sing-box check basarisiz)'
        if (Repair-NcConfigFile) { Add-NcFix 'config.json onarildi' }
    }
}

if ($mode -eq 'dpi' -and $script:NcHealFragPort -gt 0 -and $script:NcHealFragPort -ne $fragPort) {
    $fragPort = $script:NcHealFragPort
    try {
        Register-NcStartupTask -Name $script:NcFragTask -Executable $fragPath `
            -Arguments ("--port {0} --mode tlsrec --delay 3 --log `"{1}`"" -f $fragPort, (Join-Path $script:NcInstallDir 'frag.log')) `
            -WorkingDirectory $script:NcInstallDir -Description 'NetCord - TLS fragmentation proxy'
        Add-NcFix ("parcalama gorevi yeni port ile yazildi: " + $fragPort)
    } catch {
        Write-NcLog ("parcalama gorevi yazilamadi: " + $_.Exception.Message) 'WARN'
    }
}

# ---------------------------------------------------------- 4. WarpCord -----
$ownSingBox = @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath)
if (@($ownSingBox).Count -eq 0) {
    $warpCord = Get-NcWarpCordInfo
    if ($warpCord.running) {
        Add-NcProblem 'kendi tunelimiz kapali, WarpCord tuneli calisiyor'
        if (Stop-NcWarpCord) {
            Add-NcFix 'WarpCord tuneli devralindi'
            Add-Member -InputObject $state -NotePropertyName 'replacedWarpCord' -NotePropertyValue $true -Force
            Add-Member -InputObject $state -NotePropertyName 'disabledWarpCord' -NotePropertyValue @($script:NcWarpCordTasks) -Force
            Save-NcState -State $state
        }
    }
}

# ------------------------------------------------------ 5. process and TUN --
if (@(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath).Count -eq 0) {
    Add-NcProblem 'sing-box calismiyor'
    Write-NcTunnelEvidence
    if ($restarts -lt 2) {
        $restarts++
        Start-NcRuntime
        if (Wait-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath -TimeoutSeconds $WaitSeconds) {
            Add-NcFix 'tunel yeniden baslatildi'
        }
    }
}

$tun = Get-NcTunState
if (($tun.status -ne 'Up') -and $restarts -lt 2) {
    Add-NcProblem 'TUN adaptoru yok'
    $restarts++
    Start-NcRuntime
    $tun = Wait-NcTun -TimeoutSeconds $WaitSeconds
    if ($tun.present -and $tun.status -eq 'Up') { Add-NcFix 'TUN adaptoru geri geldi' }
}

# ------------------------------------------------------------ 6. DPI proxy --
if ($mode -eq 'dpi') {
    $fragRunning = @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath).Count -gt 0
    if (-not $fragRunning -and $fragPort -gt 0) { $fragRunning = Test-NcTcpPort -Port $fragPort -TimeoutMs 500 }
    if (-not $fragRunning) {
        Add-NcProblem 'parcalama proxy calismiyor'
        $fragTaskInfo = Find-NcTaskInfo -Name $script:NcFragTask
        if ($fragTaskInfo) {
            try { Start-ScheduledTask -TaskName $script:NcFragTask -ErrorAction SilentlyContinue } catch { }
        } elseif (Test-Path $fragPath) {
            try {
                Start-Process -FilePath $fragPath -ArgumentList @('--port', "$fragPort", '--mode', 'tlsrec', '--delay', '3', '--log', (Join-Path $script:NcInstallDir 'frag.log')) -WindowStyle Hidden -ErrorAction SilentlyContinue
            } catch { }
        }
        if (Wait-NcCondition -Seconds 15 -Test { if ($fragPort -gt 0) { Test-NcTcpPort -Port $fragPort -TimeoutMs 400 } else { $false } }) {
            Add-NcFix 'parcalama proxy yeniden baslatildi'
        }
    }
}

# ---------------------------------------------------------------- 7. net -----
$internet = Test-NcInternet
if (-not $internet.Ok) {
    Add-NcProblem ("internet erisimi yok: " + $internet.Detail)
    Write-NcTunnelEvidence
    if ($restarts -lt 2) {
        $restarts++
        Start-NcRuntime
        Start-Sleep -Seconds 2
        $internet = Test-NcInternet
        if ($internet.Ok) { Add-NcFix 'internet erisimi geri geldi' }
    }
}

# -------------------------------------------------------------- 8. result ---
$fragOk = $true
if ($mode -eq 'dpi') {
    $fragOk = @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath).Count -gt 0
    if (-not $fragOk -and $fragPort -gt 0) { $fragOk = Test-NcTcpPort -Port $fragPort -TimeoutMs 500 }
}
$tun = Get-NcTunState
$healthy = (@(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath).Count -gt 0) -and
           ($tun.present -and $tun.status -eq 'Up') -and $fragOk

if ($healthy) {
    if ($script:Fixes.Count -eq 0) {
        Write-NcLog 'saglikli' 'OK'
        Save-NcHealState -Status 'healthy'
        exit 0
    }
    Write-NcLog ("onarildi: {0} islem" -f $script:Fixes.Count) 'OK'
    Save-NcHealState -Status 'repaired'
    if ($Quiet) { exit 0 }
    exit 1
}

Write-NcLog ("onarilamadi: {0} sorun kaldi" -f $script:Problems.Count) 'ERROR'
Save-NcHealState -Status 'failed' -Detail 'tunel saglikli degil'
exit 2
