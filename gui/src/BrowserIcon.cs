using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NetCord
{
    /// <summary>
    /// The icon of a browser executable, taken straight from the exe the engine
    /// detected. Falls back to a neutral drawn browser-window glyph when the file
    /// is missing or the shell returns nothing.
    /// </summary>
    internal static class BrowserIcon
    {
        private static ImageSource _fallback;

        public static ImageSource FromExe(string exe)
        {
            if (string.IsNullOrEmpty(exe)) return null;
            try
            {
                if (!System.IO.File.Exists(exe)) return null;

                using (Icon icon = Icon.ExtractAssociatedIcon(exe))
                {
                    if (icon == null) return null;

                    // prefer the largest frame the file carries, up to 48 px
                    int size = Math.Max(32, Math.Min(48, icon.Width));
                    using (var scaled = new Icon(icon, new System.Drawing.Size(size, size)))
                    {
                        BitmapSource source = Imaging.CreateBitmapSourceFromHIcon(
                            scaled.Handle, Int32Rect.Empty,
                            BitmapSizeOptions.FromEmptyOptions());
                        source.Freeze();
                        return source;
                    }
                }
            }
            catch
            {
                return null;
            }
        }

        /// <summary>Neutral browser-window mark used while detection is pending or failed.</summary>
        public static ImageSource Fallback
        {
            get
            {
                if (_fallback != null) return _fallback;
                try
                {
                    using (var bitmap = new Bitmap(48, 48, System.Drawing.Imaging.PixelFormat.Format32bppArgb))
                    {
                        using (Graphics graphics = Graphics.FromImage(bitmap))
                        {
                            graphics.SmoothingMode = SmoothingMode.AntiAlias;
                            graphics.Clear(System.Drawing.Color.Transparent);

                            using (var frame = new System.Drawing.Pen(System.Drawing.Color.FromArgb(255, 0xF2, 0xF2, 0xF2), 2.2f))
                            using (var bar = new System.Drawing.Pen(System.Drawing.Color.FromArgb(255, 0x6B, 0x6B, 0x6B), 1.6f))
                            using (var dot = new SolidBrush(System.Drawing.Color.FromArgb(255, 0x6B, 0x6B, 0x6B)))
                            {
                                graphics.DrawRectangle(frame, 4.5f, 7.5f, 39f, 33f);
                                graphics.DrawLine(bar, 5f, 17f, 43f, 17f);
                                graphics.FillEllipse(dot, 8.5f, 10.5f, 3f, 3f);
                                graphics.FillEllipse(dot, 13.5f, 10.5f, 3f, 3f);
                                graphics.FillEllipse(dot, 18.5f, 10.5f, 3f, 3f);
                            }
                        }

                        IntPtr handle = bitmap.GetHicon();
                        try
                        {
                            BitmapSource source = Imaging.CreateBitmapSourceFromHIcon(
                                handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                            source.Freeze();
                            _fallback = source;
                            return source;
                        }
                        finally
                        {
                            DestroyIcon(handle);
                        }
                    }
                }
                catch
                {
                    return null;
                }
            }
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyIcon(IntPtr handle);
    }
}
