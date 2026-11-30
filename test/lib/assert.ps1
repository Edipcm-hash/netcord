# ============================================================================
#  NetCord test helpers  -  hand-rolled asserts, no Pester, ASCII only.
#  Dot-source this file once per test file; the counters live in a global
#  hashtable so dot-sourcing cannot reset them halfway through a run.
# ============================================================================

if (-not $global:NcTestState) {
    $global:NcTestState = @{
        Pass     = 0
        Fail     = 0
        Failures = (New-Object System.Collections.ArrayList)
        Skips    = (New-Object System.Collections.ArrayList)
    }
}

# The engine lives next to the test directory: <netcord>\engine.
$script:NcTestDir = Split-Path -Parent $PSScriptRoot
$script:NcTestRepo = Split-Path -Parent $script:NcTestDir

function Reset-NcTestState {
    $global:NcTestState = @{
        Pass     = 0
        Fail     = 0
        Failures = (New-Object System.Collections.ArrayList)
        Skips    = (New-Object System.Collections.ArrayList)
    }
}

function Get-NcTestStats {
    return $global:NcTestState
}

function Add-NcTestSkip {
    param([string]$Name, [string]$Reason)
    [void]$global:NcTestState.Skips.Add(("{0}: {1}" -f $Name, $Reason))
    Write-Host ("[SKIP] {0} ({1})" -f $Name, $Reason) -ForegroundColor DarkYellow
}

function Test-NcCase {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $global:NcTestState.Pass = [int]$global:NcTestState.Pass + 1
        Write-Host ("[ OK ] {0}" -f $Name) -ForegroundColor DarkGreen
    } catch {
        $global:NcTestState.Fail = [int]$global:NcTestState.Fail + 1
        $message = $_.Exception.Message
        [void]$global:NcTestState.Failures.Add(("{0}: {1}" -f $Name, $message))
        Write-Host ("[!!] {0}: {1}" -f $Name, $message) -ForegroundColor Red
    }
}

function Assert-NcTrue {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-NcFalse {
    param([bool]$Condition, [string]$Message)
    if ($Condition) { throw $Message }
}

function Assert-NcEqual {
    param($Expected, $Actual, [string]$Message)
    if ("$Expected" -ne "$Actual") {
        throw ("{0} (expected '{1}', got '{2}')" -f $Message, $Expected, $Actual)
    }
}

function Assert-NcMatch {
    param([string]$Pattern, [string]$Text, [string]$Message)
    if ($Text -notmatch $Pattern) {
        throw ("{0} (pattern '{1}' not found in '{2}')" -f $Message, $Pattern, $Text)
    }
}

function Assert-NcNotMatch {
    param([string]$Pattern, [string]$Text, [string]$Message)
    if ($Text -match $Pattern) {
        throw ("{0} (pattern '{1}' unexpectedly found in '{2}')" -f $Message, $Pattern, $Text)
    }
}

function Assert-NcContains {
    param([string]$Text, [string]$Needle, [string]$Message)
    if ($Text.IndexOf($Needle, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
        throw ("{0} ('{1}' not found in '{2}')" -f $Message, $Needle, $Text)
    }
}

function Get-NcTestEngineDir {
    return (Join-Path $script:NcTestRepo 'engine')
}

function Get-NcTestRepoDir {
    return $script:NcTestRepo
}

function Initialize-NcTestEngine {
    if (Get-Command Get-NcDefaultBrowser -ErrorAction SilentlyContinue) { return }
    . (Join-Path (Get-NcTestEngineDir) 'netcord-core.ps1')
}

function Invoke-NcPowerShellFile {
    # Runs a NetCord entry script with Windows PowerShell 5.1 and returns
    # stdout, stderr, exit code and elapsed time separately.
    param([string]$ScriptPath, [string[]]$Arguments = @())
    $stdoutFile = Join-Path $env:TEMP ('netcord-test-out-' + [guid]::NewGuid().ToString('N') + '.txt')
    $stderrFile = Join-Path $env:TEMP ('netcord-test-err-' + [guid]::NewGuid().ToString('N') + '.txt')
    $argList = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath)
    if ($Arguments) {
        foreach ($argument in $Arguments) {
            if ($null -ne $argument -and "$argument" -ne '') { $argList += [string]$argument }
        }
    }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $process = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Wait -PassThru -NoNewWindow `
        -RedirectStandardOutput $stdoutFile -RedirectStandardError $stderrFile
    $watch.Stop()
    $stdout = ''
    $stderr = ''
    try { if (Test-Path -LiteralPath $stdoutFile) { $stdout = [IO.File]::ReadAllText($stdoutFile) } } catch { }
    try { if (Test-Path -LiteralPath $stderrFile) { $stderr = [IO.File]::ReadAllText($stderrFile) } } catch { }
    $result = [pscustomobject]@{
        ExitCode = [int]$process.ExitCode
        StdOut   = $stdout
        StdErr   = $stderr
        Ms       = $watch.ElapsedMilliseconds
    }
    Remove-Item -LiteralPath $stdoutFile, $stderrFile -Force -ErrorAction SilentlyContinue
    return $result
}

function New-NcTestBrowser {
    # Fixture record shaped exactly like Get-NcDefaultBrowser's success output.
    param([string]$Exe, [string]$Family, [string]$Name)
    return [ordered]@{
        ok            = $true
        engineVersion = '1.0.0'
        name          = $Name
        family        = $Family
        exe           = $Exe
        progId        = 'NetCordTest.1'
        processNames  = @([IO.Path]::GetFileName($Exe))
        pathRegex     = (Get-NcBrowserPathRegex -ExePath $Exe)
        source        = 'manual'
    }
}
