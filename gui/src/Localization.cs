using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace NetCord
{
    /// <summary>
    /// Tiny two-language layer. The key is the Turkish source string, so XAML
    /// needs no annotations: <see cref="Apply"/> walks the window once and swaps
    /// any known literal, and code paths call <see cref="T"/> for dynamic text.
    /// </summary>
    internal static class L10n
    {
        public static string Lang = "tr";

        public static bool IsEnglish
        {
            get { return Lang == "en"; }
        }

        private static readonly string[,] Pairs = new string[,]
        {
            // window chrome and hero
            { "NetCord", "NetCord" },
            { "Tarayıcıya özel tünel", "Browser-only tunnel" },
            { "Küçült", "Minimise" },
            { "Büyüt", "Maximise" },
            { "Kapat", "Close" },
            { "Ayarlar", "Settings" },
            { "Yalnızca varsayılan tarayıcı tünellenir; geri kalan her şey doğrudan gider.", "Only the default browser is tunnelled; everything else stays direct." },
            { "Tünel durumu okunuyor…", "Reading tunnel status…" },

            // pills
            { "KONTROL EDİLİYOR", "CHECKING" },
            { "SAĞLIKLI", "HEALTHY" },
            { "SORUN VAR", "PROBLEM" },
            { "KURULU DEĞİL", "NOT INSTALLED" },
            { "KAPALI", "STOPPED" },

            // browser card
            { "VARSAYILAN TARAYICI", "DEFAULT BROWSER" },
            { "Tespit ediliyor…", "Detecting…" },
            { "Tespit edildi", "Detected" },
            { "Bulunamadı", "Not found" },
            { "Yeniden tespit et", "Detect again" },
            { "Varsayılan tarayıcıyı yeniden oku", "Read the default browser again" },

            // primary and secondary actions
            { "Kur ve Bağlan", "Install & Connect" },
            { "Bağlan", "Connect" },
            { "Bağlantıyı Kes", "Disconnect" },
            { "Çalışıyor…", "Working…" },
            { "Kontrol ediliyor…", "Checking…" },
            { "Onar", "Repair" },
            { "Durum", "Status" },
            { "Tanı", "Diagnose" },
            { "Bozulan parçayı bul ve onar", "Find and repair what is broken" },
            { "Ayrıntılı sağlık kontrolü", "Detailed health check" },
            { "Neden çalışmıyor? Ayrıntılı teşhis", "Why is it not working? Detailed diagnostics" },

            // hint card
            { "İPUCU", "HINT" },
            { "Bağlandıktan sonra sekmeleri yenile (Ctrl+F5).", "Reload your tabs after connecting (Ctrl+F5)." },
            { "Tünel yalnızca bu tarayıcıyı kapsar; Discord/masaüstü uygulamaları doğrudan gider.", "The tunnel covers this browser only; Discord/desktop apps go direct." },
            { "KAPSAM", "SCOPE" },
            { "brave.exe + NetCord.exe → tünel", "brave.exe + NetCord.exe → tunnel" },
            { "diğer tüm süreçler → doğrudan", "every other process → direct" },
            { "WarpCord tüneli çalışıyor; NetCord bağlanınca devralınacak.", "WarpCord's tunnel is running; NetCord will take it over when it connects." },
            { "Kapsam: yalnızca tarayıcı ve NetCord.exe tünellenir.", "Scope: only the browser and NetCord.exe are tunnelled." },

            // live status
            { "CANLI DURUM", "LIVE STATUS" },
            { "güncelleniyor…", "updating…" },
            { "Şimdi yenile", "Refresh now" },
            { "Durum", "Status" },
            { "Tarayıcı", "Browser" },
            { "Mod", "Mode" },
            { "Uç", "Endpoint" },
            { "TUN", "TUN" },
            { "Tünel trafiği", "Tunnel traffic" },
            { "DNS", "DNS" },
            { "Dış IP", "Public IP" },
            { "Gecikme", "Latency" },
            { "Son onarım", "Last repair" },
            { "son", "at" },
            { "(yerel proxy)", "(local proxy)" },

            // row values
            { "kurulu değil", "not installed" },
            { "kapalı", "stopped" },
            { "açık", "on" },
            { "tünel sağlıklı", "tunnel healthy" },
            { "sorun var", "problem" },
            { "çalışıyor", "running" },
            { "yok", "none" },
            { "henüz yok", "none yet" },
            { "devralınacak", "will take over" },
            { "sağlıklı", "healthy" },
            { "onarıldı", "repaired" },
            { "sorun sürüyor", "still broken" },
            { "henüz çalışmadı", "has not run yet" },
            { "gerekmiyor", "not needed" },
            { "Tünel:", "Tunnel:" },
            { "Tarayıcı:", "Browser:" },

            // logs
            { "İşlem", "Action" },
            { "Tünel", "Tunnel" },
            { "Onarım", "Repair" },
            { "Kopyala", "Copy" },
            { "Temizle", "Clear" },
            { "kaydır", "follow" },
            { "İptal", "Cancel" },
            { "hazırlanıyor…", "preparing…" },
            { "tamam", "done" },
            { "hata", "error" },
            { "kopyalandı", "copied" },
            { "Kurulum, onarım ve teşhis çıktısı burada akar. Başlamak için soldaki düğmeyi kullan.", "Install, repair and diagnostics output streams here. Use the button on the left to start." },
            { "Kurulum ücretsiz WARP hesabı açar, uçları dener ve yalnızca tarayıcıyı tüneller.", "Setup opens a free WARP account, probes endpoints and tunnels the browser only." },
            { "Tünel günlüğü boş. Bağlandıktan sonra tünel akışları burada görünür.", "The tunnel log is empty. Tunnel flows appear here after you connect." },
            { "Onarım günlüğü boş. Koruyucu çalıştığında buraya yazar.", "The repair log is empty. The guardian writes here when it runs." },

            // status bar and footer
            { "yönetici", "administrator" },
            { "yönetici değil", "not administrator" },
            { "klasör", "folder" },
            { "gömülü motor", "embedded engine" },
            { "motor bulunamadı", "engine not found" },
            { "v1.0.0", "v1.0.0" },

            // tray and notifications
            { "NetCord'u aç", "Open NetCord" },
            { "Çıkış", "Quit" },
            { "Tepside çalış", "Running in the tray" },
            { "Tünel sağlıklı", "Tunnel is healthy" },
            { "Tünelde sorun var", "The tunnel has a problem" },
            { "Bağlandı — sekmeleri yenile (Ctrl+F5).", "Connected — reload your tabs (Ctrl+F5)." },
            { "Bağlantı kesildi.", "Disconnected." },

            // dialogs
            { "Vazgeç", "Cancel" },
            { "Tamam", "OK" },
            { "Bağlantıyı kes", "Disconnect" },
            { "Bağlantı kesilsin mi?", "Disconnect?" },
            { "Tünel durdurulur; kurulum yerinde kalır. Tarayıcı yeniden doğrudan bağlanır. Devam edilsin mi?", "The tunnel stops; the install stays in place and the browser goes direct again. Continue?" },
            { "Kes", "Disconnect" },
            { "Kurulumu kaldır", "Uninstall" },
            { "Tünel görevleri, güvenlik duvarı kuralları ve NetCord verileri silinir. Devam edilsin mi?", "Tunnel tasks, firewall rules and NetCord data are removed. Continue?" },
            { "Kaldır", "Remove" },
            { "İşlem sürüyor", "An action is running" },
            { "Devam eden işlem iptal edilecek. Uygulama kapatılsın mı?", "The running action will be cancelled. Close the app?" },
            { "İşlemi iptal et", "Cancel the action" },
            { "Süreç ağacı zorla durdurulacak. İşlem yarıda kalırsa tünel kapalı kalabilir; ardından Onar çalıştırabilirsin.", "The whole process tree will be stopped. If the action is interrupted the tunnel may stay down; run Repair afterwards." },
            { "İptal et", "Cancel it" },
            { "Tarayıcı tespit edilemedi", "Browser not detected" },
            { "Varsayılan tarayıcı bulunamadı. NetCord yalnızca tarayıcıyı tünellediği için bağlanmadan önce bir tarayıcının varsayılan olması gerekir.", "No default browser was found. NetCord tunnels the browser only, so one must be the default before connecting." },
            { "Kurulu kopyadan çalışıyorsun: önce başka bir kopyayı çalıştırıp kaldır.", "You are running the installed copy: start another copy and remove it from there." },

            // settings window
            { "Genel", "General" },
            { "Dil", "Language" },
            { "Türkçe", "Turkish" },
            { "İngilizce", "English" },
            { "Otomatik", "Automatic" },            { "Tünel modu", "Tunnel mode" },
            { "Önce WARP denenir, engelliyse DPI motoruna geçilir.", "Tries WARP first and falls back to the DPI engine when it is blocked." },
            { "Uygulama", "Application" },
            { "Tepsi simgesi", "Tray icon" },
            { "Bildirimler", "Notifications" },
            { "Küçültünce tepsiye in", "Minimise to the tray" },
            { "Otomatik onarım", "Automatic repair" },
            { "Sorun görüldüğünde onarımı kendisi çalıştırır.", "Runs a repair by itself when a problem is seen." },
            { "Bu makineye kur", "Install on this machine" },
            { "Bu makineye kurulu", "Installed on this machine" },
            { "Bu makineye kurulu değil. Kurulum, Başlat menüsüne kısayol ekler (yönetici gerekmez).", "Not installed on this machine. Installing adds a Start menu shortcut (no admin needed)." },
            { "Tüneli kaldır", "Remove the tunnel" },
            { "Hakkında", "About" },
            { "Sürüm", "Version" },
            { "Motor", "Engine" },
            { "Ayarlar dosyası", "Settings file" },
            { "İmza", "Signature" },
            { "imzalı", "signed" },
            { "imzasız", "unsigned" },
            { "Smart App Control imzasız uygulamaları engelleyebilir.", "Smart App Control may block unsigned applications." },
            { "Açık: ayarlar ve motor exe'nin yanında tutulur.", "On: settings and the engine live next to the exe." },
            { "Kapalı: ayarlar %LOCALAPPDATA%\\NetCord altında tutulur.", "Off: settings live under %LOCALAPPDATA%\\NetCord." },
            { "Taşınabilir mod", "Portable mode" },
            { "Kurulum", "Install" },

            // section labels (settings window)
            { "DİL", "LANGUAGE" },
            { "TÜNEL MODU", "TUNNEL MODE" },
            { "UYGULAMA", "APPLICATION" },
            { "HAKKINDA", "ABOUT" },

            // browser detection failures
            { "Varsayılan tarayıcı kaydı bulunamadı.", "No default browser registration was found." },
            { "Varsayılan tarayıcı bir uygulama kabuğu; exe bulunamadı.", "The default browser is an application shell; no exe was found." },
            { "Tarayıcının çalıştırılabilir dosyası bulunamadı.", "The browser's executable file was not found." },
            { "Motor eksik: detect.ps1 bulunamadı.", "Engine missing: detect.ps1 not found." },
            { "Tespit zaman aşımına uğradı.", "Detection timed out." },
            { "Tespit çıktısı okunamadı.", "Detection output could not be read." },
            { "Varsayılan tarayıcı tespit edildi", "Default browser detected" },
            { "Tarayıcı bulunamadı", "Browser not found" },
            { "Önce Yeniden tespit et düğmesini dene.", "Try the Detect again button first." },
            { "NetCord yalnızca varsayılan tarayıcıyı tüneller; önce bir tarayıcı varsayılan olmalı.", "NetCord tunnels the default browser only; one must be the default first." },

            // primary button tooltips and diagnostics
            { "Tüneli durdur; kurulum yerinde kalır", "Stop the tunnel; the install stays in place" },
            { "Tüneli aç ve tarayıcıyı doğrula", "Open the tunnel and verify the browser" },
            { "Kur, tüneli aç ve yalnızca tarayıcıyı tünelle", "Install, open the tunnel and tunnel the browser only" },
            { "Tarayıcı tespit edilemedi: ", "Browser not detected: " },
            { "Yönetici olarak çalışıyor", "Running as administrator" },
            { "Yönetici hakları yok", "No administrator rights" },
            { "evet", "yes" },
            { "hayır", "no" },
            { "motor", "engine" },
            { "tarayıcı", "browser" },
            { "ayarlar", "settings" },
            { "Durum henüz okunmadı.", "Status has not been read yet." },
            { "Başlatılamadı.", "Could not start." },
            { "Betik bulunamadı", "Script not found" },
            { "yok.", "is missing." },
            { "Aranan klasör", "Looked in" },
            { "(bulunamadı, --repo ile belirtebilirsiniz)", "(not found; pass --repo)" },
            { "Yönetici gerekli", "Administrator required" },
            { "tamamlandı", "completed" },
            { "tamamlanamadı", "failed" },
            { "Panoya kopyalanamadı", "Could not copy to the clipboard" },
            { "Otomatik onarım", "Automatic repair" },
            { "Kurulum başarısız", "Install failed" },
            { "Kaldırma başarısız", "Remove failed" },
            { "Tüneli kaldır", "Remove the tunnel" },

            // status details
            { "NetCord bu bilgisayarda kurulu değil.\nKurulum ücretsiz WARP hesabı açar, uçları dener ve yalnızca tarayıcıyı tüneller.", "NetCord is not installed on this machine.\nSetup opens a free WARP account, probes endpoints and tunnels the browser only." },
            { "Tünel kapalı; tarayıcı şu an doğrudan gidiyor.\nBağlan tüneli açar, kurulum yerinde kalır.", "The tunnel is stopped; the browser goes direct right now.\nConnect opens it and leaves the install in place." },
            { "Tünel sağlıklı · ", "Tunnel healthy · " },
            { " uç ", " endpoint " },
            { "Yalnızca ", "Only " },
            { " tünelleniyor; sekmeleri yenileyince geçerli olur.", " is tunnelled; reload your tabs for it to take effect." },
            { "Sorun: ", "Problem: " },
            { "Onar düğmesi bozulan parçayı kendisi düzeltir.", "Repair fixes the broken part." },
            { "sing-box çalışmıyor", "sing-box is not running" },
            { "DPI proxy çalışmıyor", "DPI proxy is not running" },
            { "DNS çözümlenemiyor", "DNS cannot be resolved" },
            { "TUN adaptörü ayakta değil", "TUN adapter is not up" },
            { "tünel trafiği doğrulanamadı", "tunnel traffic could not be verified" },
            { "tünel doğrulanamadı", "the tunnel could not be verified" }
        };

        /// <summary>Key lookup for UI literals (Turkish is the key).</summary>
        public static string T(string turkish)
        {
            if (!IsEnglish || string.IsNullOrEmpty(turkish)) return turkish;
            for (int i = 0; i < Pairs.GetLength(0); i++)
            {
                if (string.Equals(Pairs[i, 0], turkish, StringComparison.Ordinal)) return Pairs[i, 1];
            }
            return turkish;
        }

        /// <summary>
        /// Replace known Turkish pieces inside a composed value (status rows,
        /// details). Longer keys run first so "Onarım" never becomes "Repairım".
        /// </summary>
        public static string P(string text)
        {
            if (!IsEnglish || string.IsNullOrEmpty(text)) return text;
            string result = text;
            string[][] ordered = OrderedPhrases();
            for (int i = 0; i < ordered.Length; i++)
                result = result.Replace(ordered[i][0], ordered[i][1]);
            return result;
        }

        private static string[][] _ordered;

        private static string[][] OrderedPhrases()
        {
            if (_ordered != null) return _ordered;
            var list = new System.Collections.Generic.List<string[]>();
            for (int i = 0; i < Pairs.GetLength(0); i++)
            {
                if (Pairs[i, 0] == Pairs[i, 1]) continue;   // nothing to replace
                list.Add(new[] { Pairs[i, 0], Pairs[i, 1] });
            }
            list.Sort(delegate(string[] a, string[] b) { return b[0].Length.CompareTo(a[0].Length); });
            _ordered = list.ToArray();
            return _ordered;
        }

        /// <summary>Translate then format.</summary>
        public static string F(string turkish, params object[] args)
        {
            return string.Format(T(turkish), args);
        }

        /// <summary>Swap every known literal in a loaded window (call after build, and on language change).</summary>
        public static void Apply(DependencyObject root)
        {
            if (root == null) return;
            ApplyElement(root);

            int count = VisualChildren(root);
            for (int i = 0; i < count; i++)
            {
                DependencyObject child = VisualTreeHelper.GetChild(root, i);
                Apply(child);
            }
        }

        private static void ApplyElement(DependencyObject node)
        {
            if (IsDynamic(node)) return;

            var text = node as TextBlock;
            if (text != null && text.Inlines.Count <= 1)
            {
                text.Text = T(Original(node, text.Text));
                return;
            }

            var button = node as Button;
            if (button != null)
            {
                string content = button.Content as string;
                if (content != null) button.Content = T(Original(node, content));
                return;
            }

            var radio = node as RadioButton;
            if (radio != null)
            {
                string content = radio.Content as string;
                if (content != null) radio.Content = T(Original(node, content));
                return;
            }

            var check = node as CheckBox;
            if (check != null)
            {
                string content = check.Content as string;
                if (content != null) check.Content = T(Original(node, content));
            }
        }

        /// <summary>Elements whose text is written by code never get rewritten by Apply.</summary>
        private static bool IsDynamic(DependencyObject node)
        {
            var element = node as FrameworkElement;
            return element != null && (element.Tag as string) == "dyn";
        }

        private static readonly System.Collections.Generic.Dictionary<object, string> Originals =
            new System.Collections.Generic.Dictionary<object, string>();

        /// <summary>The value an element had before the first translation, so switching back works.</summary>
        private static string Original(DependencyObject node, string current)
        {
            string stored;
            if (Originals.TryGetValue(node, out stored)) return stored;
            Originals[node] = current;
            return current;
        }

        private static int VisualChildren(DependencyObject node)
        {
            try { return VisualTreeHelper.GetChildrenCount(node); }
            catch { return 0; }
        }
    }
}
