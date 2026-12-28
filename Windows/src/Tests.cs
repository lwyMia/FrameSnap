using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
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
                Check(Media.Fit(new Size(1920,1080),480)==new Size(480,270),"configured GIF edge");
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
                    string disguised=Media.PathFor(dir,true);
                    File.Copy(png,disguised);
                    bool rejected=false;
                    try {Media.ClipboardItem(disguised,true);} catch(InvalidDataException) {rejected=true;}
                    Check(rejected,"PNG renamed GIF rejected before copy");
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
                        byte[] original=File.ReadAllBytes(path);
                        string share=ShareGif.Create(path,5);
                        Check(ShareGif.Create(path,0)==null && File.Exists(share),"share mode and original mode");
                        Check(Convert.ToBase64String(original)==Convert.ToBase64String(File.ReadAllBytes(path)),"keep original unchanged");
                        using(var output=Image.FromFile(share)) {
                            int[] time=ShareGif.Delays(output);
                            int total=0; foreach(int tick in time) total+=tick;
                            Check(time.Length==Math.Max(2,length) && total==120,"share frames and duration");
                            Check(BitConverter.ToUInt16(output.GetPropertyItem(0x5101).Value,0)==0,"share loop");
                            output.SelectActiveFrame(FrameDimension.Time,time.Length-1);
                            using(var visible=new Bitmap(output)) {
                                Check(length==1 || visible.GetPixel(174,70).B>200,"share motion");
                            }
                        }
                        var fileOnly=Media.ClipboardItem(share,true);
                        Check(fileOnly.GetFormats(false).Length==1 &&
                              ((string[])fileOnly.GetData(DataFormats.FileDrop,false))[0]==share,"only file drop");
                        var dual=Media.ClipboardItem(share,false);
                        var paths=dual.GetData(DataFormats.FileDrop,false) as string[];
                        Check(paths!=null && paths.Length==1 && paths[0]==share &&
                              !dual.GetDataPresent(DataFormats.Bitmap,false) && !dual.GetDataPresent("PNG",false),"one share, no bitmap");
                        foreach(string type in new string[]{"GIF","image/gif"}) {
                            var raw=dual.GetData(type,false) as MemoryStream;
                            Check(raw!=null && Convert.ToBase64String(raw.ToArray())==Convert.ToBase64String(File.ReadAllBytes(share)),
                                  "exact share bytes "+type);
                        }
                        string zip=Media.Archive(share);
                        using(var stream=File.OpenRead(zip))
                        using(var archive=new ZipArchive(stream,ZipArchiveMode.Read))
                        using(var input=archive.Entries[0].Open())
                        using(var memory=new MemoryStream()) {
                            input.CopyTo(memory);
                            Check(archive.Entries.Count==1 && archive.Entries[0].FullName==Path.GetFileName(share) &&
                                Convert.ToBase64String(memory.ToArray())==Convert.ToBase64String(File.ReadAllBytes(share)),"ZIP exact bytes");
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
                string noise=Media.PathFor(dir,true);
                var rng=new Random(42);
                using(var image=new Bitmap(160,120))
                using(var stream=File.Create(noise))
                using(var writer=new GifWriter(stream,image.Size)) {
                    for(int i=0;i<5;i++) {
                        for(int y=0;y<120;y++) for(int x=0;x<160;x++) image.SetPixel(x,y,Color.FromArgb(rng.Next(1<<24)));
                        writer.Add(image,i*50);
                    }
                    writer.Finish(250);
                }
                var compact=ShareGif.Compress(noise,20000);
                using(var stream=new MemoryStream(compact))
                using(var decoded=Image.FromStream(stream)) {
                    int[] time=ShareGif.Delays(decoded);
                    int sum=0; foreach(int t in time) sum+=t;
                    Check(compact.Length<=20000 && sum==25 && time.Length==5 && decoded.Width<160,"adaptive size and 20fps timing");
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
