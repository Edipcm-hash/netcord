using System;
using System.IO;

namespace NetCord
{
    /// <summary>
    /// Everything the GUI needs to know about where NetCord lives. The engine is
    /// used from the repo when it is found walking up from the exe; otherwise the
    /// copy embedded in this exe (see <see cref="Engine"/>) is unpacked and used.
    /// </summary>
    internal static class Paths
    {
        private const string InstallDirPath = @"C:\ProgramData\NetCord";
        private const string CoreRelative = @"engine\netcord-core.ps1";

        private static string _repo;
        private static string _source;
        private static bool _forceEmbedded;

        /// <summary>C:\ProgramData\NetCord — tunnel binaries, state and logs.</summary>
        public static string InstallDir
        {
            get { return InstallDirPath; }
        }

        /// <summary>The repo root (netcord\) or, in single-file mode, the unpacked engine root.</summary>
        public static string RepoRoot
        {
            get
            {
                if (_repo == null) _repo = DetectRepo();
                return _repo;
            }
        }

        /// <summary>"repo" (a real netcord\ folder) or "engine" (unpacked from this exe).</summary>
        public static string Source
        {
            get
            {
                string ignored = RepoRoot;
                if (ignored == null) return null;
                return _source;
            }
        }

        public static bool IsEmbedded
        {
            get { return Source == "engine"; }
        }

        /// <summary>--repo &lt;dir&gt;: accept the netcord root or the engine folder itself.</summary>
        public static void OverrideRepo(string path)
        {
            string normalized = NormalizeRepo(path);
            if (normalized != null)
            {
                _repo = normalized;
                _source = "repo";
            }
        }

        private static string NormalizeRepo(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            try
            {
                string full = Path.GetFullPath(path).TrimEnd('\\');
                if (File.Exists(Path.Combine(full, CoreRelative))) return full;
                // the caller pointed at netcord\engine
                if (File.Exists(Path.Combine(full, "netcord-core.ps1")))
                {
                    string parent = Path.GetDirectoryName(full);
                    if (parent != null && File.Exists(Path.Combine(parent, CoreRelative))) return parent;
                }
            }
            catch
            {
                // a bad --repo is ignored; detection still runs
            }
            return null;
        }

        /// <summary>Ignore any real repo and use the engine embedded in the exe (tests, troubleshooting).</summary>
        public static void ForceEmbedded()
        {
            _forceEmbedded = true;
            _repo = null;
            _source = null;
        }

        private static string DetectRepo()
        {
            if (!_forceEmbedded)
            {
                // dist\NetCord.exe -> netcord\ (the folder that holds engine\)
                var dir = new DirectoryInfo(AppDir);
                for (int depth = 0; dir != null && depth < 8; depth++, dir = dir.Parent)
                {
                    if (IsRepo(dir.FullName))
                    {
                        _source = "repo";
                        return dir.FullName;
                    }
                }

                // the installer records the folder it was installed from
                string recorded = Json.Str(Json.Node(StatePath), "repoPath");
                string normalized = NormalizeRepo(recorded);
                if (normalized != null)
                {
                    _source = "repo";
                    return normalized;
                }
            }

            // the engine embedded in this exe: a lone NetCord.exe still works
            string engine = Engine.TryEnsure();
            if (engine != null)
            {
                _source = "engine";
                return engine;
            }

            _source = null;
            return null;
        }

        public static bool IsRepo(string dir)
        {
            return !string.IsNullOrEmpty(dir) && File.Exists(System.IO.Path.Combine(dir, CoreRelative));
        }

        /// <summary>Repo-relative script; null when the engine is missing that file.</summary>
        public static string Script(string repoRelative)
        {
            string repo = RepoRoot;
            if (repo == null) return null;
            string candidate = System.IO.Path.Combine(repo, repoRelative);
            return File.Exists(candidate) ? candidate : null;
        }

        public static string CoreScript { get { return Script(@"engine\netcord-core.ps1"); } }
        public static string DetectScript { get { return Script(@"engine\detect.ps1"); } }
        public static string InstallScript { get { return Script(@"engine\install.ps1"); } }
        public static string DisconnectScript { get { return Script(@"engine\disconnect.ps1"); } }
        public static string StatusScript { get { return Script(@"engine\status.ps1"); } }
        public static string RepairScript { get { return Script(@"engine\repair.ps1"); } }
        public static string UninstallScript { get { return Script(@"engine\uninstall.ps1"); } }
        public static string HealScript { get { return Script(@"engine\heal.ps1"); } }

        public static string StatePath { get { return System.IO.Path.Combine(InstallDir, "state.json"); } }
        public static string HealStatePath { get { return System.IO.Path.Combine(InstallDir, "heal-state.json"); } }
        public static string HealLogPath { get { return System.IO.Path.Combine(InstallDir, "heal.log"); } }
        public static string TunnelLogPath { get { return System.IO.Path.Combine(InstallDir, "tunnel.log"); } }
        public static string InstallLogPath { get { return System.IO.Path.Combine(InstallDir, "install.log"); } }
        public static string FragLogPath { get { return System.IO.Path.Combine(InstallDir, "frag.log"); } }
        public static string ConfigPath { get { return System.IO.Path.Combine(InstallDir, "config.json"); } }

        public static bool Installed { get { return Directory.Exists(InstallDir); } }

        /// <summary>%LOCALAPPDATA%\NetCord — preferences, crash log and the unpacked engine.</summary>
        public static string AppDataDir
        {
            get
            {
                return System.IO.Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NetCord");
            }
        }

        /// <summary>The folder the exe lives in (portable mode, embedded engine).</summary>
        public static string AppDir
        {
            get { return AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\'); }
        }

        private static bool? _portable;

        /// <summary>Portable: settings and the engine live next to the exe ("portable.txt").</summary>
        public static bool IsPortable
        {
            get
            {
                if (_portable.HasValue) return _portable.Value;
                bool portable = false;
                try { portable = File.Exists(System.IO.Path.Combine(AppDir, "portable.txt")); }
                catch { }
                _portable = portable;
                return portable;
            }
        }

        public static string SettingsPath
        {
            get
            {
                return IsPortable
                    ? System.IO.Path.Combine(AppDir, "ui.json")
                    : System.IO.Path.Combine(AppDataDir, "ui.json");
            }
        }

        public static string CrashLogPath
        {
            get
            {
                return IsPortable
                    ? System.IO.Path.Combine(AppDir, "crash.log")
                    : System.IO.Path.Combine(AppDataDir, "crash.log");
            }
        }

        /// <summary>Where the embedded engine is unpacked to, one folder per version.</summary>
        public static string EngineParentDir
        {
            get
            {
                return IsPortable
                    ? System.IO.Path.Combine(AppDir, "engine")
                    : System.IO.Path.Combine(AppDataDir, "engine");
            }
        }

        public static string PowerShell
        {
            get
            {
                string exe = System.IO.Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                    @"System32\WindowsPowerShell\v1.0\powershell.exe");
                return File.Exists(exe) ? exe : "powershell.exe";
            }
        }
    }
}
