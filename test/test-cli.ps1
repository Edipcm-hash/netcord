# ============================================================================
#  Command line contract tests: detect.ps1 switches/exit codes and the
#  install.ps1 -DryRun path (no admin, no system change).
# ============================================================================
. (Join-Path $PSScriptRoot 'lib\assert.ps1')
Initialize-NcTestEngine

$engineDir = Get-NcTestEngineDir
$detectScript = Join-Path $engineDir 'detect.ps1'
$installScript = Join-Path $engineDir 'install.ps1'
$coreScript = Join-Path $engineDir 'netcord-core.ps1'
$repoRoot = Get-NcTestRepoDir
$isInstalled = Test-Path 'C:\ProgramData\NetCord\state.json'

# -------------------------------------------------------------- detect ------
$detect = Invoke-NcPowerShellFile -ScriptPath $detectScript -Arguments @('-Json')
$detectJson = $null
try { $detectJson = $detect.StdOut.Trim() | ConvertFrom-Json } catch { }
Test-NcCase 'cli1 detect -Json is valid pure JSON with exit 0' {
    Assert-NcEqual 0 $detect.ExitCode 'exit code'
    $text = $detect.StdOut.Trim()
    Assert-NcTrue ($text.StartsWith('{') -and $text.EndsWith('}')) 'pure JSON'
    Assert-NcTrue ($null -ne $detectJson) 'parses'
}
Test-NcCase 'cli2 detect reports this machine default browser' {
    Assert-NcTrue ($null -ne $detectJson) 'detect JSON missing'
    Assert-NcEqual $true $detectJson.ok 'ok'
    $progId = Get-NcUserChoiceProgId
    if ($progId -match '^BraveHTML\.') {
        Assert-NcEqual 'Brave' $detectJson.name 'name'
        Assert-NcEqual 'brave' $detectJson.family 'family'
        Assert-NcEqual 'D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe' $detectJson.exe 'exe'
        Assert-NcEqual $progId $detectJson.progId 'progId'
        Assert-NcEqual 'url-association' $detectJson.source 'source'
    }
    Assert-NcTrue (Test-Path -LiteralPath $detectJson.exe -PathType Leaf) 'exe exists'
}
Test-NcCase 'cli3 detect exposes the contract schema keys' {
    $names = @($detectJson.PSObject.Properties.Name)
    foreach ($key in @('ok', 'engineVersion', 'name', 'family', 'exe', 'progId', 'processNames', 'pathRegex', 'source', 'candidates')) {
        Assert-NcTrue ($names -contains $key) ('missing key: ' + $key)
    }
    Assert-NcTrue ($detectJson.pathRegex.StartsWith('(?i)^')) 'pathRegex shape'
    Assert-NcEqual 'brave.exe' (@($detectJson.processNames) -join ',') 'processNames'
    Assert-NcTrue (@($detectJson.candidates).Count -ge 1) 'at least one candidate'
}

$pinned = Invoke-NcPowerShellFile -ScriptPath $detectScript -Arguments @('-Json', '-Exe', $detectJson.exe)
Test-NcCase 'cli4 detect -Exe pins the browser with source=manual' {
    Assert-NcEqual 0 $pinned.ExitCode 'exit code'
    $parsed = $pinned.StdOut.Trim() | ConvertFrom-Json
    Assert-NcEqual 'manual' $parsed.source 'source'
    Assert-NcEqual $detectJson.exe $parsed.exe 'exe'
}

$missingExe = Join-Path $env:TEMP 'netcord-missing-browser.exe'
$missing = Invoke-NcPowerShellFile -ScriptPath $detectScript -Arguments @('-Json', '-Exe', $missingExe)
Test-NcCase 'cli5 detect with a missing -Exe exits 2 with missing-exe JSON' {
    Assert-NcEqual 2 $missing.ExitCode 'exit code'
    $parsed = $missing.StdOut.Trim() | ConvertFrom-Json
    Assert-NcEqual $false $parsed.ok 'ok'
    Assert-NcEqual 'missing-exe' $parsed.reason 'reason'
    Assert-NcTrue ($parsed.detail.Length -gt 0) 'detail'
}

$listResult = Invoke-NcPowerShellFile -ScriptPath $detectScript -Arguments @('-List', '-Json')
Test-NcCase 'cli6 detect -List -Json returns a JSON array of real browsers' {
    Assert-NcEqual 0 $listResult.ExitCode 'exit code'
    $text = $listResult.StdOut.Trim()
    Assert-NcTrue ($text.StartsWith('[') -and $text.EndsWith(']')) 'JSON array'
    $items = @($text | ConvertFrom-Json)
    Assert-NcTrue ($items.Count -ge 1) 'at least one installed browser'
    foreach ($item in $items) {
        Assert-NcTrue (Test-Path -LiteralPath $item.exe -PathType Leaf) ('missing exe: ' + $item.exe)
        Assert-NcTrue ($item.name.Length -gt 0) 'name'
        Assert-NcTrue ($item.family.Length -gt 0) 'family'
    }
}

$humanDetect = Invoke-NcPowerShellFile -ScriptPath $detectScript
Test-NcCase 'cli7 human detect output uses the ===> / [ OK ] conventions' {
    Assert-NcEqual 0 $humanDetect.ExitCode 'exit code'
    Assert-NcContains $humanDetect.StdOut 'N E T C O R D' 'banner'
    Assert-NcContains $humanDetect.StdOut '---' 'section rule'
    Assert-NcContains $humanDetect.StdOut '[ OK ]' 'ok marker'
}

# ------------------------------------------------------------- dry run ------
Test-NcCase 'cli8 install rejects an invalid mode with exit 2' {
    $bad = Invoke-NcPowerShellFile -ScriptPath $installScript -Arguments @('-Mode', 'bogus', '-NoElevate')
    Assert-NcEqual 2 $bad.ExitCode 'exit code'
    Assert-NcContains $bad.StdOut 'Kullanim' 'usage line'
}

if ($isInstalled) {
    Add-NcTestSkip 'install -DryRun' 'NetCord is installed on this machine'
} else {
    $before = Test-Path 'C:\ProgramData\NetCord'
    $dryDpi = Invoke-NcPowerShellFile -ScriptPath $installScript -Arguments @('-DryRun', '-Mode', 'dpi')
    Test-NcCase 'cli9 install -DryRun -Mode dpi succeeds and prints the config path' {
        Assert-NcEqual 0 $dryDpi.ExitCode ('exit code (stderr: ' + $dryDpi.StdErr.Trim() + ')')
        Assert-NcContains $dryDpi.StdOut 'config: ' 'config path line'
        Assert-NcContains $dryDpi.StdOut 'config.json' 'config file name'
        Assert-NcContains $dryDpi.StdOut 'kural ozeti:' 'rule summary line'
        Assert-NcContains $dryDpi.StdOut 'sing-box check' 'check marker'
        Assert-NcContains $dryDpi.StdOut 'NetCord 172.19.0.1/30' 'tun summary'
        Assert-NcContains $dryDpi.StdOut 'hijack-dns' 'dns hijack in rule summary'
        Assert-NcContains $dryDpi.StdOut 'brave.exe' 'browser in rule summary'
    }
    Test-NcCase 'cli10 install -DryRun never creates C:\ProgramData\NetCord' {
        Assert-NcFalse $before 'program data dir existed before the test'
        Assert-NcFalse (Test-Path 'C:\ProgramData\NetCord') 'dry run must not create the data dir'
    }
    Test-NcCase 'cli11 install -DryRun cleans its temp directory' {
        $left = @(Get-ChildItem $env:TEMP -Filter 'netcord-dryrun-*' -ErrorAction SilentlyContinue)
        Assert-NcEqual 0 $left.Count ('leftover dry-run dirs: ' + (($left | ForEach-Object { $_.Name }) -join ', '))
    }
    Test-NcCase 'cli12 install -DryRun created no scheduled tasks' {
        foreach ($task in @('NetCordTunnel', 'NetCordFrag', 'NetCordHeal')) {
            $found = $null
            try { $found = Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { $found = $null }
            Assert-NcTrue ($null -eq $found) ('unexpected task: ' + $task)
        }
    }

    $dryWarp = Invoke-NcPowerShellFile -ScriptPath $installScript -Arguments @('-DryRun', '-Mode', 'warp')
    Test-NcCase 'cli13 install -DryRun -Mode warp succeeds and prints a wireguard endpoint' {
        Assert-NcEqual 0 $dryWarp.ExitCode ('exit code (stderr: ' + $dryWarp.StdErr.Trim() + ')')
        Assert-NcContains $dryWarp.StdOut 'config: ' 'config path line'
        Assert-NcContains $dryWarp.StdOut 'endpoint: wireguard' 'wireguard endpoint line'
        Assert-NcContains $dryWarp.StdOut '-> warp' 'warp route rule'
    }

    $dryAuto = Invoke-NcPowerShellFile -ScriptPath $installScript -Arguments @('-DryRun')
    Test-NcCase 'cli14 install -DryRun auto picks a working mode' {
        Assert-NcEqual 0 $dryAuto.ExitCode 'exit code'
        # auto probes WARP with the staged sing-box (or the repo copy) and must
        # resolve to one of the two real engines, never to a broken third state.
        Assert-NcTrue ($dryAuto.StdOut -match 'mode:\s+(warp|dpi)') 'auto must resolve to warp or dpi'
        Assert-NcTrue ($dryAuto.StdOut -match 'dogrulayici: .* -> OK') 'auto config must validate'
    }
}

# --------------------------------------------------------- static wiring ----
Test-NcCase 'cli15 heal.ps1 is self-contained (core beside it)' {
    $heal = Get-Content -LiteralPath (Join-Path $engineDir 'heal.ps1') -Raw
    Assert-NcTrue ($heal.Contains('netcord-core.ps1')) 'heal must reference the core copy'
    Assert-NcTrue ($heal.Contains('$EngineDir = $PSScriptRoot')) 'heal must anchor on its own folder'
}
Test-NcCase 'cli16 install.ps1 copies heal + core into the tools dir' {
    $install = Get-Content -LiteralPath $installScript -Raw
    $core = Get-Content -LiteralPath $coreScript -Raw
    Assert-NcTrue ($install.Contains('netcord-core.ps1')) 'core copy'
    Assert-NcTrue ($install.Contains("'tools'")) 'tools directory'
    Assert-NcTrue ($install.Contains('$script:NcHealScriptName')) 'heal target constant'
    Assert-NcTrue ($core.Contains("netcord-heal.ps1")) 'heal target value'
}
Test-NcCase 'cli17 install.ps1 only takes over WarpCord in the real path' {
    $install = Get-Content -LiteralPath $installScript -Raw
    $dryIndex = $install.IndexOf('dry run exit --')
    $takeoverIndex = $install.IndexOf('WarpCord takeover --')
    Assert-NcTrue ($dryIndex -ge 0) 'dry run exit block present'
    Assert-NcTrue ($takeoverIndex -gt $dryIndex) 'takeover must come after the dry-run exit'
}
Test-NcCase 'cli18 every entry script supports -NoElevate and -RepoRoot' {
    foreach ($name in @('install.ps1', 'disconnect.ps1', 'status.ps1', 'repair.ps1', 'uninstall.ps1')) {
        $text = Get-Content -LiteralPath (Join-Path $engineDir $name) -Raw
        Assert-NcTrue ($text.Contains('[switch]$NoElevate')) ($name + ' -NoElevate')
        Assert-NcTrue ($text.Contains('[string]$RepoRoot')) ($name + ' -RepoRoot')
    }
    $healText = Get-Content -LiteralPath (Join-Path $engineDir 'heal.ps1') -Raw
    Assert-NcTrue ($healText.Contains('[switch]$NoElevate')) 'heal -NoElevate'
}
Test-NcCase 'cli19 core loads under Windows PowerShell 5.1' {
    $probe = Join-Path $env:TEMP ('netcord-core-probe-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $lines = @(
        '$ErrorActionPreference = "Stop"',
        ('. "' + $coreScript + '"'),
        'if (-not (Get-Command Get-NcDefaultBrowser)) { throw "core functions missing" }',
        'if (-not (Get-Command New-NcDpiConfig)) { throw "config builder missing" }',
        'if (-not (Get-Command Get-NcStatusSnapshot)) { throw "status builder missing" }',
        'Write-Output ("core-ok " + $script:NcVersion)'
    )
    Set-Content -LiteralPath $probe -Value $lines -Encoding ASCII
    try {
        $probeResult = Invoke-NcPowerShellFile -ScriptPath $probe
        Assert-NcEqual 0 $probeResult.ExitCode ('core load failed: ' + $probeResult.StdErr.Trim())
        Assert-NcContains $probeResult.StdOut 'core-ok 1.0.0' 'version'
    } finally {
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    }
}
