# ============================================================================
#  NetCord core  -  shared engine for the NetCord desktop app.
#  PowerShell 5.1 compatible, no external modules, no Python required.
#
#  Everything here is ASCII on purpose: Windows PowerShell 5.1 reads BOM-less
#  files as ANSI, and a Turkish "i" in a script is a very expensive bug.
#
#  NetCord tunnels exactly one browser (the machine's default one) plus the
#  NetCord GUI itself. Everything else stays on the normal route.
# ============================================================================

# A polluted PSModulePath (for example a PowerShell 7 Store install) makes
# Windows PowerShell 5.1 autoload the *wrong* Microsoft.PowerShell.Security /
# Defender / ScheduledTasks modules, and then Get-ExecutionPolicy and friends
# fail with "module could not be loaded". Reset it for this process only.
if ($PSVersionTable.PSVersion.Major -le 5) {
    $env:PSModulePath = @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Modules'),
        (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules'),
        (Join-Path $env:WINDIR 'system32\WindowsPowerShell\v1.0\Modules')
    ) -join ';'
}

$script:NcVersion          = '1.0.0'
$script:NcInstallDir       = 'C:\ProgramData\NetCord'
$script:NcLocalAppDataDir  = Join-Path $env:LOCALAPPDATA 'NetCord'
$script:NcTunnelTask       = 'NetCordTunnel'
$script:NcFragTask         = 'NetCordFrag'
$script:NcHealTask         = 'NetCordHeal'
$script:NcHealEveryMinutes = 5
$script:NcFirewallPrefix   = 'NetCord'
$script:NcTunName          = 'NetCord'
$script:NcTunAddress       = '172.19.0.1/30'
$script:NcTunMtu           = 1400
$script:NcDefaultFragPort  = 1081
$script:NcSingBoxVersion   = '1.14.4'
$script:NcWintunVersion    = '0.14.1'
$script:NcHealScriptName   = 'netcord-heal.ps1'
$script:NcCoreScriptName   = 'netcord-core.ps1'

# WarpCord is the reference implementation and may be live on the same PC.
# NetCord never deletes or edits anything below; it only reads for conflict
# detection and (on a real install) stops the tasks/processes so that two
# auto-route TUNs never fight over the default route.
$script:NcWarpCordDir   = 'C:\ProgramData\DiscordTunnel'
$script:NcWarpCordTasks = @('DiscordOnlyTunnel', 'WarpCordFrag', 'WarpCordHeal')
$script:NcWarpCordTun   = 'WarpCord'
$script:NcWarpCordSingBox = 'C:\ProgramData\DiscordTunnel\sing-box.exe'

$script:NcLogPath = $null

# Cloudflare WARP anycast. The registration response tells us the closest one,
# but Turkish ISPs like to block individual addresses/ports, so we keep a
# fallback matrix and let the prober pick what actually works on this line.
$script:NcWarpEndpointIps = @(
    '162.159.192.1', '162.159.193.1', '162.159.195.1',
    '188.114.96.1', '188.114.97.1', '188.114.98.1', '188.114.99.1'
)
$script:NcWarpEndpointPorts = @(2408, 500, 1701, 4500)
$script:NcWarpEndpointV6 = @('2606:4700:d0::a29f:c001', '2606:4700:d0::a29f:c009')
$script:NcWarpPeerPublicKey = 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo='

# ----------------------------------------------------------------- logging --
function Initialize-NcLog {
    param([string]$Path, [string]$Title = 'NetCord')
    $script:NcLogPath = $Path
    if ($Path) {
        $dir = Split-Path -Parent $Path
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        try {
            [IO.File]::WriteAllText($Path, "=== $Title $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===`r`n", (New-Object Text.UTF8Encoding($false)))
        } catch { $script:NcLogPath = $null }
    }
}

function Add-NcLogFileLine {
    param([string]$Line)
    if (-not $script:NcLogPath) { return }
    try {
        Add-Content -Path $script:NcLogPath -Value ("{0}  {1}" -f (Get-Date -Format 'HH:mm:ss'), $Line) -Encoding UTF8
    } catch { }
}

function Write-NcLog {
    param([string]$Message, [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'STEP')][string]$Level = 'INFO')
    $color = switch ($Level) {
        'OK'    { 'Green' }
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
        'STEP'  { 'Cyan' }
        default { 'Gray' }
    }
    $prefix = switch ($Level) {
        'OK'    { '[ OK ]' }
        'WARN'  { '[!]' }
        'ERROR' { '[!!] HATA:' }
        'STEP'  { '===>' }
        default { '[ -- ]' }
    }
    $line = "$prefix $Message"
    Write-Host $line -ForegroundColor $color
    Add-NcLogFileLine $line
}

function Write-NcSection {
    param([string]$Title)
    Write-Host ''
    Write-Host ('--- {0} ' -f $Title) -ForegroundColor DarkCyan -NoNewline
    Write-Host ('-' * [Math]::Max(0, 60 - $Title.Length)) -ForegroundColor DarkGray
    Add-NcLogFileLine ''
    Add-NcLogFileLine "--- $Title ---"
}

function Write-NcValue {
    param([string]$Label, [string]$Value, [string]$Color = 'White', [int]$Width = 14)
    $format = '  {0,-' + $Width + '} '
    Write-Host ($format -f $Label) -ForegroundColor DarkGray -NoNewline
    Write-Host $Value -ForegroundColor $Color
}

# --------------------------------------------------------------- elevation --
function Test-NcAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-NcConstrainedLanguage {
    return ([string]$ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage')
}

function Invoke-NcSelfElevate {
    # Re-launch the calling script through UAC, passing every bound parameter
    # back verbatim. Returns 0 when the elevated copy was started, 3 when UAC
    # was refused (the contract's "admin required" code).
    param([string]$ScriptPath, $Parameters)
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $ScriptPath))
    if ($Parameters) {
        foreach ($key in $Parameters.Keys) {
            $value = $Parameters[$key]
            if ($value -is [switch]) {
                if ($value.IsPresent) { $argList += "-$key" }
            } elseif ($null -ne $value -and "$value" -ne '') {
                $argList += @("-$key", ('"{0}"' -f $value))
            }
        }
    }
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList | Out-Null
        return 0
    } catch {
        Write-Host 'UAC reddedildi veya yonetici haklari verilmedi.' -ForegroundColor Red
        return 3
    }
}

# -------------------------------------------------------------- utilities ---
function Initialize-NcTls {
    # Windows PowerShell 5.1 defaults to TLS 1.0 on some builds; GitHub and
    # Cloudflare both refuse it. This is the single most common install failure.
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    } catch { }
    try {
        [Net.ServicePointManager]::Expect100Continue = $false
    } catch { }
}

function Get-NcArchitecture {
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
    switch ($arch.ToUpperInvariant()) {
        'AMD64' { return 'amd64' }
        'ARM64' { return 'arm64' }
        'X86'   { return 'x86' }
        default { return 'unknown' }
    }
}

function Test-NcTcpPort {
    param([string]$ComputerName = '127.0.0.1', [int]$Port, [int]$TimeoutMs = 1000)
    $client = New-Object Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect($ComputerName, $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($async)
        return $true
    } catch {
        return $false
    } finally {
        try { $client.Close() } catch { }
    }
}

function Get-NcFreeTcpPort {
    param([int]$Preferred = 0)
    if ($Preferred -gt 0) {
        $listener = $null
        try {
            $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $Preferred)
            $listener.Start()
            return $Preferred
        } catch {
        } finally {
            if ($listener) { try { $listener.Stop() } catch { } }
        }
    }
    $probe = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = ([Net.IPEndPoint]$probe.LocalEndpoint).Port
    $probe.Stop()
    return $port
}

# ------------------------------------------------------------ json / state --
function Write-NcJsonFile {
    param([string]$Path, $Object)
    $json = $Object | ConvertTo-Json -Depth 40
    # UTF8 *without* BOM: sing-box (Go) rejects a BOM as "invalid character".
    [IO.File]::WriteAllText($Path, $json, (New-Object Text.UTF8Encoding($false)))
}

function Read-NcJsonFile {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path $Path)) { return $null }
    try {
        return (Get-Content -Path $Path -Raw -ErrorAction Stop | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Get-NcStatePath {
    return (Join-Path $script:NcInstallDir 'state.json')
}

function Get-NcState {
    $state = Read-NcJsonFile (Get-NcStatePath)
    if (-not $state) { return $null }
    return $state
}

function Save-NcState {
    param($State)
    if (-not (Test-Path $script:NcInstallDir)) { New-Item -ItemType Directory -Force -Path $script:NcInstallDir | Out-Null }
    Write-NcJsonFile (Get-NcStatePath) $State
}

function Test-NcInstalled {
    return [bool](Test-Path (Get-NcStatePath))
}

function Set-NcPrivateAcl {
    param([string]$Path)
    # The WARP private key is anonymous and free, but it is still a private key.
    # ProgramData is world-readable, so drop inheritance and keep SYSTEM, the
    # Administrators group and the current user (never lock the user out).
    if (-not $Path -or -not (Test-Path $Path)) { return }
    $sid = ''
    try { $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch { }
    $grants = @('*S-1-5-18:F', '*S-1-5-32-544:F')
    if ($sid) { $grants += "*$($sid):F" }
    try {
        & icacls $Path /inheritance:r /grant:r @grants 2>&1 | Out-Null
    } catch { }
}

# ----------------------------------------------------------- registry bits --
function Get-NcRegistryValue {
    param([string]$Path, [string]$Name = '')
    if (-not $Path) { return $null }
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        return $key.GetValue($Name, $null)
    } catch {
        return $null
    }
}

function Get-NcUserChoiceProgId {
    foreach ($protocol in @('https', 'http')) {
        $path = "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\$protocol\UserChoice"
        $progId = Get-NcRegistryValue -Path $path -Name 'ProgId'
        if ($progId -and "$progId".Trim()) { return [string]$progId }
    }
    return ''
}

# ---------------------------------------------------- browser detection ----
# Contract section 5: family table. Every candidate path below is Test-Path
# validated before use; stale registry entries are common on real machines.
function Join-NcPathSafe {
    param([string]$Base, [string]$Tail)
    if (-not $Base) { return '' }
    return (Join-Path $Base $Tail)
}

function Get-NcBrowserFamilies {
    $pf = $env:ProgramFiles
    if (-not $pf) { $pf = 'C:\Program Files' }
    $pf86 = ${env:ProgramFiles(x86)}
    if (-not $pf86) { $pf86 = 'C:\Program Files (x86)' }
    $lad = $env:LOCALAPPDATA
    if (-not $lad) { $lad = '' }

    return @(
        [pscustomobject]@{
            Family = 'chrome'; Name = 'Google Chrome'; ExeName = 'chrome.exe'
            Hints = @('\Google\Chrome\')
            Paths = @(
                (Join-NcPathSafe $pf 'Google\Chrome\Application\chrome.exe'),
                (Join-NcPathSafe $pf86 'Google\Chrome\Application\chrome.exe'),
                (Join-NcPathSafe $lad 'Google\Chrome\Application\chrome.exe')
            )
        },
        [pscustomobject]@{
            Family = 'edge'; Name = 'Microsoft Edge'; ExeName = 'msedge.exe'
            Hints = @('\Microsoft\Edge\')
            Paths = @(
                (Join-NcPathSafe $pf86 'Microsoft\Edge\Application\msedge.exe'),
                (Join-NcPathSafe $pf 'Microsoft\Edge\Application\msedge.exe')
            )
        },
        [pscustomobject]@{
            Family = 'brave'; Name = 'Brave'; ExeName = 'brave.exe'
            Hints = @('\Brave-Browser\', '\BraveSoftware\')
            Paths = @(
                (Join-NcPathSafe $pf 'BraveSoftware\Brave-Browser\Application\brave.exe'),
                (Join-NcPathSafe $pf86 'BraveSoftware\Brave-Browser\Application\brave.exe'),
                (Join-NcPathSafe $lad 'BraveSoftware\Brave-Browser\Application\brave.exe')
            )
        },
        [pscustomobject]@{
            Family = 'firefox'; Name = 'Firefox'; ExeName = 'firefox.exe'
            Hints = @('\Mozilla Firefox\')
            Paths = @(
                (Join-NcPathSafe $pf 'Mozilla Firefox\firefox.exe'),
                (Join-NcPathSafe $pf86 'Mozilla Firefox\firefox.exe')
            )
        },
        [pscustomobject]@{
            Family = 'opera'; Name = 'Opera'; ExeName = 'opera.exe'
            Hints = @('\Opera\')
            Paths = @(
                (Join-NcPathSafe $lad 'Programs\Opera\opera.exe'),
                (Join-NcPathSafe $pf 'Opera\opera.exe')
            )
        },
        [pscustomobject]@{
            Family = 'vivaldi'; Name = 'Vivaldi'; ExeName = 'vivaldi.exe'
            Hints = @('\Vivaldi\')
            Paths = @(
                (Join-NcPathSafe $lad 'Vivaldi\Application\vivaldi.exe'),
                (Join-NcPathSafe $pf 'Vivaldi\Application\vivaldi.exe')
            )
        },
        [pscustomobject]@{
            Family = 'yandex'; Name = 'Yandex Browser'; ExeName = 'browser.exe'
            Hints = @('\Yandex\')
            Paths = @(
                (Join-NcPathSafe $lad 'Yandex\YandexBrowser\Application\browser.exe'),
                (Join-NcPathSafe $pf 'Yandex\YandexBrowser\Application\browser.exe')
            )
        },
        [pscustomobject]@{
            Family = 'chromium'; Name = 'Chromium'; ExeName = 'chrome.exe'
            Hints = @('\Chromium\')
            Paths = @(
                (Join-NcPathSafe $lad 'Chromium\Application\chrome.exe'),
                (Join-NcPathSafe $pf 'Chromium\Application\chrome.exe')
            )
        },
        [pscustomobject]@{
            Family = 'thorium'; Name = 'Thorium'; ExeName = 'thorium.exe'
            Hints = @('\Thorium\')
            Paths = @(
                (Join-NcPathSafe $lad 'Thorium\Application\thorium.exe'),
                (Join-NcPathSafe $pf 'Thorium\Application\thorium.exe')
            )
        }
    )
}

function Get-NcBrowserFamilyInfo {
    param([string]$Family)
    if (-not $Family) { return $null }
    foreach ($entry in @(Get-NcBrowserFamilies)) {
        if ($entry.Family -eq $Family) { return $entry }
    }
    return $null
}

function Resolve-NcBrowserFamily {
    # Path hints win over the image name: Chromium and Thorium both ship
    # chrome.exe-style launchers, and Yandex calls its binary browser.exe.
    param([string]$ExePath)
    if (-not $ExePath) { return 'other' }
    $path = $ExePath.ToLowerInvariant()
    $order = @('thorium', 'chromium', 'brave', 'edge', 'vivaldi', 'yandex', 'opera', 'firefox', 'chrome')
    foreach ($family in $order) {
        $info = Get-NcBrowserFamilyInfo -Family $family
        if (-not $info) { continue }
        foreach ($hint in $info.Hints) {
            if ($path.Contains($hint.ToLowerInvariant())) { return $family }
        }
    }
    $leaf = [IO.Path]::GetFileName($ExePath).ToLowerInvariant()
    switch ($leaf) {
        'msedge.exe'   { return 'edge' }
        'brave.exe'    { return 'brave' }
        'firefox.exe'  { return 'firefox' }
        'opera.exe'    { return 'opera' }
        'vivaldi.exe'  { return 'vivaldi' }
        'thorium.exe'  { return 'thorium' }
        'browser.exe'  { return 'yandex' }
        'chrome.exe'   { return 'chrome' }
    }
    return 'other'
}

function Get-NcBrowserDisplayName {
    param([string]$Family, [string]$ExePath)
    $info = Get-NcBrowserFamilyInfo -Family $Family
    if ($info) { return $info.Name }
    if ($ExePath -and (Test-Path -LiteralPath $ExePath)) {
        try {
            $description = [string](Get-Item -LiteralPath $ExePath).VersionInfo.FileDescription
            if ($description -and $description.Trim()) { return $description.Trim() }
        } catch { }
    }
    if ($ExePath) { return [IO.Path]::GetFileNameWithoutExtension($ExePath) }
    return 'Tarayici'
}

function Get-NcBrowserPathRegex {
    # (?i)^<escaped exe dir>\\.*$ - version subdirectories of Chromium-family
    # browsers (Application\<version>\chrome.exe) are covered by folding the
    # version segment back onto the Application directory.
    param([string]$ExePath)
    if (-not $ExePath) { return '' }
    $dir = Split-Path -Parent $ExePath
    if (-not $dir) { return '' }
    $leaf = Split-Path -Leaf $dir
    $parent = Split-Path -Parent $dir
    $parentLeaf = if ($parent) { Split-Path -Leaf $parent } else { '' }
    if ($parentLeaf -and $parentLeaf -ieq 'Application' -and $leaf -match '^\d+(\.[0-9]+)+$') { $dir = $parent }
    return ('(?i)^' + [regex]::Escape($dir) + '\\.*$')
}

function ConvertFrom-NcBrowserCommandLine {
    # "C:\...\brave.exe" --single-argument %1  ->  C:\...\brave.exe
    # C:\Program Files\X\app.exe -- "%1"       ->  C:\Program Files\X\app.exe
    param([string]$CommandLine)
    if (-not $CommandLine) { return '' }
    $text = ([string]$CommandLine).Trim()
    if (-not $text) { return '' }
    if ($text -match '^\s*"([^"]+?\.exe)"') { return $Matches[1] }
    if ($text -match '"([^"]+?\.exe)"') { return $Matches[1] }
    $index = $text.ToLowerInvariant().IndexOf('.exe')
    if ($index -gt 0) {
        $candidate = $text.Substring(0, $index + 4).Trim().Trim('"')
        if ($candidate) { return $candidate }
    }
    return ''
}

function Test-NcUnsupportedHandler {
    param([string]$ExePath)
    if (-not $ExePath) { return $false }
    $leaf = [IO.Path]::GetFileName($ExePath).ToLowerInvariant()
    $blocked = @('rundll32.exe', 'dllhost.exe', 'launchwinapp.exe', 'openwith.exe', 'applicationframehost.exe')
    return ($blocked -contains $leaf)
}

function Test-NcUnsupportedProgId {
    param([string]$ProgId)
    if (-not $ProgId) { return $false }
    return ([string]$ProgId -match '^(AppX|MSEdgePDF|IE\.)')
}

function Get-NcProgIdFamilyHint {
    # Registry ProgIds are stable prefixes plus a per-user hash:
    # BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU, MSEdgeHTM, FirefoxURL-<hash>, ...
    param([string]$ProgId)
    if (-not $ProgId) { return '' }
    $map = @(
        @('BraveHTML', 'brave'), @('Brave', 'brave'),
        @('MSEdgeHTM', 'edge'), @('MSEdgeDHTML', 'edge'), @('MSEdgeMHT', 'edge'),
        @('FirefoxURL', 'firefox'), @('FirefoxHTML', 'firefox'),
        @('ChromeHTML', 'chrome'), @('Chrome', 'chrome'),
        @('ChromiumHTML', 'chromium'), @('ThoriumHTML', 'thorium'),
        @('OperaStable', 'opera'), @('OperaHTML', 'opera'), @('Opera', 'opera'),
        @('VivaldiHTML', 'vivaldi'), @('Vivaldi', 'vivaldi'),
        @('YandexBrowser', 'yandex'), @('YandexHTML', 'yandex')
    )
    foreach ($pair in $map) {
        if ($ProgId.StartsWith($pair[0], [StringComparison]::OrdinalIgnoreCase)) { return $pair[1] }
    }
    return ''
}

function Get-NcProgIdCommand {
    param([string]$ProgId)
    if (-not $ProgId) { return '' }
    foreach ($root in @('HKCU:\Software\Classes', 'HKLM:\Software\Classes')) {
        $command = Get-NcRegistryValue -Path (Join-Path $root ($ProgId + '\shell\open\command'))
        if ($command -and "$command".Trim()) { return [string]$command }
    }
    # Fallback: Application\<exe>\shell\open\command, using the family hint.
    $hint = Get-NcProgIdFamilyHint -ProgId $ProgId
    $info = Get-NcBrowserFamilyInfo -Family $hint
    if ($info) {
        foreach ($root in @('HKLM:\Software\Classes', 'HKCU:\Software\Classes')) {
            $command = Get-NcRegistryValue -Path (Join-Path $root ('Applications\' + $info.ExeName + '\shell\open\command'))
            if ($command -and "$command".Trim()) { return [string]$command }
        }
    }
    return ''
}

function Find-NcAppPathExe {
    # App Paths is the "where did this program install" registry. Stale entries
    # are common, so the result is always Test-Path validated.
    param([string]$ExeName)
    if (-not $ExeName) { return '' }
    $key = "HKLM:\Software\Microsoft\Windows\CurrentVersion\App Paths\$ExeName"
    $value = Get-NcRegistryValue -Path $key
    if ($value -and (Test-Path -LiteralPath ([string]$value) -PathType Leaf)) { return [string]$value }
    $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\$ExeName"
    $value = Get-NcRegistryValue -Path $key
    if ($value -and (Test-Path -LiteralPath ([string]$value) -PathType Leaf)) { return [string]$value }
    $hint = ''
    foreach ($entry in @(Get-NcBrowserFamilies)) {
        if ($entry.ExeName -ieq $ExeName) { $hint = $entry.Family; break }
    }
    if ($hint) { return (Find-NcKnownBrowserPath -Family $hint) }
    return ''
}

function Find-NcKnownBrowserPath {
    param([string]$Family)
    $info = Get-NcBrowserFamilyInfo -Family $Family
    if (-not $info) { return '' }
    foreach ($candidate in $info.Paths) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return ''
}

function New-NcBrowserRecord {
    param([string]$Exe, [string]$Source = '', [string]$ProgId = '')
    if (-not $Exe) { return $null }
    $family = Resolve-NcBrowserFamily -ExePath $Exe
    $exeName = [IO.Path]::GetFileName($Exe)
    $names = @($exeName)
    return [ordered]@{
        ok            = $true
        engineVersion = $script:NcVersion
        name          = (Get-NcBrowserDisplayName -Family $family -ExePath $Exe)
        family        = $family
        exe           = $Exe
        progId        = $ProgId
        processNames  = $names
        pathRegex     = (Get-NcBrowserPathRegex -ExePath $Exe)
        source        = $Source
    }
}

function Add-NcBrowserCandidate {
    param($List, $Seen, [string]$Exe)
    if (-not $Exe) { return }
    if ([IO.Path]::GetFileName($Exe) -ieq 'iexplore.exe') { return }
    if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return }
    $key = $Exe.ToLowerInvariant()
    if ($Seen.ContainsKey($key)) { return }
    $Seen[$key] = $true
    $record = New-NcBrowserRecord -Exe $Exe
    if ($record) { [void]$List.Add($record) }
}

function Get-NcInstalledBrowsers {
    $list = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($hive in @('HKLM:\Software\Clients\StartMenuInternet', 'HKCU:\Software\Clients\StartMenuInternet')) {
        if (-not (Test-Path -LiteralPath $hive)) { continue }
        foreach ($sub in @(Get-ChildItem -LiteralPath $hive -ErrorAction SilentlyContinue)) {
            $command = Get-NcRegistryValue -Path (Join-Path $sub.PSPath 'shell\open\command')
            $exe = ConvertFrom-NcBrowserCommandLine -CommandLine ([string]$command)
            if (-not $exe) {
                $icon = Get-NcRegistryValue -Path $sub.PSPath -Name 'DefaultIcon'
                if ($icon) { $exe = ((([string]$icon) -split ',')[0]).Trim().Trim('"') }
            }
            if ($exe) { Add-NcBrowserCandidate -List $list -Seen $seen -Exe $exe }
        }
    }
    foreach ($entry in @(Get-NcBrowserFamilies)) {
        foreach ($candidate in $entry.Paths) {
            Add-NcBrowserCandidate -List $list -Seen $seen -Exe $candidate
        }
    }
    return $list.ToArray()
}

function Set-NcDetectRecord {
    param($Result, $Record)
    foreach ($key in @('ok', 'name', 'family', 'exe', 'progId', 'processNames', 'pathRegex', 'source')) {
        if ($Record.Contains($key)) { $Result[$key] = $Record[$key] }
    }
    return $Result
}

function New-NcDetectFailure {
    param($Result, [string]$Reason, [string]$Detail)
    $Result['ok'] = $false
    $Result['reason'] = $Reason
    $Result['detail'] = $Detail
    return $Result
}

function Get-NcDefaultBrowser {
    param([string]$Exe = '')
    $result = [ordered]@{
        ok            = $false
        engineVersion = $script:NcVersion
        name          = ''
        family        = ''
        exe           = ''
        progId        = ''
        processNames  = @()
        pathRegex     = ''
        source        = ''
        candidates    = @()
    }

    $installed = @(Get-NcInstalledBrowsers)
    $result['candidates'] = @($installed | ForEach-Object {
        [ordered]@{ name = $_.name; family = $_.family; exe = $_.exe }
    })

    # 5) -Exe bypasses steps 1-4.
    if ($Exe) {
        if (Test-Path -LiteralPath $Exe -PathType Leaf) {
            $record = New-NcBrowserRecord -Exe $Exe -Source 'manual'
            return (Set-NcDetectRecord -Result $result -Record $record)
        }
        return (New-NcDetectFailure -Result $result -Reason 'missing-exe' -Detail ('Belirtilen tarayici bulunamadi: ' + $Exe))
    }

    # 1) UserChoice -> ProgId
    $progId = Get-NcUserChoiceProgId
    if ($progId) {
        $result['progId'] = $progId
        if (Test-NcUnsupportedProgId -ProgId $progId) {
            return (New-NcDetectFailure -Result $result -Reason 'unsupported-handler' -Detail ('Desteklenmeyen tarayici isleyicisi: ' + $progId))
        }
        # 2) ProgId -> shell\open\command -> exe
        $command = Get-NcProgIdCommand -ProgId $progId
        $exe = ConvertFrom-NcBrowserCommandLine -CommandLine ([string]$command)
        if ($exe -and (Test-NcUnsupportedHandler -ExePath $exe)) {
            return (New-NcDetectFailure -Result $result -Reason 'unsupported-handler' -Detail ('Desteklenmeyen isleyici: ' + $exe))
        }
        if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
            $record = New-NcBrowserRecord -Exe $exe -Source 'url-association' -ProgId $progId
            return (Set-NcDetectRecord -Result $result -Record $record)
        }
        # 3) Missing exe: App Paths by basename, then known install paths.
        $fallback = ''
        if ($exe) { $fallback = Find-NcAppPathExe -ExeName ([IO.Path]::GetFileName($exe)) }
        if (-not $fallback -and $exe) {
            $fallback = Find-NcKnownBrowserPath -Family (Resolve-NcBrowserFamily -ExePath $exe)
        }
        if (-not $fallback) {
            $hint = Get-NcProgIdFamilyHint -ProgId $progId
            $info = Get-NcBrowserFamilyInfo -Family $hint
            if ($info) {
                $fallback = Find-NcAppPathExe -ExeName $info.ExeName
                if (-not $fallback) { $fallback = Find-NcKnownBrowserPath -Family $hint }
            }
        }
        if ($fallback) {
            $record = New-NcBrowserRecord -Exe $fallback -Source 'url-association-app-path' -ProgId $progId
            return (Set-NcDetectRecord -Result $result -Record $record)
        }
        $detail = 'Varsayilan tarayicinin dosyasi bulunamadi'
        if ($exe) { $detail = $detail + ': ' + $exe }
        return (New-NcDetectFailure -Result $result -Reason 'missing-exe' -Detail $detail)
    }

    # 4) No UserChoice: only a single installed browser can be inferred safely.
    if ($installed.Count -eq 1) {
        $record = New-NcBrowserRecord -Exe $installed[0].exe -Source 'single-installed'
        return (Set-NcDetectRecord -Result $result -Record $record)
    }
    if ($installed.Count -eq 0) {
        return (New-NcDetectFailure -Result $result -Reason 'no-url-association' -Detail 'Varsayilan tarayici kaydi bulunamadi.')
    }
    return (New-NcDetectFailure -Result $result -Reason 'no-default-browser' -Detail 'Varsayilan tarayici secili degil; birden fazla tarayici kurulu.')
}

function Get-NcBrowserList {
    return @(Get-NcInstalledBrowsers)
}

# ----------------------------------------------------------------- crypto --
function Initialize-NcCrypto {
    if ('NetCordCrypto' -as [type]) { return $true }
    $source = @'
using System;
using System.Numerics;
using System.Security.Cryptography;

public static class NetCordCrypto
{
    static readonly BigInteger P = BigInteger.Pow(2, 255) - 19;
    static readonly BigInteger A24 = new BigInteger(121665);

    static BigInteger ToBig(byte[] b)
    {
        var t = new byte[b.Length + 1];
        Array.Copy(b, t, b.Length);
        return new BigInteger(t);
    }

    static byte[] To32(BigInteger v)
    {
        var raw = v.ToByteArray();
        var o = new byte[32];
        Array.Copy(raw, o, Math.Min(32, raw.Length));
        return o;
    }

    static void CSwap(BigInteger s, ref BigInteger a, ref BigInteger b)
    {
        BigInteger d = s * ((a - b) % P);
        a = (a - d) % P;
        b = (b + d) % P;
    }

    public static byte[] ScalarMult(byte[] kIn, byte[] uIn)
    {
        var k = new byte[32];
        Array.Copy(kIn, k, 32);
        k[0] &= 248; k[31] &= 127; k[31] |= 64;
        BigInteger kInt = new BigInteger(k);
        var u = new byte[32];
        Array.Copy(uIn, u, 32);
        u[31] &= 127;
        BigInteger x1 = ToBig(u);
        BigInteger x2 = BigInteger.One, z2 = BigInteger.Zero, x3 = x1, z3 = BigInteger.One;
        BigInteger swap = BigInteger.Zero;
        for (int t = 254; t >= 0; t--)
        {
            BigInteger kt = (kInt >> t) & BigInteger.One;
            swap ^= kt;
            CSwap(swap, ref x2, ref x3);
            CSwap(swap, ref z2, ref z3);
            swap = kt;
            BigInteger a = (x2 + z2) % P;
            BigInteger aa = (a * a) % P;
            BigInteger b = (x2 - z2) % P;
            BigInteger bb = (b * b) % P;
            BigInteger e = (aa - bb) % P;
            BigInteger c = (x3 + z3) % P;
            BigInteger d = (x3 - z3) % P;
            BigInteger da = (d * a) % P;
            BigInteger cb = (c * b) % P;
            BigInteger sum = (da + cb) % P;
            BigInteger dif = (da - cb) % P;
            x3 = (sum * sum) % P;
            z3 = (x1 * ((dif * dif) % P)) % P;
            x2 = (aa * bb) % P;
            z2 = (e * ((aa + (A24 * e) % P) % P)) % P;
        }
        CSwap(swap, ref x2, ref x3);
        CSwap(swap, ref z2, ref z3);
        BigInteger inv = BigInteger.ModPow(z2, P - 2, P);
        return To32((x2 * inv) % P);
    }

    public static byte[] PublicKey(byte[] priv)
    {
        var basePoint = new byte[32];
        basePoint[0] = 9;
        return ScalarMult(priv, basePoint);
    }

    public static byte[] RandomBytes(int count)
    {
        var buffer = new byte[count];
        var rng = RandomNumberGenerator.Create();
        rng.GetBytes(buffer);
        return buffer;
    }
}
'@
    try {
        Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies 'System.Numerics' -ErrorAction Stop
        return $true
    } catch {
        Write-NcLog "X25519 derleyicisi yuklenemedi: $($_.Exception.Message)" 'ERROR'
        return $false
    }
}

function New-NcKeyPair {
    $private = [NetCordCrypto]::RandomBytes(32)
    $public = [NetCordCrypto]::PublicKey($private)
    return @{
        PrivateKey = [Convert]::ToBase64String($private)
        PublicKey  = [Convert]::ToBase64String($public)
    }
}

function Get-NcAccountFromConfig {
    param([string]$ConfigPath)
    $config = Read-NcJsonFile $ConfigPath
    if (-not $config -or -not $config.endpoints) { return $null }
    $endpoint = $null
    foreach ($candidate in @($config.endpoints)) {
        if ($candidate.type -eq 'wireguard') { $endpoint = $candidate; break }
    }
    if (-not $endpoint -or -not $endpoint.peers -or @($endpoint.peers).Count -lt 1) { return $null }
    $peer = @($endpoint.peers)[0]
    $address = ''
    if ($endpoint.address -and @($endpoint.address).Count -gt 0) { $address = ([string]@($endpoint.address)[0] -replace '/[0-9]+$', '') }
    $reserved = @(0, 0, 0)
    if ($peer.reserved) { $reserved = @($peer.reserved | ForEach-Object { [int]$_ }) }
    return [ordered]@{
        PrivateKey    = [string]$endpoint.private_key
        PublicKey     = ''
        AddressV4     = $address
        AddressV6     = ''
        PeerPublicKey = [string]$peer.public_key
        Reserved      = $reserved
        ClientId      = ''
        DeviceId      = ''
        AccountId     = ''
        EndpointV4    = [string]$peer.address
        EndpointV6    = ''
        EndpointHost  = ''
        Ports         = @([int]$peer.port)
        RegisteredAt  = 'mevcut config'
        Reused        = $true
    }
}

function ConvertTo-NcAccount {
    param($Response, [string]$PrivateKey)
    if (-not $Response -or -not $Response.config -or -not $Response.config.peers) { return $null }
    $config = $Response.config
    $peers = @($config.peers)
    if ($peers.Count -lt 1) { return $null }
    $peer = $peers[0]
    $clientId = [string]$config.client_id
    $reserved = @(0, 0, 0)
    if ($clientId) {
        try {
            $decoded = [Convert]::FromBase64String($clientId)
            if ($decoded.Length -ge 3) { $reserved = @([int]$decoded[0], [int]$decoded[1], [int]$decoded[2]) }
        } catch { }
    }
    $ports = @($script:NcWarpEndpointPorts)
    if ($peer.endpoint -and $peer.endpoint.ports) { $ports = @($peer.endpoint.ports | ForEach-Object { [int]$_ }) }
    $endpointV4 = ''
    $endpointV6 = ''
    if ($peer.endpoint) {
        if ($peer.endpoint.v4) { $endpointV4 = ([string]$peer.endpoint.v4 -replace ':[0-9]+$', '') }
        if ($peer.endpoint.v6) {
            $endpointV6 = [string]$peer.endpoint.v6
            if ($endpointV6 -match '^\[([^\]]+)\]') { $endpointV6 = $Matches[1] }
            else { $endpointV6 = ($endpointV6 -replace ':[0-9]+$', '') }
        }
    }
    $addressV4 = ''
    $addressV6 = ''
    if ($config.interface -and $config.interface.addresses) {
        $addressV4 = [string]$config.interface.addresses.v4
        $addressV6 = [string]$config.interface.addresses.v6
    }
    return [ordered]@{
        PrivateKey    = $PrivateKey
        PublicKey     = [string]$Response.key
        AddressV4     = $addressV4
        AddressV6     = $addressV6
        PeerPublicKey = [string]$peer.public_key
        Reserved      = $reserved
        ClientId      = $clientId
        DeviceId      = [string]$Response.id
        AccountId     = [string]$Response.account.id
        EndpointV4    = $endpointV4
        EndpointV6    = $endpointV6
        EndpointHost  = [string]$peer.endpoint.host
        Ports         = $ports
        RegisteredAt  = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

# ----------------------------------------------------------- registration --
function Invoke-NcPostJson {
    # Bounded by a job: Invoke-RestMethod has no reliable hard timeout in
    # PowerShell 5.1, and an installer must never hang on a silent server.
    param([string]$Uri, [string]$Json, [hashtable]$Headers, [string]$Proxy = '', [int]$TimeoutSec = 45, [switch]$Insecure)
    $job = Start-Job -ScriptBlock {
        param($uri, $body, $hdrs, $proxy, $timeout, $insecure)
        try {
            if ($insecure) { [Net.ServicePointManager]::ServerCertificateValidationCallback = { param($a, $b, $c, $d) $true } }
            $invoke = @{
                Uri             = $uri
                Method          = 'Post'
                Body            = $body
                ContentType     = 'application/json'
                Headers         = $hdrs
                TimeoutSec      = $timeout
                UseBasicParsing = $true
            }
            if ($proxy) { $invoke['Proxy'] = $proxy }
            $response = Invoke-RestMethod @invoke
            return @{ Ok = $true; Json = ($response | ConvertTo-Json -Depth 25); Error = '' }
        } catch {
            return @{ Ok = $false; Json = ''; Error = $_.Exception.Message }
        }
    } -ArgumentList $Uri, $Json, $Headers, $Proxy, $TimeoutSec, [bool]$Insecure
    $output = $null
    try {
        if (Wait-Job -Job $job -Timeout ($TimeoutSec + 10)) {
            $output = Receive-Job -Job $job -ErrorAction SilentlyContinue | Select-Object -Last 1
        }
    } finally {
        Stop-Job -Job $job -ErrorAction SilentlyContinue
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
    }
    if (-not $output) { return @{ Ok = $false; Json = ''; Error = 'istek zaman asimi' } }
    return $output
}

function New-NcRegistration {
    param([string]$Proxy = '', [int]$TimeoutSec = 45, [switch]$AllowInsecure, [switch]$Quiet)

    if (-not (Initialize-NcCrypto)) { return $null }

    $keyPair = New-NcKeyPair
    $body = [ordered]@{
        key           = $keyPair.PublicKey
        install_id    = ''
        fcm_token     = ''
        tos           = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        model         = 'PC'
        serial_number = ''
        locale        = 'en_US'
    }
    $json = $body | ConvertTo-Json -Compress
    $headers = @{
        'User-Agent'        = 'okhttp/3.12.1'
        'CF-Client-Version' = 'a-6.30-3106'
        'Accept'            = 'application/json'
    }

    $versions = @('v0a5641', 'v0a2158', 'v0i1909')
    $attempts = @()
    foreach ($version in $versions) {
        $uri = "https://api.cloudflareclient.com/$version/reg"
        $attempts += @{ Uri = $uri; Proxy = $Proxy }
        if ($Proxy) { $attempts += @{ Uri = $uri; Proxy = '' } }
    }

    foreach ($attempt in $attempts) {
        $label = $attempt.Uri
        if ($attempt.Proxy) { $label = "$label (proxy $($attempt.Proxy))" }
        $post = Invoke-NcPostJson -Uri $attempt.Uri -Json $json -Headers $headers `
            -Proxy $attempt.Proxy -TimeoutSec $TimeoutSec -Insecure:$AllowInsecure
        if (-not $post.Ok) {
            if (-not $Quiet) { Write-NcLog "kayit denemesi basarisiz: $label" 'WARN' }
            continue
        }
        try {
            $response = $post.Json | ConvertFrom-Json
            if (-not $response -or -not $response.config) { throw 'cevap beklenen formatta degil' }
            $account = ConvertTo-NcAccount -Response $response -PrivateKey $keyPair.PrivateKey
            if (-not $account -or -not $account.PeerPublicKey) { throw 'peer bilgisi eksik' }
            if (-not $Quiet) { Write-NcLog "WARP cihazi kaydedildi ($($account.AddressV4))" 'OK' }
            return $account
        } catch {
            if (-not $Quiet) { Write-NcLog "kayit cevabi islenemedi: $label" 'WARN' }
        }
    }
    return $null
}

function New-NcPlaceholderAccount {
    # Used by -DryRun when no WARP account exists and registration is not
    # reachable: a locally generated X25519 keypair plus a syntactically valid
    # peer key is enough for "sing-box check" to validate the whole config
    # without any network traffic and without writing anything to disk.
    if (-not (Initialize-NcCrypto)) { return $null }
    $pair = New-NcKeyPair
    $peer = [NetCordCrypto]::RandomBytes(32)
    return [ordered]@{
        PrivateKey    = $pair.PrivateKey
        PublicKey     = $pair.PublicKey
        AddressV4     = '172.16.0.2'
        AddressV6     = ''
        PeerPublicKey = [Convert]::ToBase64String($peer)
        Reserved      = @(0, 0, 0)
        ClientId      = ''
        DeviceId      = ''
        AccountId     = ''
        EndpointV4    = '162.159.192.1'
        EndpointV6    = ''
        EndpointHost  = ''
        Ports         = @(2408, 500)
        RegisteredAt  = 'gecici (DryRun)'
        Temporary     = $true
    }
}

# -------------------------------------------------------------- endpoints --
function Test-NcHasIpv6 {
    # .NET instead of Get-NetRoute: this runs on every install and probe, and
    # the CIM cmdlets cost hundreds of milliseconds.
    try {
        foreach ($adapter in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($adapter.OperationalStatus -ne 'Up') { continue }
            if ($adapter.Name -match '(?i)netcord|warpcord|loopback|teredo|ip-https|6to4|isatap|npcap') { continue }
            foreach ($unicast in $adapter.GetIPProperties().UnicastAddresses) {
                $address = $unicast.Address
                if ($address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetworkV6) { continue }
                if ($address.IsIPv6LinkLocal -or $address.IsIPv6SiteLocal -or $address.IsIPv6Teredo) { continue }
                return $true
            }
        }
    } catch { }
    return $false
}

function Test-NcIpv6Disabled {
    try {
        $value = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters' `
            -Name 'DisabledComponents' -ErrorAction SilentlyContinue).DisabledComponents
        if ($null -ne $value -and [uint32]$value -ne 0) { return $true }
    } catch { }
    return $false
}

function Get-NcEndpointCandidates {
    param($Account, [int]$MaxCount = 10)
    $list = New-Object System.Collections.ArrayList
    $seen = @{}
    $primary = '162.159.192.1'
    if ($Account -and $Account.EndpointV4) { $primary = $Account.EndpointV4 }
    $ports = @($script:NcWarpEndpointPorts)
    if ($Account -and $Account.Ports -and @($Account.Ports).Count -gt 0) {
        $ports = @($Account.Ports) + @($script:NcWarpEndpointPorts | Where-Object { @($Account.Ports) -notcontains $_ })
    }

    $add = {
        param([string]$address, [int]$port, [string]$label)
        if (-not $address -or $port -le 0) { return }
        if ($list.Count -ge $MaxCount) { return }
        $key = "$address|$port"
        if ($seen.ContainsKey($key)) { return }
        $seen[$key] = $true
        [void]$list.Add([pscustomobject]@{ Address = $address; Port = $port; Label = $label })
    }

    # 1) The address Cloudflare handed us, all of its supported ports: port
    #    2408 is the one Turkish ISPs like to filter, 500/4500 often survive.
    foreach ($port in @($ports | Select-Object -Unique)) { & $add $primary ([int]$port) 'v4' }
    # 2) The well-known anycast addresses.
    foreach ($ip in $script:NcWarpEndpointIps) {
        foreach ($port in @(2408, 500)) { & $add $ip ([int]$port) 'v4' }
    }
    # 3) IPv6 when the line actually has it.
    if (Test-NcHasIpv6) {
        $v6 = @()
        if ($Account -and $Account.EndpointV6) { $v6 += $Account.EndpointV6 }
        $v6 += $script:NcWarpEndpointV6
        foreach ($ip in @($v6 | Select-Object -Unique)) {
            foreach ($port in @(2408, 500)) { & $add $ip ([int]$port) 'v6' }
        }
    }
    return $list.ToArray()
}

# ------------------------------------------------------------ tls probing --
function Read-NcHeaderBlock {
    param([System.IO.Stream]$Stream, [int]$MaxBytes = 8192)
    $buffer = New-Object byte[] 1
    $builder = New-Object Text.StringBuilder
    $total = 0
    while ($total -lt $MaxBytes) {
        $read = $Stream.Read($buffer, 0, 1)
        if ($read -le 0) { break }
        [void]$builder.Append([char]$buffer[0])
        $total++
        if ($builder.Length -ge 4 -and $builder.ToString($builder.Length - 4, 4) -eq "`r`n`r`n") { break }
    }
    return $builder.ToString()
}

function Invoke-NcTlsProbe {
    # A deliberately dumb, fully bounded HTTPS probe: raw TCP (+ optional HTTP
    # CONNECT), TLS handshake, one GET, read to EOF. Every step has a socket
    # timeout, so it can never wedge a caller the way Invoke-WebRequest can.
    param(
        [string]$HostName = 'example.com',
        [string]$Path = '/',
        [string]$ProxyHost = '',
        [int]$ProxyPort = 0,
        [int]$TimeoutSec = 10,
        [string]$Expect = '',
        [string]$Accept = '*/*'
    )
    $result = [pscustomobject]@{ Ok = $false; Ms = -1; Detail = ''; Kind = '' }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $client = New-Object Net.Sockets.TcpClient
    $ssl = $null
    try {
        $client.NoDelay = $true
        $connectHost = $ProxyHost
        $connectPort = $ProxyPort
        if (-not $connectHost) { $connectHost = $HostName; $connectPort = 443 }
        $async = $client.BeginConnect($connectHost, $connectPort, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutSec * 1000)) {
            $result.Detail = 'baglanti zaman asimi'
            $result.Kind = 'timeout'
            return $result
        }
        $client.EndConnect($async)
        $client.ReceiveTimeout = $TimeoutSec * 1000
        $client.SendTimeout = $TimeoutSec * 1000
        $stream = $client.GetStream()
        $stream.ReadTimeout = $TimeoutSec * 1000
        $stream.WriteTimeout = $TimeoutSec * 1000

        if ($ProxyHost) {
            $request = "CONNECT ${HostName}:443 HTTP/1.1`r`nHost: ${HostName}:443`r`nProxy-Connection: keep-alive`r`n`r`n"
            $bytes = [Text.Encoding]::ASCII.GetBytes($request)
            $stream.Write($bytes, 0, $bytes.Length)
            $header = Read-NcHeaderBlock -Stream $stream
            if ($header -notmatch ' 200') {
                $line = ($header -split "`r`n")[0]
                $result.Detail = "proxy: $line"
                $result.Kind = 'proxy'
                return $result
            }
        }

        $ssl = New-Object Net.Security.SslStream($stream, $false)
        $ssl.ReadTimeout = $TimeoutSec * 1000
        $ssl.WriteTimeout = $TimeoutSec * 1000
        $ssl.AuthenticateAsClient($HostName)

        $get = "GET $Path HTTP/1.1`r`nHost: $HostName`r`nUser-Agent: NetCord/$script:NcVersion`r`nAccept: $Accept`r`nConnection: close`r`n`r`n"
        $getBytes = [Text.Encoding]::ASCII.GetBytes($get)
        $ssl.Write($getBytes, 0, $getBytes.Length)
        $reader = New-Object IO.StreamReader($ssl)
        $response = $reader.ReadToEnd()
        $result.Ms = $watch.ElapsedMilliseconds
        $clean = ($response -replace '\s+', ' ').Trim()
        if ($clean.Length -gt 140) { $clean = $clean.Substring(0, 140) + '...' }
        if (-not $Expect) {
            $result.Ok = $true
            $result.Kind = 'ok'
            $result.Detail = $clean
        } elseif ($response -match $Expect) {
            $result.Ok = $true
            $result.Kind = 'ok'
            $result.Detail = $clean
        } else {
            $result.Detail = $clean
        }
    } catch {
        $result.Ms = $watch.ElapsedMilliseconds
        $result.Detail = $_.Exception.Message
        $exception = $_.Exception
        if ($exception -is [System.Security.Authentication.AuthenticationException]) { $result.Kind = 'tls' }
        elseif ($exception -is [System.IO.IOException]) { $result.Kind = 'io' }
        elseif ($exception -is [System.Net.Sockets.SocketException]) { $result.Kind = 'socket' }
        else { $result.Kind = 'other' }
    } finally {
        if ($ssl) { try { $ssl.Dispose() } catch { } }
        try { $client.Close() } catch { }
    }
    return $result
}

# ------------------------------------------------------------ config parts --
function New-NcWireGuardEndpoint {
    param($Account, $Endpoint)
    # A lot of Windows machines have IPv6 disabled (DisabledComponents=255).
    # If we advertise ::/0 there, sing-box opens an AF_INET6 socket and the
    # handshake dies with "address family not supported". So the endpoint only
    # claims IPv6 when the line can actually carry it.
    $hasV6 = $false
    try { $hasV6 = Test-NcHasIpv6 } catch { $hasV6 = $false }

    $address = @()
    if ($Account.AddressV4) { $address += "$($Account.AddressV4)/32" }
    $allowedIps = @('0.0.0.0/0')
    if ($hasV6) {
        if ($Account.AddressV6) { $address += "$($Account.AddressV6)/128" }
        $allowedIps += '::/0'
    }
    $peer = [ordered]@{
        address                       = $Endpoint.Address
        port                          = [int]$Endpoint.Port
        public_key                    = $Account.PeerPublicKey
        reserved                      = @(@($Account.Reserved) | ForEach-Object { [int]$_ })
        allowed_ips                   = $allowedIps
        persistent_keepalive_interval = 25
    }
    return [ordered]@{
        type        = 'wireguard'
        tag         = 'warp'
        address     = $address
        private_key = $Account.PrivateKey
        mtu         = 1280
        peers       = @($peer)
    }
}

function New-NcTunInbound {
    return [ordered]@{
        type           = 'tun'
        tag            = 'tun-in'
        interface_name = $script:NcTunName
        address        = @($script:NcTunAddress)
        mtu            = $script:NcTunMtu
        auto_route     = $true
        strict_route   = $false
        stack          = 'mixed'
    }
}

function New-NcDnsSection {
    param([switch]$ThroughFrag)
    $server = [ordered]@{
        type   = 'https'
        tag    = 'doh'
        server = '1.1.1.1'
        path   = '/dns-query'
    }
    if ($ThroughFrag) { $server['detour'] = 'frag' }
    return [ordered]@{
        servers  = @($server)
        final    = 'doh'
        strategy = 'prefer_ipv4'
    }
}

function Get-NcTrafficScope {
    # Contract section 6: every process of the detected browser plus the NetCord
    # GUI itself. Everything else in the config is "direct".
    param($Browser)
    $names = @()
    if ($Browser) {
        foreach ($name in @($Browser.processNames)) {
            if ($name -and ($names -notcontains $name)) { $names += [string]$name }
        }
    }
    if ($names -notcontains 'NetCord.exe') { $names += 'NetCord.exe' }
    $regexes = @()
    if ($Browser -and $Browser.pathRegex) { $regexes += [string]$Browser.pathRegex }
    return [ordered]@{
        processNames = $names
        pathRegex    = $regexes
    }
}

function New-NcWarpConfig {
    param($Account, $Endpoint, $Browser, [string]$LogPath)
    $scope = Get-NcTrafficScope -Browser $Browser
    $rules = @([ordered]@{ action = 'sniff' }, [ordered]@{ protocol = 'dns'; action = 'hijack-dns' })
    $rules += [ordered]@{ process_name = @($scope.processNames); outbound = 'warp' }
    if (@($scope.pathRegex).Count -gt 0) {
        $rules += [ordered]@{ process_path_regex = @($scope.pathRegex); outbound = 'warp' }
    }
    return [ordered]@{
        log = [ordered]@{ level = 'info'; timestamp = $true; output = $LogPath }
        dns = (New-NcDnsSection)
        inbounds = @(New-NcTunInbound)
        outbounds = @([ordered]@{ type = 'direct'; tag = 'direct' })
        endpoints = @(New-NcWireGuardEndpoint -Account $Account -Endpoint $Endpoint)
        route = [ordered]@{
            default_domain_resolver = 'doh'
            auto_detect_interface   = $true
            rules                   = $rules
            final                   = 'direct'
        }
    }
}

function New-NcDpiConfig {
    param($Browser, [int]$FragPort, [string]$LogPath)
    $scope = Get-NcTrafficScope -Browser $Browser
    $rules = @([ordered]@{ action = 'sniff' }, [ordered]@{ protocol = 'dns'; action = 'hijack-dns' })
    # The frag proxy is an HTTP proxy: only TCP can travel through it.
    $rules += [ordered]@{ network = 'tcp'; process_name = @($scope.processNames); outbound = 'frag' }
    if (@($scope.pathRegex).Count -gt 0) {
        $rules += [ordered]@{ network = 'tcp'; process_path_regex = @($scope.pathRegex); outbound = 'frag' }
    }
    # Browsers try QUIC (UDP/443) first when they can. UDP cannot go through an
    # HTTP proxy, so without this rule the browser would bypass the tunnel over
    # QUIC and hit the SNI filter anyway. Rejecting it forces the TCP path.
    $rules += [ordered]@{ network = 'udp'; port = 443; process_name = @($scope.processNames); action = 'reject' }
    return [ordered]@{
        log = [ordered]@{ level = 'info'; timestamp = $true; output = $LogPath }
        dns = (New-NcDnsSection -ThroughFrag)
        inbounds = @(New-NcTunInbound)
        outbounds = @(
            [ordered]@{ type = 'direct'; tag = 'direct' },
            [ordered]@{ type = 'http'; tag = 'frag'; server = '127.0.0.1'; server_port = [int]$FragPort }
        )
        route = [ordered]@{
            default_domain_resolver = 'doh'
            auto_detect_interface   = $true
            rules                   = $rules
            final                   = 'direct'
        }
    }
}

function New-NcProbeConfig {
    param($Account, $Endpoint, [int]$ListenPort, [string]$LogPath)
    $rules = @([ordered]@{ action = 'sniff' }, [ordered]@{ protocol = 'dns'; action = 'hijack-dns' })
    return [ordered]@{
        log = [ordered]@{ level = 'warn'; timestamp = $true; output = $LogPath }
        dns = (New-NcDnsSection)
        inbounds = @([ordered]@{ type = 'mixed'; tag = 'probe-in'; listen = '127.0.0.1'; listen_port = $ListenPort })
        outbounds = @([ordered]@{ type = 'direct'; tag = 'direct' })
        endpoints = @(New-NcWireGuardEndpoint -Account $Account -Endpoint $Endpoint)
        route = [ordered]@{
            default_domain_resolver = 'doh'
            auto_detect_interface   = $true
            rules                   = $rules
            final                   = 'warp'
        }
    }
}

function Format-NcConfigSummary {
    # One compact, human-readable block for -DryRun. Kept deliberately close to
    # the JSON keys so a reviewer can verify the contract by eye.
    param($Config, [string]$Mode)
    $lines = New-Object System.Collections.ArrayList
    $tun = @($Config.inbounds)[0]
    $autoRoute = 'false'
    if ($tun.auto_route) { $autoRoute = 'true' }
    $strictRoute = 'false'
    if ($tun.strict_route) { $strictRoute = 'true' }
    [void]$lines.Add(("tun:      {0} {1} mtu={2} auto_route={3} strict_route={4} stack={5}" -f `
        $tun.interface_name, (@($tun.address) -join ','), $tun.mtu, $autoRoute, $strictRoute, $tun.stack))
    $dns = $Config.dns
    $server = @($dns.servers)[0]
    $doHTag = $server.server + $server.path
    if ($server.detour) { $doHTag = $doHTag + ' detour=' + $server.detour }
    [void]$lines.Add(("dns:      doh {0} final={1} strategy={2} default_domain_resolver={3}" -f `
        $doHTag, $dns.final, $dns.strategy, $Config.route.default_domain_resolver))
    $index = 0
    foreach ($rule in @($Config.route.rules)) {
        $index++
        $parts = New-Object System.Collections.ArrayList
        foreach ($key in $rule.Keys) {
            $value = $rule[$key]
            if ($value -is [array]) { $value = '[' + (@($value) -join ',') + ']' }
            if ($key -eq 'action') { [void]$parts.Add('action=' + $value); continue }
            if ($key -eq 'outbound') { [void]$parts.Add('-> ' + $value); continue }
            if ($key -eq 'protocol') { [void]$parts.Add($value); continue }
            [void]$parts.Add($key + '=' + $value)
        }
        [void]$lines.Add(('rule {0}:   {1}' -f $index, ($parts -join ' ')))
    }
    [void]$lines.Add(('final:    ' + $Config.route.final))
    if (@($Config.outbounds).Count -gt 1) {
        $tags = @($Config.outbounds | ForEach-Object { $_.tag })
        [void]$lines.Add('outbounds: ' + ($tags -join ', '))
    }
    if ($Config.endpoints) {
        $ep = @($Config.endpoints)[0]
        $peer = @($ep.peers)[0]
        [void]$lines.Add(('endpoint: wireguard {0}:{1} mtu={2} keepalive={3}' -f $peer.address, $peer.port, $ep.mtu, $peer.persistent_keepalive_interval))
    }
    [void]$lines.Add('mode:     ' + $Mode)
    return $lines.ToArray()
}

function Get-NcConfigRuleSummary {
    param($Config)
    $bits = New-Object System.Collections.ArrayList
    foreach ($rule in @($Config.route.rules)) {
        if ($rule.action -eq 'sniff') { [void]$bits.Add('sniff'); continue }
        if ($rule.action -eq 'hijack-dns') { [void]$bits.Add('hijack-dns'); continue }
        $target = $rule.action
        if ($rule.outbound) { $target = $rule.outbound }
        $scope = ''
        if ($rule.process_name) { $scope = 'process_name[' + (@($rule.process_name) -join ',') + ']' }
        elseif ($rule.process_path_regex) { $scope = 'process_path_regex[' + (@($rule.process_path_regex) -join ',') + ']' }
        $text = $target
        if ($scope) { $text = $scope + ' -> ' + $target }
        if ($rule.network) { $text = $rule.network + ' ' + $text }
        if ($rule.port) { $text = 'port=' + $rule.port + ' ' + $text }
        [void]$bits.Add($text)
    }
    return ($bits -join ' ; ') + ' ; final=' + $Config.route.final
}

# ------------------------------------------------------------ diagnostics --
function Test-NcDns {
    # DoH reachability: this is what the tunnel feeds on, so a working answer
    # here means DNS is not the reason a browser tab fails.
    $probe = Invoke-NcTlsProbe -HostName '1.1.1.1' -Path '/dns-query?name=example.com&type=A' `
        -TimeoutSec 6 -Expect '"Status"\s*:\s*0' -Accept 'application/dns-json'
    return [pscustomobject]@{
        Ok     = [bool]$probe.Ok
        Ms     = $probe.Ms
        Detail = if ($probe.Ok) { "1.1.1.1 DoH OK" } else { $probe.Detail }
    }
}

function Test-NcInternet {
    $probe = Invoke-NcTlsProbe -HostName 'example.com' -Path '/' -TimeoutSec 6 -Expect 'Example Domain'
    return [pscustomobject]@{
        Ok     = [bool]$probe.Ok
        Ms     = $probe.Ms
        Detail = if ($probe.Ok) { "example.com OK ($($probe.Ms) ms)" } else { $probe.Detail }
    }
}

function Get-NcPublicIp {
    param([int]$TimeoutSec = 5)
    # Cloudflare's trace endpoint is tiny, plain text and reachable on lines
    # where ipify is filtered. curl.exe ships with Windows 10 1803+.
    try {
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        if (Test-Path -LiteralPath $curl) {
            $trace = @(& $curl -s --max-time $TimeoutSec 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null)
            foreach ($line in $trace) {
                if ($line -match '^ip=([0-9a-fA-F\.:]+)') { return $Matches[1] }
            }
        }
    } catch { }
    try {
        $response = Invoke-RestMethod -Uri 'https://api.ipify.org/?format=json' -TimeoutSec $TimeoutSec -UseBasicParsing
        if ($response -and $response.ip) { return [string]$response.ip }
    } catch { }
    return ''
}

function Test-NcSingBoxBinary {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $output = & $Path version 2>&1
        return (($output -join "`n") -match 'sing-box version')
    } catch {
        return $false
    }
}

function Test-NcConfigFile {
    param([string]$SingBoxPath, [string]$ConfigPath)
    $result = [pscustomobject]@{ Ok = $false; Detail = '' }
    if (-not $SingBoxPath -or -not (Test-Path -LiteralPath $SingBoxPath)) {
        $result.Detail = 'sing-box dogrulayicisi yok'
        return $result
    }
    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        $result.Detail = 'config dosyasi yok'
        return $result
    }
    try {
        $output = & $SingBoxPath check -c $ConfigPath 2>&1
        if ($LASTEXITCODE -eq 0) {
            $result.Ok = $true
            $result.Detail = 'OK'
        } else {
            $result.Detail = (@($output) -join ' ').Trim()
        }
    } catch {
        $result.Detail = $_.Exception.Message
    }
    return $result
}

# --------------------------------------------------------------- binaries --
function Find-NcLocalBinary {
    # Staging fast path, in priority order:
    #   <repo>\bin\*  (a checkout that ships the binaries)
    #   <install>\*   (an existing NetCord install)
    #   <install>\cache\* (downloaded once, reused)
    param([string]$Name, [string]$RepoDir, [string]$InstallDir)
    $candidates = @()
    if ($RepoDir) { $candidates += (Join-Path (Join-Path $RepoDir 'bin') $Name) }
    if ($InstallDir) {
        $candidates += (Join-Path $InstallDir $Name)
        $candidates += (Join-Path (Join-Path $InstallDir 'cache') $Name)
    }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) { return $candidate }
    }
    return ''
}

function Invoke-NcDownload {
    param([string]$Uri, [string]$OutFile, [int]$Attempts = 3, [int]$TimeoutSec = 180)
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            if (Test-Path $OutFile) { Remove-Item $OutFile -Force -ErrorAction SilentlyContinue }
            Invoke-WebRequest -Uri $Uri -OutFile $OutFile -UseBasicParsing -TimeoutSec $TimeoutSec -ErrorAction Stop
            if ((Test-Path $OutFile) -and (Get-Item $OutFile).Length -gt 0) { return $true }
        } catch {
            Write-NcLog "indirme basarisiz ($attempt/$Attempts): $($_.Exception.Message)" 'WARN'
        }
        Start-Sleep -Seconds (2 * $attempt)
    }
    return $false
}

function Expand-NcArchive {
    param([string]$Archive, [string]$Destination)
    if (Test-Path $Destination) { Remove-Item $Destination -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    try {
        Expand-Archive -Path $Archive -DestinationPath $Destination -Force -ErrorAction Stop
    } catch {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $Destination)
    }
}

function Save-NcCache {
    param([string]$InstallDir, [string]$Name, [string]$Source)
    if (-not $InstallDir -or -not $Name -or -not (Test-Path $Source)) { return }
    try {
        $dir = Join-Path $InstallDir 'cache'
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Copy-Item -LiteralPath $Source -Destination (Join-Path $dir $Name) -Force
    } catch { }
}

function Resolve-NcSingBoxBinary {
    param([string]$Arch, [string]$RepoDir, [string]$InstallDir, [string]$Staging, [string]$Version = $script:NcSingBoxVersion)
    $local = Find-NcLocalBinary -Name 'sing-box.exe' -RepoDir $RepoDir -InstallDir $InstallDir
    if ($local -and (Test-NcSingBoxBinary $local)) {
        Write-NcLog "mevcut sing-box kullaniliyor: $local" 'OK'
        return $local
    }
    $zip = Join-Path $Staging 'sing-box.zip'
    $urls = New-Object System.Collections.ArrayList
    [void]$urls.Add("https://github.com/SagerNet/sing-box/releases/download/v$Version/sing-box-$Version-windows-$Arch.zip")
    try {
        $latest = Invoke-RestMethod -Uri 'https://api.github.com/repos/SagerNet/sing-box/releases/latest' `
            -Headers @{ 'User-Agent' = 'NetCord' } -TimeoutSec 30 -UseBasicParsing
        if ($latest -and $latest.tag_name) {
            $tag = [string]$latest.tag_name
            $cleanVersion = $tag.TrimStart('v')
            $latestUrl = "https://github.com/SagerNet/sing-box/releases/download/$tag/sing-box-$cleanVersion-windows-$Arch.zip"
            if (-not $urls.Contains($latestUrl)) { [void]$urls.Add($latestUrl) }
        }
    } catch { }
    foreach ($url in $urls) {
        Write-NcLog "sing-box indiriliyor: $url" 'STEP'
        if (-not (Invoke-NcDownload -Uri $url -OutFile $zip)) { continue }
        try {
            $extract = Join-Path $Staging 'sing-box-x'
            Expand-NcArchive -Archive $zip -Destination $extract
            $exe = Get-ChildItem -Path $extract -Recurse -Filter 'sing-box.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $exe) { throw 'arsivde sing-box.exe yok' }
            $target = Join-Path $Staging 'sing-box.exe'
            Copy-Item $exe.FullName $target -Force
            if (Test-NcSingBoxBinary $target) {
                Write-NcLog 'sing-box indirildi' 'OK'
                if ($InstallDir) { Save-NcCache -InstallDir $InstallDir -Name 'sing-box.exe' -Source $target }
                return $target
            }
            throw 'indirilen sing-box calismiyor'
        } catch {
            Write-NcLog "arsiv hatasi: $($_.Exception.Message)" 'WARN'
        }
    }
    return ''
}

function Resolve-NcWintunBinary {
    param([string]$Arch, [string]$RepoDir, [string]$InstallDir, [string]$Staging, [string]$Version = $script:NcWintunVersion)
    $local = Find-NcLocalBinary -Name 'wintun.dll' -RepoDir $RepoDir -InstallDir $InstallDir
    if ($local) { Write-NcLog "mevcut wintun.dll kullaniliyor: $local" 'OK'; return $local }
    $systemDll = Join-Path $env:SystemRoot 'System32\wintun.dll'
    if (Test-Path -LiteralPath $systemDll) {
        Write-NcLog 'wintun.dll System32 icinden kullanilacak' 'OK'
        return $systemDll
    }
    $zip = Join-Path $Staging 'wintun.zip'
    $url = "https://www.wintun.net/builds/wintun-$Version.zip"
    Write-NcLog 'wintun.dll indiriliyor' 'STEP'
    if (Invoke-NcDownload -Uri $url -OutFile $zip) {
        try {
            $extract = Join-Path $Staging 'wintun-x'
            Expand-NcArchive -Archive $zip -Destination $extract
            $dll = Join-Path $extract "wintun\bin\$Arch\wintun.dll"
            if (-not (Test-Path -LiteralPath $dll)) {
                $found = Get-ChildItem -Path $extract -Recurse -Filter 'wintun.dll' -ErrorAction SilentlyContinue |
                    Where-Object { $_.FullName -match "\\$Arch\\" } | Select-Object -First 1
                if ($found) { $dll = $found.FullName }
            }
            if ($dll -and (Test-Path -LiteralPath $dll)) {
                $target = Join-Path $Staging 'wintun.dll'
                Copy-Item $dll $target -Force
                Write-NcLog "wintun.dll indirildi ($Arch)" 'OK'
                if ($InstallDir) { Save-NcCache -InstallDir $InstallDir -Name 'wintun.dll' -Source $target }
                return $target
            }
        } catch {
            Write-NcLog "wintun hatasi: $($_.Exception.Message)" 'WARN'
        }
    }
    return ''
}

function Build-NcFragProxy {
    # Compiles engine\warpfrag\WarpFrag.cs with the in-box csc through Add-Type.
    param([string]$SourcePath, [string]$OutputPath)
    if (-not $SourcePath -or -not (Test-Path -LiteralPath $SourcePath)) {
        Write-NcLog "parcalama kaynagi bulunamadi: $SourcePath" 'ERROR'
        return $false
    }
    try {
        if (Test-Path -LiteralPath $OutputPath) { Remove-Item $OutputPath -Force -ErrorAction SilentlyContinue }
        $source = Get-Content -Path $SourcePath -Raw -ErrorAction Stop
        Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $OutputPath -OutputType ConsoleApplication -ErrorAction Stop
        return (Test-Path -LiteralPath $OutputPath)
    } catch {
        Write-NcLog "parcalama proxy derlenemedi: $($_.Exception.Message)" 'ERROR'
        return $false
    }
}

function Test-NcFragProxy {
    param([string]$FragPath, [int]$Port, [string]$LogPath, [int]$TimeoutSec = 12)
    $result = [pscustomobject]@{ Ok = $false; Ms = -1; Detail = ''; Kind = '' }
    if (-not $FragPath -or -not (Test-Path -LiteralPath $FragPath)) {
        $result.Detail = 'warp-frag.exe yok'
        return $result
    }
    $process = $null
    try {
        $arguments = @('--port', "$Port", '--mode', 'tlsrec')
        if ($LogPath) { $arguments += @('--log', "`"$LogPath`"") }
        $process = Start-Process -FilePath $FragPath -ArgumentList $arguments -PassThru -WindowStyle Hidden
        $ready = $false
        for ($i = 0; $i -lt 40; $i++) {
            if (Test-NcTcpPort -Port $Port -TimeoutMs 200) { $ready = $true; break }
            if ($process.HasExited) { break }
            Start-Sleep -Milliseconds 100
        }
        if (-not $ready) {
            $result.Detail = 'proxy baslamadi'
            return $result
        }
        $probe = Invoke-NcTlsProbe -HostName 'example.com' -Path '/' -ProxyHost '127.0.0.1' -ProxyPort $Port `
            -TimeoutSec $TimeoutSec -Expect 'Example Domain'
        $result.Ok = [bool]$probe.Ok
        $result.Ms = $probe.Ms
        $result.Detail = $probe.Detail
        $result.Kind = $probe.Kind
    } catch {
        $result.Detail = $_.Exception.Message
    } finally {
        if ($process -and -not $process.HasExited) {
            try { $process.Kill(); [void]$process.WaitForExit(3000) } catch { }
        }
    }
    return $result
}

function Select-NcEndpoint {
    param([string]$SingBoxPath, $Account, [string]$WorkDir, [int]$BudgetSeconds = 90, [int]$MaxProbes = 12, [string]$Override = '')
    if (-not $SingBoxPath) { return $null }
    $candidates = @(Get-NcEndpointCandidates -Account $Account -MaxCount $MaxProbes)
    if ($Override) {
        $parts = $Override.Split(':')
        if ($parts.Count -ge 2) {
            $candidates = @([pscustomobject]@{ Address = $parts[0]; Port = [int]$parts[1]; Label = 'manual' })
        }
    }
    Write-NcLog ("WARP uclari deneniyor ({0} aday)..." -f $candidates.Count) 'STEP'
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $best = $null
    $successes = 0
    foreach ($candidate in $candidates) {
        if ($watch.Elapsed.TotalSeconds -gt $BudgetSeconds) {
            Write-NcLog 'Sure siniri asildi, kalan adaylar atlandi.' 'WARN'
            break
        }
        $probe = Test-NcEndpoint -SingBoxPath $SingBoxPath -Account $Account -Endpoint $candidate -WorkDir $WorkDir
        if ($probe.Ok) {
            Write-NcLog ("{0}:{1} -> OK ({2} ms)" -f $probe.Address, $probe.Port, $probe.Ms) 'OK'
            $successes++
            if (-not $best -or $probe.Ms -lt $best.Ms) { $best = $probe }
            if ($best.Ms -le 1200 -or $successes -ge 3) { break }
        } else {
            $reason = switch ($probe.Kind) {
                'timeout' { 'zaman asimi' }
                'tls'     { 'TLS reddedildi (reset/sertifika)' }
                'io'      { 'baglanti kesildi' }
                'socket'  { 'soket hatasi' }
                'proxy'   { 'proxy reddetti' }
                default   { 'yanit yok' }
            }
            Write-NcLog ("{0}:{1} -> yok ({2})" -f $probe.Address, $probe.Port, $reason) 'WARN'
        }
    }
    return $best
}

function Test-NcEndpoint {
    param([string]$SingBoxPath, $Account, $Endpoint, [string]$WorkDir, [int]$TimeoutSec = 6)
    $result = [pscustomobject]@{
        Address = $Endpoint.Address
        Port    = $Endpoint.Port
        Label   = $Endpoint.Label
        Ok      = $false
        Ms      = -1
        Detail  = ''
        Kind    = ''
    }
    $listenPort = Get-NcFreeTcpPort
    $probeConfig = Join-Path $WorkDir ("probe-{0}.json" -f ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    $probeLog = Join-Path $WorkDir 'probe.log'
    try {
        Write-NcJsonFile $probeConfig (New-NcProbeConfig -Account $Account -Endpoint $Endpoint -ListenPort $listenPort -LogPath $probeLog)
    } catch {
        $result.Detail = 'sonda config yazilamadi'
        return $result
    }
    $process = $null
    try {
        $process = Start-Process -FilePath $SingBoxPath -ArgumentList @('run', '-c', "`"$probeConfig`"") -PassThru -WindowStyle Hidden
        $ready = $false
        for ($i = 0; $i -lt 60; $i++) {
            if (Test-NcTcpPort -Port $listenPort -TimeoutMs 200) { $ready = $true; break }
            if ($process.HasExited) { break }
            Start-Sleep -Milliseconds 120
        }
        if (-not $ready) {
            $result.Detail = 'sing-box baslamadi'
            return $result
        }
        $probe = Invoke-NcTlsProbe -HostName 'example.com' -Path '/' -ProxyHost '127.0.0.1' -ProxyPort $listenPort `
            -TimeoutSec $TimeoutSec -Expect 'Example Domain'
        $result.Ok = [bool]$probe.Ok
        $result.Ms = $probe.Ms
        $result.Detail = $probe.Detail
        $result.Kind = $probe.Kind
    } catch {
        $result.Detail = $_.Exception.Message
    } finally {
        if ($process -and -not $process.HasExited) {
            try { $process.Kill(); [void]$process.WaitForExit(3000) } catch { }
        }
        Remove-Item $probeConfig -Force -ErrorAction SilentlyContinue
    }
    return $result
}

# ------------------------------------------------------------- processes --
function Get-NcProcessInfo {
    # Path is the only reliable discriminator: WarpCord runs processes with the
    # same image names (sing-box, warp-frag) on this family of machines.
    param([string[]]$Names, [string]$MatchPath = '')
    $list = New-Object System.Collections.ArrayList
    foreach ($name in $Names) {
        foreach ($process in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            $path = ''
            try { $path = [string]$process.Path } catch { $path = '' }
            $own = $false
            if ($path -and $MatchPath) { $own = ($path -ieq $MatchPath) }
            [void]$list.Add([pscustomobject]@{
                Id   = [int]$process.Id
                Name = [string]$process.Name
                Path = $path
                Own  = $own
            })
        }
    }
    return $list.ToArray()
}

function Get-NcOwnProcess {
    param([string]$ImageName, [string]$Executable)
    $all = @(Get-NcProcessInfo -Names @($ImageName) -MatchPath $Executable)
    return @($all | Where-Object { $_.Own })
}

# ------------------------------------------------------------------- tun ---
function Get-NcTunState {
    param([string]$Name = $script:NcTunName)
    $result = [ordered]@{ name = $Name; present = $false; status = ''; rxBytes = [int64]0; txBytes = [int64]0 }
    try {
        foreach ($adapter in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($adapter.Name -ne $Name) { continue }
            $result['present'] = $true
            $result['status'] = [string]$adapter.OperationalStatus
            try {
                $statistics = $adapter.GetIPv4Statistics()
                $result['rxBytes'] = [int64]$statistics.BytesReceived
                $result['txBytes'] = [int64]$statistics.BytesSent
            } catch { }
            break
        }
    } catch { }
    return $result
}

function Wait-NcTun {
    param([int]$TimeoutSeconds = 30)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $tun = Get-NcTunState
        if ($tun.present -and $tun.status -eq 'Up') { return $tun }
        Start-Sleep -Milliseconds 500
    }
    return (Get-NcTunState)
}

function Wait-NcOwnProcess {
    param([string]$ImageName, [string]$Executable, [int]$TimeoutSeconds = 20)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if (@(Get-NcOwnProcess -ImageName $ImageName -Executable $Executable).Count -gt 0) { return $true }
        Start-Sleep -Milliseconds 400
    }
    return $false
}

# ----------------------------------------------------------------- tasks ---
function Register-NcStartupTask {
    param([string]$Name, [string]$Executable, [string]$Arguments, [string]$WorkingDirectory, [string]$Description)
    $action = New-ScheduledTaskAction -Execute $Executable -Argument $Arguments -WorkingDirectory $WorkingDirectory
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 `
        -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description $Description -Force | Out-Null
}

function Register-NcHealTask {
    param([string]$ScriptPath, [string]$WorkingDirectory)
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`" -Quiet -NoElevate" -f $ScriptPath) `
        -WorkingDirectory $WorkingDirectory
    $trigger = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(2)) `
        -RepetitionInterval (New-TimeSpan -Minutes $script:NcHealEveryMinutes)
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $script:NcHealTask -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description 'NetCord guardian - checks and repairs the tunnel every 5 minutes' -Force | Out-Null
}

function Enable-NcTask {
    param([string]$Name)
    try { Enable-ScheduledTask -TaskName $Name -ErrorAction Stop | Out-Null; return $true } catch { return $false }
}

function Disable-NcTask {
    param([string]$Name)
    try { Disable-ScheduledTask -TaskName $Name -ErrorAction Stop | Out-Null; return $true } catch { return $false }
}

function Find-NcTaskInfo {
    param([string]$Name)
    try { return (Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue) } catch { return $null }
}

# ------------------------------------------------------------- firewall ----
function Add-NcFirewallRules {
    param([string[]]$Programs)
    $added = 0
    foreach ($program in $Programs) {
        if (-not $program -or -not (Test-Path -LiteralPath $program)) { continue }
        $ruleName = "$($script:NcFirewallPrefix) $([IO.Path]::GetFileName($program))"
        try {
            New-NetFirewallRule -DisplayName $ruleName -Direction Outbound -Program $program `
                -Action Allow -Profile Any -ErrorAction Stop | Out-Null
            $added++
        } catch {
            try {
                & netsh advfirewall firewall add rule name="$ruleName" dir=out program="$program" action=allow 2>&1 | Out-Null
                $added++
            } catch { }
        }
    }
    return $added
}

function Remove-NcFirewallRules {
    $removed = 0
    try {
        $rules = @(Get-NetFirewallRule -DisplayName ($script:NcFirewallPrefix + ' *') -ErrorAction SilentlyContinue)
        foreach ($rule in $rules) {
            try { Remove-NetFirewallRule -Name $rule.Name -ErrorAction Stop; $removed++ } catch { }
        }
    } catch { }
    foreach ($exeName in @('sing-box.exe', 'warp-frag.exe')) {
        try { & netsh advfirewall firewall delete rule name="$($script:NcFirewallPrefix) $exeName" 2>&1 | Out-Null } catch { }
    }
    return $removed
}

# ------------------------------------------------------- runtime control ---
function Stop-NcRuntime {
    foreach ($task in @($script:NcTunnelTask, $script:NcFragTask)) {
        try { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { }
    }
    $singBoxPath = Join-Path $script:NcInstallDir 'sing-box.exe'
    $fragPath = Join-Path $script:NcInstallDir 'warp-frag.exe'
    foreach ($own in @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath)) {
        try { Stop-Process -Id $own.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    foreach ($own in @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath)) {
        try { Stop-Process -Id $own.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 700
}

function Start-NcRuntime {
    foreach ($task in @($script:NcFragTask, $script:NcTunnelTask)) {
        $info = Find-NcTaskInfo -Name $task
        if (-not $info) { continue }
        try { Enable-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue | Out-Null } catch { }
        try { Start-ScheduledTask -TaskName $task -ErrorAction Stop } catch {
            Write-NcLog "gorev baslatilamadi: $task" 'WARN'
        }
    }
}

# ------------------------------------------------------- WarpCord overlap --
function Get-NcWarpCordInfo {
    # Read-only conflict detection. NetCord never deletes WarpCord data.
    param([switch]$SkipTasks)
    $info = [ordered]@{
        running   = $false
        tasks     = @()
        processes = @()
        tun       = $false
        installed = (Test-Path $script:NcWarpCordDir)
    }
    $tun = Get-NcTunState -Name $script:NcWarpCordTun
    if ($tun.present -and $tun.status -eq 'Up') {
        $info['tun'] = $true
        $info['running'] = $true
    }
    if (-not $SkipTasks) {
        foreach ($task in $script:NcWarpCordTasks) {
            $taskInfo = Find-NcTaskInfo -Name $task
            if (-not $taskInfo) { continue }
            $scripts = @($info['tasks'])
            $scripts += $task
            $info['tasks'] = $scripts
            if ([string]$taskInfo.State -eq 'Running') { $info['running'] = $true }
        }
    }
    foreach ($name in @('sing-box', 'warp-frag')) {
        foreach ($process in @(Get-NcProcessInfo -Names @($name))) {
            if ($process.Path -and $process.Path.ToLowerInvariant().StartsWith($script:NcWarpCordDir.ToLowerInvariant())) {
                $found = @($info['processes'])
                $found += $process.Name
                $info['processes'] = @($found | Select-Object -Unique)
                $info['running'] = $true
            }
        }
    }
    return $info
}

function Stop-NcWarpCord {
    # Contract section 4.3: two auto-route TUNs cannot coexist, so a real
    # install takes the tunnel over. Tasks are only stopped, never deleted, so
    # WarpCord can be restarted later exactly as it was.
    $stopped = $false
    foreach ($task in $script:NcWarpCordTasks) {
        $taskInfo = Find-NcTaskInfo -Name $task
        if (-not $taskInfo) { continue }
        # Disable, do not delete: WarpCordHeal fires every 5 minutes and would
        # otherwise bring its tunnel back on top of ours.
        try { Disable-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue | Out-Null } catch { }
        try { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { }
        $stopped = $true
    }
    foreach ($name in @('sing-box', 'warp-frag')) {
        foreach ($process in @(Get-NcProcessInfo -Names @($name))) {
            if ($process.Path -and $process.Path.ToLowerInvariant().StartsWith($script:NcWarpCordDir.ToLowerInvariant())) {
                try { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue; $stopped = $true } catch { }
            }
        }
    }
    if ($stopped) { Start-Sleep -Milliseconds 900 }
    return $stopped
}

function Restore-NcWarpCordTasks {
    # Re-enables the WarpCord tasks that an install/repair paused. Best effort:
    # a task may have been removed by WarpCord's own uninstaller in the meantime.
    param([string[]]$Names)
    $restored = 0
    foreach ($task in @($Names)) {
        if (-not $task) { continue }
        if (-not (Find-NcTaskInfo -Name $task)) { continue }
        try { Enable-ScheduledTask -TaskName $task -ErrorAction Stop | Out-Null; $restored++ } catch { }
    }
    return $restored
}

# ----------------------------------------------------------------- status --
function Get-NcStatusSnapshot {
    param([switch]$Fast)
    $state = Get-NcState
    $installed = [bool]($state -and (Test-Path $script:NcInstallDir))

    $singBoxPath = Join-Path $script:NcInstallDir 'sing-box.exe'
    $fragPath = Join-Path $script:NcInstallDir 'warp-frag.exe'
    $ownSingBox = @(Get-NcOwnProcess -ImageName 'sing-box' -Executable $singBoxPath)
    $ownFrag = @(Get-NcOwnProcess -ImageName 'warp-frag' -Executable $fragPath)
    $tun = Get-NcTunState

    $mode = ''
    $endpoint = $null
    $fragPort = $null
    $enabled = $true
    if ($state) {
        $mode = [string]$state.mode
        if ($state.endpoint -and $state.endpoint.address) {
            $endpoint = [ordered]@{ address = [string]$state.endpoint.address; port = [int]$state.endpoint.port }
        }
        if ($null -ne $state.fragPort -and "$($state.fragPort)" -ne '') { $fragPort = [int]$state.fragPort }
        if ($null -ne $state.running) { $enabled = [bool]$state.running }
    }

    $fragRunning = (@($ownFrag).Count -gt 0)
    if (-not $fragRunning -and $mode -eq 'dpi' -and $fragPort -and $fragPort -gt 0) {
        $fragRunning = Test-NcTcpPort -Port $fragPort -TimeoutMs 250
    }
    $singBoxRunning = (@($ownSingBox).Count -gt 0)
    $tunUp = [bool]($tun.present -and $tun.status -eq 'Up')
    $running = [bool]($installed -and $enabled -and ($singBoxRunning -or $tunUp))

    $browser = Get-NcDefaultBrowser
    $browserJson = [ordered]@{
        ok           = [bool]$browser.ok
        name         = [string]$browser.name
        family       = [string]$browser.family
        exe          = [string]$browser.exe
        progId       = [string]$browser.progId
        processNames = @($browser.processNames)
        pathRegex    = [string]$browser.pathRegex
    }
    if (-not $browser.ok) { $browserJson['reason'] = [string]$browser.reason }

    $healthy = [bool]($installed -and $running -and $tunUp)
    if ($healthy -and $mode -eq 'dpi') { $healthy = $fragRunning }

    $snapshot = [ordered]@{
        engineVersion = $script:NcVersion
        installed     = $installed
        running       = $running
        healthy       = $healthy
        mode          = $mode
        modeLabel     = $(if ($mode -eq 'warp') { 'WARP' } elseif ($mode -eq 'dpi') { 'DPI' } else { '' })
        endpoint      = $endpoint
        fragPort      = $fragPort
        browser       = $browserJson
        singBox       = [ordered]@{ running = $singBoxRunning; pid = $(if (@($ownSingBox).Count -gt 0) { [int]@($ownSingBox)[0].Id } else { $null }) }
        frag          = [ordered]@{ running = $fragRunning }
        tun           = [ordered]@{
            name    = $script:NcTunName
            present = [bool]$tun.present
            status  = [string]$tun.status
            rxBytes = [int64]$tun.rxBytes
            txBytes = [int64]$tun.txBytes
        }
        warpcord      = [ordered]@{ running = $false; tasks = @() }
        changedDns    = $false
        conflict      = $false
        logs          = [ordered]@{
            install = (Join-Path $script:NcInstallDir 'install.log')
            tunnel  = (Join-Path $script:NcInstallDir 'tunnel.log')
            frag    = (Join-Path $script:NcInstallDir 'frag.log')
            heal    = (Join-Path $script:NcInstallDir 'heal.log')
        }
    }

    $warpcord = Get-NcWarpCordInfo -SkipTasks:$Fast
    $snapshot['warpcord'] = [ordered]@{ running = [bool]$warpcord.running; tasks = @($warpcord.tasks) }
    $snapshot['conflict'] = [bool]($warpcord.running -and $running)

    if (-not $Fast) {
        $dns = Test-NcDns
        $internet = Test-NcInternet
        $snapshot['dns'] = [ordered]@{ ok = [bool]$dns.Ok; ms = [int]$dns.Ms; detail = [string]$dns.Detail }
        $snapshot['internet'] = [ordered]@{ ok = [bool]$internet.Ok; ms = [int]$internet.Ms; detail = [string]$internet.Detail }
        $snapshot['publicIp'] = [string](Get-NcPublicIp)
        if ($healthy -and -not $internet.Ok) { $snapshot['healthy'] = $false }

        $tasks = @()
        foreach ($task in @($script:NcTunnelTask, $script:NcFragTask, $script:NcHealTask)) {
            $info = Find-NcTaskInfo -Name $task
            $taskState = 'missing'
            if ($info) { $taskState = [string]$info.State }
            $tasks += [ordered]@{ name = $task; state = $taskState }
        }
        $snapshot['tasks'] = @($tasks)

        $heal = Read-NcJsonFile (Join-Path $script:NcInstallDir 'heal-state.json')
        $healJson = [ordered]@{ lastRun = ''; status = ''; lastRepair = '' }
        if ($heal) {
            $healJson['lastRun'] = [string]$heal.lastRun
            $healJson['status'] = [string]$heal.status
            $healJson['lastRepair'] = [string]$heal.lastRepair
        }
        $snapshot['heal'] = $healJson
    } else {
        $snapshot.Remove('tasks')
        $snapshot.Remove('heal')
    }
    return $snapshot
}

function Get-NcHealthyStatus {
    param($Snapshot)
    if (-not $Snapshot) { return $false }
    if (-not $Snapshot.installed) { return $false }
    return [bool]$Snapshot.healthy
}

# ------------------------------------------------------------------ misc ---
function Get-NcErrorHint {
    param([string]$Message)
    $text = [string]$Message
    if (-not $text) { return '' }
    if ($text -match '(?i)not digitally signed|digital signature|AllSigned') {
        return 'Betik imzasi/ExecutionPolicy engeli: NetCord.bat kullanin (Bypass ile calisir), dosyalari sag tik > Ozellikler > Engellemeyi kaldir yapin.'
    }
    if ($text -match '(?i)Access is denied|Erisim engellendi|0x80070005') {
        return 'Erisim reddedildi: yonetici hakki, antivirus/CFA veya klasor ACL. Yonetici olarak calistirin.'
    }
    if ($text -match '(?i)virus|potentially unwanted|0x800700E1|0x800700E9') {
        return 'Defender dosyayi engelledi. Kurulum klasorune istisna ekleyin veya Windows Security > Koruma gecmisi > Izin ver.'
    }
    if ($text -match '(?i)Smart App Control|can.t be verified|code integrity') {
        return 'Smart App Control / WDAC imzasiz ikiliyi engelliyor (sing-box.exe veya warp-frag.exe).'
    }
    if ($text -match '(?i)407|tunnel connection failed|proxy authentication') {
        return 'Proxy engeli: WinHTTP proxy ayarini kontrol edin; indirme olmuyorsa bin klasorune sing-box.exe ve wintun.dll koyun.'
    }
    if ($text -match '(?i)TLS|SSL|SecureChannel|trust relationship') {
        return 'TLS engeli (kurumsal SSL denetimi olabilir): bin klasorune dosyalari elle koyun.'
    }
    if ($text -match '(?i)timeout|timed out|name resolution|Could not resolve') {
        return 'Ag/DNS engeli: baglantiyi kontrol edin; gerekirse bin klasorune dosyalari elle koyun.'
    }
    return ''
}
