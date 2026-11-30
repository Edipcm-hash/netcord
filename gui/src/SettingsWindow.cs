using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NetCord
{
    /// <summary>
    /// One settings window, a couple of sections: language, tunnel mode, app
    /// behaviour, install helpers and about. Changes are saved when it closes.
    /// </summary>
    internal sealed class SettingsWindow : Window
    {
        private readonly Settings _settings;
        private readonly Snapshot _snapshot;
        private readonly Action _onChanged;
        private readonly Action<ActionKind> _runAction;

        private Grid _root;
        private TextBlock _subtitle;
        private RadioButton _languageTr;
        private RadioButton _languageEn;
        private RadioButton _modeAuto;
        private RadioButton _modeWarp;
        private RadioButton _modeDpi;
        private CheckBox _tray;
        private CheckBox _notify;
        private CheckBox _minimize;
        private CheckBox _autoHeal;
        private TextBlock _installNote;
        private Button _installBtn;
        private Button _removeInstallBtn;
        private Button _uninstallTunnelBtn;
        private TextBlock _aboutVersion;
        private TextBlock _aboutEngine;
        private TextBlock _aboutBrowser;
        private TextBlock _aboutSettingsPath;
        private TextBlock _aboutSignature;
        private TextBlock _portableNote;

        public SettingsWindow(Settings settings, Snapshot snapshot, Action onChanged,
                              Action<ActionKind> runAction)
        {
            _settings = settings;
            _snapshot = snapshot;
            _onChanged = onChanged;
            _runAction = runAction;

            BuildWindow();
            BindElements();
            Populate();
            AttachEvents();
        }

        private void BuildWindow()
        {
            _root = Xaml.Load<Grid>("NetCord.SettingsWindow.xaml");
            Content = _root;

            Title = L10n.T("Ayarlar");
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            SizeToContent = SizeToContent.Height;
            Width = 642;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            ShowInTaskbar = false;
            Background = WindowFx.BrushFromResource("BgBrush", Brushes.Black);
            Foreground = WindowFx.BrushFromResource("TextBrush", Brushes.White);
            FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;
            Icon = Assets.Logo256;
            WindowFx.Apply(this);

            // a short screen must scroll the sections instead of clipping them
            var scroll = _root.FindName("SettingsScroll") as ScrollViewer;
            if (scroll != null)
                scroll.MaxHeight = Math.Max(420, SystemParameters.WorkArea.Height - 120);
        }

        private T N<T>(string name) where T : class
        {
            var element = _root.FindName(name) as T;
            if (element == null) throw new InvalidOperationException("Ayar öğesi bulunamadı: " + name);
            return element;
        }

        private void BindElements()
        {
            _subtitle = N<TextBlock>("SettingsSubtitle");
            _languageTr = N<RadioButton>("LanguageTr");
            _languageEn = N<RadioButton>("LanguageEn");
            _modeAuto = N<RadioButton>("ModeAuto");
            _modeWarp = N<RadioButton>("ModeWarp");
            _modeDpi = N<RadioButton>("ModeDpi");
            _tray = N<CheckBox>("SwitchTray");
            _notify = N<CheckBox>("SwitchNotify");
            _minimize = N<CheckBox>("SwitchMinimize");
            _autoHeal = N<CheckBox>("SwitchAutoHeal");
            _installNote = N<TextBlock>("InstallNote");
            _installBtn = N<Button>("InstallBtn");
            _removeInstallBtn = N<Button>("RemoveInstallBtn");
            _uninstallTunnelBtn = N<Button>("UninstallTunnelBtn");
            _aboutVersion = N<TextBlock>("AboutVersion");
            _aboutEngine = N<TextBlock>("AboutEngine");
            _aboutBrowser = N<TextBlock>("AboutBrowser");
            _aboutSettingsPath = N<TextBlock>("AboutSettingsPath");
            _aboutSignature = N<TextBlock>("AboutSignature");
            _portableNote = N<TextBlock>("PortableNote");
        }

        private void Populate()
        {
            _subtitle.Text = AppInfo.Name + " · " + AppInfo.Tagline;
            _languageTr.IsChecked = _settings.Language != "en";
            _languageEn.IsChecked = _settings.Language == "en";
            _modeAuto.IsChecked = _settings.Mode == "auto";
            _modeWarp.IsChecked = _settings.Mode == "warp";
            _modeDpi.IsChecked = _settings.Mode == "dpi";
            _tray.IsChecked = _settings.TrayEnabled;
            _notify.IsChecked = _settings.Notifications;
            _minimize.IsChecked = _settings.MinimizeToTray;
            _autoHeal.IsChecked = _settings.AutoHeal;

            PopulateAbout(_settings.Language != "en" ? "tr" : "en");
            L10n.Lang = _settings.Language;
            L10n.Apply(_root);
            RefreshInstallNote();
        }

        private void PopulateAbout(string language)
        {
            _aboutVersion.Text = "NetCord " + AppInfo.Version + " · motor " + AppInfo.EngineVersion;
            _aboutEngine.Text = (Paths.IsEmbedded ? L10n.T("gömülü motor") : L10n.T("klasör")) +
                                " · " + (Paths.RepoRoot ?? L10n.T("motor bulunamadı"));
            string browser = "—";
            if (_snapshot != null && _snapshot.Browser != null && _snapshot.Browser.Ok)
                browser = _snapshot.Browser.DisplayName + " · " + _snapshot.Browser.Exe;
            _aboutBrowser.Text = browser;
            _aboutSettingsPath.Text = Paths.SettingsPath;

            SignatureInfo signature = Signature.Read("");
            _aboutSignature.Text = (signature.Signed ? L10n.T("imzalı") : L10n.T("imzasız")) +
                                   " · " + L10n.T("Smart App Control imzasız uygulamaları engelleyebilir.");

            _portableNote.Text = Paths.IsPortable
                ? L10n.T("Taşınabilir mod") + ": " + L10n.T("Açık: ayarlar ve motor exe'nin yanında tutulur.")
                : L10n.T("Taşınabilir mod") + ": " + L10n.T("Kapalı: ayarlar %LOCALAPPDATA%\\NetCord altında tutulur.");
        }

        private void RefreshInstallNote()
        {
            _installNote.Text = SelfInstall.IsInstalled
                ? L10n.T("Bu makineye kurulu") + ": " + SelfInstall.TargetDir
                : L10n.T("Bu makineye kurulu değil. Kurulum, Başlat menüsüne kısayol ekler (yönetici gerekmez).");
            _removeInstallBtn.IsEnabled = SelfInstall.IsInstalled;
            _installBtn.IsEnabled = !SelfInstall.IsInstalled;
            _uninstallTunnelBtn.IsEnabled = Paths.Installed && Paths.UninstallScript != null;
        }

        private void AttachEvents()
        {
            N<Button>("SettingsClose").Click += delegate { Close(); };

            _languageTr.Checked += delegate { _settings.Language = "tr"; ReloadLanguage(); };
            _languageEn.Checked += delegate { _settings.Language = "en"; ReloadLanguage(); };

            _modeAuto.Checked += delegate { _settings.Mode = "auto"; };
            _modeWarp.Checked += delegate { _settings.Mode = "warp"; };
            _modeDpi.Checked += delegate { _settings.Mode = "dpi"; };

            _tray.Checked += delegate { _settings.TrayEnabled = true; };
            _tray.Unchecked += delegate { _settings.TrayEnabled = false; };
            _notify.Checked += delegate { _settings.Notifications = true; };
            _notify.Unchecked += delegate { _settings.Notifications = false; };
            _minimize.Checked += delegate { _settings.MinimizeToTray = true; };
            _minimize.Unchecked += delegate { _settings.MinimizeToTray = false; };
            _autoHeal.Checked += delegate { _settings.AutoHeal = true; };
            _autoHeal.Unchecked += delegate { _settings.AutoHeal = false; };

            _installBtn.Click += delegate { InstallApp(); };
            _removeInstallBtn.Click += delegate { RemoveApp(); };
            _uninstallTunnelBtn.Click += delegate { UninstallTunnel(); };

            KeyDown += delegate(object sender, KeyEventArgs e)
            {
                if (e.Key == Key.Escape) Close();
            };
            Closing += delegate
            {
                _settings.Save();
                if (_onChanged != null) _onChanged();
            };
        }

        private void ReloadLanguage()
        {
            L10n.Lang = _settings.Language;
            L10n.Apply(_root);
            PopulateAbout(_settings.Language);
            RefreshInstallNote();
        }

        private void InstallApp()
        {
            string error;
            bool ok = SelfInstall.Install(_settings.StartWithWindows, out error);
            RefreshInstallNote();
            if (!ok)
                Dialogs.Info(this, L10n.T("Kurulum"), error ?? L10n.T("Kurulum başarısız"));
        }

        private void RemoveApp()
        {
            string error;
            bool ok = SelfInstall.Uninstall(out error);
            RefreshInstallNote();
            if (!ok)
                Dialogs.Info(this, L10n.T("Kaldır"), error ?? L10n.T("Kaldırma başarısız"));
        }

        private void UninstallTunnel()
        {
            if (!Dialogs.Confirm(this, L10n.T("Kurulumu kaldır"),
                    L10n.T("Tünel görevleri, güvenlik duvarı kuralları ve NetCord verileri silinir. Devam edilsin mi?"),
                    L10n.T("Kaldır"), true))
                return;

            if (_runAction != null)
            {
                Close();
                _runAction(ActionKind.Uninstall);
            }
        }

        // ------------------------------------------------------------------ render
        /// <summary>Draws the settings window to a PNG (docs and visual checks).</summary>
        public static void RenderTo(string path, double scale)
        {
            var settings = Settings.Load();
            Grid root = Xaml.Load<Grid>("NetCord.SettingsWindow.xaml");

            var card = new Border
            {
                Background = WindowFx.BrushFromResource("PanelBrush", Brushes.DimGray),
                BorderBrush = WindowFx.BrushFromResource("StrokeBrush", Brushes.Gray),
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(0),
                Child = root
            };

            PopulatePreview(root, settings);

            card.Measure(new Size(642, double.PositiveInfinity));
            card.Arrange(new Rect(0, 0, 642, card.DesiredSize.Height));
            card.UpdateLayout();

            double width = 642;
            double height = card.ActualHeight > 0 ? card.ActualHeight : card.DesiredSize.Height;
            if (scale <= 0) scale = 1;

            var bitmap = new RenderTargetBitmap(
                (int)Math.Round(width * scale), (int)Math.Round(height * scale),
                96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(card);

            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));
            string full = Path.GetFullPath(path);
            string dir = Path.GetDirectoryName(full);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            using (var stream = File.Create(full)) encoder.Save(stream);
            Console.Error.WriteLine("settings render: " + (int)width + "x" + (int)height);
        }

        /// <summary>Fills the preview render with saved settings instead of empty controls.</summary>
        private static void PopulatePreview(Grid root, Settings settings)
        {
            L10n.Lang = settings.Language;

            SetChecked(root, "LanguageTr", settings.Language != "en");
            SetChecked(root, "LanguageEn", settings.Language == "en");
            SetChecked(root, "ModeAuto", settings.Mode == "auto");
            SetChecked(root, "ModeWarp", settings.Mode == "warp");
            SetChecked(root, "ModeDpi", settings.Mode == "dpi");
            SetChecked(root, "SwitchTray", settings.TrayEnabled);
            SetChecked(root, "SwitchNotify", settings.Notifications);
            SetChecked(root, "SwitchMinimize", settings.MinimizeToTray);
            SetChecked(root, "SwitchAutoHeal", settings.AutoHeal);

            var subtitle = root.FindName("SettingsSubtitle") as TextBlock;
            if (subtitle != null) subtitle.Text = AppInfo.Name + " · " + AppInfo.Tagline;

            var version = root.FindName("AboutVersion") as TextBlock;
            if (version != null) version.Text = "NetCord " + AppInfo.Version + " · motor " + AppInfo.EngineVersion;

            var engine = root.FindName("AboutEngine") as TextBlock;
            if (engine != null)
                engine.Text = (Paths.IsEmbedded ? L10n.T("gömülü motor") : L10n.T("klasör")) +
                              " · " + (Paths.RepoRoot ?? L10n.T("motor bulunamadı"));

            var browser = root.FindName("AboutBrowser") as TextBlock;
            if (browser != null)
            {
                // a render has no live snapshot: show the browser the demo card uses
                BrowserInfo demo = DemoData.Browser();
                browser.Text = demo.Ok ? demo.DisplayName + " · " + demo.Exe : "—";
            }

            var settingsPath = root.FindName("AboutSettingsPath") as TextBlock;
            if (settingsPath != null) settingsPath.Text = Paths.SettingsPath;

            var signature = root.FindName("AboutSignature") as TextBlock;
            if (signature != null)
                signature.Text = L10n.T("imzasız") + " · " +
                                 L10n.T("Smart App Control imzasız uygulamaları engelleyebilir.");

            var installNote = root.FindName("InstallNote") as TextBlock;
            if (installNote != null)
            {
                installNote.Text = SelfInstall.IsInstalled
                    ? L10n.T("Bu makineye kurulu") + ": " + SelfInstall.TargetDir
                    : L10n.T("Bu makineye kurulu değil. Kurulum, Başlat menüsüne kısayol ekler (yönetici gerekmez).");
            }

            var remove = root.FindName("RemoveInstallBtn") as Button;
            if (remove != null) remove.IsEnabled = SelfInstall.IsInstalled;

            var portable = root.FindName("PortableNote") as TextBlock;
            if (portable != null)
            {
                portable.Text = L10n.T("Taşınabilir mod") + ": " +
                    (Paths.IsPortable
                        ? L10n.T("Açık: ayarlar ve motor exe'nin yanında tutulur.")
                        : L10n.T("Kapalı: ayarlar %LOCALAPPDATA%\\NetCord altında tutulur."));
            }

            L10n.Apply(root);
        }

        private static void SetChecked(Grid root, string name, bool value)
        {
            var radio = root.FindName(name) as RadioButton;
            if (radio != null) { radio.IsChecked = value; return; }
            var check = root.FindName(name) as CheckBox;
            if (check != null) check.IsChecked = value;
        }
    }
}
