using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Windows.Forms;
using System.Collections.Generic;

namespace FrameSnap {
    sealed partial class Selection : Form {
        readonly bool gif,quick;
        readonly int gifEdge;
        readonly Bitmap frozen;
        Point start;
        Rectangle box;
        bool dragging;
        public Action<Rectangle,Bitmap> Done;
        public Selection(Rectangle monitor, bool animate,bool fast,int maxEdge=960) {
            gifEdge=maxEdge;
            quick=fast;
            gif = animate;
            frozen = Media.Capture(monitor,false);
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true; DoubleBuffered = true; KeyPreview = true;
            AutoScaleMode = AutoScaleMode.None;
            Bounds = monitor;
            Cursor = Cursors.Cross;
            Font = new Font("Microsoft YaHei UI",11);
        }
        protected override void Dispose(bool disposing) {
            if (disposing) { frozen.Dispose(); bar.Dispose(); }
            base.Dispose(disposing);
        }
        public static Rectangle Box(Point a, Point b, Size screen) {
            int x = Math.Max(0, Math.Min(b.X,screen.Width));
            int y = Math.Max(0, Math.Min(b.Y,screen.Height));
            return Rectangle.FromLTRB(Math.Min(a.X,x),Math.Min(a.Y,y),Math.Max(a.X,x),Math.Max(a.Y,y));
        }
        protected override void OnFormClosing(FormClosingEventArgs e) {
            if(e.CloseReason==CloseReason.UserClosing && Done!=null) {
                e.Cancel=true;
                BeginInvoke(new Action(delegate { if(!IsDisposed) Done(Rectangle.Empty,null); }));
                return;
            }
            base.OnFormClosing(e);
        }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            g.DrawImageUnscaled(frozen,0,0);
            using (Region mask = new Region(ClientRectangle))
            using (Brush shade = new SolidBrush(Color.FromArgb(102,8,12,32))) {
                mask.Exclude(box);
                g.FillRegion(shade,mask);
            }
            if(editing) {
                drawing.Paint(g,frozen,box,pending,replace);
                g.DrawRectangle(Pens.White,box);
                if(tool==Tool.Crop)
                    foreach(int x1 in new[]{box.Left,box.Right})
                        foreach(int y1 in new[]{box.Top,box.Bottom}) g.FillRectangle(Brushes.RoyalBlue,x1-4,y1-4,8,8);
                return;
            }
            string label = (gif ? "录制 GIF" : "区域截图") + "    拖动鼠标框选    ·    Esc 取消";
            if (box.Width>0 && box.Height>0) {
                using (Pen border = new Pen(Color.White,2)) g.DrawRectangle(border,box);
                Size target = gif ? Media.Fit(box.Size,gifEdge) : box.Size;
                label = target.Width + " × " + target.Height + " px    ·    " + (gif ? "松开开始录制" : quick ? "松开保存并复制" : "松开编辑");
            }
            Size m = TextRenderer.MeasureText(label,Font);
            int x = dragging ? Math.Min(Width-m.Width-32,Math.Max(8,box.Left)) : (Width-m.Width)/2-12;
            int y = dragging ? (box.Top>m.Height+32 ? box.Top-m.Height-24 : Math.Min(Height-m.Height-20,box.Bottom+8)) : 52;
            Rectangle pill = new Rectangle(x,y,m.Width+24,m.Height+14);
            using (Brush fill = new SolidBrush(Color.FromArgb(235,24,28,50))) g.FillRectangle(fill,pill);
            TextRenderer.DrawText(g,label,Font,pill,Color.White,TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        }
        protected override void OnKeyDown(KeyEventArgs e) {
            if (e.KeyCode == Keys.Escape) Done(Rectangle.Empty,null);
        }
        protected override void OnMouseDown(MouseEventArgs e) {
            if (e.Button == MouseButtons.Right) { Done(Rectangle.Empty,null); return; }
            if (e.Button != MouseButtons.Left) return;
            if(editing) { EditDown(e); return; }
            start = e.Location; dragging = true; Capture = true;
        }
        protected override void OnMouseMove(MouseEventArgs e) {
            if (dragging && editing) { EditMove(e.Location); return; }
            if (dragging) { box = Box(start,e.Location,ClientSize); Invalidate(); }
        }
        protected override void OnMouseUp(MouseEventArgs e) {
            if (!dragging || e.Button != MouseButtons.Left) return;
            dragging = false; Capture = false;
            if(editing) {
                EditMove(e.Location);
                if(pending!=null && (replace<0 || pending.A!=drawing.Items[replace].A)) drawing.Commit(pending,replace);
                pending=null; replace=-1;
                if(box.Width<8 || box.Height<8) box=previous;
                bar.Show(); PlaceBar(); Invalidate(); return;
            }
            box = Box(start,e.Location,ClientSize);
            if (box.Width < 8 || box.Height < 8) { box=Rectangle.Empty; Invalidate(); return; }
            if(gif || quick) Finish(); else BeginEditing();
        }
    }

    // No window pixels inside the captured rectangle. Do not place a toolbar
    // over a full-screen capture; the tray icon and hotkey remain available.
    sealed class RecordUI : IDisposable {
        sealed class Overlay : Form {
            public Overlay(Rectangle bounds, bool transparent) {
                AutoScaleMode = AutoScaleMode.None;
                FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false;
                TopMost = true; StartPosition = FormStartPosition.Manual;
                Bounds = bounds; BackColor = Color.FromArgb(227,56,75);
                passthrough = transparent;
            }
            readonly bool passthrough;
            protected override bool ShowWithoutActivation { get { return true; } }
            protected override CreateParams CreateParams {
                get {
                    CreateParams p = base.CreateParams;
                    p.ExStyle |= 0x08000000 | 0x80;
                    if (passthrough) p.ExStyle |= 0x20;
                    return p;
                }
            }
        }
        readonly List<Form> windows = new List<Form>();
        Button button;
        public static Rectangle Placement(Rectangle region, Rectangle work, Size size) {
            int x = Math.Max(work.Left, Math.Min(region.Right-size.Width,work.Right-size.Width));
            int y = Math.Max(work.Top,Math.Min(region.Top,work.Bottom-size.Height));
            foreach (Point p in new Point[] { new Point(x,region.Bottom+8), new Point(x,region.Top-size.Height-8),
                         new Point(region.Right+8,y),new Point(region.Left-size.Width-8,y) }) {
                Rectangle slot = new Rectangle(p,size);
                if (work.Contains(slot) && !region.IntersectsWith(slot)) return slot;
            }
            return Rectangle.Empty;
        }
        public void Show(Rectangle area,Action stop) {
            Rectangle screen = Screen.FromRectangle(area).Bounds;
            Rectangle outer = Rectangle.Intersect(Rectangle.Inflate(area,2,2),screen);
            if (outer != area) {
                Overlay edge = new Overlay(outer,true);
                windows.Add(edge);
                Region rim = new Region(new Rectangle(Point.Empty,outer.Size));
                rim.Exclude(new Rectangle(area.Left-outer.Left,area.Top-outer.Top,area.Width,area.Height));
                edge.Region = rim;
                edge.Show();
                edge.Bounds = outer;
            }
            Rectangle slot = Placement(area,Screen.FromRectangle(area).WorkingArea,new Size(184,42));
            if (slot.IsEmpty) return;
            Overlay bar = new Overlay(slot,false);
            windows.Add(bar);
            button = new Button {Dock=DockStyle.Fill, FlatStyle=FlatStyle.Flat, ForeColor=Color.White,
                BackColor=Color.FromArgb(200,38,63), Font=new Font("Microsoft YaHei UI",10,FontStyle.Bold),
                Text="■  停止录制    00:00",Cursor=Cursors.Hand};
            button.FlatAppearance.BorderSize=0;
            button.Click += delegate { stop(); };
            bar.Controls.Add(button);
            bar.Show(); bar.Bounds=slot;
        }
        public void Tick(int second) {
            if (button != null) button.Text = "■  停止录制    00:"+second.ToString("00");
        }
        public void Dispose() {
            foreach(Form f in windows) f.Dispose();
            windows.Clear(); button=null;
        }
    }
}
