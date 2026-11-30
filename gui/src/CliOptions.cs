using System;
using System.Globalization;

namespace NetCord
{
    /// <summary>Command line of the GUI itself.</summary>
    internal sealed class CliOptions
    {
        public string Render;
        public double RenderScale = 1;
        public double RenderWidth;
        public double RenderHeight;
        public string SettingsRender;
        public bool Smoke;
        public bool SelfTest;
        public string RepoRoot;
        public bool Demo;
        public string RunAction;
        public string PreviewState;
        public string ExecAction;
        public bool UseEmbeddedEngine;
        public bool Help;

        public static CliOptions Parse(string[] args)
        {
            var options = new CliOptions();
            for (int i = 0; i < args.Length; i++)
            {
                string arg = args[i];
                switch ((arg ?? "").ToLowerInvariant())
                {
                    case "--render":
                        options.Render = Next(args, ref i, "--render");
                        break;
                    case "--scale":
                        options.RenderScale = ToDouble(Next(args, ref i, "--scale"), 1);
                        break;
                    case "--size":
                        {
                            string size = Next(args, ref i, "--size");
                            string[] parts = (size ?? "").Split('x', 'X');
                            if (parts.Length == 2)
                            {
                                options.RenderWidth = ToDouble(parts[0], 0);
                                options.RenderHeight = ToDouble(parts[1], 0);
                            }
                            else throw new ArgumentException("--size WxH biçiminde olmalı, örn: 1000x760");
                        }
                        break;
                    case "--settings":
                        options.SettingsRender = Next(args, ref i, "--settings");
                        break;
                    case "--selftest":
                        options.SelfTest = true;
                        break;
                    case "--smoke":
                        options.Smoke = true;
                        break;
                    case "--repo":
                        options.RepoRoot = Next(args, ref i, "--repo");
                        break;
                    case "--demo":
                        options.Demo = true;
                        break;
                    case "--run":
                        options.RunAction = Next(args, ref i, "--run");
                        break;
                    case "--state":
                        options.PreviewState = Next(args, ref i, "--state");
                        break;
                    case "--exec":
                        options.ExecAction = Next(args, ref i, "--exec");
                        break;
                    case "--engine":
                        options.UseEmbeddedEngine = true;
                        break;
                    case "--help":
                    case "-h":
                    case "/?":
                        options.Help = true;
                        break;
                }
            }
            return options;
        }

        private static string Next(string[] args, ref int index, string name)
        {
            if (index + 1 >= args.Length) throw new ArgumentException(name + " bir değer bekliyor");
            index++;
            return args[index];
        }

        private static double ToDouble(string text, double fallback)
        {
            double value;
            if (double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out value)) return value;
            return fallback;
        }

        public static string Usage()
        {
            return "NetCord arayüzü " + AppInfo.Version + "\n" +
                   "  NetCord.exe                      arayüzü aç\n" +
                   "  NetCord.exe --smoke              kendi kendini test et (konsol)\n" +
                   "  NetCord.exe --selftest           saf mantık kontrolleri (konsol)\n" +
                   "  NetCord.exe --render <png>       arayüzü PNG olarak çiz (belge/görsel test)\n" +
                   "      --size 1000x760 --scale 1 --demo --state empty|running|broken\n" +
                   "  NetCord.exe --settings <png>     ayarlar penceresini PNG olarak çiz\n" +
                   "  NetCord.exe --exec <işlem>       arayüzsüz çalıştır: connect|disconnect|status|repair|uninstall\n" +
                   "  NetCord.exe --run <işlem>        yükseltilmiş kopyanın açılışta çalıştıracağı işlem\n" +
                   "      --repo <klasör>              netcord klasörünü elle göster\n" +
                   "      --engine                     gömülü motoru kullan (varsa klasörü yok say)\n";
        }
    }

    /// <summary>UTF-8 console output for the headless modes (help, smoke, exec).</summary>
    internal static class ConsoleIo
    {
        private static bool _done;

        public static void UseUtf8()
        {
            if (_done) return;
            _done = true;
            try
            {
                var stdout = new System.IO.StreamWriter(
                    Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false));
                stdout.AutoFlush = true;
                Console.SetOut(stdout);

                var stderr = new System.IO.StreamWriter(
                    Console.OpenStandardError(), new System.Text.UTF8Encoding(false));
                stderr.AutoFlush = true;
                Console.SetError(stderr);
            }
            catch
            {
                // encoding is cosmetic; keep the default writer
            }
        }
    }

    /// <summary>
    /// Single instance guard. The first instance owns the named mutex and waits on
    /// a named event; a second launch signals that event instead of opening another
    /// window, so the running window comes to the front.
    /// </summary>
    internal static class SingleInstance
    {
        private const string MutexName = @"Local\NetCord.Gui.1";
        private const string EventName = @"Local\NetCord.Gui.Focus";

        private static System.Threading.Mutex _mutex;
        private static bool _owned;
        private static System.Threading.EventWaitHandle _signal;
        private static System.Threading.Thread _listener;
        private static volatile bool _stopping;

        public static bool Acquire()
        {
            try
            {
                bool created;
                _mutex = new System.Threading.Mutex(true, MutexName, out created);
                _owned = created;

                bool createdEvent;
                _signal = new System.Threading.EventWaitHandle(
                    false, System.Threading.EventResetMode.AutoReset, EventName, out createdEvent);
                return created;
            }
            catch
            {
                return true;
            }
        }

        public static void ListenForFocus(Action onFocus)
        {
            if (_signal == null) return;
            _stopping = false;
            _listener = new System.Threading.Thread(delegate()
            {
                while (!_stopping)
                {
                    if (!_signal.WaitOne(600)) continue;
                    if (_stopping) break;
                    try { onFocus(); }
                    catch { }
                }
            });
            _listener.IsBackground = true;
            _listener.Start();
        }

        /// <summary>Lets an already running instance know it should come to the front.</summary>
        public static bool SignalExisting()
        {
            try
            {
                bool created;
                using (var handle = new System.Threading.EventWaitHandle(
                    false, System.Threading.EventResetMode.AutoReset, EventName, out created))
                {
                    handle.Set();
                    return true;
                }
            }
            catch
            {
                return false;
            }
        }

        public static void Release()
        {
            _stopping = true;
            try { if (_signal != null) _signal.Set(); }
            catch { }
            try { if (_listener != null) _listener.Join(500); }
            catch { }
            if (_signal != null)
            {
                try { _signal.Dispose(); }
                catch { }
                _signal = null;
            }
            if (_mutex != null)
            {
                try { if (_owned) _mutex.ReleaseMutex(); }
                catch { }
                try { _mutex.Dispose(); }
                catch { }
                _mutex = null;
                _owned = false;
            }
            _listener = null;
        }
    }

    internal static class CrashLog
    {
        public static void Write(Exception ex)
        {
            try
            {
                System.IO.Directory.CreateDirectory(Paths.AppDataDir);
                System.IO.File.AppendAllText(Paths.CrashLogPath,
                    "=== " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " ===\r\n" + ex + "\r\n\r\n");
            }
            catch
            {
                // nothing left to do
            }
        }
    }
}
