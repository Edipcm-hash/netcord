# ============================================================================
#  status.ps1 tests  -  the no-install JSON shape, purity and -Fast speed.
#  Read-only: never starts, stops or installs anything.
# ============================================================================
. (Join-Path $PSScriptRoot 'lib\assert.ps1')
Initialize-NcTestEngine

$engineDir = Get-NcTestEngineDir
$snapshotBrowserExe = 'D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe'
$statusScript = Join-Path $engineDir 'status.ps1'
$detectScript = Join-Path $engineDir 'detect.ps1'
$isInstalled = Test-Path 'C:\ProgramData\NetCord\state.json'

if (-not $isInstalled) {
    $result = Invoke-NcPowerShellFile -ScriptPath $statusScript -Arguments @('-Json')
    $trimmed = $result.StdOut.Trim()

    Test-NcCase 'st1 status -Json exits 0 when not installed' {
        Assert-NcEqual 0 $result.ExitCode 'exit code'
    }
    Test-NcCase 'st2 status -Json stdout is pure JSON' {
        Assert-NcTrue ($trimmed.StartsWith('{')) ('stdout must start with { (got: ' + $trimmed.Substring(0, [Math]::Min(60, $trimmed.Length)) + ')')
        Assert-NcTrue ($trimmed.EndsWith('}')) 'stdout must end with }'
        $parsed = $trimmed | ConvertFrom-Json
        Assert-NcTrue ($null -ne $parsed) 'must parse'
    }
    Test-NcCase 'st3 not-installed snapshot has installed=false and healthy=false' {
        $snapshot = $trimmed | ConvertFrom-Json
        Assert-NcEqual $false $snapshot.installed 'installed'
        Assert-NcEqual $false $snapshot.running 'running'
        Assert-NcEqual $false $snapshot.healthy 'healthy'
        Assert-NcEqual '1.0.0' $snapshot.engineVersion 'engineVersion'
        Assert-NcEqual 'NetCord' $snapshot.tun.name 'tun name'
        Assert-NcEqual $false $snapshot.tun.present 'tun not present'
        Assert-NcEqual $false $snapshot.changedDns 'changedDns'
        Assert-NcEqual $false $snapshot.conflict 'conflict'
    }
    Test-NcCase 'st4 not-installed snapshot still reports the default browser' {
        $snapshot = $trimmed | ConvertFrom-Json
        Assert-NcTrue ($null -ne $snapshot.browser) 'browser object'
        Assert-NcTrue ([bool]$snapshot.browser.ok) 'browser detected'
        Assert-NcTrue (Test-Path -LiteralPath $snapshot.browser.exe -PathType Leaf) 'browser exe exists'
        Assert-NcTrue ($snapshot.browser.pathRegex.Length -gt 0) 'pathRegex'
    }
    Test-NcCase 'st5 snapshot carries every contract key' {
        $snapshot = $trimmed | ConvertFrom-Json
        foreach ($key in @('engineVersion', 'installed', 'running', 'healthy', 'mode', 'modeLabel',
                'endpoint', 'fragPort', 'browser', 'singBox', 'frag', 'tun', 'warpcord',
                'changedDns', 'conflict', 'logs', 'dns', 'internet', 'publicIp', 'tasks', 'heal')) {
            $has = $false
            foreach ($name in $snapshot.PSObject.Properties.Name) { if ($name -eq $key) { $has = $true } }
            Assert-NcTrue $has ('missing key: ' + $key)
        }
        foreach ($key in @('install', 'tunnel', 'frag', 'heal')) {
            $has = $false
            foreach ($name in $snapshot.logs.PSObject.Properties.Name) { if ($name -eq $key) { $has = $true } }
            Assert-NcTrue $has ('missing log path: ' + $key)
        }
    }
    Test-NcCase 'st6 status -Fast stays under the one-second budget' {
        # Measured with a direct child invocation: Start-Process -Wait adds its
        # own ~600 ms of harness overhead on this machine and would hide the
        # real number.
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $lines = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $statusScript -Json -Fast 2>$null
        $watch.Stop()
        $elapsed = $watch.ElapsedMilliseconds
        $json = (@($lines) -join "`n").Trim()
        Assert-NcTrue ($json.StartsWith('{')) ('fast stdout is not JSON: ' + $json)
        $parsed = $json | ConvertFrom-Json
        Assert-NcEqual $false $parsed.installed 'fast installed'
        Write-Host ('       status -Fast: {0} ms' -f $elapsed) -ForegroundColor DarkGray
        Assert-NcTrue ($elapsed -lt 1000) ('fast took ' + $elapsed + ' ms (budget 1000)')
    }
    Test-NcCase 'st7 status -Fast omits the expensive sections' {
        $fast = Invoke-NcPowerShellFile -ScriptPath $statusScript -Arguments @('-Json', '-Fast')
        $parsed = $fast.StdOut.Trim() | ConvertFrom-Json
        $names = @($parsed.PSObject.Properties.Name)
        Assert-NcFalse ($names -contains 'tasks') 'tasks must be skipped'
        Assert-NcFalse ($names -contains 'heal') 'heal must be skipped'
        Assert-NcFalse ($names -contains 'dns') 'dns must be skipped'
        Assert-NcFalse ($names -contains 'internet') 'internet must be skipped'
    }
    Test-NcCase 'st8 human status exits 0 and says not installed' {
        $human = Invoke-NcPowerShellFile -ScriptPath $statusScript
        Assert-NcEqual 0 $human.ExitCode 'exit code'
        Assert-NcContains $human.StdOut 'KURULU DEGIL' 'not installed marker'
    }
    Test-NcCase 'st9 status accepts -NoElevate without changing behaviour' {
        $withFlag = Invoke-NcPowerShellFile -ScriptPath $statusScript -Arguments @('-Json', '-NoElevate')
        Assert-NcEqual 0 $withFlag.ExitCode 'exit code'
        $parsed = $withFlag.StdOut.Trim() | ConvertFrom-Json
        Assert-NcEqual $false $parsed.installed 'installed'
    }
} else {
    Add-NcTestSkip 'status not-installed shape' 'NetCord is installed on this machine'
    Test-NcCase 'st10 installed status -Json is pure JSON with exit 0 or 2' {
        $result = Invoke-NcPowerShellFile -ScriptPath $statusScript -Arguments @('-Json')
        $trimmed = $result.StdOut.Trim()
        Assert-NcTrue ($trimmed.StartsWith('{') -and $trimmed.EndsWith('}')) 'pure JSON'
        $parsed = $trimmed | ConvertFrom-Json
        Assert-NcEqual $true $parsed.installed 'installed'
        Assert-NcTrue ($result.ExitCode -eq 0 -or $result.ExitCode -eq 2) ('exit code ' + $result.ExitCode)
    }
}

# ------------------------------------------- installed-state snapshot ------
# C:\ProgramData\NetCord must never be created by the tests, so the snapshot
# builder is exercised in-process with a temporary install directory instead.
Test-NcCase 'st13 installed warp state reports mode, endpoint and browser' {
    $tempInstall = Join-Path $env:TEMP ('netcord-fake-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $tempInstall | Out-Null
    $original = $script:NcInstallDir
    try {
        $script:NcInstallDir = $tempInstall
        $state = [ordered]@{
            version     = '1.0.0'
            mode        = 'warp'
            endpoint    = [ordered]@{ address = '162.159.192.1'; port = 2408 }
            fragPort    = $null
            running     = $true
            changedDns  = $false
            installedAt = '2026-01-01 00:00:00'
            browser     = [ordered]@{ exe = $snapshotBrowserExe }
        }
        Write-NcJsonFile (Join-Path $tempInstall 'state.json') $state
        $snapshot = Get-NcStatusSnapshot -Fast
        Assert-NcEqual $true $snapshot.installed 'installed'
        Assert-NcEqual 'warp' $snapshot.mode 'mode'
        Assert-NcEqual 'WARP' $snapshot.modeLabel 'modeLabel'
        Assert-NcEqual '162.159.192.1' $snapshot.endpoint.address 'endpoint address'
        Assert-NcEqual 2408 $snapshot.endpoint.port 'endpoint port'
        Assert-NcEqual 'NetCord' $snapshot.tun.name 'tun name'
        Assert-NcEqual $false $snapshot.healthy 'no process and no tun means unhealthy'
        Assert-NcTrue ($null -ne $snapshot.logs.install) 'log paths'
    } finally {
        $script:NcInstallDir = $original
        Remove-Item $tempInstall -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Test-NcCase 'st14 installed dpi state reports the frag port' {
    $tempInstall = Join-Path $env:TEMP ('netcord-fake-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $tempInstall | Out-Null
    $original = $script:NcInstallDir
    try {
        $script:NcInstallDir = $tempInstall
        $state = [ordered]@{
            version  = '1.0.0'
            mode     = 'dpi'
            endpoint = $null
            fragPort = 1081
            running  = $true
        }
        Write-NcJsonFile (Join-Path $tempInstall 'state.json') $state
        $snapshot = Get-NcStatusSnapshot -Fast
        Assert-NcEqual 'dpi' $snapshot.mode 'mode'
        Assert-NcEqual 'DPI' $snapshot.modeLabel 'modeLabel'
        Assert-NcEqual 1081 $snapshot.fragPort 'fragPort'
        Assert-NcEqual $null $snapshot.endpoint 'endpoint null for dpi'
    } finally {
        $script:NcInstallDir = $original
        Remove-Item $tempInstall -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Test-NcCase 'st15 a missing state.json still means installed=false' {
    $tempInstall = Join-Path $env:TEMP ('netcord-fake-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Force -Path $tempInstall | Out-Null
    $original = $script:NcInstallDir
    try {
        $script:NcInstallDir = $tempInstall
        $snapshot = Get-NcStatusSnapshot -Fast
        Assert-NcEqual $false $snapshot.installed 'installed'
        Assert-NcEqual $false $snapshot.running 'running'
        Assert-NcEqual $false $snapshot.conflict 'conflict'
    } finally {
        $script:NcInstallDir = $original
        Remove-Item $tempInstall -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# detect.ps1 -Json must be pure JSON as well (the GUI parses it directly).
$detectResult = Invoke-NcPowerShellFile -ScriptPath $detectScript -Arguments @('-Json')
Test-NcCase 'st11 detect -Json exits 0 and is pure JSON' {
    Assert-NcEqual 0 $detectResult.ExitCode 'exit code'
    $trimmed = $detectResult.StdOut.Trim()
    Assert-NcTrue ($trimmed.StartsWith('{')) 'starts with {'
    Assert-NcTrue ($trimmed.EndsWith('}')) 'ends with }'
    $parsed = $trimmed | ConvertFrom-Json
    Assert-NcEqual $true $parsed.ok 'ok'
    Assert-NcEqual '1.0.0' $parsed.engineVersion 'engineVersion'
}
Test-NcCase 'st12 detect -Json never writes to stderr on success' {
    $stderr = $detectResult.StdErr.Trim()
    Assert-NcEqual '' $stderr 'stderr must be empty'
}
