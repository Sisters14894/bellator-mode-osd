<#
  Show-ModeToast.ps1  —— 液态玻璃版（v3）
  在屏幕下方弹一个小提示条，显示当前的性能模式（安静/均衡/野兽/斗战）。

  触发源：root\WMI -> HID_EVENT20（ACPI\PNP0C14\MIFS_0）
          EventDetail = 01 0F <mode> 00 00 00 00 00
          mode: 2=安静 0=均衡 1=野兽 3=斗战

  视觉：分层窗口 + 逐像素 alpha。弹窗时抓取桌面背景做降采样模糊，作为玻璃底板；
        再叠暗色 tint、顶部高光、渐变描边、底部内阴影、外部柔投影。
        动效：140ms 上滑 + 180ms 淡出（cubic-bezier(0.16,1,0.3,1) 近似）。

  运行环境：Windows PowerShell 5.1。本文件必须 UTF-8 带 BOM。
  用法：
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File Show-ModeToast.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File Show-ModeToast.ps1 -Demo
#>
param(
    [switch]$Demo,
    [switch]$Preview,
    [switch]$Capture,
    [string]$PreviewOut
)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Management

$code = @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public static class BellatorOsd
{
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);

    [StructLayout(LayoutKind.Sequential)] struct POINT { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLENDFUNCTION { public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat; }

    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr dst, ref POINT dstPt, ref SIZE size,
        IntPtr src, ref POINT srcPt, int crKey, ref BLENDFUNCTION blend, int flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hWnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hDC);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr hdc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr hObject);

    public static string LogPath = "";
    public static bool CaptureShots = false;

    public const int CardW = 320;
    public const int CardH = 64;
    public const int Pad = 18;
    public const float Radius = 8f;

    static ToastForm form;
    static ManagementEventWatcher watcher;

    public static void Log(string s)
    {
        if (string.IsNullOrEmpty(LogPath)) return;
        try { System.IO.File.AppendAllText(LogPath, DateTime.Now.ToString("HH:mm:ss.fff ") + s + "\r\n"); } catch { }
    }

    public static void Start(bool demo)
    {
        try { SetProcessDPIAware(); } catch { }

        form = new ToastForm();
        Log("form ready, handle=" + form.Handle);

        try
        {
            watcher = new ManagementEventWatcher(@"root\WMI", "SELECT * FROM HID_EVENT20");
            watcher.EventArrived += OnEvent;
            watcher.Start();
            Log("watcher started");
        }
        catch (Exception ex) { Log("watcher FAILED: " + ex.Message); }

        if (demo)
        {
            Thread t = new Thread(delegate()
            {
                Thread.Sleep(2500);
                Log("demo inject");
                try { form.BeginInvoke((Action)delegate { form.Popup(0, 20000); Log("demo popup called"); }); }
                catch (Exception ex) { Log("demo inject failed: " + ex.Message); }
            });
            t.IsBackground = true;
            t.Start();
        }

        Log("message loop start");
        Application.Run(new ApplicationContext(form));
    }

    static void OnEvent(object sender, EventArrivedEventArgs e)
    {
        try
        {
            byte[] d = e.NewEvent.Properties["EventDetail"].Value as byte[];
            if (d == null || d.Length < 3) { Log("event too short"); return; }
            if (d[0] != 0x01 || d[1] != 0x0F) { Log("event other key"); return; }

            int mode = (int)d[2];
            Log("event mode=" + mode);

            ToastForm f = form;
            if (f != null && f.IsHandleCreated)
                f.BeginInvoke((Action)delegate { f.Popup(mode); Log("popup " + mode); });
        }
        catch (Exception ex) { Log("OnEvent err " + ex.Message); }
    }

    public static string ModeName(int v)
    {
        switch (v)
        {
            case 2:   return "\u5B89\u9759\u6A21\u5F0F";
            case 0:   return "\u5747\u8861\u6A21\u5F0F";
            case 1:   return "\u91CE\u517D\u6A21\u5F0F";
            case 3:   return "\u6597\u6218\u6A21\u5F0F";
            case 5:   return "AI \u6027\u80FD\u6A21\u5F0F";
            case 255: return "\u81EA\u5B9A\u4E49\u6A21\u5F0F";
            default:  return "\u6A21\u5F0F " + v.ToString();
        }
    }

    public static Color Accent(int v)
    {
        switch (v)
        {
            case 2:  return Color.FromArgb(104, 214, 133);   // 安静 绿
            case 0:  return Color.FromArgb(94, 168, 255);    // 均衡 蓝
            case 1:  return Color.FromArgb(255, 170, 84);    // 野兽 橙
            case 3:  return Color.FromArgb(255, 104, 104);   // 斗战 红
            default: return Color.FromArgb(160, 160, 168);
        }
    }

    static readonly int[] CycleOrder = new int[] { 2, 0, 1, 3 };

    public static int CycleIndex(int mode)
    {
        for (int i = 0; i < CycleOrder.Length; i++)
            if (CycleOrder[i] == mode) return i;
        return -1;
    }

    public static GraphicsPath RoundRect(RectangleF r, float radius)
    {
        float d = radius * 2f;
        GraphicsPath p = new GraphicsPath();
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    // 降采样再放大 = 廉价高斯近似，做磨砂底
    static Bitmap SoftBlur(Bitmap src, int factor)
    {
        int w = Math.Max(1, src.Width / factor);
        int h = Math.Max(1, src.Height / factor);
        Bitmap small = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(small))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.DrawImage(src, new Rectangle(0, 0, w, h));
        }
        Bitmap big = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(big))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.DrawImage(small, new Rectangle(0, 0, src.Width, src.Height));
        }
        small.Dispose();
        return big;
    }

    // 玻璃底做饱和度增强（苹果液态玻璃的透色更艳）
    static void BoostSaturation(Bitmap bmp, double k)
    {
        Rectangle r = new Rectangle(0, 0, bmp.Width, bmp.Height);
        BitmapData d = bmp.LockBits(r, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
        try
        {
            int len = d.Stride * bmp.Height;
            byte[] buf = new byte[len];
            Marshal.Copy(d.Scan0, buf, 0, len);
            for (int i = 0; i + 3 < len; i += 4)
            {
                int b = buf[i], g = buf[i + 1], rr = buf[i + 2];
                int gray = (int)(0.299 * rr + 0.587 * g + 0.114 * b);
                int nb = (int)(gray + (b - gray) * k);
                int ng = (int)(gray + (g - gray) * k);
                int nr = (int)(gray + (rr - gray) * k);
                buf[i] = (byte)(nb < 0 ? 0 : nb > 255 ? 255 : nb);
                buf[i + 1] = (byte)(ng < 0 ? 0 : ng > 255 ? 255 : ng);
                buf[i + 2] = (byte)(nr < 0 ? 0 : nr > 255 ? 255 : nr);
            }
            Marshal.Copy(buf, 0, d.Scan0, len);
        }
        finally { bmp.UnlockBits(d); }
    }

    static Bitmap CaptureBackdrop(Rectangle r)
    {
        Bitmap bmp = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            try { g.CopyFromScreen(r.Location, Point.Empty, r.Size); }
            catch { using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 40, 40, 46))) g.FillRectangle(b, 0, 0, r.Width, r.Height); }
        }
        return bmp;
    }

    public static Bitmap BuildFrame(int mode, Bitmap backdrop)
    {
        int W = CardW + Pad * 2;
        int H = CardH + Pad * 2;
        Bitmap bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb);
        RectangleF card = new RectangleF(Pad, Pad, CardW, CardH);
        Color accent = Accent(mode);

        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;

            // 外部柔投影（Fluent 的阴影很淡，只做一点悬浮感）
            using (Bitmap sh = new Bitmap(W, H, PixelFormat.Format32bppArgb))
            {
                using (Graphics sg = Graphics.FromImage(sh))
                using (GraphicsPath sp = RoundRect(new RectangleF(card.X, card.Y + 3f, card.Width, card.Height), Radius))
                using (SolidBrush sb = new SolidBrush(Color.FromArgb(88, 0, 0, 0)))
                    sg.FillPath(sb, sp);
                using (Bitmap soft = SoftBlur(sh, 6)) g.DrawImage(soft, 0, 0);
            }

            using (GraphicsPath cp = RoundRect(card, Radius))
            {
                // 中性深灰实底
                using (SolidBrush bg = new SolidBrush(Color.FromArgb(247, 41, 41, 46)))
                    g.FillPath(bg, cp);

                // 顶部 1.5px 微高光
                g.SetClip(cp);
                using (SolidBrush hb = new SolidBrush(Color.FromArgb(24, 255, 255, 255)))
                    g.FillRectangle(hb, card.X, card.Y, card.Width, 1.5f);
                g.ResetClip();

                // 1px 描边
                using (Pen edge = new Pen(Color.FromArgb(34, 255, 255, 255), 1f))
                    g.DrawPath(edge, cp);
            }

            // 左侧 accent 竖条
            using (SolidBrush bar = new SolidBrush(accent))
                g.FillRectangle(bar, card.X + 14f, card.Y + (CardH - 30f) / 2f, 3.5f, 30f);

            // 模式名
            using (Font f = new Font("Microsoft YaHei UI", 18F, FontStyle.Regular, GraphicsUnit.Pixel))
            using (StringFormat sf = new StringFormat())
            {
                sf.LineAlignment = StringAlignment.Center;
                sf.Alignment = StringAlignment.Near;
                sf.FormatFlags = StringFormatFlags.NoWrap;
                using (SolidBrush tb = new SolidBrush(Color.FromArgb(243, 243, 246)))
                    g.DrawString(ModeName(mode), f, tb,
                        new RectangleF(card.X + 30f, card.Y, CardW - 46f, CardH), sf);
            }
        }
        return bmp;
    }
    public static void RenderPreview(string path)
    {
        int W = 436, H = 8 + 4 * 104;
        Bitmap bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (LinearGradientBrush lg = new LinearGradientBrush(new Rectangle(0, 0, W, H),
                Color.FromArgb(255, 58, 60, 70), Color.FromArgb(255, 22, 23, 28), 70f))
                g.FillRectangle(lg, 0, 0, W, H);
            using (SolidBrush b1 = new SolidBrush(Color.FromArgb(90, 236, 122, 70)))
                g.FillEllipse(b1, -60, 60, 300, 260);
            using (SolidBrush b2 = new SolidBrush(Color.FromArgb(80, 70, 90, 210)))
                g.FillEllipse(b2, 240, 150, 300, 280);

            int[] modes = new int[] { 2, 0, 1, 3 };
            for (int i = 0; i < modes.Length; i++)
            {
                using (Bitmap card = BuildFrame(modes[i], null))
                    g.DrawImage(card, 40, 8 + i * 104);
            }
        }
        bmp.Save(path, ImageFormat.Png);
        bmp.Dispose();
    }
    public static void Present(IntPtr hwnd, Bitmap bmp, int x, int y, byte alpha)
    {
        IntPtr screenDc = GetDC(IntPtr.Zero);
        IntPtr memDc = CreateCompatibleDC(screenDc);
        IntPtr hBmp = bmp.GetHbitmap(Color.FromArgb(0));
        IntPtr old = SelectObject(memDc, hBmp);
        POINT dst = new POINT(); dst.x = x; dst.y = y;
        SIZE size = new SIZE(); size.cx = bmp.Width; size.cy = bmp.Height;
        POINT src = new POINT(); src.x = 0; src.y = 0;
        BLENDFUNCTION blend = new BLENDFUNCTION();
        blend.BlendOp = 0; blend.BlendFlags = 0; blend.SourceConstantAlpha = alpha; blend.AlphaFormat = 1;
        UpdateLayeredWindow(hwnd, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, 2);
        SelectObject(memDc, old);
        DeleteObject(hBmp);
        DeleteDC(memDc);
        ReleaseDC(IntPtr.Zero, screenDc);
    }

    public class ToastForm : Form
    {
        const int StepMs = 20;
        const int IntroMs = 150;
        const int FadeMs = 180;

        readonly System.Windows.Forms.Timer life;
        Bitmap frame;
        int elapsed;
        int holdMs = 2200;
        int baseX, baseY;

        public ToastForm()
        {
            Text = "BellatorModeToast";
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            TopMost = true;
            StartPosition = FormStartPosition.Manual;
            Size = new Size(CardW + Pad * 2, CardH + Pad * 2);
            SetStyle(ControlStyles.Opaque | ControlStyles.OptimizedDoubleBuffer, true);
            CreateHandle();

            life = new System.Windows.Forms.Timer();
            life.Interval = StepMs;
            life.Tick += delegate { Step(); };
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= 0x00080000; // WS_EX_LAYERED
                cp.ExStyle |= 0x08000000; // WS_EX_NOACTIVATE
                cp.ExStyle |= 0x00000080; // WS_EX_TOOLWINDOW
                return cp;
            }
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        public void Popup(int m) { Popup(m, 2200); }

        public void Popup(int m, int hold)
        {
            holdMs = hold;
            elapsed = 0;

            Rectangle wa = Screen.FromPoint(Cursor.Position).WorkingArea;
            baseX = wa.X + (wa.Width - Width) / 2;
            baseY = wa.Bottom - CardH - Pad - 74 - Pad;

            if (frame != null) { frame.Dispose(); frame = null; }
            frame = BuildFrame(m, null);

            if (!Visible) Show();
            SetWindowPos(Handle, (IntPtr)(-1), baseX, baseY + 10, 0, 0,
                0x0001 | 0x0002 | 0x0010 | 0x0040 | 0x0200);
            Present(Handle, frame, baseX, baseY + 10, 255);

            Log(string.Format("show mode={0} at {1},{2}", m, baseX, baseY));
            life.Start();
        }

        void Step()
        {
            elapsed += StepMs;

            if (elapsed <= IntroMs)
            {
                double p = (double)elapsed / IntroMs;
                double e = 1 - Math.Pow(1 - p, 3);          // ease-out cubic ≈ bezier(.16,1,.3,1)
                int y = baseY + (int)Math.Round(10 * (1 - e));
                SetWindowPos(Handle, (IntPtr)(-1), baseX, y, 0, 0, 0x0001 | 0x0010 | 0x0200);
                return;
            }

            if (elapsed < holdMs) return;

            int over = elapsed - holdMs;
            if (over < FadeMs)
            {
                double p = (double)over / FadeMs;
                byte a = (byte)Math.Round(255 * (1 - p));
                if (a < 6) a = 0;
                Present(Handle, frame, baseX, baseY, a);
                return;
            }

            life.Stop();
            SaveShot();
            Hide();
        }

        void SaveShot()
        {
            if (!CaptureShots) return;
            try
            {
                string dir = System.IO.Path.Combine(System.IO.Path.GetDirectoryName(LogPath) ?? ".", "shots");
                System.IO.Directory.CreateDirectory(dir);
                Rectangle r = new Rectangle(baseX - 6, baseY - 6, Width + 12, Height + 12);
                using (Bitmap bmp = new Bitmap(r.Width, r.Height))
                {
                    using (Graphics g = Graphics.FromImage(bmp))
                        g.CopyFromScreen(r.Location, Point.Empty, r.Size);
                    bmp.Save(System.IO.Path.Combine(dir, DateTime.Now.ToString("HHmmss_fff") + ".png"), ImageFormat.Png);
                }
            }
            catch (Exception ex) { Log("capture err " + ex.Message); }
        }
    }
}
'@

Add-Type -TypeDefinition $code -Language CSharp -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing', 'System.Management'

$dataDir = Join-Path $env:LOCALAPPDATA 'BellatorModeOsd'
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null

[BellatorOsd]::LogPath = Join-Path $dataDir 'mode-toast.log'
[BellatorOsd]::CaptureShots = [bool]$Capture

if ($Preview) {
    if (-not $PreviewOut) { $PreviewOut = Join-Path $dataDir 'preview.png' }
    [BellatorOsd]::RenderPreview($PreviewOut)
    Write-Output $PreviewOut
    exit 0
}

[BellatorOsd]::Start([bool]$Demo)