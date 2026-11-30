using System;

namespace NetCord
{
    internal enum ActionKind
    {
        Connect,
        Disconnect,
        Repair,
        Status,
        Uninstall
    }

    /// <summary>Script, switches and title for one action; shared by UI and CLI.</summary>
    internal sealed class ActionSpec
    {
        public ActionSpec(string script, string switches, string title, string missingRelative)
        {
            Script = script;
            Switches = switches;
            Title = title;
            MissingRelative = missingRelative;
        }

        public string Script { get; private set; }
        public string Switches { get; private set; }
        public string Title { get; private set; }
        public string MissingRelative { get; private set; }
    }

    internal static class Actions
    {
        public static ActionSpec Build(ActionKind kind, Settings settings, string browserExe, bool force)
        {
            settings = settings ?? new Settings();
            string repoArg = Paths.RepoRoot != null ? " -RepoRoot \"" + Paths.RepoRoot + "\"" : "";

            switch (kind)
            {
                case ActionKind.Connect:
                    return new ActionSpec(
                        Paths.InstallScript,
                        "-Mode " + settings.Mode +
                        (string.IsNullOrEmpty(browserExe) ? "" : " -Browser \"" + browserExe + "\"") +
                        (force ? " -Force" : "") +
                        " -NoElevate" + repoArg,
                        "Bağlan",
                        @"engine\install.ps1");

                case ActionKind.Disconnect:
                    return new ActionSpec(
                        Paths.DisconnectScript,
                        "-NoElevate" + repoArg,
                        "Bağlantıyı kes",
                        @"engine\disconnect.ps1");

                case ActionKind.Repair:
                    return new ActionSpec(
                        Paths.RepairScript,
                        "-NoElevate" + repoArg,
                        "Onarım",
                        @"engine\repair.ps1");

                case ActionKind.Status:
                    return new ActionSpec(
                        Paths.StatusScript,
                        "-NoElevate" + repoArg,
                        "Durum kontrolü",
                        @"engine\status.ps1");

                default:
                    return new ActionSpec(
                        Paths.UninstallScript,
                        "-NoElevate" + repoArg,
                        "Kaldırma",
                        @"engine\uninstall.ps1");
            }
        }

        public static ActionKind Parse(string name, ActionKind fallback)
        {
            switch ((name ?? "").ToLowerInvariant())
            {
                case "connect": return ActionKind.Connect;
                case "install": return ActionKind.Connect;
                case "disconnect": return ActionKind.Disconnect;
                case "repair": return ActionKind.Repair;
                case "heal": return ActionKind.Repair;
                case "status": return ActionKind.Status;
                case "uninstall": return ActionKind.Uninstall;
                default: return fallback;
            }
        }

        public static string Name(ActionKind kind)
        {
            switch (kind)
            {
                case ActionKind.Connect: return "connect";
                case ActionKind.Disconnect: return "disconnect";
                case ActionKind.Repair: return "repair";
                case ActionKind.Status: return "status";
                default: return "uninstall";
            }
        }

        public static bool NeedsAdmin(ActionKind kind)
        {
            return kind != ActionKind.Status;
        }
    }
}
