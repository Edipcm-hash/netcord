using System;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NetCord
{
    /// <summary>Embedded logo bitmaps, loaded once and frozen for cross-thread use.</summary>
    internal static class Assets
    {
        private static BitmapSource _logo256;
        private static BitmapSource _logo64;
        private static BitmapSource _logo32;

        public static BitmapSource Logo256
        {
            get
            {
                if (_logo256 == null) _logo256 = Load("NetCord.Assets.netcord-256.png");
                return _logo256;
            }
        }

        public static BitmapSource Logo64
        {
            get
            {
                if (_logo64 == null) _logo64 = Load("NetCord.Assets.netcord-64.png");
                return _logo64;
            }
        }

        public static BitmapSource Logo32
        {
            get
            {
                if (_logo32 == null) _logo32 = Load("NetCord.Assets.netcord-32.png");
                return _logo32;
            }
        }

        private static BitmapSource Load(string name)
        {
            var asm = typeof(Assets).Assembly;
            using (var stream = asm.GetManifestResourceStream(name))
            {
                if (stream == null) throw new InvalidOperationException("Gorsel kaynagi bulunamadi: " + name);
                var frame = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
                frame.Freeze();
                return frame;
            }
        }
    }

    /// <summary>Fixed colours used by the live status widgets.</summary>
    internal static class Palette
    {
        public static readonly SolidColorBrush Green = Make(0xEA, 0xEA, 0xEA);
        public static readonly SolidColorBrush Amber = Make(0xB4, 0xB4, 0xB4);
        public static readonly SolidColorBrush Red = Make(0xFF, 0x55, 0x55);
        public static readonly SolidColorBrush Cyan = Make(0xF2, 0xF2, 0xF2);
        public static readonly SolidColorBrush Violet = Make(0xC9, 0xC9, 0xC9);
        public static readonly SolidColorBrush Faint = Make(0x6B, 0x6B, 0x6B);
        public static readonly SolidColorBrush Dim = Make(0xA8, 0xA8, 0xA8);
        public static readonly SolidColorBrush Text = Make(0xF2, 0xF2, 0xF2);
        public static readonly SolidColorBrush White = Make(0xFF, 0xFF, 0xFF);

        public static SolidColorBrush Make(byte r, byte g, byte b)
        {
            var brush = new SolidColorBrush(Color.FromRgb(r, g, b));
            brush.Freeze();
            return brush;
        }
    }
}
