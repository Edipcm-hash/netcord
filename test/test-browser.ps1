# ============================================================================
#  Browser detection tests (contract section 5).
#  Fixtures only: no real registry writes, no browser launched.
# ============================================================================
. (Join-Path $PSScriptRoot 'lib\assert.ps1')
Initialize-NcTestEngine

$chromePath   = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$chromeX86    = 'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
$chromeLocal  = Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe'
$edgePath     = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$bravePath    = 'D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe'
$firefoxPath  = 'C:\Program Files\Mozilla Firefox\firefox.exe'
$operaLocal   = Join-Path $env:LOCALAPPDATA 'Programs\Opera\opera.exe'
$vivaldiLocal = Join-Path $env:LOCALAPPDATA 'Vivaldi\Application\vivaldi.exe'
$yandexLocal  = Join-Path $env:LOCALAPPDATA 'Yandex\YandexBrowser\Application\browser.exe'
$chromiumLoc  = Join-Path $env:LOCALAPPDATA 'Chromium\Application\chrome.exe'
$thoriumLoc   = Join-Path $env:LOCALAPPDATA 'Thorium\Application\thorium.exe'

# ------------------------------------------------------------- family table --
Test-NcCase 'family table covers every contract family' {
    $families = @(Get-NcBrowserFamilies)
    Assert-NcEqual 9 $families.Count 'family count'
    foreach ($family in @('chrome', 'edge', 'brave', 'firefox', 'opera', 'vivaldi', 'yandex', 'chromium', 'thorium')) {
        $found = @($families | Where-Object { $_.Family -eq $family })
        Assert-NcTrue ($found.Count -eq 1) ("family missing: " + $family)
    }
}

Test-NcCase 'family display names match the contract' {
    $expected = @{
        chrome = 'Google Chrome'; edge = 'Microsoft Edge'; brave = 'Brave'
        firefox = 'Firefox'; opera = 'Opera'; vivaldi = 'Vivaldi'
        yandex = 'Yandex Browser'; chromium = 'Chromium'; thorium = 'Thorium'
    }
    foreach ($key in $expected.Keys) {
        Assert-NcEqual $expected[$key] (Get-NcBrowserFamilyInfo -Family $key).Name ("display name for " + $key)
    }
}

# ---------------------------------------------------------- family mapping --
Test-NcCase 'bf1 brave path maps to brave family' {
    Assert-NcEqual 'brave' (Resolve-NcBrowserFamily -ExePath $bravePath) 'brave'
}
Test-NcCase 'bf2 chrome path maps to chrome family' {
    Assert-NcEqual 'chrome' (Resolve-NcBrowserFamily -ExePath $chromePath) 'chrome'
    Assert-NcEqual 'chrome' (Resolve-NcBrowserFamily -ExePath $chromeX86) 'chrome'
    Assert-NcEqual 'chrome' (Resolve-NcBrowserFamily -ExePath $chromeLocal) 'chrome'
}
Test-NcCase 'bf3 edge path maps to edge family' {
    Assert-NcEqual 'edge' (Resolve-NcBrowserFamily -ExePath $edgePath) 'edge'
}
Test-NcCase 'bf4 firefox path maps to firefox family' {
    Assert-NcEqual 'firefox' (Resolve-NcBrowserFamily -ExePath $firefoxPath) 'firefox'
}
Test-NcCase 'bf5 opera path maps to opera family' {
    Assert-NcEqual 'opera' (Resolve-NcBrowserFamily -ExePath $operaLocal) 'opera'
}
Test-NcCase 'bf6 vivaldi path maps to vivaldi family' {
    Assert-NcEqual 'vivaldi' (Resolve-NcBrowserFamily -ExePath $vivaldiLocal) 'vivaldi'
}
Test-NcCase 'bf7 yandex path maps to yandex family' {
    Assert-NcEqual 'yandex' (Resolve-NcBrowserFamily -ExePath $yandexLocal) 'yandex'
}
Test-NcCase 'bf8 chromium path wins over chrome.exe image name' {
    Assert-NcEqual 'chromium' (Resolve-NcBrowserFamily -ExePath $chromiumLoc) 'chromium'
}
Test-NcCase 'bf9 thorium path maps to thorium family' {
    Assert-NcEqual 'thorium' (Resolve-NcBrowserFamily -ExePath $thoriumLoc) 'thorium'
}
Test-NcCase 'bf10 unknown path maps to other' {
    Assert-NcEqual 'other' (Resolve-NcBrowserFamily -ExePath 'C:\Tools\MyBrowser\mybrowser.exe') 'other'
    Assert-NcEqual 'other' (Resolve-NcBrowserFamily -ExePath '') 'other'
}
Test-NcCase 'bf11 versioned chrome/edge paths keep their family' {
    Assert-NcEqual 'chrome' (Resolve-NcBrowserFamily -ExePath 'C:\Program Files\Google\Chrome\Application\120.0.6099.130\chrome.exe') 'chrome'
    Assert-NcEqual 'edge' (Resolve-NcBrowserFamily -ExePath 'C:\Program Files (x86)\Microsoft\Edge\Application\120.0.2210.91\msedge.exe') 'edge'
}

# -------------------------------------------------- command line extraction --
Test-NcCase 'cl1 quoted brave command line' {
    $command = '"D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe" --single-argument %1'
    Assert-NcEqual $bravePath (ConvertFrom-NcBrowserCommandLine -CommandLine $command) 'brave exe'
}
Test-NcCase 'cl2 quoted edge command line (MSEdgeHTM)' {
    $command = '"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --single-argument %1'
    Assert-NcEqual $edgePath (ConvertFrom-NcBrowserCommandLine -CommandLine $command) 'edge exe'
}
Test-NcCase 'cl3 quoted firefox command line (FirefoxURL hash)' {
    $command = '"C:\Program Files\Mozilla Firefox\firefox.exe" -osint -url "%1"'
    Assert-NcEqual $firefoxPath (ConvertFrom-NcBrowserCommandLine -CommandLine $command) 'firefox exe'
}
Test-NcCase 'cl4 unquoted command line with spaces' {
    $command = 'C:\Program Files\Google\Chrome\Application\chrome.exe -- "%1"'
    Assert-NcEqual $chromePath (ConvertFrom-NcBrowserCommandLine -CommandLine $command) 'chrome exe'
}
Test-NcCase 'cl5 command line with leading spaces' {
    $command = '   "C:\Program Files\Mozilla Firefox\firefox.exe" -url %1'
    Assert-NcEqual $firefoxPath (ConvertFrom-NcBrowserCommandLine -CommandLine $command) 'trimmed exe'
}
Test-NcCase 'cl6 rundll32 handler is extracted but unsupported' {
    $command = 'rundll32.exe "C:\Windows\System32\ieframe.dll",OpenURL %1'
    $exe = ConvertFrom-NcBrowserCommandLine -CommandLine $command
    Assert-NcMatch 'rundll32\.exe$' $exe 'rundll32 extracted'
    Assert-NcTrue (Test-NcUnsupportedHandler -ExePath $exe) 'rundll32 must be unsupported'
}
Test-NcCase 'cl7 dllhost handler is unsupported' {
    $exe = ConvertFrom-NcBrowserCommandLine -CommandLine 'C:\Windows\System32\dllhost.exe /Processid:{x}'
    Assert-NcTrue (Test-NcUnsupportedHandler -ExePath $exe) 'dllhost must be unsupported'
}
Test-NcCase 'cl8 empty command line yields empty path' {
    Assert-NcEqual '' (ConvertFrom-NcBrowserCommandLine -CommandLine '') 'empty'
    Assert-NcEqual '' (ConvertFrom-NcBrowserCommandLine -CommandLine '   ') 'blank'
    Assert-NcEqual '' (ConvertFrom-NcBrowserCommandLine -CommandLine 'no exe here') 'no exe'
}
Test-NcCase 'cl9 appx progid is unsupported' {
    Assert-NcTrue (Test-NcUnsupportedProgId -ProgId 'AppXq0fevzme2pys62n3e0fbqa7peapykr8v') 'AppX'
    Assert-NcFalse (Test-NcUnsupportedProgId -ProgId 'BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU') 'BraveHTML'
}

# -------------------------------------------------------------- progid map --
Test-NcCase 'pg1 BraveHTML hash progid maps to brave' {
    Assert-NcEqual 'brave' (Get-NcProgIdFamilyHint -ProgId 'BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU') 'brave'
}
Test-NcCase 'pg2 MSEdgeHTM progid maps to edge' {
    Assert-NcEqual 'edge' (Get-NcProgIdFamilyHint -ProgId 'MSEdgeHTM') 'edge'
    Assert-NcEqual 'edge' (Get-NcProgIdFamilyHint -ProgId 'MSEdgeDHTML') 'edge'
}
Test-NcCase 'pg3 FirefoxURL hash progid maps to firefox' {
    Assert-NcEqual 'firefox' (Get-NcProgIdFamilyHint -ProgId 'FirefoxURL-308046B0AF4A39CB') 'firefox'
}
Test-NcCase 'pg4 chrome/opera/vivaldi/yandex/chromium/thorium progids' {
    Assert-NcEqual 'chrome' (Get-NcProgIdFamilyHint -ProgId 'ChromeHTML') 'chrome'
    Assert-NcEqual 'opera' (Get-NcProgIdFamilyHint -ProgId 'OperaStable') 'opera'
    Assert-NcEqual 'vivaldi' (Get-NcProgIdFamilyHint -ProgId 'VivaldiHTML.abc') 'vivaldi'
    Assert-NcEqual 'yandex' (Get-NcProgIdFamilyHint -ProgId 'YandexBrowser.html.abc') 'yandex'
    Assert-NcEqual 'chromium' (Get-NcProgIdFamilyHint -ProgId 'ChromiumHTML.abc') 'chromium'
    Assert-NcEqual 'thorium' (Get-NcProgIdFamilyHint -ProgId 'ThoriumHTML.abc') 'thorium'
}
Test-NcCase 'pg5 unknown progid maps to empty hint' {
    Assert-NcEqual '' (Get-NcProgIdFamilyHint -ProgId 'SomeRandomHandler.1') 'unknown'
    Assert-NcEqual '' (Get-NcProgIdFamilyHint -ProgId '') 'empty'
}

# --------------------------------------------------------------- pathregex --
Test-NcCase 'rx1 brave pathRegex matches exe and sibling files' {
    $regex = Get-NcBrowserPathRegex -ExePath $bravePath
    Assert-NcEqual ('(?i)^' + [regex]::Escape('D:\Brave\BraveSoftware\Brave-Browser\Application') + '\\.*$') $regex 'exact shape'
    Assert-NcTrue ([regex]::IsMatch($bravePath, $regex)) 'matches the exe'
    Assert-NcTrue ([regex]::IsMatch('D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe', $regex)) 'matches again'
    Assert-NcFalse ([regex]::IsMatch('D:\Other\brave.exe', $regex)) 'must not match another dir'
    Assert-NcFalse ([regex]::IsMatch('D:\Brave\BraveSoftware\Brave-Browser\ApplicationX\brave.exe', $regex)) 'must not match a prefix dir'
}
Test-NcCase 'rx2 regex is case-insensitive' {
    $regex = Get-NcBrowserPathRegex -ExePath $bravePath
    Assert-NcTrue ([regex]::IsMatch('d:\brave\bravesoftware\brave-browser\application\brave.exe', $regex)) 'case-insensitive'
}
Test-NcCase 'rx3 versioned chrome exe folds the version directory' {
    $versioned = 'C:\Program Files\Google\Chrome\Application\120.0.6099.130\chrome.exe'
    $regex = Get-NcBrowserPathRegex -ExePath $versioned
    Assert-NcEqual ('(?i)^' + [regex]::Escape('C:\Program Files\Google\Chrome\Application') + '\\.*$') $regex 'folded regex'
    Assert-NcTrue ([regex]::IsMatch('C:\Program Files\Google\Chrome\Application\chrome.exe', $regex)) 'unversioned stub'
    Assert-NcTrue ([regex]::IsMatch('C:\Program Files\Google\Chrome\Application\121.0.1.2\chrome.exe', $regex)) 'next version'
}
Test-NcCase 'rx4 versioned edge exe folds the version directory' {
    $versioned = 'C:\Program Files (x86)\Microsoft\Edge\Application\120.0.2210.91\msedge.exe'
    $regex = Get-NcBrowserPathRegex -ExePath $versioned
    Assert-NcTrue ([regex]::IsMatch('C:\Program Files (x86)\Microsoft\Edge\Application\120.0.2210.91\msedge.exe', $regex)) 'matches itself'
    Assert-NcTrue ([regex]::IsMatch('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe', $regex)) 'matches the stub'
}
Test-NcCase 'rx5 regex escapes special characters in the directory' {
    $exe = 'C:\Apps\Browser (x86)\browser.exe'
    $regex = Get-NcBrowserPathRegex -ExePath $exe
    Assert-NcTrue ([regex]::IsMatch($exe, $regex)) 'matches itself'
    Assert-NcFalse ([regex]::IsMatch('C:\Apps\Browser x86\browser.exe', $regex)) 'parentheses must be literal'
}

# ------------------------------------------------------------ record shape --
Test-NcCase 'rc1 browser record carries contract fields' {
    $record = New-NcBrowserRecord -Exe $bravePath -Source 'manual'
    Assert-NcEqual 'Brave' $record.name 'name'
    Assert-NcEqual 'brave' $record.family 'family'
    Assert-NcEqual $bravePath $record.exe 'exe'
    Assert-NcEqual 'brave.exe' (@($record.processNames) -join ',') 'processNames'
    Assert-NcEqual 'manual' $record.source 'source'
    Assert-NcTrue ($record.pathRegex.StartsWith('(?i)^')) 'pathRegex prefix'
}
Test-NcCase 'rc2 processNames equals the primary image name for every family' {
    foreach ($pair in @(
            @('chrome', $chromePath),
            @('edge', $edgePath),
            @('brave', $bravePath),
            @('firefox', $firefoxPath),
            @('opera', $operaLocal),
            @('vivaldi', $vivaldiLocal),
            @('yandex', $yandexLocal),
            @('chromium', $chromiumLoc),
            @('thorium', $thoriumLoc))) {
        $record = New-NcBrowserRecord -Exe $pair[1]
        Assert-NcEqual ([IO.Path]::GetFileName($pair[1])) (@($record.processNames) -join ',') ('processNames for ' + $pair[0])
    }
}
Test-NcCase 'rc3 other family falls back to the basename' {
    $name = Get-NcBrowserDisplayName -Family 'other' -ExePath 'C:\Tools\MyBrowser\mybrowser.exe'
    Assert-NcEqual 'mybrowser' $name 'basename fallback'
}

# ------------------------------------------------------- installed browser --
Test-NcCase 'ib1 every enumerated browser points at a real file' {
    foreach ($entry in @(Get-NcInstalledBrowsers)) {
        $exists = Test-Path -LiteralPath $entry.exe -PathType Leaf
        Assert-NcTrue $exists ('enumerated exe missing: ' + $entry.exe)
    }
}
Test-NcCase 'ib2 internet explorer is never a NetCord candidate' {
    foreach ($entry in @(Get-NcInstalledBrowsers)) {
        Assert-NcTrue (([IO.Path]::GetFileName($entry.exe) -ine 'iexplore.exe')) 'iexplore leaked into candidates'
    }
}
Test-NcCase 'ib3 candidate list is de-duplicated' {
    $seen = @{}
    foreach ($entry in @(Get-NcInstalledBrowsers)) {
        $key = $entry.exe.ToLowerInvariant()
        Assert-NcFalse ($seen.ContainsKey($key)) ('duplicate candidate: ' + $entry.exe)
        $seen[$key] = $true
    }
}

# ------------------------------------------------------------ live machine --
Test-NcCase 'lm1 default browser resolves on this machine' {
    $detected = Get-NcDefaultBrowser
    Assert-NcTrue ([bool]$detected.ok) ('detection failed: ' + [string]$detected.reason + ' ' + [string]$detected.detail)
    Assert-NcTrue ((Test-Path -LiteralPath $detected.exe -PathType Leaf)) 'detected exe must exist'
    Assert-NcTrue ($detected.pathRegex.Length -gt 0) 'pathRegex must be set'
    Assert-NcTrue (@($detected.processNames).Count -ge 1) 'processNames must not be empty'
    $progId = Get-NcUserChoiceProgId
    if ($progId -match '^BraveHTML\.') {
        Assert-NcEqual 'brave' $detected.family 'this machine is Brave'
        Assert-NcEqual 'Brave' $detected.name 'this machine is Brave'
        Assert-NcEqual $progId $detected.progId 'progId round trip'
        Assert-NcEqual 'url-association' $detected.source 'source'
    }
}
Test-NcCase 'lm2 detected pathRegex matches the detected exe' {
    $detected = Get-NcDefaultBrowser
    if ($detected.ok) {
        Assert-NcTrue ([regex]::IsMatch([string]$detected.exe, [string]$detected.pathRegex)) 'regex must match its own exe'
    }
}
Test-NcCase 'lm3 manual exe bypass reports source=manual' {
    $detected = Get-NcDefaultBrowser
    if (-not $detected.ok) { throw 'no detected browser to pin' }
    $pinned = Get-NcDefaultBrowser -Exe $detected.exe
    Assert-NcEqual 'manual' $pinned.source 'manual source'
    Assert-NcEqual $detected.exe $pinned.exe 'pinned exe'
}
Test-NcCase 'lm4 missing manual exe fails with missing-exe' {
    $missing = Join-Path $env:TEMP 'netcord-no-such-browser.exe'
    $detected = Get-NcDefaultBrowser -Exe $missing
    Assert-NcFalse ([bool]$detected.ok) 'must fail'
    Assert-NcEqual 'missing-exe' $detected.reason 'reason'
}
Test-NcCase 'lm5 failure objects stay JSON-serialisable' {
    $detected = Get-NcDefaultBrowser -Exe (Join-Path $env:TEMP 'netcord-no-such-browser.exe')
    $json = ConvertTo-Json -InputObject $detected -Depth 6 -Compress
    $back = $json | ConvertFrom-Json
    Assert-NcFalse ([bool]$back.ok) 'round trip ok=false'
    Assert-NcEqual 'missing-exe' $back.reason 'round trip reason'
}
