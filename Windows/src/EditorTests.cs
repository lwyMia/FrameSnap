using System;
using System.Collections.Generic;
using System.Drawing;
using System.Windows.Forms;

namespace FrameSnap {
    static class EditorTests {
        static void Check(bool ok,string what) {
            if(!ok) throw new InvalidOperationException("FAIL "+what);
            Console.WriteLine("PASS "+what);
        }
        public static void Run() {
            Shortcut png=new Shortcut(1,Keys.A),gif=new Shortcut(2,Keys.G);
            var active=new Dictionary<int,Keys>();
            Func<int,Keys,bool> register=delegate(int id,Keys key) {
                if(key==(Keys.Alt|Keys.B) || active.ContainsValue(key)) return false;
                active.Add(id,key); return true;
            };
            Action<int> remove=delegate(int id){active.Remove(id);};
            Check(png.Change(png.Default,gif,register,remove)==null && active.Count==1,"default key");
            Check(png.Change(gif.Value,gif,register,remove)!=null,"duplicate key rejected");
            Check(png.Change(Keys.Alt|Keys.B,gif,register,remove)!=null && active[png.Active]==png.Default,"conflict keeps previous binding");
            Check(png.Change(Keys.Control|Keys.D1,gif,register,remove)==null && active.Count==1,"replace shortcut");
            Check(!Shortcut.Valid(Keys.F1) && !Shortcut.Valid(Keys.Shift|Keys.X),"unmodified and shift-only rejected");
            png.Change(Keys.None,gif,register,remove);
            Check(active.Count==0 && png.Active==0,"unbind");
            png.Load(((int)(Keys.Alt|Keys.Shift|Keys.F)).ToString());
            Check(png.Value==(Keys.Alt|Keys.Shift|Keys.F),"persisted custom shortcut");
            png.Load("bad");
            Check(png.Value==(Keys.Alt|Keys.Shift|Keys.F),"invalid saved value ignored");
            Check(png.Change(png.Default,gif,register,remove)==null && png.Value==png.Default,"reset defaults");
            using(Bitmap source=new Bitmap(240,160)) {
                using(Graphics g=Graphics.FromImage(source)) g.Clear(Color.Orange);
                Drawing doc=new Drawing();
                Rectangle crop=new Rectangle(30,20,180,110);
                foreach(Tool kind in new[]{Tool.Box,Tool.Oval,Tool.Arrow,Tool.Pen,Tool.Text,Tool.Step,Tool.Cover,Tool.Mosaic}) {
                    doc.Commit(new Mark { Kind=kind,A=new Point(55,43),B=new Point(120,90),Weight=3,Ink=Color.Blue,
                        Text="FrameSnap",FontSize=18,Number=1,Stroke=new List<Point>{new Point(55,43),new Point(112,75)} },-1);
                }
                using(Bitmap image=doc.Export(source,crop)) {
                    Check(image.Size==crop.Size,"crop size");
                    Check(image.GetPixel(45,40).ToArgb()==Color.Black.ToArgb(),"cover wins over mosaic at crop offset");
                    Check(source.GetPixel(75,60).ToArgb()==Color.Orange.ToArgb(),"original untouched");
                }
                Drawing textDoc=new Drawing();
                Mark text=new Mark {Kind=Tool.Text,Text="FrameSnap",A=new Point(35,30),FontSize=16,Ink=Color.Red};
                textDoc.Commit(text,-1);
                Mark moved=text.Copy(); moved.A=new Point(65,40); moved.Text="Edit";
                textDoc.Commit(moved,0); textDoc.History(false);
                Check(textDoc.Items[0].Text=="FrameSnap" && textDoc.Items[0].A==new Point(35,30),"undo text edit and move");
                textDoc.History(true);
                Check(textDoc.Items[0].Text=="Edit","redo text edit");
                using(Bitmap image=textDoc.Export(source,crop)) {
                    int pixels=0;
                    for(int y=0;y<image.Height;y++) for(int x=0;x<image.Width;x++)
                        if(image.GetPixel(x,y).ToArgb()!=Color.Orange.ToArgb()) pixels++;
                    Check(pixels>10,"text rendered into output");
                }
                doc.History(false); doc.History(false);
                Check(doc.Items.Count==6,"undo twice");
                doc.History(true);
                Check(doc.Items.Count==7,"redo");
                doc.Commit(new Mark{Kind=Tool.Cover,A=new Point(44,27),B=new Point(58,35)},-1);
                doc.History(true);
                Check(doc.Items[7].Kind==Tool.Cover,"editing clears redo");
            }
        }
    }
}
