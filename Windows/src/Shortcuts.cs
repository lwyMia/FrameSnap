using System;
using System.Drawing;
using System.Windows.Forms;

namespace FrameSnap {
    // Keep the previous registration alive until the replacement succeeds.
    sealed class Shortcut {
        public readonly Keys Default;
        public Keys Value;
        public int Active { get; private set; }
        readonly int slot;
        public Shortcut(int id, Keys letter) {
            slot=id;
            Default=Value=Keys.Control|Keys.Shift|letter;
        }
        public static bool Valid(Keys keys) {
            int code=(int)(keys & Keys.KeyCode);
            return (keys & (Keys.Control|Keys.Alt))!=0 &&
                (keys & ~(Keys.Control|Keys.Alt|Keys.Shift|Keys.KeyCode))==0 &&
                ((code>=65 && code<=90) || (code>=48 && code<=57));
        }
        public static string Name(Keys keys) {
            if(keys==Keys.None) return "已禁用";
            return ((keys&Keys.Control)!=0?"Ctrl+":"")+((keys&Keys.Alt)!=0?"Alt+":"")+
                ((keys&Keys.Shift)!=0?"Shift+":"")+(char)(keys&Keys.KeyCode);
        }
        public string Label { get { return Value!=Keys.None && Active==0 ? "快捷键不可用" : Name(Value); } }
        public void Load(string raw) {
            int parsed;
            if(int.TryParse(raw,out parsed) && (parsed==0 || Valid((Keys)parsed))) Value=(Keys)parsed;
        }
        public void Release(Action<int> remove) {
            if(Active!=0) remove(Active);
            Active=0;
        }
        public string Change(Keys next,Shortcut other,Func<int,Keys,bool> register,Action<int> remove) {
            if(next!=Keys.None) {
                if(!Valid(next)) return "请按 Ctrl 或 Alt 加字母或数字，可加 Shift";
                if(next==other.Value) return "与另一项快捷键重复，请换一组";
                if(next==Value && Active!=0) return null;
                int id=Active==slot ? slot+2 : slot;
                if(!register(id,next)) return Name(next)+" 被占用或系统保留，原设置未变";
                Release(remove);
                Active=id;
            } else Release(remove);
            Value=next;
            return null;
        }
    }

    sealed class Preferences : Form {
        readonly Label note=new Label();
        readonly Button[] inputs={new Button(),new Button()};
        readonly Shortcut[] keys;
        readonly Func<int,Keys,string> change;
        int recording=-1;
        readonly Timer timeout=new Timer { Interval=6000 };
        protected override void Dispose(bool disposing) {
            if(disposing) timeout.Dispose();
            base.Dispose(disposing);
        }

        public Preferences(Shortcut[] shortcuts, bool quick, Func<int,Keys,string> apply, Action<bool> mode) {
            keys=shortcuts; change=apply;
            timeout.Tick+=delegate {
                timeout.Stop();
                if(recording<0) return;
                recording=-1; RefreshKeys();
                note.Text="未收到组合键，可能被其他应用拦截。原设置未变。";
            };
            Text="帧取 · 设置"; Font=new Font("Microsoft YaHei UI",9);
            BackColor=Color.White; FormBorderStyle=FormBorderStyle.FixedDialog;
            StartPosition=FormStartPosition.CenterParent; MaximizeBox=MinimizeBox=false;
            AutoScaleDimensions=new SizeF(96,96); AutoScaleMode=AutoScaleMode.Dpi;
            ClientSize=new Size(472,278);
            Put(new Label{Text="全局快捷键    ·    点击组合键后直接按键",ForeColor=Color.DimGray},20,18,424,24);
            for(int i=0;i<2;i++) Row(i);
            note.ForeColor=Color.Firebrick; Put(note,20,137,436,32);
            CheckBox instant=new CheckBox { Text="快速截图（跳过编辑，松开后立即保存并复制）", Checked=quick };
            instant.CheckedChanged+=delegate { mode(instant.Checked); };
            Put(instant,20,166,436,32);
            Put(new Label {Text="标准模式下，按 Enter 或双击选区完成，Esc 取消。",ForeColor=Color.DimGray},20,201,436,24);
            Put(new Button {Text="完成",DialogResult=DialogResult.OK},360,231,92,32);
            RefreshKeys();
        }
        void Put(Control c,int x,int y,int w,int h) { c.SetBounds(x,y,w,h); Controls.Add(c); }
        void Row(int i) {
            int y=48+i*43;
            Put(new Label {Text=i==0?"区域截图":"录制 GIF",TextAlign=ContentAlignment.MiddleLeft},20,y,84,32);
            Put(inputs[i],108,y,180,34);
            inputs[i].Click+=delegate {timeout.Stop(); timeout.Start(); recording=i; note.Text="按新组合键，Esc 放弃"; RefreshKeys();};
            Button off=new Button {Text="禁用"}, reset=new Button {Text="恢复默认"};
            off.Click+=delegate {Save(i,Keys.None);};
            reset.Click+=delegate {Save(i,keys[i].Default);};
            Put(off,294,y,63,34); Put(reset,363,y,89,34);
        }
        void RefreshKeys() {
            for(int i=0;i<2;i++) inputs[i].Text=recording==i?"请按组合键…":Shortcut.Name(keys[i].Value);
        }
        void Save(int i,Keys value) {
            timeout.Stop(); recording=-1;
            note.Text=change(i,value)??"";
            RefreshKeys();
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys data) {
            if(recording<0) {
                if(data==Keys.Escape) { Close(); return true; }
                return base.ProcessCmdKey(ref msg,data);
            }
            Keys code=data&Keys.KeyCode;
            if(code==Keys.Escape) { recording=-1; note.Text=""; RefreshKeys(); }
            else if(code!=Keys.ControlKey && code!=Keys.ShiftKey && code!=Keys.Menu) Save(recording,data);
            return true;
        }
        public void RegisteredKey(Keys key) { if(recording>=0) Save(recording,key); }
    }
}
