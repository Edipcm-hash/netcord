**[Türkçe](README.tr.md)** | English

> **NestOfNET is the merged successor of WarpCord and NetCord.** One app, one engine and one
> scope for Discord, the default browser and your own apps — with a new aurora UI and a native
> C# NestCore supervisor. See **[NestOfNET](https://github.com/Edipcm-hash/NestOfNET)**. This
> NetCord documentation is kept as the legacy reference.

# NetCord — with Cable Engine

**A tunnel for one browser.** One click, and only the computer's **default browser** gets past
network blocks; everything else keeps going direct.

The sibling of WarpCord, but a separate app: WarpCord tunnels Discord, NetCord tunnels **the
browser**. No VPS, no account, no VPN for the whole machine. Windows 10/11 (64-bit), admin
rights and internet are enough. **No Python, no .NET SDK.**

![NetCord window](docs/ui-preview.png)

## What it does

- **Finds the default browser itself** — from the Windows `http`/`https` URL association
  (ProgId → command → exe), with an installed-browser scan as the fallback.
- **Tunnels only that browser** — `brave.exe`, `chrome.exe`, `msedge.exe`, `firefox.exe` and
  their child processes. Other browsers, Discord, games and updaters keep going direct even
  while they are open.
- **Works for every site** — there is no Discord-only domain list; every address the browser
  visits is in scope.
- **Never leaks DNS** — resolution happens inside sing-box over DoH (1.1.1.1); the ISP's
  poisoned answer never reaches the browser. System DNS settings are **never touched**, so
  there is nothing to back up or restore.
- **One button** — *Install and connect* when absent, *Connect* when stopped, *Disconnect* when
  on.

## Quick start

1. Open `dist\NetCord.exe` (or `NetCord.bat`).
2. Press **Install and connect** and accept the UAC prompt. A free WARP device is registered,
   endpoints are probed and the TUN comes up.
3. Refresh your browser tabs: **Ctrl+F5**. (The tunnel applies to new connections.)
4. Press **Disconnect** to stop. The install stays in place; one click brings it back.

| What | File |
|---|---|
| Window + one click | `dist\NetCord.exe` |
| Classic one-click (console) | `NetCord.bat` |
| Status | `durum.bat` |
| Browser detection | `tespit.bat` |
| Uninstall | `kaldir.bat` |

The launcher names are Turkish on purpose: `durum` = status, `tespit` = detection, `kaldir` =
uninstall.

## Browser detection

The order is:

1. `HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice`
   (then `http`) → `ProgId`.
2. `ProgId` → `shell\open\command` (HKCU, then HKLM) → the first `.exe` on the command line.
3. If that exe is missing: `App Paths` and the known install paths; then the "exactly one
   installed browser" guess.
4. Shell handlers such as `rundll32`/`dllhost`/AppX are **not supported** and are reported
   clearly.

Supported families: **Chrome, Edge, Brave, Firefox, Opera, Vivaldi, Yandex, Chromium,
Thorium** (plus a generic scope for unknown exes). The scope is built from the exe name **and**
a regex for the exe folder, so processes running from Chrome/Edge version subfolders are
caught too.

To pin a specific browser:

```bat
dist\NetCord.exe --exec connect   :: detects the default itself
engine\install.ps1 -Mode auto -Browser "C:\Program Files\Mozilla Firefox\firefox.exe"
engine\detect.ps1 -Exe "C:\...\brave.exe" -Json
```

The window passes the detected exe path to the engine when connecting, so the browser shown in
the UI is the browser that gets tunneled.

## Two engines

Sites like Discord are blocked in Türkiye with DNS poisoning plus SNI filtering, and on some
lines WARP itself is blocked. NetCord knows both and **picks the one that works**:

| Mode | When | IP hidden | Scope |
|---|---|---|---|
| `warp` | when the Cloudflare WARP path carries TLS | Yes | browser TCP + UDP |
| `dpi` | when WARP is blocked (Superonline etc.) | No | browser TCP; the TLS ClientHello is fragmented |
| `auto` (default) | always | depends | measures whether endpoints actually carry TLS, falls back to DPI |

DPI mode splits the TLS handshake across multiple TLS records (RFC 8446 allows it), so DPI
cannot see "discord.com" in a single record. No driver required. **DPI mode does not hide your
IP**; it only defeats SNI-based filtering. QUIC (UDP/443) cannot traverse the proxy and is
rejected, so browsers fall back to TCP automatically.

## How it works

```
Brave.exe + child processes ─┐
NetCord.exe                 ─┴→ TUN (NetCord) → sing-box ─┬→ warp  (WireGuard, Cloudflare)
                                                            └→ frag  (127.0.0.1:1081, TLS fragmentation)
everything else ─────────────→ direct (normal route)
```

- sing-box opens a TUN device; routing is done by **process name + process path**, not by a
  domain list, so every site the browser visits is covered.
- DNS queries are captured inside the TUN (`hijack-dns`) and resolved over DoH.
- `warp` exits through a free Cloudflare WARP device; `dpi` exits through the local fragmenting
  proxy.
- `NetCord.exe` itself is in scope: the window's own latency/IP probes see the tunnel.

## Living with WarpCord

NetCord is a separate app: its own data in `C:\ProgramData\NetCord`, its own tasks
(`NetCordTunnel`, `NetCordFrag`, `NetCordHeal`). It does not touch WarpCord's data, tasks or
firewall rules.

Two auto-route TUNs cannot run at the same time. So **while NetCord connects, WarpCord's tunnel
tasks are temporarily disabled** (not deleted); disconnecting re-enables them and WarpCord's own
guardian brings its tunnel back. Only one is active at a time — a deliberate choice.

## Interface

![Connected](docs/ui-browser.png)

- **Browser card:** the real icon of the default browser, its name, exe path and *Detect again*.
- **Live status:** mode, endpoint, TUN, tunnel traffic (RX/TX), DNS, public IP, latency, last
  repair, WarpCord state.
- **Logs:** Action / Tunnel / Repair tabs; copy, clear, auto-scroll.
- **Tray:** status colour, notification when the tunnel drops, minimise to tray.
- **Settings** (gear or **Ctrl+,**): language (Türkçe/English), mode (Auto/WARP/DPI), tray and
  notifications, automatic repair, install on this machine, remove tunnel.
- **F5** refreshes the status.

![Settings](docs/ui-settings.png)

## Command line

```bat
dist\NetCord.exe                          :: the window
dist\NetCord.exe --exec connect           :: headless connect (detects the browser itself)
dist\NetCord.exe --exec status            :: headless status
dist\NetCord.exe --exec disconnect|repair|uninstall
dist\NetCord.exe --smoke                  :: GUI smoke test
dist\NetCord.exe --selftest               :: pure-logic tests
dist\NetCord.exe --render ui.png --demo   :: screenshot

NetCord.bat                               :: automatic: detect, pick a working mode
engine\install.ps1 -Mode auto|warp|dpi    :: force a mode
engine\install.ps1 -Mode auto -Browser "C:\...\firefox.exe"
engine\install.ps1 -Mode auto -Endpoint 162.159.192.1:2408
engine\install.ps1 -Mode auto -Force      :: register a new free WARP device
engine\install.ps1 -DryRun -Mode dpi      :: build + validate the config without system changes
engine\status.ps1 -Json [-Fast]           :: machine-readable status
engine\detect.ps1 -Json [-List]           :: browser detection
```

Exit codes: `install` 0 ok · 2 usage · 3 admin · 4 no browser · 5 download/build · 6 config ·
7 runtime.

## Files

| File | Purpose |
|---|---|
| `dist\NetCord.exe` | The window — one file, engine inside |
| `NetCord.bat` / `durum.bat` / `tespit.bat` / `kaldir.bat` | Classic console routes |
| `engine\netcord-core.ps1` | Shared engine: detection, X25519 WARP registration, endpoint selection, config, tasks, repair |
| `engine\install.ps1` | Connect/install; `-DryRun` validates without touching the system |
| `engine\status.ps1` | JSON and human-readable status |
| `engine\detect.ps1` | Browser detection |
| `engine\disconnect.ps1`, `repair.ps1`, `uninstall.ps1`, `heal.ps1` | Disconnect / repair / uninstall / guardian |
| `engine\warpfrag\WarpFrag.cs` | DPI engine: local proxy that fragments TLS records |
| `gui\` | WPF source (`src\*.cs`, `src\*.xaml`, `assets\`) |
| `build.ps1` | Builds `dist\NetCord.exe` |
| `test\run-all.ps1` | Engine tests (Windows PowerShell 5.1) |
| `docs\` | Screenshots and `ARCHITECTURE.md` (engine/GUI contract) |

The first install downloads sing-box (~33 MB) and `wintun.dll`. To skip the download, place
`bin\sing-box.exe` and `bin\wintun.dll`; the engine looks there first.

What the install touches: `C:\ProgramData\NetCord` (binaries, config, logs), scheduled tasks
(`NetCordTunnel`, optionally `NetCordFrag` and `NetCordHeal`) and firewall permissions.
**System DNS is not changed.**

## Build and test

```bat
powershell -ExecutionPolicy Bypass -File build.ps1 -Smoke
powershell -ExecutionPolicy Bypass -File test\run-all.ps1
dist\NetCord.exe --selftest
```

The C# compiler that ships with Windows is enough. Without code signing, Smart App Control may
block the unsigned exe (same as WarpCord).

## Troubleshooting

| Symptom | First place to look |
|---|---|
| "Default browser could not be detected" | Pick a browser in Windows **Settings → Apps → Default apps**, then check with `tespit.bat` |
| Connected but a site will not open | Refresh the tabs (Ctrl+F5). In DPI mode some sites want QUIC; the browser falls back to TCP, which can take a few seconds |
| WARP is selected but slow | Change the endpoint: Settings → WARP mode, `-Endpoint` with another address; or switch the mode to DPI |
| IP did not change | DPI mode does not hide your IP; WARP mode does |
| "PROBLEM" | **Repair**; then Logs → Tunnel/Repair and `durum.bat` |
| Install failed | `C:\ProgramData\NetCord\install.log` and `tunnel.log` |
| WarpCord stopped working | While NetCord is connected its tasks are paused; disconnect NetCord and WarpCord recovers itself |
| Antivirus/SAC warning | TUN driver plus unsigned `sing-box.exe`/`warp-frag.exe`; `wintun.dll` is official and signed |
| Corporate network / proxy | DoH and WARP may be blocked; put the binaries in `bin\` and try DPI mode |

Deeper: `engine\status.ps1`, `C:\ProgramData\NetCord\*.log`,
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (engine/GUI contract).

## Limitations

- Only the **default browser** is covered. In-app browsers (WebView2), Discord and other
  desktop apps are out of scope — that is what WarpCord/NestOfNET is for.
- WARP exits through Cloudflare: banking, some streaming services and captchas may reject the
  WARP IP. DPI mode does not hide your IP.
- If the default browser changes, reconnect NetCord (the UI shows *Detect again*; connect passes
  the current browser to the engine).

## Verified on this machine

- Engine tests: **101/101** (Windows PowerShell 5.1), GUI selftest: **123/123**, smoke test: **0**.
- `-DryRun` configs (WARP and DPI) passed `sing-box 1.14.4 check`.
- Live: `auto` → **WARP 162.159.192.2:2408**; the process in browser scope got `warp=on` /
  `104.28.249.207` (Cloudflare) while a `curl.exe` running at the same time got `warp=off` /
  `78.186.244.156` (the real line). In the sing-box log browser connections used
  `endpoint/wireguard[warp]`, everything else `outbound/direct`.
- After disconnecting NetCord, WarpCord's tasks came back and WarpCord reported **HEALTHY**.

Release notes: [CHANGELOG.md](CHANGELOG.md) (Turkish).

## Disclaimer

Built for personal use; use it at your own risk and in line with the law where you are. Not
affiliated with Discord, Cloudflare or Brave/Google/Mozilla. WARP is a free Cloudflare service
with no guarantee of availability.

MIT licensed.

