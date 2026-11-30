using System;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;

namespace NetCord
{
    /// <summary>Tray icon, settings window, log tabs, shortcuts and auto repair.</summary>
    internal sealed partial class MainWindow
    {
        private TrayIcon _tray;
        private TrayState _lastTrayState = (TrayState)(-1);
        private DateTime _lastAutoHeal = DateTime.MinValue;
        private bool _exiting;
        private bool _trayHintShown;

        private void InitLanguage()
        {
            L10n.Lang = _settings.Language;
            L10n.Apply(_root);
        }

        private void InitShell()
        {
            if (_settings.TrayEnabled) CreateTray();
            UpdateAdminUi();
            UpdateActionButtons();
        }

        // ------------------------------------------------------------------ tray
        private void CreateTray()
        {
            if (_tray != null) return;
            try
            {
                _tray = new TrayIcon(_settings.Notifications);
                _tray.OpenRequested += OnTrayOpen;
                _tray.RepairRequested += OnTrayRepair;
                _tray.ExitRequested += OnTrayExit;
                _tray.Show();
            }
            catch
            {
                _tray = null;
            }
        }

        private void DestroyTray()
        {
            if (_tray == null) return;
            try
            {
                _tray.Dispose();
            }
            catch { }
            _tray = null;
        }

        private void OnTrayOpen()
        {
            Dispatcher.BeginInvoke(new Action(delegate { RestoreFromTray(); }));
        }

        private void OnTrayRepair()
        {
            Dispatcher.BeginInvoke(new Action(delegate
            {
                RestoreFromTray();
                StartAction(ActionKind.Repair);
            }));
        }

        private void OnTrayExit()
        {
            Dispatcher.BeginInvoke(new Action(delegate
            {
                _exiting = true;
                Close();
            }));
        }

        /// <summary>Brings the window back from the tray (also used by a second launch).</summary>
        public void RestoreFromTray()
        {
            try
            {
                Show();
                if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
                Activate();
                Topmost = true;
                Topmost = false;
                Focus();
            }
            catch
            {
                // the window may be closing
            }
        }

        private void UpdateTray(Snapshot snapshot)
        {
            if (_tray == null || snapshot == null) return;

            TrayState state;
            string tooltip;
            if (_busy)
            {
                state = TrayState.Busy;
                tooltip = "NetCord · " + L10n.T("çalışıyor");
            }
            else if (!snapshot.Installed)
            {
                state = TrayState.Unknown;
                tooltip = "NetCord · " + L10n.T("kurulu değil");
            }
            else if (snapshot.Healthy)
            {
                state = TrayState.Healthy;
                tooltip = "NetCord · " + L10n.T("Tünel sağlıklı");
            }
            else
            {
                state = TrayState.Problem;
                tooltip = "NetCord · " + L10n.T("Tünelde sorun var");
            }

            _tray.SetState(state, tooltip);

            if (_lastTrayState != (TrayState)(-1) && _lastTrayState != state && snapshot.Installed && !_busy)
            {
                if (state == TrayState.Problem)
                    _tray.Notify("NetCord", L10n.T("Tünelde sorun var") + " — " + L10n.T("Onar"), true);
                else if (state == TrayState.Healthy && _lastTrayState == TrayState.Problem)
                    _tray.Notify("NetCord", L10n.T("Tünel sağlıklı"), false);
            }
            _lastTrayState = state;
        }

        // -------------------------------------------------------------- settings
        private void Settings_Click()
        {
            var window = new SettingsWindow(_settings, _snap, ApplySettingsChanged, RunActionFromSettings);
            window.Owner = this;
            window.ShowDialog();
            ApplySettingsChanged();
        }

        /// <summary>Settings asks the main window to run a privileged action (uninstall).</summary>
        private void RunActionFromSettings(ActionKind kind)
        {
            StartAction(kind);
        }

        /// <summary>Re-applies everything that depends on settings (language, tray, rows).</summary>
        private void ApplySettingsChanged()
        {
            L10n.Lang = _settings.Language;
            L10n.Apply(_root);
            if (_tray != null)
            {
                _tray.RefreshLanguage();
                _lastTrayState = (TrayState)(-1);
            }

            if (_settings.TrayEnabled) CreateTray();
            else DestroyTray();

            _engineText.Text = DescribeEngineSource();
            UpdateAdminUi();

            string browserName = _browser != null && _browser.Ok ? _browser.DisplayName : "—";
            _browserState.Text = _browser != null && _browser.Ok ? L10n.T("Tespit edildi") : L10n.T("Bulunamadı");
            _summaryBrowser.Text = L10n.P("Tarayıcı: " + browserName);
            if (_browser != null && _browser.Checked) ApplyBrowser(_browser);

            _rows.Clear();
            _index.Clear();
            InitRows();
            if (_snap != null) ApplySnapshot(_snap);
            else UpdatePrimaryLabel();
            SetLogTabHint();
            SyncEmpty();
        }

        // ------------------------------------------------------------------ logs
        private void SetLogTab(LogTab tab)
        {
            if (_log == null) return;
            _log.SetTab(tab);
            if (tab != LogTab.Action) _log.RefreshFromFiles(Paths.TunnelLogPath, Paths.HealLogPath);
            SetLogTabHint();
            SyncEmpty();
        }

        private void SetLogTabHint()
        {
            if (_consoleEmpty == null) return;
            string hint;
            if (_log == null || _log.Tab == LogTab.Action)
                hint = L10n.T("Kurulum, onarım ve teşhis çıktısı burada akar. Başlamak için soldaki düğmeyi kullan.") +
                       "\n" + L10n.T("Kurulum ücretsiz WARP hesabı açar, uçları dener ve yalnızca tarayıcıyı tüneller.");
            else if (_log.Tab == LogTab.Tunnel)
                hint = L10n.T("Tünel günlüğü boş. Bağlandıktan sonra tünel akışları burada görünür.");
            else
                hint = L10n.T("Onarım günlüğü boş. Koruyucu çalıştığında buraya yazar.");
            _consoleEmpty.Text = hint;
        }

        // ------------------------------------------------------------- shortcuts
        private void MainWindow_KeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.F5)
            {
                Task ignore = ProbeAsync(false);
                e.Handled = true;
                return;
            }

            if (e.Key == Key.OemComma && (Keyboard.Modifiers & ModifierKeys.Control) == ModifierKeys.Control)
            {
                Settings_Click();
                e.Handled = true;
            }
        }

        // ------------------------------------------------------------ auto repair
        private void MaybeAutoHeal(Snapshot snapshot)
        {
            if (!_settings.AutoHeal || _busy || _renderMode) return;
            if (snapshot == null || !snapshot.Installed || snapshot.Healthy) return;
            if ((DateTime.Now - _lastAutoHeal).TotalMinutes < 3) return;

            _lastAutoHeal = DateTime.Now;
            _log.Separator(L10n.T("Otomatik onarım") + " · " + DateTime.Now.ToString("HH:mm:ss"));
            _log.Write("  " + L10n.T("Sorun görüldüğünde onarımı kendisi çalıştırır."), Palette.Faint, false);
            SyncEmpty();
            StartAction(ActionKind.Repair);
        }
    }
}
