using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Ellipse = System.Windows.Shapes.Ellipse;

namespace NetCord
{
    internal sealed partial class MainWindow : Window
    {
        private readonly Settings _settings;
        private readonly CliOptions _cli;
        private readonly Runner _runner = new Runner();
        private readonly ObservableCollection<StatRow> _rows = new ObservableCollection<StatRow>();
        private readonly Dictionary<string, StatRow> _index = new Dictionary<string, StatRow>();
        private readonly DispatcherTimer _timer = new DispatcherTimer();
        private readonly DispatcherTimer _fullTimer = new DispatcherTimer();
        private Storyboard _spin;

        private Grid _root;
        private Border _rootBorder;
        private Grid _titleBar;
        private Button _settingsBtn;
        private Button _minBtn;
        private Button _maxBtn;
        private Button _closeBtn;
        private Button _primary;
        private Button _repairBtn;
        private Button _statusBtn;
        private Button _diagBtn;
        private Button _redetectBtn;
        private Button _refreshBtn;
        private Button _copyBtn;
        private Button _clearBtn;
        private Button _cancelBtn;
        private Button _settingsLink;
        private Border _statusPill;
        private Border _runPill;
        private Border _takeoverLine;
        private Grid _runStepHost;
        private Grid _spinner;
        private Image _titleLogo;
        private Image _heroLogo;
        private Image _browserIcon;
        private TextBlock _statusText;
        private TextBlock _statusDetail;
        private TextBlock _summaryBrowser;
        private TextBlock _summaryTunnel;
        private TextBlock _browserName;
        private TextBlock _browserPath;
        private TextBlock _browserState;
        private TextBlock _updatedText;
        private TextBlock _runPillText;
        private TextBlock _runStep;
        private TextBlock _adminText;
        private TextBlock _engineText;
        private TextBlock _versionText;
        private TextBlock _consoleEmpty;
        private TextBlock _takeoverText;
        private Ellipse _statusDot;
        private Ellipse _runPillDot;
        private Ellipse _adminDot;
        private System.Windows.Shapes.Path _maxIcon;
        private RotateTransform _spinnerRotate;
        private RichTextBox _consoleBox;
        private ItemsControl _statsList;
        private CheckBox _autoscroll;
        private RadioButton _tabAction;
        private RadioButton _tabTunnel;
        private RadioButton _tabRepair;
        private ScrollViewer _leftScroll;

        private ConsoleWriter _console;
        private LogPane _log;
        private BrowserInfo _browser = new BrowserInfo();
        private Snapshot _snap;
        private ActionKind? _pendingKind;
        private bool _busy;
        private bool _probing;
        private bool _detecting;
        private bool _initializing = true;
        private bool _renderMode;

        public MainWindow(Settings settings, CliOptions cli)
        {
            _settings = settings;
            _cli = cli;
            _renderMode = cli.Render != null;

            BuildWindow();
            BindElements();
            _console = new ConsoleWriter(_consoleBox);
            _log = new LogPane(_console, _consoleEmpty);
            _log.Autoscroll = _settings.Autoscroll;
            InitRows();
            LoadSettingsIntoUi();
            AttachEvents();
            SetLogTabHint();

            _spin = CreateSpinner();
            _timer.Interval = TimeSpan.FromSeconds(3);
            _timer.Tick += delegate { OnTimerTick(); };
            _fullTimer.Interval = TimeSpan.FromSeconds(15);
            _fullTimer.Tick += delegate { OnFullTimerTick(); };

            Loaded += OnLoaded;
            Closing += OnClosing;
            StateChanged += OnStateChanged;
            _initializing = false;
            InitLanguage();
        }

        // ============================================================ construction
        private void BuildWindow()
        {
            _root = Xaml.Load<Grid>("NetCord.MainWindow.xaml");
            Content = _root;

            Title = AppInfo.Name;
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.CanResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = Res<Brush>("BgBrush", Brushes.Black);
            Foreground = Res<Brush>("TextBrush", Brushes.White);
            FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
            MinWidth = 940;
            MinHeight = 700;
            Icon = Assets.Logo256;
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Ideal);
            TextOptions.SetTextRenderingMode(this, TextRenderingMode.ClearType);

            WindowFx.Apply(this);
        }

        private static T Res<T>(string key, T fallback) where T : class
        {
            if (Application.Current == null) return fallback;
            return Application.Current.Resources[key] as T ?? fallback;
        }

        private T N<T>(string name) where T : class
        {
            var element = _root.FindName(name) as T;
            if (element == null) throw new InvalidOperationException("Arayüz öğesi bulunamadı: " + name);
            return element;
        }

        private void BindElements()
        {
            _rootBorder = N<Border>("RootBorder");
            _leftScroll = N<ScrollViewer>("LeftScroll");
            _titleBar = N<Grid>("TitleBar");
            _titleLogo = N<Image>("TitleLogo");
            _heroLogo = N<Image>("HeroLogo");
            _settingsBtn = N<Button>("SettingsBtn");
            _minBtn = N<Button>("MinBtn");
            _maxBtn = N<Button>("MaxBtn");
            _maxIcon = N<System.Windows.Shapes.Path>("MaxIcon");
            _closeBtn = N<Button>("CloseBtn");

            _statusPill = N<Border>("StatusPill");
            _statusDot = N<Ellipse>("StatusDot");
            _statusText = N<TextBlock>("StatusText");
            _statusDetail = N<TextBlock>("StatusDetail");
            _summaryBrowser = N<TextBlock>("SummaryBrowser");
            _summaryTunnel = N<TextBlock>("SummaryTunnel");

            _browserIcon = N<Image>("BrowserIcon");
            _browserName = N<TextBlock>("BrowserName");
            _browserPath = N<TextBlock>("BrowserPath");
            _browserState = N<TextBlock>("BrowserState");
            _redetectBtn = N<Button>("RedetectBtn");

            _primary = N<Button>("PrimaryButton");
            _repairBtn = N<Button>("RepairBtn");
            _statusBtn = N<Button>("StatusBtn");
            _diagBtn = N<Button>("DiagBtn");

            _takeoverLine = N<Border>("TakeoverLine");
            _takeoverText = N<TextBlock>("TakeoverText");

            _statsList = N<ItemsControl>("StatsList");
            _updatedText = N<TextBlock>("UpdatedText");
            _refreshBtn = N<Button>("RefreshBtn");

            _tabAction = N<RadioButton>("TabAction");
            _tabTunnel = N<RadioButton>("TabTunnel");
            _tabRepair = N<RadioButton>("TabRepair");
            _runPill = N<Border>("RunPill");
            _runPillDot = N<Ellipse>("RunPillDot");
            _runPillText = N<TextBlock>("RunPillText");
            _copyBtn = N<Button>("CopyBtn");
            _clearBtn = N<Button>("ClearBtn");
            _autoscroll = N<CheckBox>("AutoscrollCheck");
            _runStepHost = N<Grid>("RunStepHost");
            _spinner = N<Grid>("Spinner");
            _spinnerRotate = N<RotateTransform>("SpinnerRotate");
            _runStep = N<TextBlock>("RunStep");
            _cancelBtn = N<Button>("CancelBtn");
            _consoleBox = N<RichTextBox>("ConsoleBox");
            _consoleEmpty = N<TextBlock>("ConsoleEmpty");

            _adminDot = N<Ellipse>("AdminDot");
            _adminText = N<TextBlock>("AdminText");
            _engineText = N<TextBlock>("EngineText");
            _versionText = N<TextBlock>("VersionText");
            _settingsLink = N<Button>("SettingsLink");

            _titleLogo.Source = Assets.Logo32;
            _heroLogo.Source = Assets.Logo256;
            _browserIcon.Source = BrowserIcon.Fallback;

            _autoscroll.IsChecked = _settings.Autoscroll;

            System.Windows.Automation.AutomationProperties.SetName(_settingsBtn, L10n.T("Ayarlar"));
            System.Windows.Automation.AutomationProperties.SetName(_primary, L10n.T("Kur ve Bağlan"));
            System.Windows.Automation.AutomationProperties.SetHelpText(_primary, L10n.T("Tüneli kur ve bağlan"));
            System.Windows.Automation.AutomationProperties.SetName(_repairBtn, L10n.T("Onar"));
            System.Windows.Automation.AutomationProperties.SetName(_statusBtn, L10n.T("Durum"));
            System.Windows.Automation.AutomationProperties.SetName(_diagBtn, L10n.T("Tanı"));
            System.Windows.Automation.AutomationProperties.SetName(_redetectBtn, L10n.T("Yeniden tespit et"));
            System.Windows.Automation.AutomationProperties.SetName(_refreshBtn, L10n.T("Şimdi yenile"));
            System.Windows.Automation.AutomationProperties.SetName(_copyBtn, L10n.T("Kopyala"));
            System.Windows.Automation.AutomationProperties.SetName(_clearBtn, L10n.T("Temizle"));
            System.Windows.Automation.AutomationProperties.SetName(_minBtn, L10n.T("Küçült"));
            System.Windows.Automation.AutomationProperties.SetName(_maxBtn, L10n.T("Büyüt"));
            System.Windows.Automation.AutomationProperties.SetName(_closeBtn, L10n.T("Kapat"));
            System.Windows.Automation.AutomationProperties.SetName(_tabAction, L10n.T("İşlem"));
            System.Windows.Automation.AutomationProperties.SetName(_tabTunnel, L10n.T("Tünel"));
            System.Windows.Automation.AutomationProperties.SetName(_tabRepair, L10n.T("Onarım"));
        }

        // The contract names this row "WarpCord" (ARCHITECTURE.md §7.4): it reports the
        // other product's tunnel, which NetCord takes over on connect. It is the only
        // place besides the takeover notice where that name is user-visible.
        private const string WarpcordLabel = "WarpCord";

        private void InitRows()
        {
            AddRow("status", L10n.T("Durum"));
            AddRow("browser", L10n.T("Tarayıcı"));
            AddRow("mode", L10n.T("Mod"));
            AddRow("endpoint", L10n.T("Uç"));
            AddRow("tun", "TUN");
            AddRow("traffic", L10n.T("Tünel trafiği"));
            AddRow("dns", "DNS");
            AddRow("ip", L10n.T("Dış IP"));
            AddRow("latency", L10n.T("Gecikme"));
            AddRow("heal", L10n.T("Son onarım"));
            AddRow("warpcord", WarpcordLabel);
            _statsList.ItemsSource = _rows;
        }

        private void AddRow(string key, string label)
        {
            var row = new StatRow(label);
            _index[key] = row;
            _rows.Add(row);
        }

        private void LoadSettingsIntoUi()
        {
            // never restore a window bigger than the screen it has to fit on
            Rect work = SystemParameters.WorkArea;
            double width = Math.Min(Math.Max(MinWidth, _settings.Width), Math.Max(MinWidth, work.Width - 40));
            double height = Math.Min(Math.Max(MinHeight, _settings.Height), Math.Max(MinHeight, work.Height - 40));
            Width = width;
            Height = height;

            if (!_renderMode && _settings.HasBounds && IsOnScreen(_settings.Left, _settings.Top))
            {
                WindowStartupLocation = WindowStartupLocation.Manual;
                Left = _settings.Left;
                Top = _settings.Top;
            }

            _engineText.Text = DescribeEngineSource();
            _versionText.Text = "v" + AppInfo.Version;
            UpdateAdminUi();

            if (!_renderMode && _settings.Maximized) WindowState = WindowState.Maximized;
        }

        private static bool IsOnScreen(double left, double top)
        {
            return left > SystemParameters.VirtualScreenLeft - 40 &&
                   top > SystemParameters.VirtualScreenTop - 40 &&
                   left < SystemParameters.VirtualScreenLeft + SystemParameters.VirtualScreenWidth - 120 &&
                   top < SystemParameters.VirtualScreenTop + SystemParameters.VirtualScreenHeight - 120;
        }

        private void AttachEvents()
        {
            _primary.Click += delegate { Primary_Click(); };
            _repairBtn.Click += delegate { StartAction(ActionKind.Repair); };
            _statusBtn.Click += delegate { StartAction(ActionKind.Status); };
            _diagBtn.Click += delegate { Diagnose_Click(); };
            _redetectBtn.Click += delegate { DetectAsync(true); };
            _refreshBtn.Click += delegate { Task ignore = ProbeAsync(false); };
            _copyBtn.Click += delegate { Copy_Click(); };
            _clearBtn.Click += delegate { _log.Clear(); SyncEmpty(); };
            _cancelBtn.Click += delegate { Cancel_Click(); };
            _settingsBtn.Click += delegate { Settings_Click(); };
            _settingsLink.Click += delegate { Settings_Click(); };
            _tabAction.Checked += delegate { SetLogTab(LogTab.Action); };
            _tabTunnel.Checked += delegate { SetLogTab(LogTab.Tunnel); };
            _tabRepair.Checked += delegate { SetLogTab(LogTab.Repair); };
            _autoscroll.Checked += delegate { Autoscroll_Changed(); };
            _autoscroll.Unchecked += delegate { Autoscroll_Changed(); };
            _minBtn.Click += delegate { WindowState = WindowState.Minimized; };
            _maxBtn.Click += delegate { ToggleMaximize(); };
            _closeBtn.Click += delegate { Close(); };
            _titleBar.MouseLeftButtonDown += TitleBar_MouseLeftButtonDown;
            KeyDown += MainWindow_KeyDown;

            _runner.Line += delegate(LogLine line)
            {
                Dispatcher.BeginInvoke(new Action(delegate
                {
                    _log.Write(line);
                    SyncEmpty();
                }));
            };
            _runner.StepChanged += delegate(string step)
            {
                Dispatcher.BeginInvoke(new Action(delegate { _runStep.Text = step; }));
            };
            _runner.Finished += delegate(int code, TimeSpan elapsed)
            {
                Dispatcher.BeginInvoke(new Action(delegate { OnRunFinished(code, elapsed); }));
            };
        }

        private Storyboard CreateSpinner()
        {
            try
            {
                var animation = new DoubleAnimation(0, 360, TimeSpan.FromSeconds(1.1))
                {
                    RepeatBehavior = RepeatBehavior.Forever
                };
                Storyboard.SetTarget(animation, _spinnerRotate);
                Storyboard.SetTargetProperty(animation, new PropertyPath(RotateTransform.AngleProperty));
                var storyboard = new Storyboard();
                storyboard.Children.Add(animation);
                return storyboard;
            }
            catch
            {
                return null;
            }
        }

        // ================================================================= startup
        private void OnLoaded(object sender, RoutedEventArgs e)
        {
            if (_renderMode)
            {
                BeginRender();
                return;
            }

            InitShell();
            L10n.Apply(_root);
            SetLogTabHint();
            _timer.Start();
            _fullTimer.Start();
            ShowBrowserPending(false);
            DetectAsync(false);

            if (!string.IsNullOrEmpty(_cli.RunAction)) StartActionByName(_cli.RunAction);
            else { Task ignore = ProbeAsync(false); }
        }

        private void OnTimerTick()
        {
            if (_busy || _probing || _renderMode) return;
            if (_log != null) _log.RefreshFromFiles(Paths.TunnelLogPath, Paths.HealLogPath);
            Task ignore = ProbeAsync(true);
        }

        private void OnFullTimerTick()
        {
            if (_busy || _probing || _renderMode) return;
            Task ignore = ProbeAsync(false);
        }

        // ================================================================== render
        private async void BeginRender()
        {
            try
            {
                ShowInTaskbar = false;
                Width = _cli.RenderWidth > 0 ? _cli.RenderWidth : 1000;
                Height = _cli.RenderHeight > 0 ? _cli.RenderHeight : 760;

                string state = (_cli.PreviewState ?? "").ToLowerInvariant();
                bool demo = _cli.Demo;
                bool synthetic = demo &&
                                 (state == "running" || state == "broken" ||
                                  state == "empty" || state == "stopped");

                BrowserInfo browser;
                Snapshot snapshot;

                if (synthetic)
                {
                    snapshot = DemoData.Snapshot(state);
                    browser = DemoData.Browser();
                }
                else if (demo)
                {
                    // honest machine state, but a representative browser card
                    snapshot = await RenderProbeAsync();
                    browser = DemoData.Browser();
                }
                else
                {
                    // honest render: bounded detection so a screenshot never hangs
                    snapshot = await RenderProbeAsync();
                    browser = await RenderDetectAsync();
                }

                ApplyBrowser(browser);
                ApplySnapshot(snapshot ?? new Snapshot());
                if (synthetic) SeedDemoConsole();
                L10n.Apply(_root);
                await Task.Delay(90);
                UpdateLayout();
                SaveRender(_cli.Render, _cli.RenderScale <= 0 ? 1 : _cli.RenderScale);
            }
            catch (Exception ex)
            {
                CrashLog.Write(ex);
                Console.Error.WriteLine(ex);
            }
            finally
            {
                Application.Current.Shutdown();
            }
        }

        /// <summary>Status for a render, capped so a slow engine can never hang the screenshot.</summary>
        private async Task<Snapshot> RenderProbeAsync()
        {
            Task<Snapshot> task = Prober.StatusAsync(false);
            Task done = await Task.WhenAny(task, Task.Delay(9000));
            if (done == task)
            {
                try { return task.Result; }
                catch { }
            }
            return new Snapshot { Error = "durum zaman aşımı" };
        }

        /// <summary>Detection for a render, capped and without demo fallback.</summary>
        private async Task<BrowserInfo> RenderDetectAsync()
        {
            Task<BrowserInfo> task = Prober.DetectAsync(null, 8000);
            Task done = await Task.WhenAny(task, Task.Delay(9000));
            if (done == task)
            {
                try { return task.Result; }
                catch { }
            }
            return BrowserInfo.Failed("timeout", "tespit zaman aşımı");
        }

        private void SeedDemoConsole()
        {
            // screenshots read better from the first line than from the bottom
            _log.Autoscroll = false;
            foreach (string line in DemoData.LogLines())
                _log.Write(new LogLine(Runner.Classify(line), line));
            _log.Autoscroll = _settings.Autoscroll;
            SyncEmpty();
        }

        private void SaveRender(string path, double scale)
        {
            FrameworkElement element = _rootBorder;
            element.UpdateLayout();

            double width = element.ActualWidth;
            double height = element.ActualHeight;
            if (width < 10 || height < 10)
            {
                width = Width;
                height = Height;
                element.Measure(new Size(width, height));
                element.Arrange(new Rect(0, 0, width, height));
                element.UpdateLayout();
            }

            var bitmap = new RenderTargetBitmap(
                (int)Math.Round(width * scale), (int)Math.Round(height * scale),
                96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(element);

            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));

            string full = System.IO.Path.GetFullPath(path);
            string dir = System.IO.Path.GetDirectoryName(full);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            using (var stream = File.Create(full)) encoder.Save(stream);

            if (_leftScroll != null)
            {
                Console.Error.WriteLine("layout: " + (int)width + "x" + (int)height +
                                        " viewport=" + _leftScroll.ViewportHeight.ToString("0") +
                                        " extent=" + _leftScroll.ExtentHeight.ToString("0") +
                                        " scrollable=" + _leftScroll.ScrollableHeight.ToString("0"));
            }
        }

        // ================================================================ polling
        internal async Task<Snapshot> ProbeAsync(bool fast)
        {
            if (_probing) return _snap;
            _probing = true;
            try
            {
                Snapshot snapshot = await Prober.StatusAsync(fast);
                if (snapshot != null)
                {
                    AdoptBrowser(snapshot);
                    ApplySnapshot(snapshot);
                }
            }
            catch (Exception ex)
            {
                if (_snap == null) _snap = new Snapshot();
                _snap.Error = ex.Message;
                _log.Write("Durum okunamadı: " + ex.Message, Palette.Red, false);
                SyncEmpty();
            }
            finally
            {
                _probing = false;
            }
            return _snap;
        }

        private async void DetectAsync(bool manual)
        {
            if (_detecting || _renderMode) return;
            _detecting = true;
            if (manual)
            {
                _log.Separator("Tarayıcı tespiti · " + DateTime.Now.ToString("HH:mm:ss"));
                _log.Write("  detect.ps1 -Json çalıştırılıyor…", Palette.Faint, false);
                SyncEmpty();
            }
            ShowBrowserPending(true);
            _redetectBtn.IsEnabled = false;
            try
            {
                BrowserInfo info = await Prober.DetectAsync(null, 10000);
                ApplyBrowser(info);
                if (manual)
                {
                    if (info.Ok)
                        _log.Write("  " + L10n.T("Varsayılan tarayıcı tespit edildi") + ": " +
                                   info.DisplayName + " · " + info.Exe, Palette.Green, false);
                    else
                        _log.Write("  " + L10n.T("Tarayıcı bulunamadı") + ": " +
                                   (info.Detail ?? info.Reason ?? "?"), Palette.Amber, false);
                    SyncEmpty();
                }
            }
            catch (Exception ex)
            {
                ApplyBrowser(BrowserInfo.Failed("error", ex.Message));
            }
            finally
            {
                _detecting = false;
                _redetectBtn.IsEnabled = !_busy;
            }

            if (_snap == null) { Task ignore = ProbeAsync(true); }
        }

        private void AdoptBrowser(Snapshot snapshot)
        {
            if (_browser != null && _browser.Ok) return;
            if (snapshot == null || snapshot.Browser == null) return;
            if (!snapshot.Browser.Ok || string.IsNullOrEmpty(snapshot.Browser.Exe)) return;
            ApplyBrowser(snapshot.Browser);
        }

        // ================================================================= browser
        private void ShowBrowserPending(bool keepText)
        {
            _browserName.Text = "—";
            _browserPath.Text = L10n.T("Tespit ediliyor…");
            _browserState.Text = L10n.T("Tespit ediliyor…");
            _browserState.Foreground = Palette.Faint;
            _browserIcon.Source = BrowserIcon.Fallback;
            if (!keepText) _summaryBrowser.Text = L10n.P("Tarayıcı: —");
        }

        private void ApplyBrowser(BrowserInfo info)
        {
            if (info == null) return;
            _browser = info;
            _browser.Checked = true;
            _browser.Pending = false;

            if (info.Ok && !string.IsNullOrEmpty(info.Exe))
            {
                _browserName.Text = info.DisplayName;
                _browserPath.Text = info.Exe;
                _browserPath.ToolTip = info.Exe;
                _browserState.Text = L10n.T("Tespit edildi");
                _browserState.Foreground = Palette.Green;
                _browserIcon.Source = BrowserIcon.FromExe(info.Exe) ?? BrowserIcon.Fallback;
                _summaryBrowser.Text = L10n.P("Tarayıcı: " + info.DisplayName);
            }
            else
            {
                _browserName.Text = L10n.T("Bulunamadı");
                _browserPath.Text = ExplainFailure(info);
                _browserPath.ToolTip = (info.Reason ?? "") +
                                       (string.IsNullOrEmpty(info.Detail) ? "" : " · " + info.Detail);
                _browserState.Text = L10n.T("Bulunamadı");
                _browserState.Foreground = Palette.Red;
                _browserIcon.Source = BrowserIcon.Fallback;
                _summaryBrowser.Text = L10n.P("Tarayıcı: —");
            }

            if (!_busy) UpdatePrimaryLabel();
            UpdateActionButtons();
        }

        private static string ExplainFailure(BrowserInfo info)
        {
            string reason = (info.Reason ?? "").ToLowerInvariant();
            switch (reason)
            {
                case "no-url-association":
                case "no-default-browser":
                    return L10n.T("Varsayılan tarayıcı kaydı bulunamadı.");
                case "unsupported-handler":
                    return L10n.T("Varsayılan tarayıcı bir uygulama kabuğu; exe bulunamadı.");
                case "missing-exe":
                    return L10n.T("Tarayıcının çalıştırılabilir dosyası bulunamadı.");
                case "engine-missing":
                    return L10n.T("Motor eksik: detect.ps1 bulunamadı.");
                case "timeout":
                    return L10n.T("Tespit zaman aşımına uğradı.");
                case "engine-error":
                    return L10n.T("Tespit çıktısı okunamadı.");
                default:
                    return string.IsNullOrEmpty(info.Detail)
                        ? L10n.T("Varsayılan tarayıcı kaydı bulunamadı.")
                        : info.Detail;
            }
        }

        // ================================================================== states
        private enum PillTone { Idle, Ok, Problem }

        private static readonly Brush AmberText = Frozen(Color.FromRgb(0xD9, 0xB3, 0x6C));
        private static readonly Brush AmberFill = Frozen(Color.FromArgb(0x12, 0xD9, 0xB3, 0x6C));
        private static readonly Brush AmberEdge = Frozen(Color.FromArgb(0x44, 0xD9, 0xB3, 0x6C));
        private static readonly Brush NeutralFill = Frozen(Color.FromArgb(0x08, 0xFF, 0xFF, 0xFF));
        private static readonly Brush NeutralEdge = Frozen(Color.FromArgb(0x22, 0xFF, 0xFF, 0xFF));

        private static Brush Frozen(Color color)
        {
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            return brush;
        }

        private void ApplySnapshot(Snapshot s)
        {
            if (s == null) s = new Snapshot();
            _snap = s;

            if (!s.Installed) StateNotInstalled(s);
            else if (!s.Running) StateStopped(s);
            else if (s.Healthy) StateHealthy(s);
            else StateProblem(s);

            UpdateRows(s);
            UpdateHeader(s);

            _updatedText.Text = L10n.T("son") + " " + DateTime.Now.ToString("HH:mm:ss");
            UpdateTray(s);
            MaybeAutoHeal(s);
            UpdateActionButtons();
            if (!_busy) UpdatePrimaryLabel();
        }

        private void StateNotInstalled(Snapshot s)
        {
            SetPill(L10n.T("KURULU DEĞİL"), PillTone.Idle);
            _statusDetail.Text = L10n.P(
                "NetCord bu bilgisayarda kurulu değil.\nKurulum ücretsiz WARP hesabı açar, uçları dener ve yalnızca tarayıcıyı tüneller.");
        }

        private void StateStopped(Snapshot s)
        {
            SetPill(L10n.T("KAPALI"), PillTone.Idle);
            _statusDetail.Text = L10n.P(
                "Tünel kapalı; tarayıcı şu an doğrudan gidiyor.\nBağlan tüneli açar, kurulum yerinde kalır.");
        }

        private void StateHealthy(Snapshot s)
        {
            SetPill(L10n.T("SAĞLIKLI"), PillTone.Ok);
            string route = s.DpiMode
                ? "DPI · 127.0.0.1:" + s.FragPort
                : s.ModeName + (string.IsNullOrEmpty(s.EndpointAddress)
                    ? ""
                    : " · uç " + s.EndpointAddress + ":" + s.EndpointPort);
            string latency = s.InternetChecked && s.InternetMs > 0 ? " · " + s.InternetMs + " ms" : "";
            string browser = _browser != null && _browser.Ok ? _browser.DisplayName : L10n.T("tarayıcı");
            _statusDetail.Text = L10n.P(
                "Tünel sağlıklı · " + route + latency + "\nYalnızca " + browser +
                " tünelleniyor; sekmeleri yenileyince geçerli olur.");
        }

        private void StateProblem(Snapshot s)
        {
            SetPill(L10n.T("SORUN VAR"), PillTone.Problem);
            var reasons = new List<string>();
            if (!s.SingBoxRunning) reasons.Add(L10n.T("sing-box çalışmıyor"));
            if (s.DpiMode && !s.FragRunning) reasons.Add(L10n.T("DPI proxy çalışmıyor"));
            if (s.DnsChecked && !s.DnsOk) reasons.Add(L10n.T("DNS çözümlenemiyor"));
            if (!s.TunUp) reasons.Add(L10n.T("TUN adaptörü ayakta değil"));
            if (s.InternetChecked && !s.InternetOk) reasons.Add(L10n.T("tünel trafiği doğrulanamadı"));
            if (reasons.Count == 0) reasons.Add(L10n.T("tünel doğrulanamadı"));
            if (reasons.Count > 3) reasons.RemoveRange(3, reasons.Count - 3);

            _statusDetail.Text = L10n.P("Sorun: " + string.Join(", ", reasons.ToArray()) +
                                        ".\nOnar düğmesi bozulan parçayı kendisi düzeltir.");
        }

        private void SetPill(string text, PillTone tone)
        {
            Color foreground;
            Color border;
            Color background;
            switch (tone)
            {
                case PillTone.Ok:
                    foreground = Color.FromRgb(0xF2, 0xF2, 0xF2);
                    border = Color.FromArgb(0x88, 0xF2, 0xF2, 0xF2);
                    background = Color.FromArgb(0x10, 0xFF, 0xFF, 0xFF);
                    break;
                case PillTone.Problem:
                    // inverse video: black on white, like a terminal alarm
                    foreground = Color.FromRgb(0x05, 0x05, 0x05);
                    border = Color.FromRgb(0xF2, 0xF2, 0xF2);
                    background = Color.FromRgb(0xF2, 0xF2, 0xF2);
                    break;
                default:
                    foreground = Color.FromRgb(0xA8, 0xA8, 0xA8);
                    border = Color.FromArgb(0x33, 0xFF, 0xFF, 0xFF);
                    background = Color.FromRgb(0x0B, 0x0B, 0x0B);
                    break;
            }

            var solid = new SolidColorBrush(foreground);
            solid.Freeze();
            var edge = new SolidColorBrush(border);
            edge.Freeze();
            var fill = new SolidColorBrush(background);
            fill.Freeze();

            _statusText.Text = text;
            _statusText.Foreground = solid;
            _statusPill.BorderBrush = edge;
            _statusPill.Background = fill;
            _statusDot.Fill = solid;
        }

        private void UpdateHeader(Snapshot s)
        {
            string browser = _browser != null && _browser.Ok ? _browser.DisplayName : "—";
            if (!_browser.Checked) _summaryBrowser.Text = L10n.P("Tarayıcı: " + browser);
            else _summaryBrowser.Text = L10n.P("Tarayıcı: " + browser);

            string tunnel;
            if (!s.Installed) tunnel = L10n.T("kurulu değil");
            else if (!s.Running) tunnel = L10n.T("kapalı");
            else
            {
                tunnel = s.ModeName;
                if (s.InternetChecked && s.InternetMs > 0) tunnel += " · " + s.InternetMs + " ms";
            }
            _summaryTunnel.Text = L10n.P("Tünel: " + tunnel);

            if (s.WarpcordRunning)
            {
                _takeoverText.Text = L10n.T("WarpCord tüneli çalışıyor; NetCord bağlanınca devralınacak.");
                _takeoverText.Foreground = AmberText;
                _takeoverLine.Background = AmberFill;
                _takeoverLine.BorderBrush = AmberEdge;
            }
            else
            {
                _takeoverText.Text = L10n.T("Kapsam: yalnızca tarayıcı ve NetCord.exe tünellenir.");
                _takeoverText.Foreground = Palette.Faint;
                _takeoverLine.Background = NeutralFill;
                _takeoverLine.BorderBrush = NeutralEdge;
            }
            _takeoverLine.Visibility = Visibility.Visible;

            _engineText.Text = DescribeEngineSource();
            _versionText.Text = "v" + AppInfo.Version;
        }

        private void UpdateRows(Snapshot s)
        {
            string browser = _browser != null && _browser.Ok ? _browser.DisplayName : "—";

            if (!s.Installed)
            {
                Row("status", L10n.T("kurulu değil"), Palette.Faint);
                Row("browser", browser, _browser != null && _browser.Ok ? Palette.Dim : Palette.Faint);
                Row("mode", "—", Palette.Faint);
                Row("endpoint", "—", Palette.Faint);
                Row("tun", L10n.T("yok"), Palette.Faint);
                Row("traffic", "—", Palette.Faint);
                Row("dns", "—", Palette.Faint);
                Row("ip", string.IsNullOrEmpty(s.PublicIp) ? "—" : s.PublicIp, Palette.Faint);
                Row("latency", "—", Palette.Faint);
                Row("heal", "—", Palette.Faint);
                Row("warpcord", WarpcordText(s), s.WarpcordRunning ? Palette.Amber : Palette.Faint);
                return;
            }

            if (s.Running && s.Healthy) Row("status", L10n.T("tünel sağlıklı"), Palette.Green);
            else if (s.Running) Row("status", L10n.T("sorun var"), Palette.Red);
            else Row("status", L10n.T("kapalı"), Palette.Amber);

            Row("browser", browser, _browser != null && _browser.Ok ? Palette.Dim : Palette.Amber);
            Row("mode", s.ModeName, s.DpiMode ? Palette.Cyan : Palette.Violet);

            string endpoint;
            if (s.DpiMode && s.FragPort > 0) endpoint = "127.0.0.1:" + s.FragPort + " " + L10n.T("(yerel proxy)");
            else if (!string.IsNullOrEmpty(s.EndpointAddress)) endpoint = s.EndpointAddress + ":" + s.EndpointPort;
            else endpoint = "—";
            Row("endpoint", endpoint, endpoint == "—" ? Palette.Faint : Palette.Dim);

            string tun = s.TunUp
                ? s.TunName + " · Up"
                : (s.TunPresent ? s.TunName + " · " + L10n.T("kapalı") : L10n.T("yok"));
            Row("tun", tun, s.TunUp ? Palette.Green : Palette.Amber);

            Row("traffic", s.TunRx > 0 || s.TunTx > 0
                    ? "RX " + Prober.FormatBytes(s.TunRx) + " · TX " + Prober.FormatBytes(s.TunTx)
                    : "—",
                s.TunRx > 0 ? Palette.Dim : Palette.Faint);

            Row("dns", s.DnsChecked ? DnsText(s) : "—", s.DnsOk ? Palette.Green : Palette.Red);
            Row("ip", string.IsNullOrEmpty(s.PublicIp) ? "—" : s.PublicIp,
                string.IsNullOrEmpty(s.PublicIp) ? Palette.Faint : Palette.Dim);
            Row("latency", s.InternetChecked ? Ms(s.InternetMs) : "—",
                s.InternetOk ? Palette.Dim : Palette.Amber);
            Row("heal", HealText(s), HealTone(s));
            Row("warpcord", WarpcordText(s), s.WarpcordRunning ? Palette.Amber : Palette.Faint);
        }

        private static string DnsText(Snapshot s)
        {
            if (!s.DnsOk) return string.IsNullOrEmpty(s.DnsDetail) ? L10n.T("sorun var") : s.DnsDetail;
            return (s.DnsMs > 0 ? s.DnsMs + " ms · " : "") +
                   (string.IsNullOrEmpty(s.DnsDetail) ? "DoH" : s.DnsDetail);
        }

        private static string Ms(int value)
        {
            return value > 0 ? value + " ms" : "—";
        }

        private static string HealText(Snapshot s)
        {
            if (string.IsNullOrEmpty(s.HealStatus) && string.IsNullOrEmpty(s.HealLastRun))
                return L10n.T("henüz yok");

            string label;
            if (string.Equals(s.HealStatus, "healthy", StringComparison.OrdinalIgnoreCase)) label = L10n.T("sağlıklı");
            else if (string.Equals(s.HealStatus, "repaired", StringComparison.OrdinalIgnoreCase)) label = L10n.T("onarıldı");
            else if (string.Equals(s.HealStatus, "failed", StringComparison.OrdinalIgnoreCase)) label = L10n.T("sorun sürüyor");
            else label = string.IsNullOrEmpty(s.HealStatus) ? L10n.T("henüz yok") : s.HealStatus;

            string when = FormatTime(s.HealLastRun);
            return when == null ? label : label + " · " + when;
        }

        private static Brush HealTone(Snapshot s)
        {
            if (string.IsNullOrEmpty(s.HealStatus)) return Palette.Faint;
            if (string.Equals(s.HealStatus, "healthy", StringComparison.OrdinalIgnoreCase)) return Palette.Dim;
            if (string.Equals(s.HealStatus, "repaired", StringComparison.OrdinalIgnoreCase)) return Palette.Amber;
            return Palette.Red;
        }

        private static string FormatTime(string text)
        {
            if (string.IsNullOrEmpty(text)) return null;
            DateTime parsed;
            if (DateTime.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.None, out parsed))
                return parsed.ToString("HH:mm");
            return text;
        }

        private string WarpcordText(Snapshot s)
        {
            if (s.WarpcordRunning) return L10n.T("çalışıyor") + " · " + L10n.T("devralınacak");
            return L10n.T("kapalı");
        }

        private void Row(string key, string value, Brush dot)
        {
            StatRow row;
            if (!_index.TryGetValue(key, out row)) return;
            row.Value = L10n.P(value);
            row.Dot = dot ?? Palette.Faint;
        }

        private void UpdateAdminUi()
        {
            bool admin = Elevation.IsAdmin;
            _adminDot.Fill = admin ? Palette.Green : Palette.Amber;
            _adminText.Text = admin ? L10n.T("yönetici") : L10n.T("yönetici değil");
            _adminDot.ToolTip = admin
                ? L10n.T("Yönetici olarak çalışıyor")
                : L10n.T("Yönetici hakları yok");
        }

        // ================================================================ actions
        private void UpdatePrimaryLabel()
        {
            if (_busy) return;

            string label;
            if (_snap == null) label = L10n.T("Kontrol ediliyor…");
            else if (_snap.Running) label = L10n.T("Bağlantıyı Kes");
            else if (_snap.Installed) label = L10n.T("Bağlan");
            else label = L10n.T("Kur ve Bağlan");

            _primary.Content = label;
            System.Windows.Automation.AutomationProperties.SetName(_primary, label);

            if (label == L10n.T("Bağlantıyı Kes"))
                _primary.ToolTip = L10n.T("Tüneli durdur; kurulum yerinde kalır");
            else if (label == L10n.T("Bağlan"))
                _primary.ToolTip = L10n.T("Tüneli aç ve tarayıcıyı doğrula");
            else
                _primary.ToolTip = L10n.T("Kur, tüneli aç ve yalnızca tarayıcıyı tünelle");

            if (!BrowserReady() && (_snap == null || !_snap.Running))
                _primary.ToolTip = L10n.T("Tarayıcı tespit edilemedi: ") + ExplainFailure(_browser);
        }

        private bool BrowserReady()
        {
            return _browser != null && _browser.Ok && !string.IsNullOrEmpty(_browser.Exe);
        }

        private void UpdateActionButtons()
        {
            bool running = _snap != null && _snap.Running;
            _primary.IsEnabled = !_busy && (running || BrowserReady());
            _repairBtn.IsEnabled = !_busy && _snap != null && _snap.Installed && Paths.RepairScript != null;
            _statusBtn.IsEnabled = !_busy && Paths.StatusScript != null;
            _diagBtn.IsEnabled = !_busy;
            _redetectBtn.IsEnabled = !_busy && !_detecting;
        }

        private void Primary_Click()
        {
            if (_busy) return;

            if (_snap != null && _snap.Running)
            {
                StartAction(ActionKind.Disconnect);
                return;
            }

            if (!BrowserReady())
            {
                _log.Separator(L10n.T("Tarayıcı tespit edilemedi") + " · " + DateTime.Now.ToString("HH:mm:ss"));
                _log.Write("  " + ExplainFailure(_browser), Palette.Red, false);
                _log.Write("  " + L10n.T("Önce Yeniden tespit et düğmesini dene."), Palette.Faint, false);
                SyncEmpty();
                Dialogs.Info(this, L10n.T("Tarayıcı tespit edilemedi"),
                    ExplainFailure(_browser) + "\n\n" +
                    L10n.T("NetCord yalnızca varsayılan tarayıcıyı tüneller; önce bir tarayıcı varsayılan olmalı."));
                return;
            }

            StartAction(ActionKind.Connect);
        }

        private void Diagnose_Click()
        {
            if (_busy) return;
            Snapshot s = _snap;
            _log.Separator(L10n.T("Tanı") + " · " + DateTime.Now.ToString("HH:mm:ss"));
            _log.Write("  " + L10n.T("motor") + ": " + DescribeEngineSource(), Palette.Faint, false);
            _log.Write("  " + L10n.T("yönetici") + ": " + (Elevation.IsAdmin ? L10n.T("evet") : L10n.T("hayır")),
                Palette.Faint, false);
            _log.Write("  " + L10n.T("tarayıcı") + ": " +
                       (_browser != null && _browser.Ok
                           ? _browser.DisplayName + " · " + _browser.Exe
                           : L10n.T("Bulunamadı") + " · " + ExplainFailure(_browser)),
                Palette.Faint, false);
            if (_browser != null && !string.IsNullOrEmpty(_browser.ProgId))
                _log.Write("  ProgId: " + _browser.ProgId, Palette.Faint, false);

            if (s == null)
            {
                _log.Write("  " + L10n.T("Durum henüz okunmadı."), Palette.Amber, false);
            }
            else
            {
                _log.Write("  installed=" + s.Installed + " running=" + s.Running +
                           " healthy=" + s.Healthy + " mode=" + (s.ModeName ?? "—"), Palette.Dim, false);
                _log.Write("  TUN: " + (s.TunUp ? "Up" : (s.TunStatus ?? "yok")) +
                           " · RX " + Prober.FormatBytes(s.TunRx) + " · TX " + Prober.FormatBytes(s.TunTx),
                    Palette.Dim, false);
                _log.Write("  DNS: " + (s.DnsChecked ? DnsText(s) : "—") +
                           " · internet: " + (s.InternetChecked ? Ms(s.InternetMs) : "—") +
                           " · IP: " + (s.PublicIp ?? "—"), Palette.Dim, false);
                _log.Write("  heal: " + (s.HealStatus ?? "—") + " · " + (s.HealLastRun ?? "—"),
                    Palette.Dim, false);
                _log.Write("  " + WarpcordLabel + ": " + (s.WarpcordRunning ? L10n.T("çalışıyor") : L10n.T("kapalı")) +
                           (s.WarpcordTasks.Count > 0 ? " · " + string.Join(", ", s.WarpcordTasks.ToArray()) : ""),
                    s.WarpcordRunning ? Palette.Amber : Palette.Dim, false);
                if (!string.IsNullOrEmpty(s.Error))
                    _log.Write("  hata: " + s.Error, Palette.Red, false);
            }
            _log.Write("  " + L10n.T("ayarlar") + ": " + Paths.SettingsPath + " · mod=" + _settings.Mode,
                Palette.Faint, false);
            SyncEmpty();
        }

        private void StartActionByName(string name)
        {
            StartAction(Actions.Parse(name, ActionKind.Status));
        }

        private void StartAction(ActionKind kind)
        {
            if (_busy) return;
            if (Actions.NeedsAdmin(kind) && !Elevation.IsAdmin)
            {
                RequestElevation(kind);
                return;
            }

            string browser = BrowserReady() ? _browser.Exe : null;
            ActionSpec spec = Actions.Build(kind, _settings, browser, false);
            if (spec.Script == null)
            {
                ScriptMissing(spec.MissingRelative);
                return;
            }

            _log.Separator(spec.Title + " · " + DateTime.Now.ToString("HH:mm:ss"));
            _log.Write("$ " + Path.GetFileName(spec.Script) + " " + spec.Switches, Palette.Faint, false);
            SyncEmpty();

            if (!_runner.Start(spec.Script, spec.Switches, Paths.RepoRoot ?? Paths.InstallDir))
            {
                _log.Write(L10n.T("Başlatılamadı."), Palette.Red, false);
                SyncEmpty();
                return;
            }

            _pendingKind = kind;
            SetBusy(true, spec.Title);
        }

        private void ScriptMissing(string relative)
        {
            _log.Separator(L10n.T("Betik bulunamadı"));
            _log.Write("  " + relative + " " + L10n.T("yok."), Palette.Red, false);
            _log.Write("  " + L10n.T("Aranan klasör") + ": " +
                       (Paths.RepoRoot ?? L10n.T("(bulunamadı, --repo ile belirtebilirsiniz)")),
                Palette.Faint, false);
            SyncEmpty();
        }

        private void RequestElevation(ActionKind kind)
        {
            string arguments = "--run " + Actions.Name(kind);
            if (Paths.RepoRoot != null && !Paths.IsEmbedded) arguments += " --repo \"" + Paths.RepoRoot + "\"";

            SingleInstance.Release();
            string error;
            if (Elevation.Relaunch(arguments, out error))
            {
                Close();
                return;
            }
            _log.Separator(L10n.T("Yönetici gerekli"));
            _log.Write("  " + error, Palette.Red, false);
            SyncEmpty();
            Dialogs.Info(this, L10n.T("Yönetici gerekli"), error);
        }

        private void SetBusy(bool busy, string title)
        {
            _busy = busy;

            _primary.IsEnabled = !busy;
            _repairBtn.IsEnabled = !busy && _snap != null && _snap.Installed;
            _statusBtn.IsEnabled = !busy;
            _diagBtn.IsEnabled = !busy;
            _redetectBtn.IsEnabled = !busy && !_detecting;

            if (busy)
            {
                _primary.Content = L10n.T("Çalışıyor…");
                _runPill.Visibility = Visibility.Visible;
                _runPillText.Text = L10n.T("çalışıyor");
                _runPillText.Foreground = Palette.Cyan;
                _runPillDot.Fill = Palette.Cyan;
                _runPill.Background = new SolidColorBrush(Color.FromArgb(0x16, 0xF2, 0xF2, 0xF2));
                _runPill.BorderBrush = new SolidColorBrush(Color.FromArgb(0x38, 0xF2, 0xF2, 0xF2));
                _runStepHost.Visibility = Visibility.Visible;
                _runStep.Text = title + " …";
                _cancelBtn.Visibility = Visibility.Visible;
                if (_spin != null) { try { _spin.Begin(this, true); } catch { } }
            }
            else
            {
                _cancelBtn.Visibility = Visibility.Collapsed;
                _runStepHost.Visibility = Visibility.Collapsed;
                if (_spin != null) { try { _spin.Stop(this); } catch { } }
                UpdatePrimaryLabel();
            }
        }

        private void OnRunFinished(int code, TimeSpan elapsed)
        {
            bool ok = code == 0;
            ActionKind? kind = _pendingKind;
            _pendingKind = null;

            _log.Write("", null, false);
            _log.Write((ok ? "✓ " : "✗ ") + L10n.T("İşlem") + " " +
                       (ok ? L10n.T("tamamlandı") : L10n.T("tamamlanamadı")) +
                       " · kod " + code + " · " + FormatDuration(elapsed),
                ok ? Palette.Green : Palette.Red, true);
            SyncEmpty();

            SetBusy(false, "");

            _runPill.Visibility = Visibility.Visible;
            _runPillText.Text = ok ? L10n.T("tamam") : L10n.T("hata");
            _runPillText.Foreground = ok ? Palette.Green : Palette.Red;
            _runPillDot.Fill = ok ? Palette.Green : Palette.Red;
            byte alpha = 0x16;
            Color tone = ok ? Color.FromRgb(0xF2, 0xF2, 0xF2) : Color.FromRgb(0xFF, 0x55, 0x55);
            _runPill.Background = new SolidColorBrush(Color.FromArgb(alpha, tone.R, tone.G, tone.B));
            _runPill.BorderBrush = new SolidColorBrush(Color.FromArgb(0x38, tone.R, tone.G, tone.B));

            Later(900, delegate { Task ignore = ProbeAsync(false); });
            Later(9000, delegate { if (!_busy) _runPill.Visibility = Visibility.Collapsed; });

            if (ok && kind == ActionKind.Connect)
            {
                _log.Write("  " + L10n.T("Bağlandı — sekmeleri yenile (Ctrl+F5)."), Palette.Green, false);
                SyncEmpty();
                if (_tray != null) _tray.Notify("NetCord", L10n.T("Bağlandı — sekmeleri yenile (Ctrl+F5)."), false);
            }
            else if (ok && kind == ActionKind.Disconnect)
            {
                _log.Write("  " + L10n.T("Bağlantı kesildi."), Palette.Dim, false);
                SyncEmpty();
                if (_tray != null) _tray.Notify("NetCord", L10n.T("Bağlantı kesildi."), false);
            }
        }

        private static string FormatDuration(TimeSpan elapsed)
        {
            if (elapsed.TotalSeconds < 60) return Math.Round(elapsed.TotalSeconds) + " sn";
            return Math.Round(elapsed.TotalMinutes, 1).ToString(CultureInfo.InvariantCulture) + " dk";
        }

        private static void Later(int milliseconds, Action action)
        {
            var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(milliseconds) };
            timer.Tick += delegate
            {
                timer.Stop();
                action();
            };
            timer.Start();
        }

        private void Cancel_Click()
        {
            if (!_busy) return;
            if (!Dialogs.Confirm(this, L10n.T("İşlemi iptal et"),
                    L10n.T("Süreç ağacı zorla durdurulacak. İşlem yarıda kalırsa tünel kapalı kalabilir; ardından Onar çalıştırabilirsin."),
                    L10n.T("İptal et"), true))
                return;
            _runner.Cancel();
        }

        // ================================================================ console
        private void SyncEmpty()
        {
            _consoleEmpty.Visibility = _log.IsEmpty ? Visibility.Visible : Visibility.Collapsed;
        }

        private void Copy_Click()
        {
            try
            {
                Clipboard.SetText(_log.Dump());
                _runPill.Visibility = Visibility.Visible;
                _runPillText.Text = L10n.T("kopyalandı");
                _runPillText.Foreground = Palette.Dim;
                _runPillDot.Fill = Palette.Dim;
                Later(2500, delegate { if (!_busy) _runPill.Visibility = Visibility.Collapsed; });
            }
            catch (Exception ex)
            {
                _log.Write(L10n.T("Panoya kopyalanamadı") + ": " + ex.Message, Palette.Red, false);
            }
        }

        private void Autoscroll_Changed()
        {
            if (_initializing) return;
            _settings.Autoscroll = _autoscroll.IsChecked == true;
            _log.Autoscroll = _settings.Autoscroll;
            if (_settings.Autoscroll) _consoleBox.ScrollToEnd();
        }

        // ================================================================ window
        private void ToggleMaximize()
        {
            WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        }

        private void TitleBar_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
        {
            if (IsInsideButton(e.OriginalSource as DependencyObject)) return;
            if (e.ClickCount == 2)
            {
                ToggleMaximize();
                return;
            }
            try { DragMove(); }
            catch (InvalidOperationException) { }
        }

        private static string DescribeEngineSource()
        {
            string root = Paths.RepoRoot;
            if (root == null) return L10n.T("motor bulunamadı");
            string label = Paths.IsEmbedded ? L10n.T("gömülü motor") : L10n.T("klasör");
            return label + " · " + root;
        }

        private static bool IsInsideButton(DependencyObject source)
        {
            while (source != null)
            {
                if (source is ButtonBase) return true;
                source = VisualTreeHelper.GetParent(source) ?? LogicalTreeHelper.GetParent(source);
            }
            return false;
        }

        private void OnStateChanged(object sender, EventArgs e)
        {
            bool maximized = WindowState == WindowState.Maximized;
            if (!_renderMode && WindowState == WindowState.Minimized && _settings.MinimizeToTray &&
                _tray != null && _tray.Visible)
            {
                Hide();
            }
            if (_rootBorder != null)
            {
                _rootBorder.BorderThickness = maximized ? new Thickness(0) : new Thickness(1);
                _rootBorder.Margin = maximized ? new Thickness(7) : new Thickness(0);
            }
            if (_maxIcon != null)
            {
                _maxIcon.Data = Geometry.Parse(maximized
                    ? "M 0,2.5 L 8,2.5 L 8,10.5 L 0,10.5 Z M 2.5,2.5 L 2.5,0.5 L 10.5,0.5 L 10.5,8.5 L 8,8.5"
                    : "M 0.5,0.5 L 10.5,0.5 L 10.5,10.5 L 0.5,10.5 Z");
            }
        }

        private void OnClosing(object sender, System.ComponentModel.CancelEventArgs e)
        {
            if (_renderMode)
            {
                SingleInstance.Release();
                return;
            }

            if (!_exiting && _tray != null && _tray.Visible && _settings.MinimizeToTray)
            {
                e.Cancel = true;
                Hide();
                if (!_trayHintShown)
                {
                    _trayHintShown = true;
                    _tray.Notify("NetCord", L10n.T("Tepside çalış"), false);
                }
                return;
            }

            if (_busy)
            {
                if (!Dialogs.Confirm(this, L10n.T("İşlem sürüyor"),
                        L10n.T("Devam eden işlem iptal edilecek. Uygulama kapatılsın mı?"),
                        L10n.T("Kapat"), true))
                {
                    e.Cancel = true;
                    return;
                }
                _runner.Cancel();
            }

            if (WindowState == WindowState.Normal)
            {
                _settings.Width = ActualWidth;
                _settings.Height = ActualHeight;
                _settings.Left = Left;
                _settings.Top = Top;
                _settings.HasBounds = true;
            }
            _settings.Maximized = WindowState == WindowState.Maximized;
            _settings.Save();
            DestroyTray();
            SingleInstance.Release();
        }
    }
}
