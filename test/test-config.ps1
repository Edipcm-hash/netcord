# ============================================================================
#  Tunnel config tests (contract section 6).
#  Builds configs in %TEMP% and validates them with sing-box check when a
#  validator is available on the machine (read-only use of the binary).
# ============================================================================
. (Join-Path $PSScriptRoot 'lib\assert.ps1')
Initialize-NcTestEngine

$bravePath = 'D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe'
$browser = New-NcTestBrowser -Exe $bravePath -Family 'brave' -Name 'Brave'
$tempDir = Join-Path $env:TEMP ('netcord-cfgtest-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

function Get-NcRuleByIndex {
    param($Config, [int]$Index)
    return @($Config.route.rules)[$Index]
}

function Find-NcSingBoxValidator {
    $candidates = @(
        (Join-Path (Join-Path (Get-NcTestEngineDir) '..') 'bin\sing-box.exe'),
        'C:\ProgramData\NetCord\sing-box.exe',
        'C:\ProgramData\DiscordTunnel\sing-box.exe'
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate) -and (Test-NcSingBoxBinary $candidate)) { return $candidate }
    }
    return ''
}

try {
    $dpiConfig = New-NcDpiConfig -Browser $browser -FragPort 1081 -LogPath (Join-Path $tempDir 'tunnel.log')
    $warpConfig = New-NcWarpConfig -Account (New-NcPlaceholderAccount) `
        -Endpoint ([pscustomobject]@{ Address = '162.159.192.1'; Port = 2408 }) `
        -Browser $browser -LogPath (Join-Path $tempDir 'tunnel.log')

    # ------------------------------------------------------------ TUN part --
    Test-NcCase 'tun inbound is NetCord with the contract address/mtu' {
        $tun = @($dpiConfig.inbounds)[0]
        Assert-NcEqual 'tun' $tun.type 'type'
        Assert-NcEqual 'tun-in' $tun.tag 'tag'
        Assert-NcEqual 'NetCord' $tun.interface_name 'interface_name'
        Assert-NcEqual '172.19.0.1/30' (@($tun.address) -join ',') 'address'
        Assert-NcEqual 1400 $tun.mtu 'mtu'
        Assert-NcEqual $true $tun.auto_route 'auto_route'
        Assert-NcEqual $false $tun.strict_route 'strict_route'
        Assert-NcEqual 'mixed' $tun.stack 'stack'
    }
    Test-NcCase 'warp config uses the same TUN inbound' {
        $tun = @($warpConfig.inbounds)[0]
        Assert-NcEqual 'NetCord' $tun.interface_name 'interface_name'
        Assert-NcEqual '172.19.0.1/30' (@($tun.address) -join ',') 'address'
        Assert-NcEqual 1400 $tun.mtu 'mtu'
    }

    # ---------------------------------------------------------------- dns ---
    Test-NcCase 'dpi dns is DoH through the frag detour' {
        $dns = $dpiConfig.dns
        $server = @($dns.servers)[0]
        Assert-NcEqual 'https' $server.type 'type'
        Assert-NcEqual 'doh' $server.tag 'tag'
        Assert-NcEqual '1.1.1.1' $server.server 'server'
        Assert-NcEqual '/dns-query' $server.path 'path'
        Assert-NcEqual 'frag' $server.detour 'detour'
        Assert-NcEqual 'doh' $dns.final 'final'
        Assert-NcEqual 'prefer_ipv4' $dns.strategy 'strategy'
        Assert-NcEqual 'doh' $dpiConfig.route.default_domain_resolver 'default_domain_resolver'
    }
    Test-NcCase 'warp dns is DoH without a detour' {
        $server = @($warpConfig.dns.servers)[0]
        Assert-NcEqual 'https' $server.type 'type'
        Assert-NcEqual '1.1.1.1' $server.server 'server'
        $hasDetour = $false
        foreach ($key in $server.Keys) { if ($key -eq 'detour') { $hasDetour = $true } }
        Assert-NcFalse $hasDetour 'warp dns must not use detour'
        Assert-NcEqual 'doh' $warpConfig.route.default_domain_resolver 'default_domain_resolver'
    }

    # -------------------------------------------------------------- rules ---
    Test-NcCase 'dpi rule 1 is sniff, rule 2 is dns hijack' {
        $rules = @($dpiConfig.route.rules)
        Assert-NcEqual 'sniff' (Get-NcRuleByIndex $dpiConfig 0).action 'rule 1'
        $hijack = Get-NcRuleByIndex $dpiConfig 1
        Assert-NcEqual 'hijack-dns' $hijack.action 'rule 2 action'
        Assert-NcEqual 'dns' $hijack.protocol 'rule 2 protocol'
    }
    Test-NcCase 'dpi routes browser tcp by process_name to frag' {
        $rule = Get-NcRuleByIndex $dpiConfig 2
        Assert-NcEqual 'tcp' $rule.network 'network'
        Assert-NcEqual 'frag' $rule.outbound 'outbound'
        $names = @($rule.process_name)
        Assert-NcTrue ($names -contains 'brave.exe') 'process_name must include the browser'
        Assert-NcTrue ($names -contains 'NetCord.exe') 'process_name must include NetCord.exe'
    }
    Test-NcCase 'dpi routes browser tcp by process_path_regex to frag' {
        $rule = Get-NcRuleByIndex $dpiConfig 3
        Assert-NcEqual 'tcp' $rule.network 'network'
        Assert-NcEqual 'frag' $rule.outbound 'outbound'
        $regexes = @($rule.process_path_regex)
        Assert-NcEqual 1 $regexes.Count 'one regex'
        Assert-NcTrue ([regex]::IsMatch($bravePath, $regexes[0])) 'regex must match the browser exe'
    }
    Test-NcCase 'dpi rejects quic udp/443 for the browser scope only' {
        $rule = Get-NcRuleByIndex $dpiConfig 4
        Assert-NcEqual 'udp' $rule.network 'network'
        Assert-NcEqual 443 $rule.port 'port'
        Assert-NcEqual 'reject' $rule.action 'action'
        $names = @($rule.process_name)
        Assert-NcTrue ($names -contains 'brave.exe') 'browser in scope'
        Assert-NcTrue ($names -contains 'NetCord.exe') 'NetCord in scope'
    }
    Test-NcCase 'both configs finish with final=direct' {
        Assert-NcEqual 'direct' $dpiConfig.route.final 'dpi final'
        Assert-NcEqual 'direct' $warpConfig.route.final 'warp final'
    }
    Test-NcCase 'dpi outbounds expose direct plus the local frag proxy' {
        $tags = @()
        foreach ($outbound in @($dpiConfig.outbounds)) { $tags += [string]$outbound.tag }
        Assert-NcEqual 'direct,frag' ($tags -join ',') 'outbound tags'
        $frag = @($dpiConfig.outbounds)[1]
        Assert-NcEqual 'http' $frag.type 'frag type'
        Assert-NcEqual '127.0.0.1' $frag.server 'frag server'
        Assert-NcEqual 1081 $frag.server_port 'frag port'
    }
    Test-NcCase 'warp rules send browser traffic to the wireguard endpoint' {
        $rules = @($warpConfig.route.rules)
        Assert-NcEqual 'sniff' $rules[0].action 'rule 1'
        Assert-NcEqual 'hijack-dns' $rules[1].action 'rule 2'
        Assert-NcEqual 'warp' $rules[2].outbound 'rule 3 outbound'
        Assert-NcTrue ((@($rules[2].process_name)) -contains 'brave.exe') 'rule 3 scope'
        Assert-NcEqual 'warp' $rules[3].outbound 'rule 4 outbound'
        $endpoint = @($warpConfig.endpoints)[0]
        Assert-NcEqual 'wireguard' $endpoint.type 'endpoint type'
        Assert-NcEqual 'warp' $endpoint.tag 'endpoint tag'
        $peer = @($endpoint.peers)[0]
        Assert-NcEqual '162.159.192.1' $peer.address 'peer address'
        Assert-NcEqual 2408 $peer.port 'peer port'
        Assert-NcEqual 25 $peer.persistent_keepalive_interval 'keepalive'
    }
    Test-NcCase 'scope helper dedupes and always adds NetCord.exe' {
        $scope = Get-NcTrafficScope -Browser $browser
        $names = @($scope.processNames)
        Assert-NcEqual 2 $names.Count 'two process names'
        Assert-NcEqual 'brave.exe' $names[0] 'browser first'
        Assert-NcEqual 'NetCord.exe' $names[1] 'NetCord second'
        $again = Get-NcTrafficScope -Browser ([ordered]@{ processNames = @('brave.exe', 'NetCord.exe'); pathRegex = '' })
        Assert-NcEqual 2 (@($again.processNames).Count) 'no duplicates'
        Assert-NcEqual 0 (@($again.pathRegex).Count) 'no regex when empty'
    }

    # ------------------------------------------------------------- summary --
    Test-NcCase 'dry-run summary mentions tun, dns, rules and mode' {
        $lines = @(Format-NcConfigSummary -Config $dpiConfig -Mode 'dpi')
        $text = $lines -join "`n"
        Assert-NcContains $text 'tun:' 'tun line'
        Assert-NcContains $text 'dns:' 'dns line'
        Assert-NcContains $text 'rule 1:' 'rule line'
        Assert-NcContains $text 'final:    direct' 'final line'
        Assert-NcContains $text 'mode:     dpi' 'mode line'
    }
    Test-NcCase 'rule summary is one compact line' {
        $summary = Get-NcConfigRuleSummary -Config $dpiConfig
        Assert-NcContains $summary 'sniff' 'sniff'
        Assert-NcContains $summary 'hijack-dns' 'hijack'
        Assert-NcContains $summary 'NetCord.exe' 'scope'
        Assert-NcContains $summary 'final=direct' 'final'
        Assert-NcFalse ($summary -match "`n") 'must be a single line'
    }

    # ---------------------------------------------------------------- json --
    Test-NcCase 'config JSON round-trips and has no BOM' {
        $path = Join-Path $tempDir 'config.json'
        Write-NcJsonFile $path $dpiConfig
        $bytes = [IO.File]::ReadAllBytes($path)
        Assert-NcTrue ($bytes.Length -gt 100) 'file written'
        Assert-NcFalse ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) 'no UTF-8 BOM'
        $back = Read-NcJsonFile $path
        Assert-NcTrue ($null -ne $back) 'readable'
        Assert-NcEqual 'NetCord' (@($back.inbounds)[0].interface_name) 'tun name after round trip'
        Assert-NcEqual 'frag' (@($back.dns.servers)[0].detour) 'dns detour after round trip'
        Assert-NcEqual 'direct' $back.route.final 'final after round trip'
    }

    # ------------------------------------------------------------ sing-box --
    $validator = Find-NcSingBoxValidator
    if ($validator) {
        Test-NcCase 'dpi config passes sing-box check' {
            $path = Join-Path $tempDir 'dpi-check.json'
            Write-NcJsonFile $path $dpiConfig
            $check = Test-NcConfigFile -SingBoxPath $validator -ConfigPath $path
            Assert-NcTrue ([bool]$check.Ok) ('sing-box check failed: ' + $check.Detail)
        }
        Test-NcCase 'warp config passes sing-box check' {
            $path = Join-Path $tempDir 'warp-check.json'
            Write-NcJsonFile $path $warpConfig
            $check = Test-NcConfigFile -SingBoxPath $validator -ConfigPath $path
            Assert-NcTrue ([bool]$check.Ok) ('sing-box check failed: ' + $check.Detail)
        }
    } else {
        Add-NcTestSkip 'sing-box check' 'no sing-box binary on this machine'
    }
} finally {
    if (Test-Path $tempDir) { Remove-Item $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
}
