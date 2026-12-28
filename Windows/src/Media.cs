using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace FrameSnap {
    // Stream one opaque frame at a time. Use GDI+ for palette quantization and LZW.
    // Retain the previous frame only until the next timestamp gives its duration.
    sealed class GifWriter : IDisposable {
        readonly BinaryWriter output;
        readonly Size size;
        byte[] pending;
        long last;
        int count;
        public GifWriter(Stream target, Size dimensions) {
            size = dimensions;
            output = new BinaryWriter(target, Encoding.ASCII, true);
            output.Write(Encoding.ASCII.GetBytes("GIF89a"));
            output.Write((ushort)size.Width); output.Write((ushort)size.Height);
            output.Write(new byte[]{0x70,0,0,0x21,0xff,11});
            output.Write(Encoding.ASCII.GetBytes("NETSCAPE2.0"));
            output.Write(new byte[]{3,1,0,0,0});
        }
        static int SkipBlocks(byte[] data, int p) {
            while (p < data.Length) {
                int n = data[p++];
                if (n == 0) return p;
                p += n;
            }
            throw new InvalidDataException("GIF 数据块不完整。");
        }
        void WriteFrame(int delay) {
            byte[] b = pending;
            int table = 13, colors = (b[10] & 128) == 0 ? 0 : 6 << (b[10] & 7);
            int p = 13 + colors;
            while (b[p] == 0x21) p = SkipBlocks(b, p+2);
            if (b[p] != 0x2c) throw new InvalidDataException("GIF 缺少图像。");
            int flag = b[p+9];
            int pixels = p+10;
            if ((flag & 128) != 0) {
                table = pixels;
                colors = 6 << (flag & 7);
                pixels += colors;
            } else flag = (flag & 64) | 128 | (b[10] & 7);
            if (colors == 0) throw new InvalidDataException("GIF 色表为空。");
            int end = SkipBlocks(b, pixels+1);
            output.Write(new byte[]{0x21,0xf9,4,4});
            output.Write((ushort)Math.Max(2, Math.Min(65535,delay)));
            output.Write((ushort)0);
            output.Write(b,p,9); output.Write((byte)flag);
            output.Write(b,table,colors);
            output.Write(b,pixels,end-pixels);
            count++;
        }
        public void Add(Bitmap frame, long ms) {
            if (frame.Size != size) throw new ArgumentException("GIF 画面尺寸变化。");
            if (pending != null) WriteFrame((int)((ms+5)/10 - (last+5)/10));
            using (MemoryStream one = new MemoryStream()) {
                frame.Save(one, ImageFormat.Gif);
                pending = one.ToArray();
            }
            last = ms;
        }
        public void Finish(long ms) {
            if (pending == null) throw new InvalidOperationException("未收到画面。");
            int ticks = (int)((ms+5)/10 - (last+5)/10);
            if (count == 0) { ticks = Math.Max(4,ticks); WriteFrame(ticks/2); ticks -= ticks/2; }
            WriteFrame(ticks);
            output.Write((byte)0x3b);
            output.Flush();
            pending = null;
        }
        public void Dispose() { output.Dispose(); }
    }

    static class Media {
        public const int MaxMs = 20000;
        public static Size Fit(Size area, int edge=960) {
            double factor = Math.Min(1.0, (double)edge / Math.Max(area.Width, area.Height));
            return new Size(Math.Max(1,(int)Math.Round(area.Width*factor)),
                            Math.Max(1,(int)Math.Round(area.Height*factor)));
        }
        [StructLayout(LayoutKind.Sequential)]
        struct CursorInfo { public int size, flags; public IntPtr cursor; public Point pos; }
        [StructLayout(LayoutKind.Sequential)]
        struct Hotspot { public int icon, x, y; public IntPtr mask, color; }
        [DllImport("user32.dll")] static extern bool GetCursorInfo(ref CursorInfo info);
        [DllImport("user32.dll")] static extern bool GetIconInfo(IntPtr icon, out Hotspot spot);
        [DllImport("user32.dll")] static extern bool DrawIconEx(IntPtr dc, int x,int y,IntPtr icon,int w,int h,int step,IntPtr brush,int flags);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
        static void DrawPointer(Graphics g, Rectangle area) {
            CursorInfo info = new CursorInfo();
            info.size = Marshal.SizeOf(typeof(CursorInfo));
            Hotspot spot;
            if (!GetCursorInfo(ref info) || info.flags != 1 || !GetIconInfo(info.cursor, out spot)) return;
            try {
                IntPtr dc = g.GetHdc();
                try { DrawIconEx(dc, info.pos.X-area.Left-spot.x, info.pos.Y-area.Top-spot.y,
                                 info.cursor, 0, 0, 0, IntPtr.Zero, 3); }
                finally { g.ReleaseHdc(dc); }
            } finally {
                if (spot.mask != IntPtr.Zero) DeleteObject(spot.mask);
                if (spot.color != IntPtr.Zero) DeleteObject(spot.color);
            }
        }
        public static Bitmap Capture(Rectangle area, bool pointer) {
            Bitmap raw = new Bitmap(area.Width,area.Height,PixelFormat.Format24bppRgb);
            try {
                using (Graphics g = Graphics.FromImage(raw)) {
                    g.CopyFromScreen(area.Location,Point.Empty,area.Size,CopyPixelOperation.SourceCopy);
                    if (pointer) DrawPointer(g,area);
                }
                return raw;
            } catch { raw.Dispose(); throw; }
        }
        public static string PathFor(string folder, bool gif) {
            Directory.CreateDirectory(folder);
            return Path.Combine(folder,"FrameSnap-"+DateTime.Now.ToString("yyyyMMdd-HHmmss-fff")+
                                "-"+Guid.NewGuid().ToString("N").Substring(0,5)+(gif?".gif":".png"));
        }
        public static void SavePng(Bitmap image,string path) {
            string temp = path+".part";
            try {
                image.Save(temp,ImageFormat.Png);
                File.Move(temp,path);
            } finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        public static void Record(Rectangle area, bool pointer, string file, ManualResetEventSlim stop, Stopwatch clock, int fps, int edge) {
            string temp = file+".part";
            Size size = Fit(area.Size,edge);
            int interval=(int)Math.Round(1000.0/fps);
            try {
                using (FileStream stream = new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                using (GifWriter gif = new GifWriter(stream,size))
                using (Bitmap scaled = new Bitmap(size.Width,size.Height,PixelFormat.Format24bppRgb)) {
                    long next = 0;
                    do {
                        long now = clock.ElapsedMilliseconds;
                        if (now >= MaxMs && next > 0) break;
                        using (Bitmap raw = Capture(area,pointer)) {
                            if (size == area.Size) gif.Add(raw, now);
                            else {
                                using (Graphics g = Graphics.FromImage(scaled)) {
                                    g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                                    g.DrawImage(raw, 0, 0, size.Width, size.Height);
                                }
                                gif.Add(scaled, now);
                            }
                        }
                        next = Math.Max(next+interval, now+interval);
                        int wait = (int)Math.Max(0,Math.Min(next,MaxMs)-clock.ElapsedMilliseconds);
                        if (stop.Wait(wait)) break;
                    } while (clock.ElapsedMilliseconds < MaxMs);
                    gif.Finish(Math.Min(MaxMs,clock.ElapsedMilliseconds));
                }
                File.Move(temp,file);
            } finally { if(File.Exists(temp)) File.Delete(temp); }
        }
        public static string Archive(string path) {
            string zip=Path.Combine(Path.GetDirectoryName(path),Path.GetFileNameWithoutExtension(path)+"-"+Guid.NewGuid().ToString("N").Substring(0,6)+".zip");
            string temp=zip+".part";
            try {
                using(var stream=new FileStream(temp,FileMode.CreateNew,FileAccess.Write))
                using(var archive=new ZipArchive(stream,ZipArchiveMode.Create))
                using(var entry=archive.CreateEntry(Path.GetFileName(path),CompressionLevel.NoCompression).Open())
                using(var file=File.OpenRead(path)) file.CopyTo(entry);
                File.Move(temp,zip);
                return zip;
            } finally { if(File.Exists(temp)) File.Delete(temp); }
        }
        // File-only mode does not offer a bitmap or any convertible image representation.
        public static DataObject ClipboardItem(string path,bool fileOnly=false) {
            DataObject data = new DataObject();
            bool gif = Path.GetExtension(path).Equals(".gif",StringComparison.OrdinalIgnoreCase);
            if (gif) {
                using(var image=Image.FromFile(path)) {
                    if(image.RawFormat.Guid!=ImageFormat.Gif.Guid || image.GetFrameCount(FrameDimension.Time)<2)
                        throw new InvalidDataException("文件不是多帧 GIF。");
                }
            }
            if(fileOnly) {
                if(!File.Exists(path)) throw new FileNotFoundException("文件已移动或删除。");
                data.SetData(DataFormats.FileDrop,true,new string[]{path});
                return data;
            }
            if (gif) {
                byte[] bytes = File.ReadAllBytes(path);
                data.SetData("GIF",false,new MemoryStream(bytes,false));
                data.SetData("image/gif",false,new MemoryStream(bytes,false));
            } else {
                using (Image png = Image.FromFile(path)) data.SetImage(new Bitmap(png));
                data.SetData("PNG",false,new MemoryStream(File.ReadAllBytes(path),false));
            }
            data.SetData(DataFormats.FileDrop,true,new string[]{path});
            return data;
        }
        public static void Copy(string path,bool fileOnly=false) {
            DataObject data = ClipboardItem(path,fileOnly);
            try { Clipboard.SetDataObject(data,true,8,60); }
            finally {
                Image bitmap = data.GetData(DataFormats.Bitmap,false) as Image;
                if (bitmap != null) bitmap.Dispose();
            }
        }
    }
}
