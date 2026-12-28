using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Windows.Forms;

namespace FrameSnap {
    enum Tool { Crop, Box, Oval, Arrow, Pen, Text, Step, Mosaic, Cover }

    // Coordinates are pixels in the frozen monitor. Never render editor chrome into the PNG.
    sealed class Mark {
        public Tool Kind;
        public Point A,B;
        public Color Ink;
        public int Weight,Number;
        public List<Point> Stroke;
        public string Text;
        public FontStyle Style;
        public int FontSize;
        public bool Background;
        public Rectangle TextBounds;
        public Mark Copy() { return (Mark)MemberwiseClone(); }
        public Rectangle Area {
            get { return Rectangle.FromLTRB(Math.Min(A.X,B.X),Math.Min(A.Y,B.Y),Math.Max(A.X,B.X),Math.Max(A.Y,B.Y)); }
        }
        public void Paint(Graphics g,Bitmap source) {
            Rectangle r=Area;
            using(Pen p=new Pen(Ink,Weight))
            using(Brush ink=new SolidBrush(Ink)) {
                p.LineJoin=LineJoin.Round;
                if(Kind==Tool.Pen) {
                    if(Stroke.Count>1) g.DrawLines(p,Stroke.ToArray());
                    else g.FillEllipse(ink,A.X-Weight/2,A.Y-Weight/2,Weight,Weight);
                } else if(Kind==Tool.Arrow && A!=B) {
                    using(AdjustableArrowCap cap=new AdjustableArrowCap(4,5,true)) {
                        p.CustomEndCap=cap; g.DrawLine(p,A,B);
                    }
                } else if(Kind==Tool.Step) {
                    int radius=10+Weight;
                    Rectangle badge=new Rectangle(A.X-radius,A.Y-radius,2*radius,2*radius);
                    g.FillEllipse(ink,badge);
                    using(Font font=new Font("Arial",radius,FontStyle.Bold,GraphicsUnit.Pixel))
                    using(StringFormat fmt=new StringFormat {Alignment=StringAlignment.Center,LineAlignment=StringAlignment.Center})
                        g.DrawString(Number.ToString(),font,Ink.GetBrightness()>0.7?Brushes.Black:Brushes.White,badge,fmt);
                } else if(Kind==Tool.Text && !String.IsNullOrEmpty(Text)) {
                    using(Font font=new Font("Microsoft YaHei UI",FontSize,Style,GraphicsUnit.Pixel)) {
                        TextBounds=new Rectangle(A,g.MeasureString(Text,font).ToSize());
                        if(Background) g.FillRectangle(Ink.GetBrightness()<0.55?Brushes.White:Brushes.Black,TextBounds);
                        g.DrawString(Text,font,ink,A);
                    }
                } else if(r.Width>0 && r.Height>0) {
                    if(Kind==Tool.Box) g.DrawRectangle(p,r);
                    if(Kind==Tool.Oval) g.DrawEllipse(p,r);
                    if(Kind==Tool.Cover) {
                        GraphicsState state=g.Save();
                        g.SmoothingMode=SmoothingMode.None;
                        g.FillRectangle(Brushes.Black,r);
                        g.Restore(state);
                    }
                    if(Kind==Tool.Mosaic) {
                        int tile=6+Weight*2;
                        using(Bitmap tiny=new Bitmap(Math.Max(1,r.Width/tile),Math.Max(1,r.Height/tile))) {
                            using(Graphics small=Graphics.FromImage(tiny)) {
                                small.InterpolationMode=InterpolationMode.HighQualityBilinear;
                                small.DrawImage(source,new Rectangle(Point.Empty,tiny.Size),r,GraphicsUnit.Pixel);
                            }
                            GraphicsState state=g.Save();
                            g.InterpolationMode=InterpolationMode.NearestNeighbor;
                            g.PixelOffsetMode=PixelOffsetMode.Half;
                            g.DrawImage(tiny,r,0,0,tiny.Width,tiny.Height,GraphicsUnit.Pixel);
                            g.Restore(state);
                        }
                    }
                }
            }
        }
    }

    sealed class Drawing {
        public List<Mark> Items=new List<Mark>();
        readonly Stack<List<Mark>> undo=new Stack<List<Mark>>(),redo=new Stack<List<Mark>>();
        public void Commit(Mark mark,int replace) {
            undo.Push(Items); redo.Clear();
            Items=new List<Mark>(Items);
            if(replace<0) Items.Add(mark); else Items[replace]=mark;
        }
        public void History(bool forward) {
            Stack<List<Mark>> from=forward?redo:undo;
            if(from.Count==0) return;
            (forward?undo:redo).Push(Items); Items=from.Pop();
        }
        public void Paint(Graphics g,Bitmap source,Rectangle crop,Mark pending,int replace) {
            GraphicsState state=g.Save();
            g.SetClip(crop,CombineMode.Intersect); g.SmoothingMode=SmoothingMode.AntiAlias;
            for(int i=0;i<Items.Count;i++) if(i!=replace && Items[i].Kind!=Tool.Cover) Items[i].Paint(g,source);
            if(pending!=null) pending.Paint(g,source);
            // Redactions must win even if the user later pixelates the same location.
            foreach(Mark m in Items) if(m.Kind==Tool.Cover) m.Paint(g,source);
            g.Restore(state);
        }
        public Bitmap Export(Bitmap source,Rectangle crop) {
            Bitmap result=source.Clone(crop,PixelFormat.Format24bppRgb);
            try {
                using(Graphics g=Graphics.FromImage(result)) {
                    g.TranslateTransform(-crop.Left,-crop.Top);
                    Paint(g,source,crop,null,-1);
                }
                return result;
            } catch { result.Dispose(); throw; }
        }
    }

    sealed partial class Selection {
        readonly Drawing drawing=new Drawing();
        readonly FlowLayoutPanel bar=new FlowLayoutPanel();
        readonly List<Button> tools=new List<Button>();
        readonly Color[] palette={Color.FromArgb(233,56,56),Color.RoyalBlue,Color.SeaGreen,Color.Orange,Color.White,Color.Black};
        Tool tool=Tool.Crop;
        public static int LastColor,LastFont=24;
        int color=LastColor,weight=3,replace=-1;
        bool editing;
        Mark pending;
        Rectangle previous;
        int edges;
        public Action Editing;
        Button Command(string title,Action click) {
            Button b=new Button {Text=title,AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,FlatStyle=FlatStyle.Flat,
                BackColor=Color.White,ForeColor=Color.FromArgb(38,43,61),Margin=new Padding(2),Cursor=Cursors.Hand,TabStop=false};
            b.FlatAppearance.BorderSize=0;
            b.Click+=delegate { click(); if(!IsDisposed) { ActiveControl=null; Invalidate(); } };
            bar.Controls.Add(b);
            return b;
        }
        void Choose(Tool next) {
            tool=next;
            for(int i=0;i<tools.Count;i++) {
                tools[i].BackColor=i==(int)tool?Color.FromArgb(78,76,204):Color.White;
                tools[i].ForeColor=i==(int)tool?Color.White:Color.FromArgb(38,43,61);
            }
        }
        void BeginEditing() {
            editing=true;
            if(Editing!=null) Editing();
            bar.SuspendLayout(); bar.BackColor=Color.White; bar.Padding=new Padding(5);
            bar.AutoSize=true; bar.AutoSizeMode=AutoSizeMode.GrowAndShrink;
            bar.Cursor=Cursors.Default; bar.Font=new Font("Microsoft YaHei UI",9);
            bar.MaximumSize=new Size(Math.Max(250,Width-12),0);
            string[] titles={"选区","矩形","椭圆","箭头","画笔","文字","序号","马赛克","遮挡"};
            for(int i=0;i<titles.Length;i++) {
                Tool next=(Tool)i;
                tools.Add(Command(titles[i],delegate { Choose(next); }));
            }
            Choose(Tool.Crop);
            Button swatch=null, width=null;
            swatch=Command("● 颜色",delegate {
                LastColor=color=(color+1)%palette.Length; swatch.ForeColor=palette[color];
                swatch.BackColor=color==4?Color.SlateGray:Color.White;
            });
            swatch.ForeColor=palette[color]; swatch.BackColor=color==4?Color.SlateGray:Color.White;
            width=Command("粗细 3",delegate { weight=weight==3?5:weight==5?8:weight==8?1:3; width.Text="粗细 "+weight; });
            Command("撤销",delegate { drawing.History(false); });
            Command("重做",delegate { drawing.History(true); });
            Command("取消",delegate { Done(Rectangle.Empty,null); });
            Button confirm=Command("完成",Finish);
            confirm.BackColor=Color.FromArgb(32,125,89); confirm.ForeColor=Color.White;
            Controls.Add(bar); bar.ResumeLayout(true); PlaceBar(); Invalidate();
        }
        void PlaceBar() {
            int y=box.Bottom+9;
            if(y+bar.Height>Height-5) y=box.Top-bar.Height-9;
            if(y<5) y=Height-bar.Height-8;
            bar.Location=new Point(Math.Max(5,Math.Min(box.Right-bar.Width,Width-bar.Width-5)),Math.Max(0,y));
        }
        void Finish() {
            if(dragging || box.Width<8 || box.Height<8) return;
            Bitmap image=null;
            try { if(!gif) image=drawing.Export(frozen,box); }
            catch(Exception ex) { MessageBox.Show(this,ex.Message,"导出失败"); return; }
            Rectangle global=box; global.Offset(Left,Top); Done(global,image);
        }
        void TextDialog(Mark mark,int index) {
            using(Form dialog=new Form {AutoScaleDimensions=new SizeF(96,96),AutoScaleMode=AutoScaleMode.Dpi,Text="文字标注",ClientSize=new Size(410,234),FormBorderStyle=FormBorderStyle.FixedDialog,
                StartPosition=FormStartPosition.CenterParent,TopMost=true,Font=new Font("Microsoft YaHei UI",9),MaximizeBox=false,MinimizeBox=false}) {
                TextBox input=new TextBox {Multiline=true,AcceptsReturn=true,ScrollBars=ScrollBars.Vertical,Text=mark.Text??"",Bounds=new Rectangle(12,12,386,120)};
                NumericUpDown size=new NumericUpDown {Minimum=10,Maximum=144,Value=mark.FontSize,Bounds=new Rectangle(12,146,65,26)};
                CheckBox bold=new CheckBox {Text="粗体",Checked=mark.Style.HasFlag(FontStyle.Bold),Bounds=new Rectangle(88,144,70,26)};
                CheckBox italic=new CheckBox {Text="斜体",Checked=mark.Style.HasFlag(FontStyle.Italic),Bounds=new Rectangle(160,144,70,26)};
                CheckBox line=new CheckBox {Text="下划线",Checked=mark.Style.HasFlag(FontStyle.Underline),Bounds=new Rectangle(232,144,84,26)};
                CheckBox bg=new CheckBox {Text="底色",Checked=mark.Background,Bounds=new Rectangle(322,144,75,26)};
                Button ok=new Button {Text="确定",DialogResult=DialogResult.OK,Bounds=new Rectangle(302,188,96,32)};
                Button cancel=new Button {Text="取消",DialogResult=DialogResult.Cancel,Bounds=new Rectangle(200,188,90,32)};
                dialog.Controls.AddRange(new Control[]{input,size,bold,italic,line,bg,ok,cancel}); dialog.CancelButton=cancel;
                if(dialog.ShowDialog(this)!=DialogResult.OK || String.IsNullOrWhiteSpace(input.Text)) return;
                mark.Text=input.Text; LastFont=mark.FontSize=(int)size.Value; mark.Background=bg.Checked;
                mark.Style=(bold.Checked?FontStyle.Bold:0)|(italic.Checked?FontStyle.Italic:0)|(line.Checked?FontStyle.Underline:0);
                drawing.Commit(mark,index); Invalidate();
            }
        }
        int Hit(Point p) {
            if(!Rectangle.Inflate(box,6,6).Contains(p)) return -1;
            return (Math.Abs(p.X-box.Left)<=6?1:Math.Abs(p.X-box.Right)<=6?2:0) |
                   (Math.Abs(p.Y-box.Top)<=6?4:Math.Abs(p.Y-box.Bottom)<=6?8:0);
        }
        void EditDown(MouseEventArgs e) {
            start=e.Location; previous=box; edges=Hit(start);
            if(tool==Tool.Text || tool==Tool.Crop) {
                for(int i=drawing.Items.Count-1;i>=0;i--) {
                    Mark m=drawing.Items[i];
                    if(m.Kind!=Tool.Text || !m.TextBounds.Contains(start) || !box.Contains(start)) continue;
                    if(e.Clicks>=2) { TextDialog(m.Copy(),i); return; }
                    pending=m.Copy(); replace=i; dragging=Capture=true; return;
                }
            }
            if(e.Clicks>=2 && box.Contains(start) && tool==Tool.Crop) { Finish(); return; }
            if(tool!=Tool.Crop) {
                if(!box.Contains(start)) return;
                Mark mark=new Mark {Kind=tool,A=start,B=start,Ink=palette[color],Weight=weight,Stroke=new List<Point>{start},FontSize=LastFont};
                if(tool==Tool.Text) { TextDialog(mark,-1); return; }
                if(tool==Tool.Step) {
                    mark.Number=1+drawing.Items.FindAll(m=>m.Kind==Tool.Step).Count;
                    drawing.Commit(mark,-1); Invalidate(); return;
                }
                pending=mark;
            } else bar.Hide();
            dragging=Capture=true;
        }
        void EditMove(Point p) {
            int dx=p.X-start.X,dy=p.Y-start.Y;
            if(replace>=0) {
                Point a=drawing.Items[replace].A;
                pending.A=new Point(Math.Max(box.Left,Math.Min(box.Right-1,a.X+dx)),Math.Max(box.Top,Math.Min(box.Bottom-1,a.Y+dy)));
            } else if(pending!=null) {
                pending.B=new Point(Math.Max(box.Left,Math.Min(box.Right,p.X)),Math.Max(box.Top,Math.Min(box.Bottom,p.Y)));
                if(tool==Tool.Pen) pending.Stroke.Add(pending.B);
            } else if(edges<0) box=Box(start,p,ClientSize);
            else if(edges==0) box=new Rectangle(Math.Max(0,Math.Min(Width-previous.Width,previous.X+dx)),
                Math.Max(0,Math.Min(Height-previous.Height,previous.Y+dy)),previous.Width,previous.Height);
            else box=Rectangle.FromLTRB(
                (edges&1)>0?Math.Max(0,Math.Min(previous.Right-8,p.X)):previous.Left,
                (edges&4)>0?Math.Max(0,Math.Min(previous.Bottom-8,p.Y)):previous.Top,
                (edges&2)>0?Math.Min(Width,Math.Max(previous.Left+8,p.X)):previous.Right,
                (edges&8)>0?Math.Min(Height,Math.Max(previous.Top+8,p.Y)):previous.Bottom);
            Invalidate();
        }
        protected override bool ProcessCmdKey(ref Message msg,Keys keys) {
            if(keys==Keys.Escape) { Done(Rectangle.Empty,null); return true; }
            if(!editing || dragging) return base.ProcessCmdKey(ref msg,keys);
            if(keys==Keys.Enter) { Finish(); return true; }
            if(keys==(Keys.Control|Keys.Z)) drawing.History(false);
            else if(keys==(Keys.Control|Keys.Y) || keys==(Keys.Control|Keys.Shift|Keys.Z)) drawing.History(true);
            else return base.ProcessCmdKey(ref msg,keys);
            Invalidate(); return true;
        }
    }
}
