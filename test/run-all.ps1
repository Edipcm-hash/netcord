# ============================================================================
#  NetCord engine test runner.
#
#    powershell.exe -NoProfile -ExecutionPolicy Bypass -File netcord\test\run-all.ps1
#
#  Hand-rolled asserts, no Pester, no modules. Runs on Windows PowerShell 5.1.
#  Byte scan and every fixture test are read-only: nothing is installed,
#  started, stopped or deleted outside %TEMP%.
#
#  Exit codes: 0 all passed | 1 one or more failures
# ============================================================================
param(
    [string[]]$Only = @()
)

$ErrorActionPreference = 'Continue'

$testDir = $PSScriptRoot
$engineDir = Join-Path (Split-Path -Parent $testDir) 'engine'

if (-not (Test-Path (Join-Path $engineDir 'netcord-core.ps1'))) {
    Write-Host ('[!!] HATA: engine bulunamadi: ' + $engineDir) -ForegroundColor Red
    exit 1
}

Write-Host ''
Write-Host '  N E T C O R D   -   motor testleri' -ForegroundColor Cyan
Write-Host ('  ' + ('-' * 60)) -ForegroundColor DarkGray
Write-Host ('  PowerShell {0} | {1}' -f $PSVersionTable.PSVersion, $engineDir) -ForegroundColor DarkGray

. (Join-Path $testDir 'lib\assert.ps1')
Reset-NcTestState
. (Join-Path $engineDir 'netcord-core.ps1')
Initialize-NcTls

$suites = @(
    'test-browser.ps1',
    'test-config.ps1',
    'test-cli.ps1',
    'test-status.ps1',
    'test-ascii.ps1'
)
if ($Only -and $Only.Count -gt 0) {
    # Substring match so "-Only status" (and the comma-joined form that
    # powershell.exe -File produces) both work.
    $filtered = @()
    foreach ($suite in $suites) {
        foreach ($pattern in $Only) {
            foreach ($part in ([string]$pattern).Split(',')) {
                $part = $part.Trim()
                if ($part -and $suite -like ('*' + $part + '*')) { $filtered += $suite; break }
            }
        }
    }
    $suites = @($filtered | Select-Object -Unique)
}

$watch = [Diagnostics.Stopwatch]::StartNew()
$suiteResults = New-Object System.Collections.ArrayList

foreach ($suite in $suites) {
    $path = Join-Path $testDir $suite
    if (-not (Test-Path $path)) {
        Write-Host ('[!!] HATA: test dosyasi yok: ' + $suite) -ForegroundColor Red
        [void]$global:NcTestState.Failures.Add(($suite + ': missing file'))
        $global:NcTestState.Fail = [int]$global:NcTestState.Fail + 1
        continue
    }
    Write-Host ''
    Write-Host ('--- {0} ' -f $suite) -ForegroundColor DarkCyan -NoNewline
    Write-Host ('-' * [Math]::Max(0, 56 - $suite.Length)) -ForegroundColor DarkGray
    $passBefore = [int]$global:NcTestState.Pass
    $failBefore = [int]$global:NcTestState.Fail
    $suiteWatch = [Diagnostics.Stopwatch]::StartNew()
    try {
        . $path
    } catch {
        $global:NcTestState.Fail = [int]$global:NcTestState.Fail + 1
        [void]$global:NcTestState.Failures.Add(($suite + ': suite crashed: ' + $_.Exception.Message))
        Write-Host ('[!!] suite crashed: ' + $_.Exception.Message) -ForegroundColor Red
    }
    $suiteWatch.Stop()
    [void]$suiteResults.Add([pscustomobject]@{
        Suite = $suite
        Pass  = ([int]$global:NcTestState.Pass - $passBefore)
        Fail  = ([int]$global:NcTestState.Fail - $failBefore)
        Ms    = $suiteWatch.ElapsedMilliseconds
    })
}

$watch.Stop()

Write-Host ''
Write-Host ('  ' + ('-' * 60)) -ForegroundColor DarkGray
foreach ($result in $suiteResults) {
    $state = 'OK'
    $color = 'Green'
    if ($result.Fail -gt 0) { $state = 'FAIL'; $color = 'Red' }
    Write-Host ('  {0,-22} {1,3} gecti  {2,3} hata  {3,6} ms  {4}' -f $result.Suite, $result.Pass, $result.Fail, $result.Ms, $state) -ForegroundColor $color
}
Write-Host ('  ' + ('-' * 60)) -ForegroundColor DarkGray
Write-Host ('  TOPLAM: {0} gecti, {1} hata, {2} atlandi  ({3} ms)' -f $global:NcTestState.Pass, $global:NcTestState.Fail, $global:NcTestState.Skips.Count, $watch.ElapsedMilliseconds) -ForegroundColor $(if ($global:NcTestState.Fail -eq 0) { 'Green' } else { 'Red' })

if ($global:NcTestState.Skips.Count -gt 0) {
    Write-Host ''
    Write-Host '  atlanan:' -ForegroundColor DarkYellow
    foreach ($skip in $global:NcTestState.Skips) { Write-Host ('    - ' + $skip) -ForegroundColor DarkYellow }
}

if ($global:NcTestState.Fail -gt 0) {
    Write-Host ''
    Write-Host '  hatalar:' -ForegroundColor Red
    foreach ($failure in $global:NcTestState.Failures) { Write-Host ('    - ' + $failure) -ForegroundColor Red }
    Write-Host ''
    exit 1
}

Write-Host ''
Write-Host '  TUM TESTLER GECTI' -ForegroundColor Green
Write-Host ''
exit 0
