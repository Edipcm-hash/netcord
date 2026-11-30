using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;

namespace NetCord
{
    /// <summary>
    /// Pure-logic checks that need no window, no tunnel and no admin rights.
    /// Exit code 0 means everything passed.
    /// </summary>
    internal static class SelfTest
    {
        private static int _failures;
        private static int _checks;

        public static int Run()
        {
            ConsoleIo.UseUtf8();

            Console.WriteLine("NetCord " + AppInfo.Version + " · selftest");
            Console.WriteLine();

            JsonChecks();
            VersionChecks();
            LanguageChecks();
            ActionChecks();
            CliChecks();
            LogChecks();
            StatusChecks();
            DetectChecks();
            EngineChecks();
            PathChecks();

            Console.WriteLine();
            Console.WriteLine(_failures == 0
                ? "SONUC: " + _checks + " kontrol gecti."
                : "SONUC: " + _failures + "/" + _checks + " kontrol basarisiz.");
            return _failures == 0 ? 0 : 1;
        }

        private static void JsonChecks()
        {
            Console.WriteLine("json");
            object node = Json.Parse("{\"a\":{\"b\":\"x\"},\"n\":3,\"f\":true,\"arr\":[1,2],\"e\":\"\"}");
            Check("nested string", Json.Str(node, "a", "b") == "x");
            Check("int", Json.Int(node, 0, "n") == 3);
            Check("bool", Json.Bool(node, false, "f"));
            Check("missing key is null", Json.Str(node, "a", "nope") == null);
            Check("missing int uses fallback", Json.Int(node, 42, "nope") == 42);
            IList<object> list = Json.List(node, "arr");
            Check("array length", list != null && list.Count == 2);
            Check("empty string stays empty", Json.Str(node, "e") == "");
            Check("broken json is null", Json.Parse("{oops") == null);
            Check("json with prefix noise", Json.Str(Json.Parse("x{\"k\":1}"), "k") == "1");
        }

        private static void VersionChecks()
        {
            Console.WriteLine("surum");
            Check("equal", VersionUtil.Compare("1.0.0", "1.0.0") == 0);
            Check("minor newer", VersionUtil.Compare("1.1.0", "1.0.9") > 0);
            Check("old is older", VersionUtil.Compare("0.9.9", "1.0.0") < 0);
            Check("leading v ignored", VersionUtil.Compare("v1.0.0", "1.0.0") == 0);
            Check("short form", VersionUtil.Compare("1", "1.0.0") == 0);
        }

        private static void LanguageChecks()
        {
            Console.WriteLine("dil");
            string previous = L10n.Lang;
            L10n.Lang = "tr";
            Check("turkish passthrough", L10n.T("Onar") == "Onar");
            L10n.Lang = "en";
            Check("english lookup", L10n.T("Onar") == "Repair");
            Check("connect lookup", L10n.T("Bağlan") == "Connect");
            Check("disconnect lookup", L10n.T("Bağlantıyı Kes") == "Disconnect");
            Check("unknown falls back", L10n.T("bilinmeyen metin") == "bilinmeyen metin");
            Check("phrase replace", L10n.P("Tarayıcı: Brave") == "Browser: Brave");
            Check("longer phrase wins", L10n.P("Son onarım") == "Last repair");
            Check("phrase keeps english", L10n.P("running") == "running");

            string[] required =
            {
                "Tarayıcıya özel tünel", "Kur ve Bağlan", "Bağlan", "Bağlantıyı Kes",
                "Onar", "Durum", "Tanı", "Tünel trafiği", "Son onarım", "CANLI DURUM",
                "VARSAYILAN TARAYICI", "Yeniden tespit et", "Ayarlar", "Dış IP",
                "Tespit edildi", "Bulunamadı", "Çalışıyor…", "KURULU DEĞİL",
                "Bağlandıktan sonra sekmeleri yenile (Ctrl+F5)."
            };
            int untranslated = 0;
            foreach (string key in required)
            {
                if (L10n.T(key) == key && L10n.P(key) == key) untranslated++;
            }
            Check("ui strings have english", untranslated == 0);
            if (untranslated > 0) Console.WriteLine("    eksik ceviri: " + untranslated);
            L10n.Lang = previous;
        }

        private static void ActionChecks()
        {
            Console.WriteLine("islemler");
            var settings = new Settings();
            foreach (ActionKind kind in Enum.GetValues(typeof(ActionKind)))
            {
                ActionSpec spec = Actions.Build(kind, settings, @"C:\Brave\brave.exe", false);
                Check(kind + " has title", !string.IsNullOrEmpty(spec.Title));
                Check(kind + " has switches", spec.Switches != null);
                Check(kind + " has missing hint", !string.IsNullOrEmpty(spec.MissingRelative));
                Check(kind + " name round trip", Actions.Parse(Actions.Name(kind), ActionKind.Status) == kind);
                Check(kind + " no elevation flag", spec.Switches.Contains("-NoElevate"));
            }
            ActionSpec connect = Actions.Build(ActionKind.Connect, settings, @"C:\Brave\brave.exe", false);
            Check("connect carries browser", connect.Switches.Contains("-Browser \"C:\\Brave\\brave.exe\""));
            Check("connect carries mode", connect.Switches.Contains("-Mode auto"));
            settings.Mode = "dpi";
            Check("connect honours mode", Actions.Build(ActionKind.Connect, settings, "x", false)
                .Switches.Contains("-Mode dpi"));
            Check("status needs no admin", !Actions.NeedsAdmin(ActionKind.Status));
            Check("connect needs admin", Actions.NeedsAdmin(ActionKind.Connect));
            Check("disconnect needs admin", Actions.NeedsAdmin(ActionKind.Disconnect));
            Check("install alias", Actions.Parse("install", ActionKind.Status) == ActionKind.Connect);
            Check("heal alias", Actions.Parse("heal", ActionKind.Status) == ActionKind.Repair);
        }

        private static void CliChecks()
        {
            Console.WriteLine("komut satiri");
            CliOptions parsed = CliOptions.Parse(new[]
            {
                "--render", "out.png", "--size", "1000x760", "--demo", "--state", "broken", "--engine"
            });
            Check("render path", parsed.Render == "out.png");
            Check("size width", Math.Abs(parsed.RenderWidth - 1000) < 0.5);
            Check("size height", Math.Abs(parsed.RenderHeight - 760) < 0.5);
            Check("demo flag", parsed.Demo);
            Check("state flag", parsed.PreviewState == "broken");
            Check("engine flag", parsed.UseEmbeddedEngine);

            CliOptions settings = CliOptions.Parse(new[] { "--settings", "s.png" });
            Check("settings render path", settings.SettingsRender == "s.png");

            CliOptions exec = CliOptions.Parse(new[] { "--exec", "status" });
            Check("exec action", exec.ExecAction == "status");

            bool threw = false;
            try { CliOptions.Parse(new[] { "--render" }); }
            catch (ArgumentException) { threw = true; }
            Check("missing value throws", threw);
        }

        private static void LogChecks()
        {
            Console.WriteLine("gunluk");
            Check("ok line", Runner.Classify("03:00 [ OK ] bir sey") == LogKind.Ok);
            Check("error line", Runner.Classify("[!] HATA oldu") == LogKind.Error);
            Check("warn line", Runner.Classify("UYARI: dikkat") == LogKind.Warn);
            Check("header line", Runner.Classify("--- Dogrulama ---") == LogKind.Header);
            Check("step line", Runner.Classify("===> uclar deneniyor") == LogKind.Step);
            Check("plain line", Runner.Classify("outbound/direct[direct] connection") == LogKind.Info);
        }

        private static void StatusChecks()
        {
            Console.WriteLine("durum");
            const string json =
                "{\"engineVersion\":\"1.0.0\",\"installed\":true,\"running\":true,\"healthy\":true," +
                "\"mode\":\"warp\",\"modeLabel\":\"WARP\",\"endpoint\":{\"address\":\"162.159.192.1\",\"port\":2408}," +
                "\"fragPort\":1081,\"browser\":{\"ok\":true,\"name\":\"Brave\",\"family\":\"brave\"," +
                "\"exe\":\"D:\\\\Brave\\\\brave.exe\"},\"singBox\":{\"running\":true,\"pid\":4812}," +
                "\"frag\":{\"running\":false},\"tun\":{\"name\":\"NetCord\",\"present\":true,\"status\":\"Up\"," +
                "\"rxBytes\":2048,\"txBytes\":1048576},\"dns\":{\"ok\":true,\"ms\":42,\"detail\":\"1.1.1.1 DoH OK\"}," +
                "\"internet\":{\"ok\":true,\"ms\":84,\"detail\":\"ok\"},\"publicIp\":\"1.2.3.4\"," +
                "\"heal\":{\"lastRun\":\"2026-11-30 03:40:00\",\"status\":\"healthy\",\"lastRepair\":\"\"}," +
                "\"warpcord\":{\"running\":true,\"tasks\":[\"DiscordOnlyTunnel\"]}}";

            Snapshot snapshot = Prober.ParseStatus(json);
            Check("valid", snapshot.Valid);
            Check("installed", snapshot.Installed);
            Check("running", snapshot.Running);
            Check("healthy", snapshot.Healthy);
            Check("mode label", snapshot.ModeName == "WARP");
            Check("endpoint", snapshot.EndpointAddress == "162.159.192.1" && snapshot.EndpointPort == 2408);
            Check("frag port", snapshot.FragPort == 1081);
            Check("browser", snapshot.Browser != null && snapshot.Browser.Name == "Brave");
            Check("sing-box pid", snapshot.SingBoxRunning && snapshot.SingBoxPid == 4812);
            Check("tun up", snapshot.TunPresent && snapshot.TunUp);
            Check("tun bytes", snapshot.TunRx == 2048 && snapshot.TunTx == 1048576);
            Check("dns", snapshot.DnsChecked && snapshot.DnsOk && snapshot.DnsMs == 42);
            Check("internet", snapshot.InternetOk && snapshot.InternetMs == 84);
            Check("ip", snapshot.PublicIp == "1.2.3.4");
            Check("heal", snapshot.HealStatus == "healthy");
            Check("warpcord", snapshot.WarpcordRunning && snapshot.WarpcordTasks.Count == 1);

            Snapshot empty = Prober.ParseStatus("{\"installed\":false}");
            Check("not installed parses", empty.Valid && !empty.Installed);
            Check("garbage is invalid", !Prober.ParseStatus("not json at all").Valid);
            Check("empty is invalid", !Prober.ParseStatus("").Valid);
        }

        private static void DetectChecks()
        {
            Console.WriteLine("tespit");
            BrowserInfo ok = Prober.ParseDetect(
                "{\"ok\":true,\"name\":\"Brave\",\"family\":\"brave\"," +
                "\"exe\":\"D:\\\\Brave\\\\brave.exe\",\"progId\":\"BraveHTML.X\"," +
                "\"source\":\"url-association\",\"candidates\":[{\"name\":\"Brave\",\"family\":\"brave\"," +
                "\"exe\":\"D:\\\\Brave\\\\brave.exe\"}]}");
            Check("ok", ok.Ok);
            Check("name", ok.Name == "Brave");
            Check("family", ok.Family == "brave");
            Check("exe", ok.Exe == @"D:\Brave\brave.exe");
            Check("progId", ok.ProgId == "BraveHTML.X");
            Check("candidates", ok.Candidates.Count == 1 && ok.Candidates[0].Name == "Brave");

            BrowserInfo bad = Prober.ParseDetect(
                "{\"ok\":false,\"reason\":\"no-default-browser\",\"detail\":\"yok\",\"candidates\":[]}");
            Check("failure parsed", !bad.Ok && bad.Reason == "no-default-browser");
            Check("failure detail", bad.Detail == "yok");
            Check("broken detect is failed", !Prober.ParseDetect("{oops").Ok);
        }

        private static void EngineChecks()
        {
            Console.WriteLine("motor");
            string[] expected = Engine.ExpectedResources().ToArray();
            Check("expects nine engine files", expected.Length == 9);
            var embedded = new HashSet<string>(
                typeof(Engine).Assembly.GetManifestResourceNames(), StringComparer.Ordinal);
            int missing = expected.Count(name => !embedded.Contains(name));
            Check("all engine files embedded", missing == 0);
            if (missing > 0)
                Console.WriteLine("    eksik: " + string.Join(", ",
                    expected.Where(n => !embedded.Contains(n)).ToArray()));

            foreach (string resource in expected)
            {
                Check("resource " + resource, embedded.Contains(resource));
            }
        }

        private static void PathChecks()
        {
            Console.WriteLine("kaynak");
            string root = Paths.RepoRoot;
            Check("engine or repo found", root != null);
            Check("core script", Paths.CoreScript != null);
            Check("install script", Paths.InstallScript != null);
            Check("detect script", Paths.DetectScript != null);
            Check("status script", Paths.StatusScript != null);
            Check("repair script", Paths.RepairScript != null);
            Check("disconnect script", Paths.DisconnectScript != null);
            Check("heal script", Paths.HealScript != null);
            Check("uninstall script", Paths.UninstallScript != null);
            Check("powershell present", System.IO.File.Exists(Paths.PowerShell));
            Check("settings path is absolute", System.IO.Path.IsPathRooted(Paths.SettingsPath));
            Check("install dir", Paths.InstallDir == @"C:\ProgramData\NetCord");
            Check("source known", Paths.Source == "repo" || Paths.Source == "engine");
        }

        private static void Check(string name, bool ok)
        {
            _checks++;
            if (ok)
            {
                Console.WriteLine("  [ok]   " + name);
                return;
            }
            _failures++;
            Console.WriteLine("  [FAIL] " + name);
        }
    }
}
