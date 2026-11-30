Türkçe | **[English](README.md)**

> **NestOfNET, WarpCord ve NetCord'un birleşik halefidir.** Discord, varsayılan tarayıcı ve kendi
> uygulamaların tek uygulamada, tek motorda ve tek kapsamda; yeni aurora arayüzü ve yerel C# NestCore
> gözcüsü ile. **[NestOfNET](https://github.com/Edipcm-hash/NestOfNET)** · Bu NetCord belgesi eski
> sürüm referansı olarak saklanır.

# NetCord — with Cable Engine

**Tarayıcıya özel tünel.** Tek tıkla, yalnızca bilgisayarın **varsayılan tarayıcısı** erişim
engellerini aşar; geri kalan her şey doğrudan gitmeye devam eder.

WarpCord'un kardeşi ama ayrı bir uygulama: WarpCord Discord'u tüneller, NetCord **tarayıcıyı**
tüneller. VPS yok, hesap yok, tüm cihazı VPN'e sokmak yok. Windows 10/11 (64-bit), yönetici
hakkı ve internet yeterli. **Python ve .NET SDK gerekmez.**

![NetCord arayüzü](docs/ui-preview.png)

## Ne yapar

- **Varsayılan tarayıcıyı kendisi bulur** — Windows kayıt defterindeki `http`/`https`
  ilişkilendirmesinden (ProgId → komut → exe), gerekirse kurulu tarayıcı taramasından.
- **Yalnızca o tarayıcıyı tüneller** — `brave.exe`, `chrome.exe`, `msedge.exe`, `firefox.exe` ve
  alt süreçleri. Aynı anda açık olsa bile başka tarayıcılar, Discord, oyunlar, güncellemeler
  doğrudan gider.
- **Tüm siteler için geçerli** — Discord'a özel alan adı listesi yok; tarayıcının girdiği her
  adres tünel kapsamındadır.
- **DNS'i kaçırmaz** — çözümleme sing-box içinde DoH (1.1.1.1) ile yapılır; ISP'nin zehirli
  cevabı tarayıcıya ulaşmaz. Sistem DNS ayarlarına **hiç dokunulmaz** (yedek/geri alma derdi yok).
- **Tek düğme** — kurulu değilse *Kur ve Bağlan*, kapalıysa *Bağlan*, açıksa *Bağlantıyı Kes*.

## Hızlı başlangıç

1. `dist\NetCord.exe` dosyasını aç (veya `NetCord.bat`).
2. **Kur ve Bağlan**'a bas, UAC'ı onayla. Ücretsiz WARP cihazı kaydedilir, uçlar denenir, TUN
   açılır.
3. Tarayıcıda sekmeleri yenile: **Ctrl+F5**. (Tünel yeni bağlantılara uygulanır.)
4. Durdurmak için **Bağlantıyı Kes**. Kurulum yerinde kalır, tek tıkla geri açılır.

| Ne | Dosya |
|---|---|
| Arayüz + tek tık | `dist\NetCord.exe` |
| Klasik tek tık (konsol) | `NetCord.bat` |
| Durum | `durum.bat` |
| Tarayıcı tespiti | `tespit.bat` |
| Kaldırma | `kaldir.bat` |

## Tarayıcı tespiti

Sıra şu:

1. `HKCU\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice`
   (yoksa `http`) → `ProgId`.
2. `ProgId` → `shell\open\command` (HKCU, sonra HKLM) → komut satırındaki ilk `.exe`.
3. Exe yoksa `App Paths` ve bilinen kurulum yolları; hâlâ yoksa "kurulu tek tarayıcı" tahmini.
4. `rundll32`/`dllhost`/AppX gibi kabuk işleyicileri **desteklenmez** ve açıkça söylenir.

Desteklenen aileler: **Chrome, Edge, Brave, Firefox, Opera, Vivaldi, Yandex, Chromium, Thorium**
(+ bilinmeyen exe'ler için genel kapsam). Kapsam, exe adı **ve** exe klasörü düzenli ifadesiyle
kurulur; Chrome/Edge'un sürüm alt klasöründen çalışan süreçleri de yakalanır.

Belirli bir tarayıcıyı sabitlemek istersen:

```bat
dist\NetCord.exe --exec connect   :: varsayılanı kendisi bulur
engine\install.ps1 -Mode auto -Browser "C:\Program Files\Mozilla Firefox\firefox.exe"
engine\detect.ps1 -Exe "C:\...\brave.exe" -Json
```

Uygulama, tespit ettiği exe yolunu bağlanırken motora aynen geçirir; yani arayüzde gördüğün
tarayıcı ile tünellenen tarayıcı aynıdır.

## İki motor

Türkiye'de Discord gibi siteler DNS zehirlenmesi + SNI filtresiyle engelleniyor; bazı hatlarda
WARP'ın kendisi de engelli. NetCord ikisini de bilir ve **çalışanı seçer**:

| Mod | Ne zaman | IP gizlenir | Kapsam |
|---|---|---|---|
| `warp` | Cloudflare WARP hattı TLS taşıyorsa | Evet | Tarayıcının TCP + UDP trafiği |
| `dpi` | WARP engelliyse (Superonline vb.) | Hayır | Tarayıcının TCP trafiği; TLS ClientHello parçalanır |
| `auto` (varsayılan) | Her zaman | Duruma göre | Uçlar gerçekten TLS taşıyor mu diye ölçer, taşımıyorsa DPI'a düşer |

DPI modu TLS el sıkışmasını birden çok TLS kaydına böler (RFC 8446 izin verir); DPI
"discord.com"u tek kayıtta göremez. Sürücü gerektirmez. **DPI modunda IP gizlenmez**, yalnızca
SNI tabanlı filtre aşılır. QUIC (UDP/443) proxy'den geçemediği için reddedilir; tarayıcı otomatik
olarak TCP'ye düşer.

## Nasıl çalışır

```
Brave.exe + alt süreçleri ─┐
NetCord.exe               ─┴→ TUN (NetCord) → sing-box ─┬→ warp  (WireGuard, Cloudflare)
                                                          └→ frag  (127.0.0.1:1081, TLS parçalama)
diğer tüm süreçler ─────────→ direct (normal hat)
```

- sing-box bir TUN cihazı açar; yönlendirme **süreç adı + süreç yolu** ile yapılır, alan adı
  listesiyle değil. Böylece tarayıcının girdiği her site kapsama girer.
- DNS sorguları TUN içinde yakalanır (`hijack-dns`) ve DoH ile çözülür.
- `warp` çıkışı ücretsiz bir Cloudflare WARP cihazıdır; `dpi` çıkışı yerel parçalayıcı proxydir.
- `NetCord.exe` de kapsam içindedir: arayüzün kendi gecikme/IP ölçümü tüneli görür.

## WarpCord ile birlikte

NetCord ayrı bir uygulamadır: kendi verisi `C:\ProgramData\NetCord`, kendi görevleri
(`NetCordTunnel`, `NetCordFrag`, `NetCordHeal`). WarpCord'un verisine, görevlerine veya
güvenlik duvarı kurallarına dokunmaz.

Ancak iki otomatik yönlendirmeli TUN aynı anda çalışamaz. Bu yüzden **NetCord bağlanırken
WarpCord'un tünel görevleri geçici olarak devre dışı bırakılır** (silinmez); NetCord'u
kestiğinde geri açılır ve WarpCord kendi koruyucusuyla tünelini geri getirir. Yani ikisini aynı
anda kullanmak yerine biri aktif olur — bu bilinçli bir tercihtir.

## Arayüz

![Bağlı durum](docs/ui-browser.png)

- **Tarayıcı kartı:** varsayılan tarayıcının gerçek simgesi, adı, exe yolu ve *Yeniden tespit et*.
- **Canlı durum:** mod, uç, TUN, tünel trafiği (RX/TX), DNS, dış IP, gecikme, son onarım,
  WarpCord durumu.
- **Günlük:** İşlem / Tünel / Onarım sekmeleri; kopyala, temizle, otomatik kaydır.
- **Tepsi:** durum rengi, tünel düşünce bildirim, küçültünce tepsiye in.
- **Ayarlar** (dişli veya **Ctrl+,**): dil (Türkçe/English), mod (Otomatik/WARP/DPI), tepsi ve
  bildirimler, otomatik onarım, bu makineye kur, tüneli kaldır.
- **F5** durumu yeniler.

![Ayarlar](docs/ui-settings.png)

## Komut satırı

```bat
dist\NetCord.exe                          :: arayüz
dist\NetCord.exe --exec connect           :: başsız bağlan (tespiti kendisi yapar)
dist\NetCord.exe --exec status            :: başsız durum
dist\NetCord.exe --exec disconnect|repair|uninstall
dist\NetCord.exe --smoke                  :: arayüz duman testi
dist\NetCord.exe --selftest               :: saf mantık testleri
dist\NetCord.exe --render ui.png --demo   :: ekran görüntüsü

NetCord.bat                               :: otomatik: tespit et, çalışan modu seç
engine\install.ps1 -Mode auto|warp|dpi    :: modu zorla
engine\install.ps1 -Mode auto -Browser "C:\...\firefox.exe"
engine\install.ps1 -Mode auto -Endpoint 162.159.192.1:2408
engine\install.ps1 -Mode auto -Force      :: yeni ücretsiz WARP cihazı kaydet
engine\install.ps1 -DryRun -Mode dpi      :: sistem değiştirmeden config üret + doğrula
engine\status.ps1 -Json [-Fast]           :: makine okunur durum
engine\detect.ps1 -Json [-List]           :: tarayıcı tespiti
```

Çıkış kodları: `install` 0 ok · 2 kullanım · 3 yönetici · 4 tarayıcı yok · 5 indirme/derleme ·
6 config · 7 çalışma zamanı.

## Dosyalar

| Dosya | Görev |
|---|---|
| `dist\NetCord.exe` | Arayüz — tek dosya, motoru içinde taşır |
| `NetCord.bat` / `durum.bat` / `tespit.bat` / `kaldir.bat` | Klasik konsol yolları |
| `engine\netcord-core.ps1` | Ortak motor: tespit, X25519 WARP kaydı, uç seçimi, config, görevler, onarım |
| `engine\install.ps1` | Bağlan/kur; `-DryRun` ile systemsiz doğrulama |
| `engine\status.ps1` | JSON/insan okunur durum |
| `engine\detect.ps1` | Tarayıcı tespiti |
| `engine\disconnect.ps1`, `repair.ps1`, `uninstall.ps1`, `heal.ps1` | Kes / onar / kaldır / koruyucu |
| `engine\warpfrag\WarpFrag.cs` | DPI motoru: TLS kaydı parçalayan yerel proxy |
| `gui\` | WPF arayüz kaynağı (`src\*.cs`, `src\*.xaml`, `assets\`) |
| `build.ps1` | `dist\NetCord.exe` derlemesi |
| `test\run-all.ps1` | Motor testleri (Windows PowerShell 5.1) |
| `docs\` | Ekran görüntüleri, `ARCHITECTURE.md` (geliştirici sözleşmesi) |

İlk kurulumda sing-box (~33 MB) ve `wintun.dll` indirilir. İndirme istemiyorsan
`bin\sing-box.exe` ve `bin\wintun.dll` olarak koy; motor önce oraya bakar.

Kurulumun sisteme dokunduğu yerler: `C:\ProgramData\NetCord` (ikili dosyalar, config, loglar),
zamanlanmış görevler (`NetCordTunnel`, gerekirse `NetCordFrag`, `NetCordHeal`) ve güvenlik
duvarı izinleri. **Sistem DNS'i değiştirilmez.**

## Derleme ve test

```bat
powershell -ExecutionPolicy Bypass -File build.ps1 -Smoke
powershell -ExecutionPolicy Bypass -File test\run-all.ps1
dist\NetCord.exe --selftest
```

Windows ile gelen C# derleyicisi yeterlidir; imzalama yoksa Smart App Control imzasız exe'yi
engelleyebilir (WarpCord'daki gibi).

## Sorun giderme

| Belirti | İlk bakılacak |
|---|---|
| "Varsayılan tarayıcı tespit edilemedi" | Windows **Ayarlar → Uygulamalar → Varsayılan uygulamalar**'dan bir tarayıcı seç; `tespit.bat` ile doğrula |
| Bağlandı ama site açılmıyor | Sekmeleri yenile (Ctrl+F5). DPI modunda bazı siteler QUIC ister; tarayıcı TCP'ye düşer, birkaç saniye sürebilir |
| WARP seçildi ama yavaş | Uç değiştir: Ayarlar → mod WARP, `-Endpoint` ile başka uç; ya da modu DPI yap |
| IP değişmedi | DPI modu IP gizlemez; WARP modu gerekir |
| "SORUN VAR" | **Onar**; olmazsa Günlük → Tünel/Onarım, `durum.bat` |
| Kurulum başarısız | `C:\ProgramData\NetCord\install.log` ve `tunnel.log` |
| WarpCord açılmıyor | NetCord bağlıyken WarpCord görevleri duraklatılmıştır; NetCord'u kes, WarpCord kendini toparlar |
| Antivirüs/SAC uyarısı | TUN sürücüsü + imzasız `sing-box.exe`/`warp-frag.exe`; `wintun.dll` resmî ve imzalıdır |
| Kurumsal ağ / proxy | DoH ve WARP engelli olabilir; `bin\` klasörüne ikilileri koyup DPI modunu dene |

Daha derin: `engine\status.ps1`, `C:\ProgramData\NetCord\*.log`,
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (motor/arayüz sözleşmesi).

## Sınırlar

- Yalnızca **varsayılan tarayıcı** kapsanır. Uygulama içi tarayıcılar (WebView2), Discord ve
  diğer masaüstü uygulamaları kapsam dışıdır — onlar için WarpCord var.
- WARP çıkışı Cloudflare'dir; bankacılık, bazı yayın servisleri ve captcha'lar WARP IP'sini
  reddedebilir. DPI modu IP gizlemez.
- Varsayılan tarayıcı değişirse NetCord yeniden bağlanmalıdır (arayüz *Yeniden tespit et* ile
  gösterir; bağlanırken güncel tarayıcıyı motora geçirir).

## Bu makinede doğrulananlar

- Motor testleri: **101/101** (Windows PowerShell 5.1), arayüz selftest: **123/123**, duman
  testi: **0**.
- `-DryRun` (WARP ve DPI) configleri `sing-box 1.14.4 check` ile geçti.
- Canlı test: `auto` → **WARP 162.159.192.2:2408**; tarayıcı kapsamındaki süreç
  `warp=on` / `104.28.249.207` (Cloudflare) alırken aynı anda çalışan `curl.exe`
  `warp=off` / `78.186.244.156` (gerçek hat) aldı. sing-box günlüğünde tarayıcı bağlantıları
  `endpoint/wireguard[warp]`, diğerleri `outbound/direct`.
- NetCord kesildikten sonra WarpCord görevleri geri açıldı; WarpCord durumu **SAĞLIKLI**.

Sürüm notları: [CHANGELOG.md](CHANGELOG.md)

## Sorumluluk reddi

Kendi kullanımın için geliştirildi; kendi riskinle ve bulunduğun yerin yasalarına uygun kullan.
Discord, Cloudflare veya Brave/Google/Mozilla ile bağlantılı değildir. WARP ücretsiz bir
Cloudflare servisidir, çalışma garantisi yoktur.

MIT lisanslı.

