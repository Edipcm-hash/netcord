using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading.Tasks;

namespace NetCord
{
    /// <summary>One installed browser the engine knows about.</summary>
    internal sealed class BrowserCandidate
    {
        public string Name;
        public string Family;
        public string Exe;
    }

    /// <summary>Result of engine\detect.ps1 -Json (the default browser).</summary>
    internal sealed class BrowserInfo
    {
        public bool Checked;          // detection ran at least once
        public bool Pending;          // detection is in flight
        public bool Ok;
        public string Name;
        public string Family;
        public string Exe;
        public string ProgId;
        public string Reason;
        public string Detail;
        public List<BrowserCandidate> Candidates = new List<BrowserCandidate>();

        public string DisplayName
        {
            get { return string.IsNullOrEmpty(Name) ? "—" : Name; }
        }

        public bool HasExe
        {
            get
            {
                if (string.IsNullOrEmpty(Exe)) return false;
                try { return File.Exists(Exe); }
                catch { return false; }
            }
        }

        public static BrowserInfo Failed(string reason, string detail)
        {
            return new BrowserInfo
            {
                Checked = true,
                Ok = false,
                Reason = reason,
                Detail = detail,
                Name = null,
                Exe = null
            };
        }

        public static BrowserInfo FromSnapshot(Snapshot snapshot)
        {
            if (snapshot == null || snapshot.Browser == null || !snapshot.Browser.Ok) return null;
            return snapshot.Browser;
        }
    }

    /// <summary>The tunnel state as reported by engine\status.ps1 -Json.</summary>
    internal sealed class Snapshot
    {
        public bool Valid;
        public string Error;
        public string EngineVersion;
        public string EngineSource;
        public bool Installed;
        public bool Running;
        public bool Healthy;
        public string Mode = "";
        public string ModeLabel = "";
        public string EndpointAddress;
        public int EndpointPort;
        public int FragPort;
        public BrowserInfo Browser;
        public bool SingBoxRunning;
        public int SingBoxPid;
        public bool FragRunning;
        public string TunName = "NetCord";
        public bool TunPresent;
        public bool TunUp;
        public string TunStatus;
        public long TunRx;
        public long TunTx;
        public bool DnsChecked;
        public bool DnsOk;
        public int DnsMs;
        public string DnsDetail;
        public bool InternetChecked;
        public bool InternetOk;
        public int InternetMs;
        public string InternetDetail;
        public string PublicIp;
        public string HealLastRun;
        public string HealStatus;
        public string HealLastRepair;
        public bool WarpcordRunning;
        public List<string> WarpcordTasks = new List<string>();
        public bool Conflict;
        public bool ChangedDns;

        public bool DpiMode
        {
            get { return string.Equals(Mode, "dpi", StringComparison.OrdinalIgnoreCase); }
        }

        public string ModeName
        {
            get
            {
                if (!string.IsNullOrEmpty(ModeLabel)) return ModeLabel;
                if (string.Equals(Mode, "warp", StringComparison.OrdinalIgnoreCase)) return "WARP";
                if (string.Equals(Mode, "dpi", StringComparison.OrdinalIgnoreCase)) return "DPI";
                return string.IsNullOrEmpty(Mode) ? "—" : Mode.ToUpperInvariant();
            }
        }
    }

    /// <summary>Engine calls: async status polling, browser detection, log tails.</summary>
    internal static class Prober
    {
        private const int FastTimeoutMs = 6000;
        private const int FullTimeoutMs = 25000;

        // ------------------------------------------------------------------ status
        public static Task<Snapshot> StatusAsync(bool fast)
        {
            string script = Paths.StatusScript;
            if (script == null)
            {
                return Task.FromResult(new Snapshot
                {
                    Error = "status.ps1 bulunamadı",
                    EngineVersion = AppInfo.EngineVersion
                });
            }

            return Task.Run(delegate
            {
                try
                {
                    string json = ScriptHost.Run(script, fast ? "-Json -Fast" : "-Json",
                        fast ? FastTimeoutMs : FullTimeoutMs);
                    Snapshot snapshot = ParseStatus(json);
                    snapshot.EngineVersion = snapshot.EngineVersion ?? AppInfo.EngineVersion;
                    return snapshot;
                }
                catch (Exception ex)
                {
                    return new Snapshot { Error = ex.Message };
                }
            });
        }

        internal static Snapshot ParseStatus(string json)
        {
            var snapshot = new Snapshot();
            if (string.IsNullOrEmpty(json))
            {
                snapshot.Error = "durum çıktısı boş";
                return snapshot;
            }

            object node = Json.Parse(json);
            if (node == null)
            {
                snapshot.Error = "durum JSON okunamadı";
                return snapshot;
            }

            snapshot.Valid = true;
            snapshot.EngineVersion = Json.Str(node, "engineVersion");
            snapshot.Installed = Json.Bool(node, false, "installed");
            snapshot.Running = Json.Bool(node, false, "running");
            snapshot.Healthy = Json.Bool(node, false, "healthy");
            snapshot.Mode = Json.Str(node, "mode") ?? "";
            snapshot.ModeLabel = Json.Str(node, "modeLabel") ?? "";
            snapshot.EndpointAddress = Json.Str(node, "endpoint", "address");
            snapshot.EndpointPort = Json.Int(node, 0, "endpoint", "port");
            snapshot.FragPort = Json.Int(node, 0, "fragPort");

            object browser = Json.Get(node, "browser");
            if (browser != null)
            {
                snapshot.Browser = ParseBrowserNode(browser);
            }

            snapshot.SingBoxRunning = Json.Bool(node, false, "singBox", "running");
            snapshot.SingBoxPid = Json.Int(node, 0, "singBox", "pid");
            snapshot.FragRunning = Json.Bool(node, false, "frag", "running");
            snapshot.TunName = Json.Str(node, "tun", "name") ?? "NetCord";
            snapshot.TunPresent = Json.Bool(node, false, "tun", "present");
            snapshot.TunStatus = Json.Str(node, "tun", "status");
            snapshot.TunUp = snapshot.TunPresent &&
                             (snapshot.TunStatus == null ||
                              string.Equals(snapshot.TunStatus, "Up", StringComparison.OrdinalIgnoreCase) ||
                              string.Equals(snapshot.TunStatus, "up", StringComparison.OrdinalIgnoreCase));
            snapshot.TunRx = Json.Long(node, 0, "tun", "rxBytes");
            snapshot.TunTx = Json.Long(node, 0, "tun", "txBytes");

            object dns = Json.Get(node, "dns");
            if (dns != null)
            {
                snapshot.DnsChecked = true;
                snapshot.DnsOk = Json.Bool(node, false, "dns", "ok");
                snapshot.DnsMs = Json.Int(node, 0, "dns", "ms");
                snapshot.DnsDetail = Json.Str(node, "dns", "detail");
            }

            object internet = Json.Get(node, "internet");
            if (internet != null)
            {
                snapshot.InternetChecked = true;
                snapshot.InternetOk = Json.Bool(node, false, "internet", "ok");
                snapshot.InternetMs = Json.Int(node, 0, "internet", "ms");
                snapshot.InternetDetail = Json.Str(node, "internet", "detail");
            }

            snapshot.PublicIp = Json.Str(node, "publicIp");
            snapshot.HealLastRun = Json.Str(node, "heal", "lastRun");
            snapshot.HealStatus = Json.Str(node, "heal", "status");
            snapshot.HealLastRepair = Json.Str(node, "heal", "lastRepair");

            snapshot.WarpcordRunning = Json.Bool(node, false, "warpcord", "running");
            IList<object> tasks = Json.List(node, "warpcord", "tasks");
            if (tasks != null)
            {
                foreach (object task in tasks)
                {
                    string name = task as string;
                    if (name != null) snapshot.WarpcordTasks.Add(name);
                }
            }

            snapshot.Conflict = Json.Bool(node, false, "conflict");
            snapshot.ChangedDns = Json.Bool(node, false, "changedDns");
            return snapshot;
        }

        private static BrowserInfo ParseBrowserNode(object node)
        {
            var browser = new BrowserInfo
            {
                Checked = true,
                Ok = Json.Bool(node, false, "ok"),
                Name = Json.Str(node, "name"),
                Family = Json.Str(node, "family"),
                Exe = Json.Str(node, "exe"),
                ProgId = Json.Str(node, "progId"),
                Reason = Json.Str(node, "reason"),
                Detail = Json.Str(node, "detail")
            };
            return browser;
        }

        // ------------------------------------------------------------------ detect
        public static Task<BrowserInfo> DetectAsync(string exe, int timeoutMs)
        {
            string script = Paths.DetectScript;
            if (script == null)
                return Task.FromResult(BrowserInfo.Failed("engine-missing", "detect.ps1 bulunamadı"));

            string arguments = "-Json" + (string.IsNullOrEmpty(exe) ? "" : " -Exe \"" + exe + "\"");
            int timeout = timeoutMs > 0 ? timeoutMs : 10000;

            return Task.Run(delegate
            {
                try
                {
                    return ParseDetect(ScriptHost.Run(script, arguments, timeout));
                }
                catch (Exception ex)
                {
                    return BrowserInfo.Failed("timeout", ex.Message);
                }
            });
        }

        internal static BrowserInfo ParseDetect(string json)
        {
            if (string.IsNullOrEmpty(json))
                return BrowserInfo.Failed("engine-error", "tespit çıktısı boş");

            object node = Json.Parse(json);
            if (node == null)
                return BrowserInfo.Failed("engine-error", "tespit JSON okunamadı");

            var browser = new BrowserInfo
            {
                Checked = true,
                Ok = Json.Bool(node, false, "ok"),
                Name = Json.Str(node, "name"),
                Family = Json.Str(node, "family"),
                Exe = Json.Str(node, "exe"),
                ProgId = Json.Str(node, "progId"),
                Reason = Json.Str(node, "reason"),
                Detail = Json.Str(node, "detail")
            };

            IList<object> candidates = Json.List(node, "candidates");
            if (candidates != null)
            {
                foreach (object item in candidates)
                {
                    string name = Json.Str(item, "name");
                    if (name == null) continue;
                    browser.Candidates.Add(new BrowserCandidate
                    {
                        Name = name,
                        Family = Json.Str(item, "family"),
                        Exe = Json.Str(item, "exe")
                    });
                }
            }
            return browser;
        }

        // -------------------------------------------------------------------- files
        /// <summary>Last <paramref name="maxLines"/> lines of a log, tolerant of writers.</summary>
        public static string[] Tail(string path, int maxLines)
        {
            if (string.IsNullOrEmpty(path) || maxLines <= 0) return new string[0];
            try
            {
                if (!File.Exists(path)) return new string[0];
                var lines = new List<string>();
                using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read,
                                                   FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(stream, Encoding.UTF8, true))
                {
                    string line;
                    while ((line = reader.ReadLine()) != null)
                    {
                        lines.Add(line);
                        if (lines.Count > maxLines * 4) lines.RemoveRange(0, lines.Count - maxLines * 2);
                    }
                }
                if (lines.Count > maxLines) lines.RemoveRange(0, lines.Count - maxLines);
                return lines.ToArray();
            }
            catch
            {
                return new string[0];
            }
        }

        public static string FormatBytes(long bytes)
        {
            if (bytes <= 0) return "0 B";
            string[] units = { "B", "KB", "MB", "GB", "TB" };
            double value = bytes;
            int unit = 0;
            while (value >= 1024 && unit < units.Length - 1)
            {
                value /= 1024;
                unit++;
            }
            return unit == 0
                ? value.ToString("0", CultureInfo.InvariantCulture) + " " + units[unit]
                : value.ToString(value >= 100 ? "0" : "0.#", CultureInfo.InvariantCulture) + " " + units[unit];
        }
    }
}
