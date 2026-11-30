<#
.SYNOPSIS
    Builds the NetCord desktop GUI: one self-contained NetCord.exe.

.DESCRIPTION
    The GUI is WPF on .NET Framework 4.8, which ships with Windows 10/11, so the
    build only needs the C# compiler that is already in %WINDIR%. No .NET SDK, no
    NuGet, no MSBuild: XAML is embedded as a resource and parsed at run time, and
    the logo is embedded both as the exe icon and as PNG resources.

    The PowerShell engine (netcord\engine\*) travels inside the exe as
    NetCord.Engine.engine.<file>, so a lone NetCord.exe still installs, repairs and
    reports status. It is unpacked to %LOCALAPPDATA%\NetCord\engine\<version>\ on
    first use (see gui\src\Engine.cs); a real netcord\ folder next to the exe wins.

    Works from any working directory (everything is resolved from $PSScriptRoot).

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File netcord\build.ps1
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File netcord\build.ps1 -Clean -Smoke
#>
[CmdletBinding()]
param(
    [switch]$Smoke,
    [switch]$Clean,
    [string]$Certificate = '',
    [string]$PfxPassword = '',
    [string]$TimestampUrl = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'

$root   = $PSScriptRoot          # netcord\  (build.ps1 sits at the product root, not inside gui\)
$gui    = Join-Path $root 'gui'
$src    = Join-Path $gui 'src'
$assets = Join-Path $gui 'assets'
$engine = Join-Path $root 'engine'
$dist   = Join-Path $root 'dist'
$exe    = Join-Path $dist 'NetCord.exe'

if ($Clean -and (Test-Path -LiteralPath $dist)) {
    Remove-Item -LiteralPath $dist -Recurse -Force -ErrorAction SilentlyContinue
}

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) {
    throw "C# derleyicisi bulunamadi: $csc . Windows 10/11 uzerinde .NET Framework 4.x ile birlikte gelir."
}

function Get-AssemblyPath {
    param([string]$Name)
    $roots = @(
        (Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_64'),
        (Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL'),
        (Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_32')
    )
    foreach ($rootDir in $roots) {
        $candidate = Join-Path $rootDir $Name
        if (-not (Test-Path -LiteralPath $candidate)) { continue }
        $dll = Get-ChildItem -LiteralPath $candidate -Recurse -Filter "$Name.dll" -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($dll) { return $dll.FullName }
    }
    $framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
    $local = Join-Path $framework "$Name.dll"
    if (Test-Path -LiteralPath $local) { return $local }
    throw "Assembly bulunamadi: $Name"
}

$frameworkDir = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$references = @(
    (Join-Path $frameworkDir 'System.dll'),
    (Join-Path $frameworkDir 'System.Core.dll'),
    (Join-Path $frameworkDir 'System.Drawing.dll'),
    (Join-Path $frameworkDir 'System.Windows.Forms.dll'),
    (Get-AssemblyPath 'PresentationFramework'),
    (Get-AssemblyPath 'PresentationCore'),
    (Get-AssemblyPath 'WindowsBase'),
    (Get-AssemblyPath 'System.Xaml'),
    (Get-AssemblyPath 'System.Web.Extensions'),
    (Get-AssemblyPath 'System.Net.Http')
) | ForEach-Object { "/r:$_" }

$resources = @(
    "/resource:$(Join-Path $assets 'netcord-256.png'),NetCord.Assets.netcord-256.png",
    "/resource:$(Join-Path $assets 'netcord-64.png'),NetCord.Assets.netcord-64.png",
    "/resource:$(Join-Path $assets 'netcord-32.png'),NetCord.Assets.netcord-32.png",
    "/resource:$(Join-Path $src 'Theme.xaml'),NetCord.Theme.xaml",
    "/resource:$(Join-Path $src 'MainWindow.xaml'),NetCord.MainWindow.xaml",
    "/resource:$(Join-Path $src 'SettingsWindow.xaml'),NetCord.SettingsWindow.xaml"
)

# --- embedded engine ---------------------------------------------------------
# Exactly the files the GUI expects (see gui\src\Engine.cs -> Engine.Files).
# Resource name = NetCord.Engine.<relative path with . separators>.
$engineEmbed = @(
    'engine\netcord-core.ps1',
    'engine\detect.ps1',
    'engine\install.ps1',
    'engine\disconnect.ps1',
    'engine\status.ps1',
    'engine\repair.ps1',
    'engine\uninstall.ps1',
    'engine\heal.ps1',
    'engine\warpfrag\WarpFrag.cs'
)
foreach ($relative in $engineEmbed) {
    $full = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $full)) { throw "Gomulu motor dosyasi yok: $full" }
    $name = 'NetCord.Engine.' + ($relative -replace '\\', '.')
    $resources += "/resource:$full,$name"
}

$sources = Get-ChildItem -LiteralPath $src -Filter '*.cs' | Sort-Object Name | ForEach-Object { $_.FullName }
if ($sources.Count -eq 0) { throw "Kaynak dosya yok: $src" }

New-Item -ItemType Directory -Path $dist -Force | Out-Null

Write-Host "Derleniyor: $($sources.Count) dosya -> $exe"
& $csc /nologo /noconfig /target:winexe /platform:anycpu /optimize+ /warn:2 /codepage:65001 `
    "/out:$exe" `
    "/win32icon:$(Join-Path $assets 'netcord.ico')" `
    "/win32manifest:$(Join-Path $gui 'app.manifest')" `
    @references @resources @sources

if ($LASTEXITCODE -ne 0) { throw "Derleme basarisiz (csc kodu $LASTEXITCODE)" }
if (-not (Test-Path -LiteralPath $exe)) { throw "Derleme cikti uretmedi: $exe" }

$size = [math]::Round((Get-Item -LiteralPath $exe).Length / 1KB)
Write-Host "Hazir: $exe ($size KB)"

Copy-Item -LiteralPath (Join-Path $assets 'netcord.ico') -Destination (Join-Path $dist 'netcord.ico') -Force
Copy-Item -LiteralPath (Join-Path $assets 'netcord-256.png') -Destination (Join-Path $dist 'netcord.png') -Force

# --- optional Authenticode signing -------------------------------------------
# Smart App Control (and SmartScreen) block unsigned binaries with no
# reputation, and SAC has no per-app allowlist, so shipping to many machines
# means signing. A CA-issued OV/EV certificate is required (self-signed is not
# trusted); SAC does not accept ECC certificates, use RSA.
if ($Certificate) {
    $signTool = Get-Command 'signtool.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $signTool) {
        $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
        if (Test-Path -LiteralPath $kits) {
            $signTool = Get-ChildItem -LiteralPath $kits -Recurse -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -match '\\x64\\' } |
                Sort-Object FullName -Descending |
                Select-Object -First 1
        }
    }
    if (-not $signTool) {
        throw "signtool.exe bulunamadi. Visual Studio / Windows SDK kurun ya da 'signtool' PATH'e ekleyin."
    }

    $signArgs = @('sign', '/fd', 'SHA256', '/td', 'SHA256', '/tr', $TimestampUrl)
    if ($Certificate -like '*.pfx') {
        $signArgs += @('/f', $Certificate)
        if ($PfxPassword) { $signArgs += @('/p', $PfxPassword) }
    } else {
        $signArgs += @('/sha1', $Certificate)
    }
    $signArgs += $exe

    & $signTool.FullName @signArgs
    if ($LASTEXITCODE -ne 0) { throw "Imzalama basarisiz (signtool kodu $LASTEXITCODE)" }

    $sig = Get-AuthenticodeSignature -LiteralPath $exe
    Write-Host "Imzalandi: $($sig.SignerCertificate.Subject) [$($sig.Status)]"
}

if ($Smoke) {
    Write-Host ''
    # a GUI exe is not waited for by "&"; Start-Process -Wait gives us the exit code
    $smokeRun = Start-Process -FilePath $exe -ArgumentList '--smoke' -NoNewWindow -Wait -PassThru
    Write-Host "duman testi cikis kodu: $($smokeRun.ExitCode)"
    if ($smokeRun.ExitCode -ne 0) { exit $smokeRun.ExitCode }
}
