using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace FrameSnap {
    // Only used for the application's own opaque recordings, after saving the original.
    static class ShareGif {
        public static string Create(string original,int mb) {
            if (mb!=1 && mb!=5 && mb!=10) return null;
            string output=Path.Combine(Path.GetDirectoryName(original),Path.GetFileNameWithoutExtension(original)+"-share.gif");
            string tmp=output+"."+Guid.NewGuid().ToString("N")+".part";
            try {
                byte[] encoded=Compress(original,mb*1000000);
                using(var file=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write))
                    file.Write(encoded,0,encoded.Length);
                File.Move(tmp,output);
                return output;
            } finally { if(File.Exists(tmp)) File.Delete(tmp); }
        }
        public static int[] Delays(Image source) {
            int n=source.GetFrameCount(FrameDimension.Time);
            if(n<2 || source.RawFormat.Guid!=ImageFormat.Gif.Guid) throw new InvalidDataException("动图数据不完整。");
            byte[] data=source.GetPropertyItem(0x5100).Value;
            var ticks=new int[n];
            for(int i=0;i<n;i++) {
                if(data.Length==4) {
                    source.SelectActiveFrame(FrameDimension.Time,i);
                    ticks[i]=BitConverter.ToInt32(source.GetPropertyItem(0x5100).Value,0);
                } else ticks[i]=BitConverter.ToInt32(data,i*4);
                ticks[i]=Math.Max(2,Math.Min(65535,ticks[i]));
            }
            return ticks;
        }
        static int[] ReadFrame(Image source,int index,int w,int h) {
            source.SelectActiveFrame(FrameDimension.Time,index);
            using(var image=new Bitmap(w,h,PixelFormat.Format32bppRgb)) {
                var bounds=new Rectangle(0,0,w,h);
                using(Graphics g=Graphics.FromImage(image))
                using(var attributes=new ImageAttributes()) {
                    attributes.SetWrapMode(WrapMode.TileFlipXY);
                    g.InterpolationMode=InterpolationMode.HighQualityBilinear;
                    g.DrawImage(source,bounds,0,0,source.Width,source.Height,GraphicsUnit.Pixel,attributes);
                }
                BitmapData lockData=image.LockBits(bounds,ImageLockMode.ReadOnly,PixelFormat.Format32bppRgb);
                try {
                    var pixels=new int[w*h];
                    for(int y=0;y<h;y++) Marshal.Copy(IntPtr.Add(lockData.Scan0,y*lockData.Stride),pixels,y*w,w);
                    return pixels;
                } finally { image.UnlockBits(lockData); }
            }
        }
        public static byte[] Compress(string original,int limit) {
            using(var source=Image.FromFile(original)) {
                int[] delays=Delays(source);
                int n=delays.Length, longest=Math.Max(source.Width,source.Height);
                var palette=new GifPalette();
                int samples=Math.Min(n,8);
                for(int i=0;i<samples;i++)
                    palette.Sample(ReadFrame(source,i*(n-1)/(samples-1),source.Width,source.Height));
                palette.Build();
                for(int edge=longest;;) {
                    int w=Math.Max(1,(source.Width*edge+longest/2)/longest);
                    int h=Math.Max(1,(source.Height*edge+longest/2)/longest);
                    using(var stream=new MemoryStream())
                    using(var output=new BinaryWriter(stream,Encoding.ASCII,true)) {
                        var writer=new DeltaGif(output,w,h,palette);
                        int frames=0;
                        for(int i=0;i<n;i++) {
                            writer.Add(ReadFrame(source,i,w,h),delays[i]);
                            frames++;
                            if(stream.Length+1>limit) break;
                        }
                        if(frames==n && stream.Length+1<=limit) {
                            output.Write((byte)0x3b);
                            output.Flush();
                            stream.Position=0;
                            using(var verify=Image.FromStream(stream)) {
                                if(verify.GetFrameCount(FrameDimension.Time)!=n)
                                    throw new InvalidDataException("分享版校验失败。");
                                verify.SelectActiveFrame(FrameDimension.Time,n-1);
                            }
                            return stream.ToArray();
                        }
                        if(edge<=32) throw new InvalidDataException("无法达到大小目标。");
                        edge=Math.Max(32,edge*(frames*3<n?55:78)/100);
                    }
                }
            }
        }
    }

    // Median cut on a 5-bit histogram, with one cached map for the entire recording.
    sealed class GifPalette {
        readonly int[] freq=new int[32768];
        readonly byte[] lookup=new byte[32768];
        public readonly List<byte> Colors=new List<byte>();
        static int Key(int rgb) { return ((rgb>>9)&0x7c00)|((rgb>>6)&0x3e0)|((rgb>>3)&31); }
        static int Channel(int bin,int shift) { return ((bin>>shift)&31)*255/31; }
        public void Sample(int[] pixels) {
            for(int i=0;i<pixels.Length;i+=7) freq[Key(pixels[i])]++;
        }
        static readonly int[] Shifts={10,5,0};
        sealed class Box {
            public List<int> bins;
            public int axis,weight;
            public long score;
            public Box(List<int> values,int[] frequency) {
                bins=values;
                foreach(int v in bins) weight+=frequency[v];
                int span=0;
                foreach(int shift in Shifts) {
                    int low=255,high=0;
                    foreach(int v in bins) {
                        int c=Channel(v,shift);
                        low=Math.Min(low,c); high=Math.Max(high,c);
                    }
                    if(high-low>span) { span=high-low; axis=shift; }
                }
                score=(long)span*span*weight;
            }
        }
        public void Build() {
            int[] levels={0,10,21,31};
            foreach(int r in levels) foreach(int g in levels) foreach(int b in levels) freq[r*1024+g*32+b]++;
            var bins=new List<int>();
            for(int i=0;i<freq.Length;i++) if(freq[i]>0) bins.Add(i);
            var boxes=new List<Box>{new Box(bins,freq)};
            while(boxes.Count<255) {
                int j=0;
                for(int i=1;i<boxes.Count;i++) if(boxes[i].score>boxes[j].score) j=i;
                Box box=boxes[j];
                if(box.score==0) break;
                bins=box.bins;
                bins.Sort(delegate(int a,int b) {
                    int d=Channel(a,box.axis)-Channel(b,box.axis);
                    return d==0 ? a-b : d;
                });
                int mid=0,sum=0;
                while(mid<bins.Count-1 && sum*2<box.weight) sum+=freq[bins[mid++]];
                boxes[j]=new Box(bins.GetRange(0,mid),freq);
                boxes.Add(new Box(bins.GetRange(mid,bins.Count-mid),freq));
            }
            foreach(Box box in boxes) foreach(int shift in Shifts) {
                int sum=0;
                foreach(int bin in box.bins) sum+=Channel(bin,shift)*freq[bin];
                Colors.Add((byte)((sum+box.weight/2)/box.weight));
            }
        }
        public byte Index(int pixel) {
            int bin=Key(pixel);
            if(lookup[bin]==0) {
                int r=Channel(bin,10),g=Channel(bin,5),b=Channel(bin,0),best=int.MaxValue;
                for(int i=0;i<Colors.Count;i+=3) {
                    int dr=r-Colors[i],dg=g-Colors[i+1],db=b-Colors[i+2];
                    int d=dr*dr*2+dg*dg*3+db*db;
                    if(d<best) { best=d; lookup[bin]=(byte)(1+i/3); }
                }
            }
            return (byte)(lookup[bin]-1);
        }
    }

    // Disposal 1 retains the canvas. Palette index 255 skips unchanged pixels.
    sealed class DeltaGif {
        readonly BinaryWriter output;
        readonly int width,height;
        readonly GifPalette palette;
        readonly byte[] previous,delta;
        bool first=true;
        public DeltaGif(BinaryWriter dst,int w,int h,GifPalette colors) {
            output=dst; width=w; height=h; palette=colors;
            previous=new byte[w*h]; delta=new byte[w*h];
            output.Write(Encoding.ASCII.GetBytes("GIF89a"));
            output.Write((ushort)w); output.Write((ushort)h);
            output.Write(new byte[]{0xf7,0,0});
            output.Write(colors.Colors.ToArray());
            output.Write(new byte[768-colors.Colors.Count]);
            output.Write(new byte[]{0x21,0xff,11});
            output.Write(Encoding.ASCII.GetBytes("NETSCAPE2.0"));
            output.Write(new byte[]{3,1,0,0,0});
        }
        public void Add(int[] pixels,int delay) {
            int left=width,top=height,right=0,bottom=0;
            for(int i=0;i<pixels.Length;i++) {
                byte color=palette.Index(pixels[i]);
                if(!first && previous[i]==color) {delta[i]=255;continue;}
                previous[i]=delta[i]=color;
                int x=i%width,y=i/width;
                left=Math.Min(left,x); right=Math.Max(right,x);
                top=Math.Min(top,y); bottom=Math.Max(bottom,y);
            }
            if(left==width) {left=top=0;}
            output.Write(new byte[]{0x21,0xf9,4,(byte)(first?4:5)});
            output.Write((ushort)delay);
            output.Write(new byte[]{255,0,0x2c});
            output.Write((ushort)left); output.Write((ushort)top);
            output.Write((ushort)(right-left+1)); output.Write((ushort)(bottom-top+1));
            output.Write(new byte[]{0,8});
            var encoder=new GifLzw(output);
            for(int y=top;y<=bottom;y++) for(int x=left;x<=right;x++) encoder.Push(delta[y*width+x]);
            encoder.Finish();
            first=false;
        }
    }

    sealed class GifLzw {
        readonly BinaryWriter output;
        readonly uint[] table=new uint[8192];
        readonly byte[] block=new byte[255];
        int count,next=258,bits=9,buffer,used,prefix=-1;
        public GifLzw(BinaryWriter dst) {output=dst;}
        void Flush() {
            if(count==0) return;
            output.Write((byte)count); output.Write(block,0,count); count=0;
        }
        void Emit(int code) {
            buffer|=code<<used; used+=bits;
            while(used>=8) {
                block[count++]=(byte)(buffer&255);
                if(count==255) Flush();
                buffer>>=8; used-=8;
            }
            if(next==(1<<bits) && bits<12) bits++;
        }
        public void Push(int symbol) {
            if(prefix<0) { Emit(256); prefix=symbol; return; }
            uint key=(uint)(prefix<<8|symbol);
            int slot=(int)(unchecked(key*2654435761u)>>19);
            while(table[slot]!=0) {
                if((table[slot]>>12)==key) { prefix=(int)(table[slot]&4095); return; }
                slot=(slot+1)&8191;
            }
            Emit(prefix);
            if(next<4096) table[slot]=(key<<12)|(uint)next++;
            else { Emit(256); bits=9;next=258;Array.Clear(table,0,table.Length); }
            prefix=symbol;
        }
        public void Finish() {
            Emit(prefix); Emit(257);
            if(used>0) block[count++]=(byte)(buffer&255);
            Flush(); output.Write((byte)0);
        }
    }
}
