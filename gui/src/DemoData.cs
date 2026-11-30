using System;
using System.Collections.Generic;
using System.IO;

namespace NetCord
{
    /// <summary>
    /// Representative data for --render / --demo. Screenshots must never depend on
    /// an installed tunnel or on the engine track finishing; the browser is taken
    /// from the real exe when one is present so its icon is genuine.
    /// </summary>
    internal static class DemoData
    {
        private static readonly string[] KnownExes =
        {
            @"D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe",
            @"%LOCALAPPDATA%\BraveSoftware\Brave-Browser\Application\brave.exe",
            @"%PROGRAMFILES%\Google\Chrome\Application\chrome.exe",
            @"%PROGRAMFILES(X86)%\Google\Chrome\Application\chrome.exe",
            @"%PROGRAMFILES%\Mozilla Firefox\firefox.exe",
            @"%PROGRAMFILES(X86)%\Microsoft\Edge\Application\msedge.exe"
        };

        private static readonly Dictionary<string, string> FamilyOf = new Dictionary<string, string>
        {
            { "brave.exe", "brave" },
            { "chrome.exe", "chrome" },
            { "firefox.exe", "firefox" },
            { "msedge.exe", "edge" },
            { "opera.exe", "opera" },
            { "vivaldi.exe", "vivaldi" },
            { "browser.exe", "yandex" },
            { "thorium.exe", "thorium" }
        };

        private static readonly Dictionary<string, string> NameOf = new Dictionary<string, string>
        {
            { "brave", "Brave" },
            { "chrome", "Google Chrome" },
            { "firefox", "Firefox" },
            { "edge", "Microsoft Edge" },
            { "opera", "Opera" },
            { "vivaldi", "Vivaldi" },
            { "yandex", "Yandex Browser" },
            { "chromium", "Chromium" },
            { "thorium", "Thorium" }
        };

        /// <summary>A plausible default browser, preferring one that really exists.</summary>
        public static BrowserInfo Browser()
        {
            string exe = null;
            foreach (string pattern in KnownExes)
            {
                try
                {
                    string expanded = Environment.ExpandEnvironmentVariables(pattern);
                    if (expanded.IndexOf('%') >= 0) continue;
                    if (File.Exists(expanded)) { exe = expanded; break; }
                }
                catch { }
            }

            if (exe == null) exe = @"D:\Brave\BraveSoftware\Brave-Browser\Application\brave.exe";

            string fileName = Path.GetFileName(exe);
            string family;
            if (!FamilyOf.TryGetValue(fileName.ToLowerInvariant(), out family)) family = "other";
            string name;
            if (!NameOf.TryGetValue(family, out name)) name = "Tarayıcı";

            var browser = new BrowserInfo
            {
                Checked = true,
                Ok = true,
                Name = name,
                Family = family,
                Exe = exe,
                ProgId = family == "brave" ? "BraveHTML.IYHJCLIJK6DDLTLXKCF3FMJ7AU" : null
            };
            return browser;
        }

        /// <summary>Installed/running/broken state used by --state and --demo renders.</summary>
        public static Snapshot Snapshot(string state)
        {
            string normalized = (state ?? "").ToLowerInvariant();
            var snapshot = new Snapshot
            {
                Valid = true,
                EngineVersion = AppInfo.EngineVersion,
                EngineSource = "demo",
                Browser = Browser()
            };

            if (normalized == "empty" || normalized == "notinstalled")
            {
                snapshot.Installed = false;
                return snapshot;
            }

            snapshot.Installed = true;
            snapshot.Running = normalized != "stopped" && normalized != "off";
            snapshot.Mode = "warp";
            snapshot.ModeLabel = "WARP";
            snapshot.EndpointAddress = "162.159.192.1";
            snapshot.EndpointPort = 2408;
            snapshot.FragPort = 1081;
            snapshot.SingBoxRunning = snapshot.Running;
            snapshot.SingBoxPid = 4812;
            snapshot.TunPresent = snapshot.Running;
            snapshot.TunStatus = snapshot.Running ? "Up" : "Down";
            snapshot.TunName = "NetCord";
            snapshot.DnsChecked = true;
            snapshot.InternetChecked = true;
            snapshot.HealLastRun = DateTime.Now.AddMinutes(-23).ToString("yyyy-MM-dd HH:mm:ss");
            snapshot.HealStatus = "healthy";

            if (snapshot.Running)
            {
                snapshot.Healthy = true;
                snapshot.TunUp = true;
                snapshot.TunRx = 1048576 + 442368;      // 1.4 MB
                snapshot.TunTx = 8822784;               // 8.4 MB
                snapshot.DnsOk = true;
                snapshot.DnsMs = 42;
                snapshot.DnsDetail = "1.1.1.1 DoH OK";
                snapshot.InternetOk = true;
                snapshot.InternetMs = 84;
                snapshot.InternetDetail = "tünel üzerinden";
                snapshot.PublicIp = "185.241.44.19";
            }
            else
            {
                snapshot.DnsOk = true;
                snapshot.DnsMs = 38;
                snapshot.DnsDetail = "1.1.1.1 DoH OK";
                snapshot.InternetOk = true;
                snapshot.InternetMs = 22;
                snapshot.PublicIp = "88.230.114.7";
                snapshot.HealStatus = null;
                snapshot.HealLastRun = null;
            }

            if (normalized == "broken")
            {
                snapshot.Running = true;
                snapshot.Healthy = false;
                snapshot.SingBoxRunning = true;
                snapshot.TunPresent = true;
                snapshot.TunUp = false;
                snapshot.TunStatus = "Down";
                snapshot.DnsOk = false;
                snapshot.DnsMs = 0;
                snapshot.DnsDetail = "çözümlenemedi";
                snapshot.InternetOk = false;
                snapshot.InternetMs = 0;
                snapshot.InternetDetail = "erişilemiyor";
                snapshot.HealStatus = "failed";
                snapshot.WarpcordRunning = true;
                snapshot.WarpcordTasks.Add("DiscordOnlyTunnel");
            }

            return snapshot;
        }

        /// <summary>A believable install log for the İşlem tab (demo renders only).</summary>
        public static string[] LogLines()
        {
            return new[]
            {
                "=== NetCord kurulumu · 1.0.0 ===",
                "===> Varsayılan tarayıcı tespit ediliyor",
                "[ OK ] Brave · brave.exe · D:\\Brave\\BraveSoftware\\Brave-Browser\\Application\\brave.exe",
                "===> WARP hesabı denetleniyor",
                "[ OK ] Ücretsiz WARP cihazı hazır (account.json)",
                "===> Uçlar deneniyor (4 aday)",
                "[ OK ] 162.159.192.1:2408 · 62 ms",
                "[!] 188.114.96.1:2408 yanıt vermedi, atlandı",
                "===> Tünel yapılandırması yazılıyor",
                "[ OK ] config.json · TUN NetCord · DoH 1.1.1.1",
                "===> Tünel başlatılıyor",
                "[ OK ] sing-box çalışıyor · PID 4812",
                "[ OK ] NetCord adaptörü ayakta · 172.19.0.1/30",
                "[ OK ] Kapsam: brave.exe + NetCord.exe tünellenir, geri kalan doğrudan",
                "--- Doğrulama ---",
                "[ OK ] Tünel sağlıklı · DNS temiz · 84 ms",
                "[ OK ] Koruyucu görev NetCordHeal kaydedildi (5 dk)"
            };
        }
    }
}
