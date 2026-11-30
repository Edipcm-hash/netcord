using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using WinForms = System.Windows.Forms;

namespace NetCord
{
    internal enum TrayState
    {
        Unknown,
        Healthy,
        Problem,
        Busy
    }

    /// <summary>Status icon in the notification area, with a small menu and balloons.</summary>
    internal sealed class TrayIcon : IDisposable
    {
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyIcon(IntPtr handle);

        private readonly WinForms.NotifyIcon _notify;
        private readonly WinForms.ToolStripMenuItem _openItem;
        private readonly WinForms.ToolStripMenuItem _repairItem;
        private readonly WinForms.ToolStripMenuItem _exitItem;
        private readonly bool _notifications;
        private Icon _icon;
        private TrayState _state = (TrayState)(-1);
        private string _tooltip = "";

        public event Action OpenRequested;
        public event Action RepairRequested;
        public event Action ExitRequested;

        public TrayIcon(bool notifications)
        {
            _notifications = notifications;

            var menu = new WinForms.ContextMenuStrip();
            menu.ShowImageMargin = false;
            _openItem = new WinForms.ToolStripMenuItem(L10n.T("NetCord'u aç"));
            _repairItem = new WinForms.ToolStripMenuItem(L10n.T("Onar"));
            _exitItem = new WinForms.ToolStripMenuItem(L10n.T("Çıkış"));
            _openItem.Click += delegate { Raise(OpenRequested); };
            _repairItem.Click += delegate { Raise(RepairRequested); };
            _exitItem.Click += delegate { Raise(ExitRequested); };
            menu.Items.Add(_openItem);
            menu.Items.Add(_repairItem);
            menu.Items.Add(new WinForms.ToolStripSeparator());
            menu.Items.Add(_exitItem);

            _notify = new WinForms.NotifyIcon();
            _notify.Text = "NetCord";
            _notify.ContextMenuStrip = menu;
            _notify.Visible = false;
            _notify.DoubleClick += delegate { Raise(OpenRequested); };
            ApplyIcon(TrayState.Unknown);
        }

        public bool Visible
        {
            get { return _notify.Visible; }
        }

        public void Show()
        {
            _notify.Visible = true;
        }

        public void Hide()
        {
            _notify.Visible = false;
        }

        public void SetState(TrayState state, string tooltip)
        {
            if (state != _state) ApplyIcon(state);

            string text = string.IsNullOrEmpty(tooltip) ? "NetCord" : tooltip;
            if (text.Length > 63) text = text.Substring(0, 60) + "...";
            if (_tooltip == text) return;
            _tooltip = text;
            try { _notify.Text = text; }
            catch { }
        }

        public void RefreshLanguage()
        {
            _openItem.Text = L10n.T("NetCord'u aç");
            _repairItem.Text = L10n.T("Onar");
            _exitItem.Text = L10n.T("Çıkış");
        }

        public void Notify(string title, string body, bool warning)
        {
            if (!_notifications || !_notify.Visible) return;
            try
            {
                _notify.ShowBalloonTip(4000, title, body,
                    warning ? WinForms.ToolTipIcon.Warning : WinForms.ToolTipIcon.Info);
            }
            catch
            {
                // balloons are best effort
            }
        }

        private static void Raise(Action handler)
        {
            if (handler != null) handler();
        }

        private void ApplyIcon(TrayState state)
        {
            Icon icon = BuildIcon(state);
            Icon previous = _icon;
            _icon = icon;
            _state = state;
            try { _notify.Icon = icon; }
            catch { }
            if (previous != null)
            {
                try { previous.Dispose(); }
                catch { }
            }
        }

        private static Color ToneFor(TrayState state)
        {
            switch (state)
            {
                case TrayState.Healthy: return Color.FromArgb(255, 0xF2, 0xF2, 0xF2);
                case TrayState.Problem: return Color.FromArgb(255, 0xFF, 0x55, 0x55);
                case TrayState.Busy: return Color.FromArgb(255, 0xA8, 0xA8, 0xA8);
                default: return Color.FromArgb(255, 0x6B, 0x6B, 0x6B);
            }
        }

        private static Icon BuildIcon(TrayState state)
        {
            using (var bitmap = new Bitmap(32, 32, System.Drawing.Imaging.PixelFormat.Format32bppArgb))
            {
                using (Graphics graphics = Graphics.FromImage(bitmap))
                {
                    graphics.SmoothingMode = SmoothingMode.AntiAlias;
                    graphics.Clear(Color.Transparent);

                    using (GraphicsPath shape = RoundedRect(new Rectangle(1, 1, 30, 30), 4))
                    using (var fill = new SolidBrush(Color.FromArgb(255, 5, 5, 5)))
                    using (var border = new Pen(Color.FromArgb(255, 58, 58, 58), 1.2f))
                    {
                        graphics.FillPath(fill, shape);
                        graphics.DrawPath(border, shape);
                    }

                    // 5x5 pixel "N", the same mark as the window logo
                    graphics.SmoothingMode = SmoothingMode.None;
                    float cell = 3.4f;
                    float ox = 8.5f, oy = 9.5f;
                    int[,] glyph = new int[,]
                    {
                        { 1,0,0,0,1 },
                        { 1,1,0,0,1 },
                        { 1,0,1,0,1 },
                        { 1,0,0,1,1 },
                        { 1,0,0,0,1 }
                    };
                    using (var ink = new SolidBrush(Color.FromArgb(255, 242, 242, 242)))
                    {
                        for (int row = 0; row < 5; row++)
                            for (int col = 0; col < 5; col++)
                                if (glyph[row, col] == 1)
                                    graphics.FillRectangle(ink, ox + col * cell, oy + row * cell, cell, cell);
                    }

                    // state square in the corner: white = ok, red = problem, grey = busy
                    using (var dot = new SolidBrush(ToneFor(state)))
                        graphics.FillRectangle(dot, 22, 22, 6, 6);
                }

                IntPtr handle = bitmap.GetHicon();
                try
                {
                    using (Icon raw = Icon.FromHandle(handle))
                        return (Icon)raw.Clone();
                }
                finally
                {
                    DestroyIcon(handle);
                }
            }
        }

        private static GraphicsPath RoundedRect(Rectangle bounds, int radius)
        {
            int diameter = radius * 2;
            var path = new GraphicsPath();
            path.AddArc(bounds.X, bounds.Y, diameter, diameter, 180, 90);
            path.AddArc(bounds.Right - diameter, bounds.Y, diameter, diameter, 270, 90);
            path.AddArc(bounds.Right - diameter, bounds.Bottom - diameter, diameter, diameter, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - diameter, diameter, diameter, 90, 90);
            path.CloseFigure();
            return path;
        }

        public void Dispose()
        {
            try
            {
                _notify.Visible = false;
                if (_notify.ContextMenuStrip != null) _notify.ContextMenuStrip.Dispose();
                _notify.Dispose();
            }
            catch { }

            if (_icon != null)
            {
                try { _icon.Dispose(); }
                catch { }
                _icon = null;
            }
        }
    }
}
