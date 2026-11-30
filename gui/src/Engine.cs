using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;

namespace NetCord
{
    /// <summary>
    /// The PowerShell engine (core, detection, install, status, repair, heal,
    /// disconnect, uninstall and the DPI proxy source) is embedded in the exe, so
    /// a lone NetCord.exe on a Desktop still works. On first use the files are
    /// written to %LOCALAPPDATA%\NetCord\engine\&lt;version&gt;\ and run from there;
    /// a real netcord\ repo next to the exe always wins over this copy.
    /// </summary>
    internal static class Engine
    {
        private const string Marker = ".engine";
        private const string ResourcePrefix = "NetCord.Engine.";

        /// <summary>Exactly the files build.ps1 embeds, relative to the netcord root.</summary>
        private static readonly string[] FileList =
        {
            @"engine\netcord-core.ps1",
            @"engine\detect.ps1",
            @"engine\install.ps1",
            @"engine\disconnect.ps1",
            @"engine\status.ps1",
            @"engine\repair.ps1",
            @"engine\uninstall.ps1",
            @"engine\heal.ps1",
            @"engine\warpfrag\WarpFrag.cs"
        };

        private static string _root;
        private static bool _failed;

        /// <summary>The embedded engine files, in build order.</summary>
        public static IEnumerable<string> Files
        {
            get { return FileList; }
        }

        /// <summary>Extracts (or reuses) the embedded engine; null if it cannot.</summary>
        public static string TryEnsure()
        {
            if (_root != null) return _root;
            if (_failed) return null;

            try
            {
                string parent = Paths.EngineParentDir;
                string root = System.IO.Path.Combine(parent, AppInfo.EngineVersion);

                if (IsComplete(root))
                {
                    _root = root;
                    return root;
                }

                Directory.CreateDirectory(root);
                foreach (string relative in FileList) Extract(root, relative);
                File.WriteAllText(System.IO.Path.Combine(root, Marker), AppInfo.EngineVersion);

                PruneOld(parent, root);
                _root = root;
                return root;
            }
            catch
            {
                _failed = true;
                return null;
            }
        }

        /// <summary>Manifest resource names the build must embed for the engine.</summary>
        public static IEnumerable<string> ExpectedResources()
        {
            foreach (string relative in FileList)
                yield return ResourcePrefix + relative.Replace('\\', '.');
        }

        public static bool IsComplete(string root)
        {
            if (string.IsNullOrEmpty(root) || !Directory.Exists(root)) return false;
            string marker = System.IO.Path.Combine(root, Marker);
            if (!File.Exists(marker)) return false;
            try
            {
                if (File.ReadAllText(marker).Trim() != AppInfo.EngineVersion) return false;
            }
            catch
            {
                return false;
            }
            foreach (string relative in FileList)
            {
                if (!File.Exists(System.IO.Path.Combine(root, relative))) return false;
            }
            return true;
        }

        private static void Extract(string root, string relative)
        {
            Assembly assembly = typeof(Engine).Assembly;
            string resource = ResourcePrefix + relative.Replace('\\', '.');

            using (Stream stream = assembly.GetManifestResourceStream(resource))
            {
                if (stream == null)
                    throw new InvalidOperationException("Gömülü motor dosyası bulunamadı: " + resource);

                string destination = System.IO.Path.Combine(root, relative);
                string directory = System.IO.Path.GetDirectoryName(destination);
                if (!string.IsNullOrEmpty(directory)) Directory.CreateDirectory(directory);

                using (FileStream file = File.Create(destination)) stream.CopyTo(file);
            }
        }

        /// <summary>Drops engine copies of older GUI versions (best effort).</summary>
        private static void PruneOld(string parent, string keep)
        {
            try
            {
                foreach (string directory in Directory.GetDirectories(parent))
                {
                    if (string.Equals(directory, keep, StringComparison.OrdinalIgnoreCase)) continue;
                    try { Directory.Delete(directory, true); }
                    catch { }
                }
            }
            catch
            {
                // leftovers are harmless
            }
        }
    }
}
