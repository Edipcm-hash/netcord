# ============================================================================
#  ASCII / encoding guard: every NetCord script and the DPI proxy source must
#  be pure ASCII (each byte < 128) and free of a UTF-8 BOM.
#  Windows PowerShell 5.1 reads BOM-less files as ANSI, so a stray Turkish
#  character is a runtime bug, not a cosmetic one.
# ============================================================================
. (Join-Path $PSScriptRoot 'lib\assert.ps1')

$engineDir = Get-NcTestEngineDir
$repoDir = Split-Path -Parent $engineDir

function Get-NcTextFileBytes {
    param([string]$Path)
    return [IO.File]::ReadAllBytes($Path)
}

function Test-NcFileIsAscii {
    param([string]$Path)
    $bytes = Get-NcTextFileBytes -Path $Path
    $bad = @()
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -gt 127) {
            $bad += $i
            if ($bad.Count -ge 5) { break }
        }
    }
    return [pscustomobject]@{ Ok = ($bad.Count -eq 0); Offsets = $bad }
}

function Test-NcFileHasBom {
    param([string]$Path)
    $bytes = Get-NcTextFileBytes -Path $Path
    if ($bytes.Length -lt 3) { return $false }
    return ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
}

$engineScripts = @(Get-ChildItem -LiteralPath $engineDir -Filter '*.ps1' -File | Sort-Object Name)
$testScripts = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File -Recurse | Sort-Object FullName)
$csFiles = @(Get-ChildItem -LiteralPath $engineDir -Filter '*.cs' -File -Recurse | Sort-Object FullName)

Test-NcCase 'asc1 engine contains every entry script' {
    foreach ($name in @('netcord-core.ps1', 'detect.ps1', 'install.ps1', 'disconnect.ps1',
            'status.ps1', 'repair.ps1', 'uninstall.ps1', 'heal.ps1')) {
        Assert-NcTrue (Test-Path (Join-Path $engineDir $name)) ('missing script: ' + $name)
    }
    Assert-NcTrue (Test-Path (Join-Path $engineDir 'warpfrag\WarpFrag.cs')) 'missing DPI proxy source'
}

Test-NcCase 'asc2 every engine script is ASCII-only' {
    Assert-NcTrue ($engineScripts.Count -ge 8) 'engine scripts found'
    foreach ($file in $engineScripts) {
        $check = Test-NcFileIsAscii -Path $file.FullName
        if (-not $check.Ok) {
            throw ("non-ASCII byte in {0} at offset(s) {1}" -f $file.Name, ($check.Offsets -join ','))
        }
    }
}

Test-NcCase 'asc3 every engine script is BOM-free' {
    foreach ($file in $engineScripts) {
        Assert-NcFalse (Test-NcFileHasBom -Path $file.FullName) ('UTF-8 BOM in ' + $file.Name)
    }
}

Test-NcCase 'asc4 DPI proxy source is ASCII-only and BOM-free' {
    Assert-NcTrue ($csFiles.Count -ge 1) 'C# sources found'
    foreach ($file in $csFiles) {
        $check = Test-NcFileIsAscii -Path $file.FullName
        Assert-NcTrue $check.Ok ('non-ASCII byte in ' + $file.Name)
        Assert-NcFalse (Test-NcFileHasBom -Path $file.FullName) ('UTF-8 BOM in ' + $file.Name)
    }
}

Test-NcCase 'asc5 the test suite itself is ASCII-only' {
    Assert-NcTrue ($testScripts.Count -ge 3) 'test scripts found'
    foreach ($file in $testScripts) {
        $check = Test-NcFileIsAscii -Path $file.FullName
        if (-not $check.Ok) {
            throw ("non-ASCII byte in {0} at offset(s) {1}" -f $file.Name, ($check.Offsets -join ','))
        }
        Assert-NcFalse (Test-NcFileHasBom -Path $file.FullName) ('UTF-8 BOM in ' + $file.Name)
    }
}

Test-NcCase 'asc6 engine scripts contain no PowerShell 7 only syntax' {
    foreach ($file in $engineScripts) {
        $text = Get-Content -LiteralPath $file.FullName -Raw
        $patterns = @('\?\?', '\?\.', 'ForEach-Object\s+-Parallel', 'Get-Content\s+-AsByteStream',
            '\$PSStyle', 'Join-String', 'ConvertFrom-Json\s+-AsHashtable')
        foreach ($pattern in $patterns) {
            Assert-NcNotMatch $pattern $text ('PS7 syntax in ' + $file.Name + ' (' + $pattern + ')')
        }
    }
}

Test-NcCase 'asc7 engine scripts emit the shared log markers' {
    $core = Get-Content -LiteralPath (Join-Path $engineDir 'netcord-core.ps1') -Raw
    Assert-NcContains $core "'[ OK ]'" 'ok marker'
    Assert-NcContains $core "'[!]'" 'warn marker'
    Assert-NcContains $core "===>" 'step marker'
    Assert-NcContains $core "--- {0} " 'section marker'
}

Test-NcCase 'asc8 every engine script parses under Windows PowerShell 5.1' {
    foreach ($file in $engineScripts) {
        $errors = $null
        [void][System.Management.Automation.PSParser]::Tokenize((Get-Content -LiteralPath $file.FullName -Raw), [ref]$errors)
        $messages = @()
        foreach ($error in @($errors)) { $messages += [string]$error.Message }
        Assert-NcEqual 0 @($errors).Count ('parse error in ' + $file.Name + ': ' + ($messages -join '; '))
    }
}
