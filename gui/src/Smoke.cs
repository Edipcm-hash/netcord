using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace NetCord
{
    /// <summary>
    /// Headless self-check: parses the XAML, loads the assets, resolves the engine
    /// scripts and checks the plumbing. Exit code 0 means the GUI itself is healthy
    /// (a missing tunnel or browser is reported, never required).
    /// </summary>
    internal static class Smoke
    {
        private static int _failures;

        public static int Run()
        {
            ConsoleIo.UseUtf8();

            Console.WriteLine("NetCord " + AppInfo.Version + " · duman testi");
            Console.WriteLine();

            var app = new Application();

            Check("tema XAML", delegate
            {
                app.Resources.MergedDictionaries.Add(Xaml.Load<ResourceDictionary>("NetCord.Theme.xaml"));
            });
            Check("pencere XAML", delegate { Xaml.Load<Grid>("NetCord.MainWindow.xaml"); });
            Check("ayarlar XAML", delegate { Xaml.Load<Grid>("NetCord.SettingsWindow.xaml"); });
            Check("logo (256/64/32)", delegate
            {
                if (Assets.Logo256.PixelWidth != 256) throw new Exception("256 px logo okunamadı");
                if (Assets.Logo64.PixelWidth != 64) throw new Exception("64 px logo okunamadı");
                if (Assets.Logo32.PixelWidth != 32) throw new Exception("32 px logo okunamadı");
            });
            Check("tarayıcı simgesi (yedek)", delegate
            {
                if (BrowserIcon.Fallback == null) throw new Exception("yedek simge üretilemedi");
            });
            Check("motor (klasör veya gömülü)", delegate
            {
                if (Paths.RepoRoot == null) throw new Exception("engine\\netcord-core.ps1 yok ve gömülü motor açılamadı");
                if (Paths.IsEmbedded && !Engine.IsComplete(Paths.RepoRoot))
                    throw new Exception("gömülü motor eksik: " + Paths.RepoRoot);
            });
            Check("betikler", delegate
            {
                if (Paths.CoreScript == null) throw new Exception("netcord-core.ps1 yok");
                if (Paths.DetectScript == null) throw new Exception("detect.ps1 yok");
                if (Paths.StatusScript == null) throw new Exception("status.ps1 yok");
                if (Paths.InstallScript == null) throw new Exception("install.ps1 yok");
                if (Paths.RepairScript == null) throw new Exception("repair.ps1 yok");
                if (Paths.DisconnectScript == null) throw new Exception("disconnect.ps1 yok");
                if (Paths.HealScript == null) throw new Exception("heal.ps1 yok");
                if (Paths.UninstallScript == null) throw new Exception("uninstall.ps1 yok");
            });
            Check("PowerShell", delegate
            {
                if (!File.Exists(Paths.PowerShell)) throw new Exception(Paths.PowerShell);
            });
            Check("ayarlar (yaz/oku)", delegate
            {
                string probe = Path.Combine(Path.GetTempPath(),
                    "netcord-smoke-" + Guid.NewGuid().ToString("N") + ".json");
                File.WriteAllText(probe, "{\"mode\":\"dpi\",\"autoHeal\":false,\"width\":1000}");
                object node = Json.Node(probe);
                File.Delete(probe);
                if (Json.Str(node, "mode") != "dpi" || Json.Bool(node, true, "autoHeal"))
                    throw new Exception("JSON okunamadı");
            });
            Check("durum JSON", delegate
            {
                Snapshot snapshot = Prober.ParseStatus(
                    "{\"installed\":true,\"running\":true,\"healthy\":true,\"mode\":\"warp\"," +
                    "\"tun\":{\"name\":\"NetCord\",\"present\":true,\"status\":\"Up\"}}");
                if (!snapshot.Installed || !snapshot.Running || !snapshot.TunUp)
                    throw new Exception("durum ayrıştırılamadı");
            });
            Check("tespit JSON", delegate
            {
                BrowserInfo info = Prober.ParseDetect(
                    "{\"ok\":true,\"name\":\"Brave\",\"family\":\"brave\"," +
                    "\"exe\":\"C:\\\\Brave\\\\brave.exe\"}");
                if (!info.Ok || info.Name != "Brave") throw new Exception("tespit ayrıştırılamadı");
            });

            Info("kaynak", (Paths.IsEmbedded ? "gömülü motor" : "klasör") + " · " + (Paths.RepoRoot ?? "—"));
            Info("ayarlar", Paths.SettingsPath);
            Info("yönetici", Elevation.IsAdmin ? "evet" : "hayır");
            Info("kurulum", Paths.Installed ? "C:\\ProgramData\\NetCord var" : "kurulu değil");
            Info("imza", Signature.Read("").Signed ? "imzalı" : "imzasız");
            Info("SAC", SmartAppControl.Name(SmartAppControl.Read()));

            Console.WriteLine();
            Console.WriteLine(_failures == 0
                ? "SONUC: arayüz hazır."
                : "SONUC: " + _failures + " kontrol başarısız.");
            return _failures == 0 ? 0 : 1;
        }

        private static void Check(string name, Action action)
        {
            try
            {
                action();
                Console.WriteLine("  [ OK ] " + name);
            }
            catch (Exception ex)
            {
                _failures++;
                Console.WriteLine("  [FAIL] " + name + " -> " + ex.Message);
            }
        }

        private static void Info(string name, string value)
        {
            Console.WriteLine("  [ -- ] " + name.PadRight(10) + " " + value);
        }
    }
}
