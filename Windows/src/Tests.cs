using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Windows.Forms;
using System.Collections.Generic;

namespace FrameSnap {
    static class Tests {
        static void Check(bool value,string name) {
            if (!value) throw new InvalidOperationException("FAIL "+name);
            Console.WriteLine("PASS "+name);
        }
        public static void Run(string root) {
            EditorTests.Run();
            Directory.CreateDirectory(root);
            string dir = Path.Combine(root,Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try {
                Check(Selection.Box(new Point(100,80),new Point(-12,12),new Size(200,120))==
                    new Rectangle(0,12,100,68),"reverse drag, clamp");
                Check(Media.Fit(new Size(1920,1080))==new Size(960,540),"downscale");
                Check(Media.Fit(new Size(110,90))==new Size(110,90),"small native size");
                Rectangle work=new Rectangle(-1920,0,1920,1080), area=new Rectangle(-1600,40,500,700);
                Size size=new Size(184,42);
                Rectangle tool=RecordUI.Placement(area,work,size);
                Check(!tool.IsEmpty && !area.IntersectsWith(tool) && work.Contains(tool),"negative monitor");
                Check(RecordUI.Placement(work,work,size).IsEmpty,"full monitor");
                string png=Media.PathFor(dir,false);
                using (Bitmap canvas=new Bitmap(200,110,PixelFormat.Format24bppRgb)) {
                    using(Graphics g=Graphics.FromImage(canvas)) g.Clear(Color.Navy);
                    Media.SavePng(canvas,png);
                    using(Bitmap read=new Bitmap(png))
                        Check(read.Size==canvas.Size && read.GetPixel(0,0).B==128,"PNG round trip");
                    DataObject snap=Media.ClipboardItem(png);
                    Check(snap.ContainsImage() && snap.GetDataPresent("PNG",false),"PNG clipboard");
                    foreach(int length in new int[]{1,12}) {
                        string path=Media.PathFor(dir,true);
                        using(FileStream file=File.Create(path))
                        using(GifWriter writer=new GifWriter(file,canvas.Size)) {
                            for(int i=0;i<length;i++) {
                                using(Graphics g=Graphics.FromImage(canvas)) {
                                    g.Clear(i==0 ? Color.Red : Color.Blue);
                                    g.FillEllipse(Brushes.White,i*8,28,30,30);
                                }
                                writer.Add(canvas,i*100);
                            }
                            writer.Finish(1200);
                        }
                        using(Bitmap read=new Bitmap(path)) {
                            int frames=read.GetFrameCount(FrameDimension.Time);
                            Check(frames==Math.Max(2,length),"GIF frame count");
                            Check(BitConverter.ToUInt16(read.GetPropertyItem(0x5101).Value,0)==0,"loop forever");
                            byte[] delays=read.GetPropertyItem(0x5100).Value;
                            int ticks=0;
                            for (int i=0;i<frames;i++) {
                                // Some decoders return just the active frame's delay.
                                if(delays.Length==4) {
                                    read.SelectActiveFrame(FrameDimension.Time,i);
                                    ticks+=BitConverter.ToInt32(read.GetPropertyItem(0x5100).Value,0);
                                } else ticks+=BitConverter.ToInt32(delays,i*4);
                            }
                            Check(ticks==120,"GIF timing");
                            read.SelectActiveFrame(FrameDimension.Time,0);
                            Check(read.GetPixel(174,70).R>200,"first frame");
                            read.SelectActiveFrame(FrameDimension.Time,frames-1);
                            if(length>1) Check(read.GetPixel(174,70).B>200,"final frame");
                        }
                        DataObject clip=Media.ClipboardItem(path);
                        string[] files=clip.GetData(DataFormats.FileDrop,false) as string[];
                        Check(files!=null && files.Length==1 && files[0]==path && !clip.GetDataPresent(DataFormats.Bitmap,false),"GIF file drop");
                        if(Environment.OSVersion.Platform==PlatformID.Win32NT)
                            Check(clip.GetFileDropList()[0]==path,"Windows file drop conversion");
                        foreach(string format in new string[]{"GIF","image/gif"}) {
                            MemoryStream stream=clip.GetData(format,false) as MemoryStream;
                            Check(stream!=null && stream.Length==new FileInfo(path).Length,"GIF raw bytes "+format);
                        }
                    }
                }
                if (Environment.GetEnvironmentVariable("GITHUB_ACTIONS")=="true") {
                    using(Home form=new Home()) {
                        IntPtr hwnd=form.Handle;
                        Check(hwnd!=IntPtr.Zero && form.Controls.Count>=10,"home window");
                    }
                }
                File.WriteAllText(Path.Combine(root,"passed.txt"),"FrameSnap Windows tests passed");
            } finally { Directory.Delete(dir,true); }
        }
    }
}
