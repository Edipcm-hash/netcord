# NetCord — engine/GUI contract

NetCord is a **standalone desktop app** (this repository). It shares ideas with WarpCord but
does not modify or depend on WarpCord's files at run time: NetCord has its own engine, its own
data directory and its own GUI.

Product promise: **one click, and the PC's default browser — and only that browser — reaches
every site without ISP DNS/SNI/IP blocking.** Everything else on the machine stays on the
normal route. Works with Chrome, Edge, Brave, Firefox, Opera, Vivaldi, Yandex, Chromium,
Thorium.

This file is the contract between the PowerShell engine and the WPF GUI. Treat every path,
switch, JSON field and string below as fixed.

---

## 1. Hard rules

1. Keep generated data out of the repository: `bin/`, `dist/` (except `NetCord.exe`), logs,
   `config.json` and account material are ignored.
2. **Do not touch WarpCord's runtime state** while building or testing:
   `C:\ProgramData\DiscordTunnel`, `%LOCALAPPDATA%\WarpCord`, tasks `DiscordOnlyTunnel`,
   `WarpCordFrag`, `WarpCordHeal`, processes `sing-box`, `warp-frag`, firewall rules
   `WarpCord*`. Automated tests must never start, stop or repair a WarpCord installation. The
   *shipped* installer deliberately pauses WarpCord's tasks while NetCord runs and re-enables
   them on disconnect/uninstall — that is product behaviour, not a test action, and it never
   deletes WarpCord data.
3. Engine scripts (`engine/*.ps1`) are **ASCII only** and must run on **Windows
   PowerShell 5.1** (no PS7-only syntax, no modules beyond what ships with Windows, no Python,
   no .NET SDK). No Turkish characters in engine scripts, comments included.
4. GUI is **WPF on .NET Framework 4.8**, compiled with `%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe`
   exactly like `build.ps1`. No NuGet, no MSBuild, no third-party assemblies beyond the
   GAC ones `build.ps1` already references. Source files are UTF-8 **without BOM**.
5. Engine code, UI copy and logs are Turkish for the user; code identifiers/comments in
   English or Turkish are both fine. English UI strings live in `Localization.cs`.
6. Never run `install.ps1`, `disconnect.ps1`, `uninstall.ps1` or `heal.ps1` against the live
   system during development. Use `install.ps1 -DryRun` for verification. A maintainer runs the
   single live end-to-end test.
7. No secrets in the repo. Account material lives in `C:\ProgramData\NetCord\account.json`
   and is never committed.

---

## 2. Layout

```
NetCord.bat  durum.bat  kaldir.bat   one-click launchers
tespit.bat                           browser detection helper
build.ps1                            GUI build -> dist\NetCord.exe
README.md
docs/                                screenshots, this contract
engine/                              PowerShell engine (ASCII, PS 5.1)
  netcord-core.ps1
  detect.ps1
  install.ps1
  disconnect.ps1
  status.ps1
  repair.ps1
  uninstall.ps1
  heal.ps1
  warpfrag/WarpFrag.cs               DPI proxy source (TLS fragmentation)
test/                                engine tests (PowerShell, ASCII)
gui/                                 WPF app: app.manifest, assets/, src/
dist/NetCord.exe                     build output (tracked for convenience)
bin/                                 optional local sing-box/wintun (ignored)
```

Engine and GUI are separate areas in day-to-day work; a change that crosses the contract in
§4 or §7 must update both sides and the tests.

---

## 3. Runtime paths and identities

| Thing | Value |
|---|---|
| Install/data dir | `C:\ProgramData\NetCord` |
| Engine self-copy (heal) | `C:\ProgramData\NetCord\tools\netcord-heal.ps1` |
| Settings / crash / engine cache | `%LOCALAPPDATA%\NetCord` (`ui.json`, `crash.log`, `engine\<version>\`) |
| Portable mode | `portable.txt` next to `NetCord.exe` → `ui.json` + engine in the exe's folder |
| TUN adapter name | `NetCord` |
| Tunnel task | `NetCordTunnel` (SYSTEM, at startup, runs `sing-box.exe run -c config.json`) |
| DPI proxy task | `NetCordFrag` (SYSTEM, at startup, runs `warp-frag.exe`) |
| Guardian task | `NetCordHeal` (SYSTEM, every 5 min) |
| Firewall rule prefix | `NetCord <exe name>` |
| sing-box | `C:\ProgramData\NetCord\sing-box.exe` |
| wintun | `C:\ProgramData\NetCord\wintun.dll` |
| DPI proxy | `C:\ProgramData\NetCord\warp-frag.exe` |
| sing-box config | `C:\ProgramData\NetCord\config.json` |
| WARP account | `C:\ProgramData\NetCord\account.json` |
| State | `C:\ProgramData\NetCord\state.json` |
| Logs | `install.log`, `tunnel.log`, `frag.log`, `heal.log` (same dir) |
| Heal state | `C:\ProgramData\NetCord\heal-state.json` |
| Engine/app version | `1.0.0` |

The engine keeps WarpCord compatibility on purpose: same WARP registration, same sing-box
version family (1.14.x), same frag proxy technique. It must not reuse WarpCord's binaries or
account.

---

## 4. Engine CLI contract

All entry scripts accept `-NoElevate` and `-RepoRoot <dir>` where it makes sense, and
self-elevate with `Start-Process -Verb RunAs` when admin is missing and `-NoElevate` was not
passed. All write progress to `install.log` and to stdout using WarpCord's classification
conventions (`===>`, `[ OK ]`, `[!]`, `---`).

### 4.1 `detect.ps1`
Read-only, no admin, < 2 s.

```
detect.ps1 [-Json] [-Exe <path>] [-List]
```

`-Json` stdout must be **pure JSON** (no banner, no warnings). Schema:

```json
{
  "ok": true,
  "engineVersion": "1.0.0",
  "name": "Brave",
  "family": "brave",
  "exe": "D:\\Brave\\BraveSoftware\\Brave-Browser\\Application\\brave.exe",
  "progId": "BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU",
  "processNames": ["brave.exe"],
  "pathRegex": "(?i)^D:\\\\Brave\\\\BraveSoftware\\\\Brave-Browser\\\\Application\\\\.*$",
  "source": "url-association",
  "candidates": [
    { "name": "Brave", "family": "brave", "exe": "D:\\Brave\\...\\brave.exe" }
  ]
}
```

Failure (still valid JSON, exit code 2):

```json
{ "ok": false, "engineVersion": "1.0.0", "reason": "no-default-browser",
  "detail": "Varsayilan tarayici kaydi bulunamadi.", "candidates": [] }
```

`reason` ∈ `no-url-association` | `unsupported-handler` | `missing-exe` | `no-default-browser`.
`source` ∈ `url-association` | `url-association-app-path` | `single-installed` | `manual`.
`-List` prints every detected installed browser (JSON array with `-Json`).

### 4.2 `status.ps1`
No admin; every script must survive a missing install.

```
status.ps1 [-Json] [-Fast]
```

`-Json` schema (fields may be omitted only when genuinely unknown; never emit non-JSON):

```json
{
  "engineVersion": "1.0.0",
  "installed": true,
  "running": true,
  "healthy": true,
  "mode": "warp",
  "modeLabel": "WARP",
  "endpoint": { "address": "162.159.192.1", "port": 2408 },
  "fragPort": 1081,
  "browser": { "ok": true, "name": "Brave", "family": "brave", "exe": "...",
               "progId": "...", "processNames": ["brave.exe"], "pathRegex": "..." },
  "singBox": { "running": true, "pid": 1234 },
  "frag": { "running": false },
  "tun": { "name": "NetCord", "present": true, "status": "Up",
           "rxBytes": 123456, "txBytes": 654321 },
  "dns": { "ok": true, "ms": 42, "detail": "1.1.1.1 DoH OK" },
  "internet": { "ok": true, "ms": 120, "detail": "..." },
  "publicIp": "1.2.3.4",
  "tasks": [ { "name": "NetCordTunnel", "state": "Running" },
             { "name": "NetCordFrag", "state": "Ready" } ],
  "heal": { "lastRun": "2026-11-30 03:40:00", "status": "healthy", "lastRepair": "" },
  "warpcord": { "running": false, "tasks": ["DiscordOnlyTunnel"] },
  "changedDns": false,
  "conflict": false,
  "logs": { "install": "C:\\ProgramData\\NetCord\\install.log",
            "tunnel": "...\\tunnel.log", "frag": "...\\frag.log", "heal": "...\\heal.log" }
}
```

Exit codes: `0` healthy, not installed, or intentionally stopped, `2` installed and supposed to
be running but not healthy. `-Fast` may skip `dns`, `internet`, `publicIp`, `tasks` and
`heal` and must finish in < 1 s; the GUI uses it for polling. Human output (no `-Json`) is a
compact Turkish report.

`browser` is always the currently detected default browser, even when not installed.

### 4.3 `install.ps1` — connect (installs on first run)
```
install.ps1 [-Mode auto|warp|dpi] [-Browser <exe>] [-Endpoint IP:PORT] [-Force]
            [-NoHeal] [-DryRun] [-NoElevate] [-RepoRoot <dir>]
```
* `auto` (default): register/keep the free WARP account, probe WARP endpoints; if a WARP
  endpoint actually carries TLS traffic, use `warp`; otherwise use `dpi`. A failed WARP must
  never leave a broken tunnel — fall back to `dpi`.
* `warp`/`dpi` force one engine.
* `-Browser` pins the browser executable (GUI passes the detected path). Without it, detect.
* `-Force` re-registers the WARP account.
* `-DryRun`: full detection + config generation + `sing-box check` in a temp dir, **no system
  change, no admin needed**, prints the config path; exit 0 on success.
* First run downloads `sing-box` and `wintun.dll` if absent (cache under `...\cache`), builds
  `warp-frag.exe` from `engine/warpfrag/WarpFrag.cs` with csc, writes state, registers tasks,
  starts the tunnel, waits for the `NetCord` adapter (30 s), verifies, and installs the
  guardian unless `-NoHeal`.
* Before starting, if WarpCord's tasks/TUN exist, **disable (never delete or unregister)
  WarpCord's tasks, stop its tunnel processes** and record `replacedWarpCord: true` plus the
  paused task names in `disabledWarpCord` — two auto-route TUNs cannot coexist, and
  `WarpCordHeal` would otherwise revive its tunnel within five minutes. `disconnect.ps1` and
  `uninstall.ps1` re-enable those tasks (WarpCord's own guardian brings its tunnel back). Log
  it clearly (`[ OK ] WarpCord gorevleri NetCord sirasinda devre disi`).
* Never touch system DNS. DNS bypass is done inside sing-box (DoH + `hijack-dns`).
* Exit codes: 0 ok · 2 usage · 3 admin required · 4 browser not found · 5 download/build
  failed · 6 config invalid · 7 runtime failed to start.

`disconnect.ps1` stops tasks and processes, leaves the install in place (state `running=false`).
`uninstall.ps1` stops everything, deletes tasks/firewall rules/data dir. Both take `-NoElevate`.

`repair.ps1` rebuilds the config from the recorded mode/browser, restarts the tunnel, verifies;
it is what the GUI's "Onar" button runs and must work without reinstalling.

`heal.ps1` is the guardian: checks sing-box/frag/TUN, restarts what died, appends to
`heal.log`, writes `heal-state.json` (`status`: `healthy|repaired|failed`). It is copied to
`C:\ProgramData\NetCord\tools\netcord-heal.ps1` at install time and registered as `NetCordHeal`.

### 4.4 `-DryRun` output

The generated config must pass
`C:\ProgramData\DiscordTunnel\sing-box.exe check -c <config>` (read-only use of that binary is
allowed; it is a plain executable). Do not copy WarpCord's binaries into NetCord at test time.

---

## 5. Browser detection rules

1. Read `HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice`,
   then `...\http\UserChoice`; take `ProgId`.
2. Resolve `ProgId` → `shell\open\command` under `HKCU\Software\Classes` then
   `HKLM\Software\Classes`; if absent, try `Application` and App Paths. Extract the first
   quoted `*.exe` (or first unquoted `*.exe`) from the command. `rundll32`/`dllhost`/AppX
   handlers → `unsupported-handler`.
3. If the file is missing, look the basename up in
   `HKLM\Software\Microsoft\Windows\CurrentVersion\App Paths` and the known install paths for
   that family; first existing wins.
4. If no `UserChoice`, enumerate installed browsers (registry `Clients\StartMenuInternet` for
   HKLM/HKCU + known paths). Use it only when exactly one is installed; otherwise
   `no-default-browser`.
5. `-Exe <path>` bypasses steps 1–4 (`source` = `manual`).

Families (name shown to the user, process names, install paths):

| family | display | primary exe | also probe paths |
|---|---|---|---|
| chrome | Google Chrome | chrome.exe | ProgramFiles, ProgramFiles(x86), LocalAppData `\Google\Chrome\Application\chrome.exe` |
| edge | Microsoft Edge | msedge.exe | ProgramFiles(x86), ProgramFiles `\Microsoft\Edge\Application\msedge.exe` |
| brave | Brave | brave.exe | ProgramFiles, ProgramFiles(x86), LocalAppData `\BraveSoftware\Brave-Browser\Application\brave.exe` |
| firefox | Firefox | firefox.exe | ProgramFiles, ProgramFiles(x86) `\Mozilla Firefox\firefox.exe` |
| opera | Opera | opera.exe | LocalAppData `\Programs\Opera\opera.exe`, ProgramFiles `\Opera\opera.exe` |
| vivaldi | Vivaldi | vivaldi.exe | LocalAppData `\Vivaldi\Application\vivaldi.exe`, ProgramFiles `\Vivaldi\Application\vivaldi.exe` |
| yandex | Yandex Browser | browser.exe | LocalAppData `\Yandex\YandexBrowser\Application\browser.exe` |
| chromium | Chromium | chrome.exe | LocalAppData `\Chromium\Application\chrome.exe` |
| thorium | Thorium | thorium.exe | LocalAppData `\Thorium\Application\thorium.exe` |
| other | file description or basename | basename | — |

`processNames` = the primary exe (child/network processes of Chromium and Firefox keep the same
image name) plus family helpers if any. `pathRegex` = `(?i)^` + escaped exe directory + `\\.*$`
so version subdirectories (Edge/Chrome `Application\<version>\`) are covered. The exe directory
used for the regex is the **resolved exe's directory**; for Edge/Chrome stubs that is
`...\Application`, which also matches `...\Application\<version>\msedge.exe`.

Reference case from development: default browser **Brave**, `ProgId`
`BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU`, exe under
`D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe`.

---

## 6. Tunnel config requirements

Use sing-box 1.14 schema (see `engine/netcord-core.ps1`
`New-NcWarpConfig` / `New-NcDpiConfig` and the endpoint probe config).

* TUN inbound: `interface_name=NetCord`, `address 172.19.0.1/30`, `mtu 1400`,
  `auto_route true`, `strict_route false`, `stack mixed`.
* DNS: DoH to `1.1.1.1` (fallback `8.8.8.8` allowed), `final=doh`, `strategy=prefer_ipv4`,
  `default_domain_resolver=doh`; `protocol=dns → hijack-dns` rule first.
* Scope: **all traffic of the browser processes and of `NetCord.exe`** (so the GUI's own
  probes show the tunneled IP) goes to `warp` (WARP mode) or `frag` (DPI mode). Everything else
  is `direct`. No domain-suffix rules are needed — the browser may visit any site.
* Route rules: `action=sniff`, DNS hijack, `process_name` list → tunnel, `process_path_regex`
  list → tunnel, `final=direct`.
* WARP mode: `wireguard` endpoint from the WARP account (same crypto/registration/probe code as
  WarpCord), endpoint selection reuses the existing candidate/probe approach. In DPI mode the
  DoH server must use `detour=frag` like WarpCord so a filtered DoH name cannot break DNS.
* `config.json` is written with the same JSON serialization helpers as WarpCord (ordered
  dictionaries + UTF-8 no BOM).
* `-DryRun` may write configs under `%TEMP%\netcord-dryrun-*` and must delete nothing of
  WarpCord.

---

## 7. GUI contract

### 7.1 Build
`build.ps1` compiles the GUI with the inbox csc:
* compiles `gui/src/*.cs` with `/target:winexe`, WPF references,
  manifest `gui/app.manifest`, icon `gui/assets/netcord.ico`;
* embeds theme/window XAML and PNGs as `NetCord.*` resources;
* embeds the engine as `NetCord.Engine.engine.<file>` (relative path with `.` separators),
  for every file listed in `Engine.Files`;
* writes `dist/NetCord.exe`, copies `netcord.ico` / `netcord.png` beside it;
* supports `-Smoke` (runs `NetCord.exe --smoke` and fails on non-zero) and `-Clean`.

`build.ps1` must work when invoked from any working directory.

### 7.2 Engine embedding
The GUI runs from `engine` when the repo is present (walk up from the exe), else from
`%LOCALAPPDATA%\NetCord\engine\1.0.0\` (or `portable.txt` mode) after unpacking the embedded
files. A lone `NetCord.exe` must be usable. This mirrors `gui/src/Engine.cs` + `Paths.cs`.

### 7.3 CLI
```
NetCord.exe                      open the window
NetCord.exe --smoke              headless self-check, 0 = GUI healthy
NetCord.exe --selftest           pure-logic checks, 0 = pass
NetCord.exe --render <png> [--size WxH] [--demo] [--state empty|running|broken]
NetCord.exe --exec connect|disconnect|status|repair|uninstall   (headless, console)
NetCord.exe --run <action>       elevated instance auto-runs <action> (UAC flow)
NetCord.exe --repo <dir> --engine --help
```
`--render` must work with no tunnel installed and is how `docs/ui-preview.png`,
`ui-browser.png`, `ui-settings.png` are produced.

### 7.4 Screen (Turkish, monochrome terminal theme copied from `gui/src/Theme.xaml`)
Window title bar: logo + **NetCord** + `Tarayıcıya özel tünel`; settings gear, min/max/close.

Left column (416 px):
1. **Hero card** — logo, `NetCord`, one-line state, status pill:
   `SAĞLIKLI` / `SORUN VAR` / `KURULU DEĞİL` / `KAPALI`, and two summary lines
   (`Tarayıcı: Brave`, `Tünel: WARP · 84 ms`).
2. **Browser card** — caption `VARSAYILAN TARAYICI`, the browser's real icon (extracted from
   the exe), name, exe path (truncated, tooltip full), state (`Tespit edildi` /
   `Tespit ediliyor…` / `Bulunamadı`), `Yeniden tespit et` ghost button. If detection failed:
   explanation + `WarpCord'daki gibi tarayıcı seç` is **not** required; show the error reason.
3. **Primary button** (large): `Kur ve Bağlan` (not installed) / `Bağlan` (installed, stopped) /
   `Bağlantıyı Kes` (running) / `Çalışıyor…` (busy, disabled + cancel). Below it a ghost row:
   `Onar`, `Durum`, `Tanı` (writes to İşlem log).
4. **Hint card**: `Bağlandıktan sonra sekmeleri yenile (Ctrl+F5). Tünel yalnızca bu tarayıcıyı
   kapsar; Discord/masaüstü uygulamaları doğrudan gider.` and, when WarpCord is running,
   an amber line `WarpCord tüneli çalışıyor; NetCord bağlanınca devralınacak.`

Right column:
1. **Canlı durum** card (`CANLI DURUM`, refresh): rows — Durum, Tarayıcı, Mod (WARP/DPI),
   Uç, TUN, Tünel trafiği (RX/TX formatted), DNS, Dış IP, Gecikme, Son onarım, WarpCord.
   Missing values show `—`, never crash.
2. **Günlük** card with tabs `İşlem` / `Tünel` / `Onarım`, copy + clear, autoscroll; polls
   `tunnel.log`/`heal.log` and streams runner output for `İşlem`.

Footer: engine source (`klasör` / `gömülü motor`) + `v1.0.0` + a small `Ayarlar` link.

### 7.5 Behaviour
* Single instance; second launch focuses the window.
* Status refresh must be async (no UI freeze), at most one status process at a time.
* The GUI starts unelevated. `install/repair/disconnect/uninstall` require admin: if not admin,
  relaunch self with `--run <action>` via UAC (WarpCord pattern), preserving `--repo`.
* Connect passes the **detected browser exe** (`-Browser`) and the settings mode; if detection
  failed, connect is disabled with a clear message.
* After a successful connect, refresh the snapshot and show `Bağlandı — sekmeleri yenile`.
* Tray icon (state colours), minimize to tray, notifications on tunnel drop; auto-repair
  toggle; F5 refresh; Ctrl+, settings.
* Settings window: language (Türkçe/English), mode (Otomatik/WARP/DPI), tray + notifications,
  otomatik onarım, `Bu makineye kur` (start menu shortcut, optional) and about/version.
  Keep it to one window with a couple of sections; no SAC/endpoint/extra-apps pages.

### 7.6 Copy to use
Engine/source strings: `NetCord`, `Tarayıcıya özel tünel`,
`Varsayılan tarayıcı tespit edildi`, `Yalnızca bu tarayıcı tünellenir`,
`Kur ve Bağlan`, `Bağlan`, `Bağlantıyı Kes`, `Onar`, `Durum`, `Tanı`,
`Tünel sağlıklı`, `Tünelde sorun var`, `Tespit ediliyor…`, `Bulunamadı`,
`Sekmeleri yenile (Ctrl+F5)`, `WarpCord tüneli çalışıyor; NetCord bağlanınca devralınacak.`,
`Tünel trafiği`, `Son onarım`, `Gömülü motor`, `Ayarlar`.

English translations belong in `Localization.cs` keyed by the Turkish string, as WarpCord does.

---

## 8. Verification

Engine:
* `powershell -NoProfile -ExecutionPolicy Bypass -File engine\detect.ps1 -Json` on this
  machine returns Brave / `D:\Brave\...\brave.exe` and exits 0.
* `detect.ps1 -Exe <edge path>` style unit checks for every family (test fixtures, no real
  registry needed for the mapping functions).
* `install.ps1 -DryRun -Mode warp` and `-Mode dpi` produce configs that pass
  `sing-box.exe check` and contain the browser process rules, `hijack-dns`, DoH, TUN NetCord.
* `status.ps1 -Json` on a machine with no NetCord install returns `installed:false` as pure JSON
  with exit code 0.
* ASCII check: every `engine/*.ps1` byte < 128.
* No PS7 syntax: run the checks with `powershell.exe` (5.1), not `pwsh`.

GUI:
* `build.ps1 -Smoke` builds and the smoke test exits 0.
* `NetCord.exe --selftest` exits 0.
* `NetCord.exe --render docs\ui-preview.png --size 1000x760 --demo` writes a real
  screenshot that shows the browser card and the primary button.
* No reference to `WarpCord` branding remains in GUI strings (paths to WarpCord source are fine
  in comments; not in UI copy).
* The app must open and be usable after the engine lands.

---

## 9. Integration notes

* Live test: `install.ps1` disables WarpCord's tasks and stops its processes; after NetCord is
  verified, the maintainer disconnects NetCord (which re-enables WarpCord tasks), starts
  `WarpCordFrag` + `DiscordOnlyTunnel`, and re-checks WarpCord's status.
* Measured on this line: WARP carries TLS (162.159.192.2:2408), so auto selects `warp`;
  browser-scoped traffic exits with `warp=on` while `curl.exe` stays on the real IP.
* NetCord must never leave the machine without DNS (no system DNS edits at all).
