# Sürüm notları

## v1.0.0 — 30 Kasım 2026

İlk sürüm.

**Ürün**
- Varsayılan tarayıcıyı Windows kayıt defterinden tespit eder (ProgId → komut → exe; App Paths
  ve kurulu tarayıcı taraması yedekleri) ve **yalnızca o tarayıcıyı** tüneller.
- Kapsam alan adı listesi değil süreçtir: tarayıcının girdiği her site tünelden çıkar; diğer
  tüm süreçler doğrudan gider.
- İki motor: **WARP** (Cloudflare WireGuard) ve **DPI** (TLS kaydı parçalama). `auto` uçları
  gerçek TLS ile dener, WARP taşımıyorsa DPI'a düşer.
- DNS sing-box içinde DoH ile çözülür; sistem DNS'i değiştirilmez.
- Chrome, Edge, Brave, Firefox, Opera, Vivaldi, Yandex, Chromium, Thorium desteği.

**Arayüz (WPF, .NET Framework 4.8, tek dosya)**
- Durum şeridi, tarayıcı kartı (gerçek tarayıcı simgesi + yol), tek büyük düğme
  (Kur ve Bağlan / Bağlan / Bağlantıyı Kes), canlı durum, İşlem/Tünel/Onarım günlükleri.
- Tepsi simgesi, bildirimler, otomatik onarım, F5, Ctrl+, ayarları; Türkçe/İngilizce.
- WarpCord ile çakışma yönetimi: NetCord bağlanırken WarpCord görevleri duraklatılır, kesilince
  geri açılır.
- Monokrom piksel "N" logosu: WarpCord'un arayüz markıyla aynı ızgara dili.

**Motor**
- X25519 WARP kaydı, uç seçimi, config doğrulama (`sing-box check`), zamanlanmış görevler
  (`NetCordTunnel`, `NetCordFrag`, `NetCordHeal`), koruyucu onarım, temiz kaldırma.
- `-DryRun` ile sistem değiştirmeden config üretimi; `-Json` durum/tespit çıktıları.
- Windows PowerShell 5.1 uyumlu, ASCII motor betikleri; Python/.NET SDK gerekmez.

**Doğrulama**
- Motor testleri 101/101, arayüz selftest 123/123, duman testi geçti.
- WARP ve DPI configleri sing-box 1.14.4 `check` ile doğrulandı.
- Canlı test: kapsamdaki süreç `warp=on`, aynı anda çalışan `curl.exe` `warp=off`; WarpCord
  test sonrası sağlıklı biçimde geri geldi.

**Bilinen sınırlar**
- Yalnızca varsayılan tarayıcı; WebView2/uygulama içi tarayıcılar kapsam dışı.
- DPI modu IP gizlemez ve QUIC'i reddeder (tarayıcı TCP'ye düşer).
- WARP çıkışı Cloudflare'dir; bazı servisler bu IP'yi reddedebilir.
