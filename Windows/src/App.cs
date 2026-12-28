using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using System.Reflection;

[assembly: AssemblyTitle("FrameSnap")]
[assembly: AssemblyProduct("FrameSnap")]
[assembly: AssemblyVersion("1.2.0.0")]
[assembly: AssemblyFileVersion("1.2.0.0")]

namespace FrameSnap {
    static class Program {
        [STAThread]
        static int Main(string[] args) {
            try {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                if (args.Length==2 && args[0]=="--self-test") {
                    Tests.Run(args[1]); return 0;
                }
                bool first;
                using (Mutex mutex = new Mutex(true,@"Local\FrameSnap.Capture.Win",out first)) {
                    if (!first) { MessageBox.Show("帧取已经在运行，请点击任务栏托盘中的取景框图标。","FrameSnap"); return 0; }
                    using (Home home = new Home()) Application.Run(home);
                }
                return 0;
            } catch (Exception ex) {
                if (args.Length == 2 && args[0]=="--self-test") {
                    File.WriteAllText(Path.Combine(args[1],"failure.txt"),ex.ToString()); return 1;
                }
                MessageBox.Show(ex.Message,"FrameSnap"); return 1;
            }
        }
    }

    sealed class CaptureCard : Button {
        readonly bool gif;
        bool hover;
        public string ShortcutLabel="";
        public CaptureCard(bool gifMode) {
            gif = gifMode;
            AccessibleName = gif ? "录制 GIF" : "区域截图";
            Cursor = Cursors.Hand;
            FlatStyle=FlatStyle.Flat; FlatAppearance.BorderSize=0;
        }
        protected override void OnMouseEnter(EventArgs e) { hover=true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover=false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g=e.Graphics; g.SmoothingMode=SmoothingMode.AntiAlias;
            g.Clear(Parent.BackColor);
            Color ink = gif ? Color.FromArgb(176,73,20) : Color.FromArgb(66,66,183);
            Color tint = gif ? Color.FromArgb(255,241,225) : Color.FromArgb(234,235,255);
            float s=Width/206f; int arc=(int)(28*s);
            using(GraphicsPath shape = new GraphicsPath()) {
                shape.AddArc(1,1,arc,arc,180,90); shape.AddArc(Width-arc-2,1,arc,arc,270,90);
                shape.AddArc(Width-arc-2,Height-arc-2,arc,arc,0,90); shape.AddArc(1,Height-arc-2,arc,arc,90,90);
                shape.CloseFigure();
                using(Brush bg=new SolidBrush(tint)) g.FillPath(bg,shape);
                using(Pen p=new Pen(Color.FromArgb(hover || Focused ? 190 : 60,ink),1.5f*s)) g.DrawPath(p,shape);
            }
            using (Pen p = new Pen(ink,2*s)) {
                if(gif) {
                    g.DrawEllipse(p,17*s,16*s,24*s,24*s);
                    using(Brush b=new SolidBrush(ink)) g.FillEllipse(b,23*s,22*s,12*s,12*s);
                } else {
                    g.DrawRectangle(p,16*s,19*s,27*s,19*s);
                    g.DrawEllipse(p,24*s,23*s,11*s,11*s); g.DrawLine(p,24*s,15*s,34*s,15*s);
                }
            }
            using(Font title = new Font("Microsoft YaHei UI",17*s,FontStyle.Bold,GraphicsUnit.Pixel))
            using(Font small = new Font("Microsoft YaHei UI",12*s,FontStyle.Regular,GraphicsUnit.Pixel)) {
                TextRenderer.DrawText(g,ShortcutLabel,
                    small,new Rectangle(0,(int)(15*s),Width-(int)(13*s),(int)(26*s)),ink,
                    TextFormatFlags.VerticalCenter|TextFormatFlags.Right);
                TextRenderer.DrawText(g,AccessibleName,title,new Point((int)(14*s),(int)(54*s)),Color.FromArgb(27,31,53));
                TextRenderer.DrawText(g,gif ? "停止后保存并复制 GIF" : "保存 PNG 并复制",small,
                    new Point((int)(15*s),(int)(86*s)),Color.FromArgb(73,80,99));
            }
        }
    }

    sealed class Home : Form {
        [DllImport("user32.dll",SetLastError=true)] static extern bool RegisterHotKey(IntPtr handle,int id,uint modifiers,uint key);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr handle,int id);
        const int WM_HOTKEY=0x0312;
        enum Phase { Idle, Selecting, Starting, Recording, Saving }
        Phase phase;
        readonly CaptureCard png = new CaptureCard(false), gif = new CaptureCard(true);
        readonly CheckBox pointer = new CheckBox();
        readonly Label location = new Label(), message = new Label();
        readonly Button copy = new Button(), reveal = new Button();
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
        readonly NotifyIcon tray = new NotifyIcon();
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly List<Selection> overlays = new List<Selection>();
        readonly string config = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"FrameSnap","settings.txt");
        string folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),"FrameSnap");
        readonly CheckBox dualShare=new CheckBox();
        readonly ComboBox target=new ComboBox(), fps=new ComboBox(), edge=new ComboBox();
        readonly Button preview=new Button(), more=new Button();
        static readonly int[] Limits={1,5,10,0}, Rates={5,10,15,20}, Edges={480,720,960};
        string last, original;
        bool asFile, shareFailed;
        bool quitting,restore,quick,ready;
        Preferences preferences;
        readonly Shortcut[] shortcuts={new Shortcut(1,Keys.A),new Shortcut(2,Keys.G)};
        ManualResetEventSlim stop;
        RecordUI controls;
        Stopwatch clock;

        public Home() {
            SuspendLayout();
            Text="帧取 · FrameSnap 1.2.0";
            Font=new Font("Microsoft YaHei UI",9);
            Icon=System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            StartPosition=FormStartPosition.CenterScreen; FormBorderStyle=FormBorderStyle.FixedSingle;
            MaximizeBox=false; BackColor=Color.White; ClientSize=new Size(472,437);
            AutoScaleDimensions=new SizeF(96,96); AutoScaleMode=AutoScaleMode.Dpi;
            Add(new PictureBox{Image=Icon.ToBitmap(),SizeMode=PictureBoxSizeMode.Zoom},24,20,36,36);
            Add(new Label{Text="帧取",Font=new Font(Font.FontFamily,16,FontStyle.Bold)},70,20,71,38);
            Add(new Label{Text="FrameSnap",ForeColor=Color.DimGray},140,30,112,25);
            SetButton(new Button(),"设置",255,21,80,33,delegate { Settings(); });
            SetButton(new Button(),"打开目录",344,21,104,33,delegate { OpenFolder(); });
            Add(png,24,74,206,121); Add(gif,242,74,206,121);
            png.Click+=delegate { Start(false); }; gif.Click+=delegate { Start(true); };
            pointer.Text="GIF 显示鼠标"; pointer.Checked=true;
            Add(pointer,25,204,162,33);
            Add(new Label{Text="最长 20 秒",TextAlign=ContentAlignment.MiddleRight,ForeColor=Color.DimGray},190,204,258,33);
            AddChoice(target,"GIF 分享",24,173,new string[]{"微信 · 1 MB","微信 · 5 MB","微信 · 10 MB","原件"},1);
            AddChoice(fps,"帧率",209,114,new string[]{"5 fps","10 fps","15 fps","20 fps"},1);
            AddChoice(edge,"最长边",335,113,new string[]{"480 px","720 px","960 px"},2);
            dualShare.Text="分享版同时复制 GIF 数据和文件地址（微信建议关闭）";
            Add(dualShare,24,292,424,25);
            target.SelectedIndexChanged+=delegate { dualShare.Enabled=Limits[target.SelectedIndex]>0; };
            message.Text="关闭窗口后仍可用全局快捷键"; message.TextAlign=ContentAlignment.MiddleLeft;
            message.ForeColor=Color.FromArgb(59,71,104); Add(message,24,317,188,52);
            SetButton(preview,"预览",214,327,55,32,delegate { Preview(); });
            SetButton(copy,"复制",274,327,55,32,delegate { CopyLast(); });
            SetButton(reveal,"查看",334,327,55,32,delegate { Reveal(); });
            SetButton(more,"更多",394,327,55,32,delegate { More(); });
            preview.Enabled=more.Enabled=false;
            copy.Enabled=reveal.Enabled=false;
            LoadSettings(); ready=true; if(IsHandleCreated) RegisterAll();
            dualShare.CheckedChanged+=delegate { SaveSettings(); };
            pointer.CheckedChanged+=delegate { SaveSettings(); };
            location.Text=folder; location.AutoEllipsis=true; location.ForeColor=Color.DimGray;
            location.TextAlign=ContentAlignment.MiddleLeft; Add(location,24,381,306,32);
            SetButton(new Button(),"更改位置",344,382,104,31,delegate { ChangeFolder(); });
            tray.Icon=Icon; tray.Text="帧取 · FrameSnap";
            tray.MouseClick+=delegate(object sender, MouseEventArgs e) { if(e.Button==MouseButtons.Left) { if(phase==Phase.Recording) Stop(); else ShowHome(); } };
            menu.Items.Add("打开帧取",null,delegate {ShowHome();});
            menu.Items.Add("区域截图",null,delegate {Start(false);});
            menu.Items.Add("录制 / 停止 GIF",null,delegate {ToggleGif();});
            menu.Items.Add("设置",null,delegate { ShowHome(); Settings(); });
            menu.Items.Add("打开保存位置",null,delegate {OpenFolder();});
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("退出帧取",null,delegate {
                if(phase!=Phase.Idle) { Notify("请先完成或取消当前操作"); return; }
                quitting=true; Close();
            });
            tray.ContextMenuStrip=menu;
            timer.Interval=200;
            timer.Tick+=delegate {
                if(phase != Phase.Recording) return;
                int secs=(int)clock.Elapsed.TotalSeconds;
                tray.Text="帧取 · 录制中 00:"+secs.ToString("00")+" · 单击停止";
                controls.Tick(secs);
                if (clock.ElapsedMilliseconds>=Media.MaxMs) Stop();
            };
            ResumeLayout(true);
        }
        void Add(Control c,int x,int y,int w,int h) { c.SetBounds(x,y,w,h); Controls.Add(c); }
        void SetButton(Button b,string title,int x,int y,int w,int h,EventHandler action) {
            b.Text=title; b.FlatStyle=FlatStyle.Flat; b.FlatAppearance.BorderColor=Color.FromArgb(217,222,235);
            b.Cursor=Cursors.Hand; b.Click+=action; Add(b,x,y,w,h);
        }
        void AddChoice(ComboBox box,string name,int x,int w,string[] labels,int selected) {
            Add(new Label{Text=name,ForeColor=Color.DimGray},x,238,w,21);
            box.AccessibleName=name; box.DropDownStyle=ComboBoxStyle.DropDownList;
            box.Items.AddRange(labels); box.SelectedIndex=selected;
            box.SelectedIndexChanged+=delegate {if(ready) SaveSettings();};
            Add(box,x,260,w,30);
        }
        static void RestoreChoice(ComboBox box,int[] values,string value) {
            int n;
            if(int.TryParse(value,out n) && Array.IndexOf(values,n)>=0) box.SelectedIndex=Array.IndexOf(values,n);
        }
        void LoadSettings() {
            try {
                if(!File.Exists(config)) return;
                string[] lines=File.ReadAllLines(config);
                if(lines.Length>=11) dualShare.Checked=lines[10]=="1";
                if(lines.Length>=10) {
                    RestoreChoice(target,Limits,lines[7]);
                    RestoreChoice(fps,Rates,lines[8]);
                    RestoreChoice(edge,Edges,lines[9]);
                }
                if(lines.Length>=7) {
                    int c,sz;
                    if(int.TryParse(lines[5],out c) && c>=0 && c<6) Selection.LastColor=c;
                    if(int.TryParse(lines[6],out sz) && sz>=10 && sz<=144) Selection.LastFont=sz;
                }
                if(lines.Length>=5) {
                    quick=lines[2]=="1";
                    shortcuts[0].Load(lines[3]); shortcuts[1].Load(lines[4]);
                    if(shortcuts[0].Value==shortcuts[1].Value) shortcuts[1].Value=Keys.None;
                }
                if(lines.Length>=2 && Path.IsPathRooted(lines[0])) {folder=lines[0]; pointer.Checked=lines[1]=="1";}
            } catch(IOException) {message.Text="设置读取失败，使用默认值";}
            catch(UnauthorizedAccessException) {message.Text="无法读取设置，使用默认值";}
        }
        void SaveSettings() {
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(config));
                File.WriteAllLines(config,new string[]{folder,pointer.Checked?"1":"0",quick?"1":"0",
                    ((int)shortcuts[0].Value).ToString(),((int)shortcuts[1].Value).ToString(),
                    Selection.LastColor.ToString(),Selection.LastFont.ToString(),
                    Limits[target.SelectedIndex].ToString(),Rates[fps.SelectedIndex].ToString(),Edges[edge.SelectedIndex].ToString(),
                    dualShare.Checked?"1":"0"});
            } catch(Exception ex) { Warn(ex); }
        }
        void ChangeFolder() {
            using(FolderBrowserDialog picker=new FolderBrowserDialog()) {
                picker.SelectedPath=folder;
                if(picker.ShowDialog(this)==DialogResult.OK) { location.Text=folder=picker.SelectedPath; SaveSettings(); }
            }
        }
        void OpenFolder() {
            try { Directory.CreateDirectory(folder); Process.Start("explorer.exe","\""+folder+"\""); }
            catch(Exception ex) { Warn(ex); }
        }
        void Reveal() {
            try { if(File.Exists(last)) Process.Start("explorer.exe","/select,\""+last+"\""); else OpenFolder(); }
            catch(Exception ex) { Warn(ex); }
        }
        void Notify(string note) { tray.ShowBalloonTip(1800,"帧取",note,ToolTipIcon.Info); }
        void Warn(Exception ex) { MessageBox.Show(ex.Message,"帧取",MessageBoxButtons.OK,MessageBoxIcon.Warning); }
        void ShowHome() { if(phase!=Phase.Idle) return; Show(); WindowState=FormWindowState.Normal; Activate(); }
        void Settings() {
            if(phase!=Phase.Idle || preferences!=null || !Enabled) return;
            using(var dialog=new Preferences(shortcuts,quick,ChangeKey,delegate(bool v){ quick=v; SaveSettings(); })) {
                preferences=dialog;
                try { dialog.ShowDialog(this); } finally { preferences=null; }
            }
        }
        bool Register(int id, Keys k) {
            uint modifiers=0x4000;
            if((k&Keys.Alt)!=0) modifiers|=1;
            if((k&Keys.Control)!=0) modifiers|=2;
            if((k&Keys.Shift)!=0) modifiers|=4;
            return RegisterHotKey(Handle,id,modifiers,(uint)(k&Keys.KeyCode));
        }
        void RemoveKey(int id) { UnregisterHotKey(Handle,id); }
        void RefreshKeys() {
            png.ShortcutLabel=shortcuts[0].Label; gif.ShortcutLabel=shortcuts[1].Label;
            png.Invalidate(); gif.Invalidate();
        }
        string ChangeKey(int i,Keys next) {
            string failure=shortcuts[i].Change(next,shortcuts[1-i],Register,RemoveKey);
            if(failure==null) { RefreshKeys(); SaveSettings(); message.Text="设置已更新"; }
            return failure;
        }
        void RegisterAll() {
            for(int i=0;i<2;i++) {
                if(shortcuts[i].Change(shortcuts[i].Value,shortcuts[1-i],Register,RemoveKey)!=null)
                    message.Text="快捷键不可用，请在设置中修改";
            }
            RefreshKeys();
        }
        protected override void OnHandleCreated(EventArgs e) {
            base.OnHandleCreated(e);
            if(ready) RegisterAll();
        }
        protected override void OnHandleDestroyed(EventArgs e) {
            foreach(Shortcut key in shortcuts) key.Release(RemoveKey);
            base.OnHandleDestroyed(e);
        }
        protected override void OnShown(EventArgs e) { base.OnShown(e); tray.Visible=true; }
        protected override void WndProc(ref Message m) {
            if (m.Msg==WM_HOTKEY) {
                int id=m.WParam.ToInt32();
                for(int i=0;i<2;i++) if(id!=0 && id==shortcuts[i].Active) {
                    if(preferences!=null) preferences.RegisteredKey(shortcuts[i].Value);
                    else if(i==0) Start(false);
                    else ToggleGif();
                    break;
                }
                return;
            }
            if (m.Msg==0x007e && phase==Phase.Recording) Stop();
            base.WndProc(ref m);
        }
        protected override void OnFormClosing(FormClosingEventArgs e) {
            if (!quitting && e.CloseReason==CloseReason.UserClosing) { e.Cancel=true; Hide(); return; }
            base.OnFormClosing(e);
        }
        protected override void Dispose(bool disposing) {
            if (disposing) {
                timer.Dispose(); tray.Visible=false; tray.Dispose(); menu.Dispose();
                if(stop!=null) stop.Set();
                if(controls!=null) controls.Dispose();
                ClearOverlays();
            }
            base.Dispose(disposing);
        }
        void ToggleGif() { if(phase==Phase.Recording) Stop(); else Start(true); }
        void ClearOverlays() { foreach(Selection s in overlays) s.Dispose(); overlays.Clear(); }
        async void Start(bool animate) {
            if (phase!=Phase.Idle || preferences!=null || !Enabled) return;
            phase=Phase.Starting; restore=Visible && WindowState!=FormWindowState.Minimized;
            Hide();
            try {
                await Task.Delay(170);
                if(IsDisposed) return;
                Selection active=null;
                foreach(Screen screen in Screen.AllScreens) {
                    Selection s=new Selection(screen.Bounds,animate,quick,Edges[edge.SelectedIndex]);
                    overlays.Add(s);
                    s.Editing=delegate { foreach(Selection other in overlays) if(other!=s) other.Hide(); };
                    s.Done=delegate(Rectangle r,Bitmap b) { Selected(r,b,animate); };
                    if(screen.Bounds.Contains(Cursor.Position)) active=s;
                }
                if (overlays.Count==0) throw new InvalidOperationException("未找到可用的显示器。");
                phase=Phase.Selecting;
                foreach(Selection s in overlays) s.Show();
                (active ?? overlays[0]).Activate();
            } catch(Exception ex) { ClearOverlays(); Failed(ex); }
        }
        async void Selected(Rectangle region,Bitmap photo,bool animate) {
            if(phase!=Phase.Selecting) { if(photo!=null) photo.Dispose(); return; }
            phase=Phase.Starting;
            ClearOverlays();
            if(region.IsEmpty) { phase=Phase.Idle; if(restore) ShowHome(); return; }
            try {
                string path=Media.PathFor(folder,animate);
                string recorded=path;
                int limit=animate ? Limits[target.SelectedIndex] : 0;
                bool failed=false;
                if(animate) {
                    await Task.Delay(140);
                    if(IsDisposed) return;
                    bool mouse=pointer.Checked;
                    controls=new RecordUI();
                    controls.Show(region,Stop);
                    stop=new ManualResetEventSlim(false);
                    clock=Stopwatch.StartNew();
                    phase=Phase.Recording;
                    tray.Text="帧取 · 录制中 · 单击停止"; timer.Start();
                    int rate=Rates[fps.SelectedIndex], pixels=Edges[edge.SelectedIndex];
                    await Task.Run(delegate { Media.Record(region,mouse,recorded,stop,clock,rate,pixels); });
                    phase=Phase.Saving;
                    ResetRecording();
                    if(limit>0) {
                        tray.Text="帧取 · 正在压缩 GIF";
                        try { path=await Task.Run(delegate { return ShareGif.Create(recorded,limit); }); }
                        catch(Exception) { path=recorded; failed=true; }
                        tray.Text="帧取 · FrameSnap";
                    }
                } else {
                    phase=Phase.Saving;
                    if(!quick) SaveSettings();
                    await Task.Run(delegate {Media.SavePng(photo,path);});
                }
                if (IsDisposed) return;
                phase=Phase.Idle; last=path; original=recorded; asFile=limit>0 && (failed || !dualShare.Checked); shareFailed=failed;
                preview.Enabled=more.Enabled=animate;
                copy.Enabled=reveal.Enabled=true;
                CopyLast();
            } catch(Exception ex) { Failed(ex); }
            finally { if(photo!=null) photo.Dispose(); }
        }
        void Stop() {
            if (phase!=Phase.Recording) return;
            phase=Phase.Saving; stop.Set(); timer.Stop(); tray.Text="帧取 · 正在保存 GIF";
        }
        void ResetRecording() {
            timer.Stop(); tray.Text="帧取 · FrameSnap";
            if(controls!=null) { controls.Dispose(); controls=null; }
            if(stop!=null) { stop.Dispose(); stop=null; }
        }
        void Failed(Exception ex) {
            if(IsDisposed) return;
            ResetRecording(); phase=Phase.Idle; ShowHome(); Warn(ex);
        }
        static string SizeLabel(string path) {
            long bytes=new FileInfo(path).Length;
            return bytes<1000000 ? (bytes/1000.0).ToString("0.0")+" KB" : (bytes/1000000.0).ToString("0.00")+" MB";
        }
        void Preview() {
            try {
                using(var image=Image.FromFile(last))
                using(var dialog=new Form())
                using(var box=new PictureBox()) {
                    int[] ticks=ShareGif.Delays(image);
                    image.SelectActiveFrame(System.Drawing.Imaging.FrameDimension.Time,0);
                    int total=0; foreach(int t in ticks) total+=t;
                    dialog.Text="GIF · "+SizeLabel(last)+" · "+ticks.Length+" 帧 · "+(total/100.0).ToString("0.00")+" 秒";
                    dialog.ClientSize=new Size(640,400); dialog.StartPosition=FormStartPosition.CenterParent;
                    box.Dock=DockStyle.Fill; box.SizeMode=PictureBoxSizeMode.Zoom; box.Image=image;
                    dialog.Controls.Add(box); dialog.ShowDialog(this);
                }
            } catch(Exception ex) {Warn(ex);}
        }
        void More() {
            var options=new ContextMenuStrip();
            options.Items.Add("复制 GIF 文件",null,delegate {CopyOther(last,true,false);});
            options.Items.Add("双格式复制（GIF 数据和文件地址）",null,delegate {CopyOther(last,false,false);});
            options.Items.Add("复制原件",null,delegate {CopyOther(original,false,false);});
            options.Items.Add("复制 ZIP（需解压）",null,delegate {CopyOther(last,true,true);});
            options.Closed+=delegate { BeginInvoke((Action)delegate {options.Dispose();}); };
            options.Show(more,new Point(0,more.Height));
        }
        void CopyOther(string file,bool fileOnly,bool zip) {
            try {
                Media.Copy(zip ? Media.Archive(file) : file,fileOnly);
                message.Text=zip ? "已复制 ZIP，解压后播放" : (fileOnly ? "已复制 GIF 文件" : "已复制 GIF 数据和文件地址");
            } catch(Exception ex) {Warn(ex);}
        }
        void CopyLast() {
            try {
                Media.Copy(last,asFile);
                message.Text=shareFailed ? "压缩失败，已复制原件文件" :
                    (asFile ? "已复制分享文件 · "+SizeLabel(last) : (last.EndsWith(".gif") ? "GIF 已双格式复制" : "截图已保存并复制"));
                if(!Visible) Notify(message.Text+"，按 Ctrl + V 粘贴");
            } catch(Exception ex) {
                message.Text="文件已保存，复制失败，请重试";
                ShowHome(); Warn(ex);
            }
        }
    }
}
