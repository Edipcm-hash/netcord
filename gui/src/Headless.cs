using System;
using System.Threading;

namespace NetCord
{
    /// <summary>
    /// Runs one action without the window and streams its output to the console.
    /// This is the path the GUI uses for the same scripts, so it doubles as an
    /// end-to-end check of the PowerShell plumbing.
    /// </summary>
    internal static class Headless
    {
        public static int RunAction(string name)
        {
            ConsoleIo.UseUtf8();

            ActionKind kind = Actions.Parse(name, ActionKind.Status);
            var settings = Settings.Load();

            string browser = null;
            if (kind == ActionKind.Connect)
            {
                BrowserInfo info = Prober.DetectAsync(null, 15000).GetAwaiter().GetResult();
                if (!info.Ok || string.IsNullOrEmpty(info.Exe))
                {
                    Console.Error.WriteLine("Tarayıcı tespit edilemedi: " +
                                            (info.Detail ?? info.Reason ?? "bilinmiyor"));
                    return 4;
                }
                browser = info.Exe;
                Console.WriteLine("tarayıcı: " + info.Name + " · " + info.Exe);
            }

            ActionSpec spec = Actions.Build(kind, settings, browser, false);

            Console.WriteLine("NetCord · " + spec.Title + " (başsız)");
            if (spec.Script == null)
            {
                Console.Error.WriteLine("Betik bulunamadı: " + spec.MissingRelative +
                                        " (klasör: " + (Paths.RepoRoot ?? "?") + ")");
                return 2;
            }
            if (Actions.NeedsAdmin(kind) && !Elevation.IsAdmin)
            {
                Console.Error.WriteLine("Yönetici hakları gerekiyor.");
                return 3;
            }

            Console.WriteLine("$ " + System.IO.Path.GetFileName(spec.Script) + " " + spec.Switches);
            Console.WriteLine();

            var done = new ManualResetEventSlim(false);
            int exitCode = -1;
            var runner = new Runner();
            runner.Line += delegate(LogLine line) { Console.WriteLine(Decorate(line)); };
            runner.Finished += delegate(int code, TimeSpan elapsed)
            {
                exitCode = code;
                done.Set();
            };

            if (!runner.Start(spec.Script, spec.Switches, Paths.RepoRoot ?? Paths.InstallDir))
            {
                Console.Error.WriteLine("Başlatılamadı.");
                return 4;
            }

            if (!done.Wait(TimeSpan.FromMinutes(15)))
            {
                Console.Error.WriteLine("Zaman aşımı.");
                runner.Cancel();
                return 5;
            }

            Console.WriteLine();
            Console.WriteLine("çıkış kodu: " + exitCode);
            return exitCode;
        }

        private static string Decorate(LogLine line)
        {
            switch (line.Kind)
            {
                case LogKind.Ok: return "  [ok]   " + line.Text;
                case LogKind.Error: return "  [hata] " + line.Text;
                case LogKind.Warn: return "  [uyar] " + line.Text;
                case LogKind.Step: return "  ==>    " + line.Text;
                default: return "         " + line.Text;
            }
        }
    }
}
