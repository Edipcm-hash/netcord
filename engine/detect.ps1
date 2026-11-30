# ============================================================================
#  NetCord detect  -  which browser is the machine's default, and is it one we
#  can tunnel? Read-only, no admin, no writes. Well under 2 seconds.
#
#    detect.ps1 [-Json] [-Exe <path>] [-List] [-RepoRoot <dir>]
#
#  Exit codes: 0 = detected, 2 = not detected (still valid JSON with -Json).
# ============================================================================
param(
    [switch]$Json,
    [string]$Exe = '',
    [switch]$List,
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
    # Pure JSON on stdout, one line. Never mix banners or warnings in: the GUI
    # parses this with ConvertFrom-Json and a stray line breaks it.
    param($Object, [switch]$AsArray)
    if ($AsArray) {
        $parts = @()
        foreach ($item in @($Object)) {
            $parts += (ConvertTo-Json -InputObject $item -Depth 8 -Compress)
        }
        [Console]::Out.WriteLine('[' + ($parts -join ',') + ']')
    } else {
        [Console]::Out.WriteLine((ConvertTo-Json -InputObject $Object -Depth 8 -Compress))
    }
}

$failed = $false
$result = $null
try {
    if ($List) {
        $browsers = @(Get-NcBrowserList)
        $records = @()
        foreach ($entry in $browsers) {
            $records += [ordered]@{
                name    = [string]$entry.name
                family  = [string]$entry.family
                exe     = [string]$entry.exe
                progId  = ''
            }
        }
        if ($Json) {
            Write-NcJsonDocument -Object $records -AsArray
        } else {
            Write-Host ''
            Write-Host '  N E T C O R D   -   kurulu tarayicilar' -ForegroundColor Cyan
            Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray
            if ($records.Count -eq 0) {
                Write-NcLog 'kurulu tarayici bulunamadi' 'WARN'
            } else {
                foreach ($record in $records) {
                    Write-NcValue $record.name $record.exe 'White' 18
                }
            }
            Write-Host ''
        }
        if ($records.Count -eq 0) { exit 2 }
        exit 0
    }

    $result = Get-NcDefaultBrowser -Exe $Exe
    $failed = -not $result.ok
} catch {
    $failed = $true
    $result = [ordered]@{
        ok            = $false
        engineVersion = $script:NcVersion
        reason        = 'no-url-association'
        detail        = $_.Exception.Message
        candidates    = @()
    }
}

if ($Json) {
    Write-NcJsonDocument -Object $result
    if ($failed) { exit 2 }
    exit 0
}

# ------------------------------------------------------------- human mode --
Write-Host ''
Write-Host '  N E T C O R D   -   tarayici tespiti' -ForegroundColor Cyan
Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray
if ($result.ok) {
    Write-NcValue 'Tarayici' ([string]$result.name) 'Green' 14
    Write-NcValue 'Aile' ([string]$result.family) 'Gray' 14
    Write-NcValue 'Dosya' ([string]$result.exe) 'White' 14
    if ($result.progId) { Write-NcValue 'ProgId' ([string]$result.progId) 'DarkGray' 14 }
    Write-NcValue 'Kaynak' ([string]$result.source) 'DarkGray' 14
    Write-NcValue 'Surec' ((@($result.processNames) -join ', ')) 'Gray' 14
    Write-NcValue 'Kapsam' ([string]$result.pathRegex) 'DarkGray' 14
    Write-Host ('  ' + ('-' * 58)) -ForegroundColor DarkGray
    Write-NcLog 'varsayilan tarayici tespit edildi' 'OK'
    Write-Host ''
    exit 0
}
Write-NcLog ('tarayici tespit edilemedi: ' + [string]$result.detail) 'ERROR'
Write-NcValue 'Neden' ([string]$result.reason) 'Yellow' 14
if (@($result.candidates).Count -gt 0) {
    Write-Host '  Bulunan tarayicilar:' -ForegroundColor DarkGray
    foreach ($candidate in @($result.candidates)) {
        Write-NcValue ('- ' + $candidate.name) ([string]$candidate.exe) 'Gray' 18
    }
}
Write-Host ''
exit 2
