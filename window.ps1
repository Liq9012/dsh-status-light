$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -ReferencedAssemblies System.Drawing,System.Windows.Forms -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class SlWin32 {
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx, cy; }
  [StructLayout(LayoutKind.Sequential)] public struct BLEND {
    public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat;
  }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool UpdateLayeredWindow(
    IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize,
    IntPtr hdcSrc, ref POINT pptSrc, uint crKey, ref BLEND pblend, uint dwFlags);
  [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hwnd, IntPtr dc);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hdc);
  [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
  [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
  [DllImport("user32.dll")] public static extern bool SetWindowLong(IntPtr hwnd, int index, int value);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hwnd, int index);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] static extern uint GetDpiForSystem();
  [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr hwnd);
  public static int InitDpi() {
    try {
      SetThreadDpiAwarenessContext(new IntPtr(-4)); // Per-monitor aware V2, before creating any HWND.
      return (int)GetDpiForSystem();
    } catch (EntryPointNotFoundException) { return 96; }
  }
  public static int WindowDpi(IntPtr hwnd) {
    try { return (int)GetDpiForWindow(hwnd); }
    catch (EntryPointNotFoundException) { return 96; }
  }
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hwnd, uint cmd);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hwnd, System.Text.StringBuilder lpClassName, int nMaxCount);
  public const uint GW_HWNDPREV = 3;
  public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
  public static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
  public const uint SWP_NOMOVE = 0x0002, SWP_NOSIZE = 0x0001, SWP_FRAMECHANGED = 0x0020, SWP_SHOWWINDOW = 0x0040, SWP_NOACTIVATE = 0x0010;
  public const int WS_EX_LAYERED = 0x80000, WS_EX_TOOLWINDOW = 0x80, WS_EX_TRANSPARENT = 0x20, GWL_EXSTYLE = -20;
}

public sealed class SlLightMenu : ContextMenuStrip {
  readonly int dpi;
  readonly FlatRenderer flat;
  int Px(int value) { return (value * dpi + 48) / 96; }

  // ToolStripDropDownMenu restores DefaultPadding when it measures its items.
  protected override Padding DefaultPadding {
    get { return new Padding(Px(4), Px(6), Px(4), Px(6)); }
  }

  public SlLightMenu(int windowDpi) {
    dpi = windowDpi > 0 ? windowDpi : 96;
    ShowImageMargin = ShowCheckMargin = DropShadowEnabled = false;
    AutoSize = false;
    Padding = DefaultPadding;
    BackColor = Color.White;
    ForeColor = Color.FromArgb(47, 51, 58);
    // Use the system menu face at 9pt on the light's monitor.
    Font font = new Font(Font.Name, 12f * dpi / 96f, GraphicsUnit.Pixel);
    Font = font;
    flat = new FlatRenderer(Px(12));
    Renderer = flat;
    Disposed += delegate {
      if (Region != null) Region.Dispose();
      flat.Dispose();
      font.Dispose();
    };
  }

  public void FitItems() {
    int width = Px(112), row = Px(30), height = Padding.Vertical;
    foreach (ToolStripItem item in Items) {
      if (item is ToolStripSeparator) continue;
      Size text = TextRenderer.MeasureText(item.Text, Font);
      width = Math.Max(width, text.Width + 2 * Px(12));
      row = Math.Max(row, text.Height + Px(6));
    }
    SuspendLayout();
    foreach (ToolStripItem item in Items) {
      item.AutoSize = false;
      item.Size = new Size(width, item is ToolStripSeparator ? Px(9) : row);
      height += item.Height;
    }
    ClientSize = new Size(width, height);
    ResumeLayout(true);
    flat.SetCorners(this, Px(8));
  }

  sealed class FlatRenderer : ToolStripRenderer, IDisposable {
    readonly int inset;
    readonly SolidBrush card = new SolidBrush(Color.White);
    readonly SolidBrush hover = new SolidBrush(Color.FromArgb(237, 239, 243));
    readonly Pen line = new Pen(Color.FromArgb(227, 230, 235));
    readonly Pen border = new Pen(Color.FromArgb(216, 220, 227));
    readonly GraphicsPath outline = new GraphicsPath();

    public FlatRenderer(int textInset) { inset = textInset; }

    public void SetCorners(ContextMenuStrip menu, int radius) {
      int d = radius * 2, x = menu.Width - d, y = menu.Height - d;
      outline.Reset();
      outline.AddArc(0, 0, d, d, 180, 90);
      outline.AddArc(x, 0, d, d, 270, 90);
      outline.AddArc(x, y, d, d, 0, 90);
      outline.AddArc(0, y, d, d, 90, 90);
      outline.CloseFigure();
      // WinForms disposes replaced regions. The menu releases the last one.
      menu.Region = new Region(outline);
      // Keep the right and bottom strokes inside the last pixel.
      using (Matrix scale = new Matrix()) {
        scale.Scale(1f - 1f / menu.Width, 1f - 1f / menu.Height);
        outline.Transform(scale);
      }
    }

    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) {
      e.Graphics.FillRectangle(card, e.ToolStrip.ClientRectangle);
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) {
      int pad = e.ToolStrip.Padding.Left;
      e.Graphics.FillRectangle(e.Item.Selected || e.Item.Pressed ? hover : card,
        pad, 0, e.Item.Width - 2 * pad, e.Item.Height);
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
      Rectangle bounds = new Rectangle(inset, 0, e.Item.Width - 2 * inset, e.Item.Height);
      TextRenderer.DrawText(e.Graphics, e.Text, e.TextFont, bounds, e.ToolStrip.ForeColor,
        TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
    }

    protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e) {
      int y = e.Item.Height / 2, x = inset - e.Item.Bounds.Left;
      e.Graphics.DrawLine(line, x, y, x + e.ToolStrip.Width - 2 * inset - 1, y);
    }

    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) {
      SmoothingMode previous = e.Graphics.SmoothingMode;
      e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
      e.Graphics.DrawPath(border, outline);
      e.Graphics.SmoothingMode = previous;
    }

    public void Dispose() {
      card.Dispose();
      hover.Dispose();
      line.Dispose();
      border.Dispose();
      outline.Dispose();
    }
  }
}
'@

# A persistent 32bpp top-down DIB section. UpdateLayeredWindow needs premultiplied
# BGRA pixels that keep their alpha channel; Bitmap.GetHbitmap() drops alpha and
# turns transparent margins into opaque white, which is exactly the white frame
# this window must not have.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class LayerSurface : IDisposable {
  [StructLayout(LayoutKind.Sequential)] struct BIH {
    public uint biSize; public int biWidth; public int biHeight;
    public ushort biPlanes; public ushort biBitCount; public uint biCompression;
    public uint biSizeImage; public int biXPelsPerMeter; public int biYPelsPerMeter;
    public uint biClrUsed; public uint biClrImportant;
  }
  [StructLayout(LayoutKind.Sequential)] struct BI { public BIH h; public uint c; }
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
  [StructLayout(LayoutKind.Sequential)] struct BLEND { public byte Op, Flags, SrcAlpha, AlphaFmt; }
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr d);
  [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr d);
  [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr d);
  [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr d, IntPtr o);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
  [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr d, ref BI bi, uint usage, out IntPtr bits, IntPtr sec, uint off);
  [DllImport("user32.dll", SetLastError = true)] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dd, ref POINT pd, ref SIZE sz, IntPtr sd, ref POINT ps, uint key, ref BLEND bl, uint flags);
  [DllImport("gdi32.dll")] static extern bool GdiFlush();

  IntPtr memDc = IntPtr.Zero, hBitmap = IntPtr.Zero, oldObj = IntPtr.Zero, bits = IntPtr.Zero;
  // Destination buffer for SetPixelsFromArgb, reused across frames: allocating
  // ~70 KB per frame at 60 fps was ~4 MB/s of pure garbage pressure.
  byte[] dstBuffer;
  readonly int width, height;
  bool disposed;

  public LayerSurface(int w, int h) {
    width = w; height = h;
    IntPtr screen = GetDC(IntPtr.Zero);
    memDc = CreateCompatibleDC(screen);
    ReleaseDC(IntPtr.Zero, screen);
    BI bi = new BI();
    bi.h.biSize = (uint)Marshal.SizeOf(typeof(BIH));
    bi.h.biWidth = w;
    bi.h.biHeight = -h;   // negative: top-down row order
    bi.h.biPlanes = 1;
    bi.h.biBitCount = 32;
    bi.h.biCompression = 0;   // BI_RGB keeps the alpha bytes intact
    hBitmap = CreateDIBSection(memDc, ref bi, 0, out bits, IntPtr.Zero, 0);
    if (hBitmap != IntPtr.Zero) oldObj = SelectObject(memDc, hBitmap);
  }
  public int Width { get { return width; } }
  public int Height { get { return height; } }
  public bool Ready { get { return hBitmap != IntPtr.Zero && bits != IntPtr.Zero; } }
  public void SetPixels(byte[] data) {
    if (data == null) throw new ArgumentNullException("data");
    if (data.Length != width * height * 4) throw new ArgumentException("pixel buffer size mismatch");
    Marshal.Copy(data, 0, bits, data.Length);
    GdiFlush();
  }
  // Convert straight-alpha ARGB rows into premultiplied BGRA in place, once, in
  // native code. Doing this per pixel in PowerShell cost ~106ms per frame at
  // 90x192, which starved the UI thread while the chase animation ran.
  public void SetPixelsFromArgb(byte[] src, int stride) {
    if (src == null) throw new ArgumentNullException("src");
    if (stride < width * 4 || src.Length < stride * height) throw new ArgumentException("source buffer too small");
    if (dstBuffer == null) dstBuffer = new byte[width * height * 4];
    int o = 0;
    for (int y = 0; y < height; y++) {
      int row = y * stride;
      for (int x = 0; x < width; x++) {
        int si = row + x * 4;
        byte a = src[si + 3];
        if (a == 0) {
          // Clear all channels left by the previous frame in this reused buffer.
          dstBuffer[o] = dstBuffer[o + 1] = dstBuffer[o + 2] = dstBuffer[o + 3] = 0;
          o += 4;
          continue;
        }
        dstBuffer[o]     = (byte)((src[si]     * a + 127) / 255);
        dstBuffer[o + 1] = (byte)((src[si + 1] * a + 127) / 255);
        dstBuffer[o + 2] = (byte)((src[si + 2] * a + 127) / 255);
        dstBuffer[o + 3] = a;
        o += 4;
      }
    }
    Marshal.Copy(dstBuffer, 0, bits, width * height * 4);
    GdiFlush();
  }
  public int LastPresentError { get; private set; }
  public bool Present(IntPtr hwnd, int x, int y, int opacity) {
    POINT pd = new POINT(); pd.X = x; pd.Y = y;
    SIZE sz = new SIZE(); sz.cx = width; sz.cy = height;
    POINT ps = new POINT();
    BLEND bl = new BLEND();
    if (opacity < 0) opacity = 0;
    if (opacity > 255) opacity = 255;
    // Per-pixel alpha carries the shape; SourceConstantAlpha applies the user's
    // global opacity once, in the compositor. Scaling the pixels here instead
    // would multiply opacity twice: invisible at low settings, flat at high ones.
    bl.Op = 0; bl.Flags = 0; bl.SrcAlpha = (byte)opacity; bl.AlphaFmt = 1;   // AC_SRC_ALPHA
    bool ok = UpdateLayeredWindow(hwnd, IntPtr.Zero, ref pd, ref sz, memDc, ref ps, 0, ref bl, 2);
    LastPresentError = ok ? 0 : Marshal.GetLastWin32Error();
    return ok;
  }
  public void Dispose() {
    if (disposed) return;
    disposed = true;
    if (memDc != IntPtr.Zero) {
      if (oldObj != IntPtr.Zero) SelectObject(memDc, oldObj);
      if (hBitmap != IntPtr.Zero) DeleteObject(hBitmap);
      DeleteDC(memDc);
    }
    memDc = hBitmap = oldObj = bits = IntPtr.Zero;
  }
}
'@

$logPath = Join-Path $env:TEMP 'dsh-status-light-window.log'
function Write-Log {
  param([string]$message)
  try {
    Add-Content -LiteralPath $logPath -Value ("{0:yyyy-MM-dd HH:mm:ss.fff} {1}" -f (Get-Date), $message)
  } catch { }
}
# The shared log is truncated below, after the single-instance check.
Write-Log "start pid=$PID (candidate)"

# ---- single instance via named mutex ----
$createdNew = $false
# Do NOT trust createdNew for exclusion: when the object already exists the
# constructor still requests initial ownership, and a second instance can then
# wait on the acquisition instead of failing fast (observed: a rejected instance
# lingered without ever writing its "candidate" line). A zero-timeout WaitOne on
# a non-owning mutex returns immediately and is abandoned-mutex safe.
$mutex = New-Object System.Threading.Mutex($false, 'Local\dsh-status-light-window')
$ownsMutex = $mutex.WaitOne(0)
if (-not $ownsMutex) {
  $mutex.Dispose()
  exit 0
}
# Only the instance that won the mutex may truncate the shared log; a rejected
# respawn must not erase the live window's diagnostics.
try { Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue } catch { }
Write-Log "start pid=$PID (owner)"

$apiUrl = $env:DSH_STATUS_LIGHT_API
if ([string]::IsNullOrEmpty($apiUrl)) {
  Write-Log 'DSH_STATUS_LIGHT_API missing; exiting'
  try { $mutex.ReleaseMutex(); $mutex.Dispose() } catch { }
  exit 1
}
Write-Log "api=$apiUrl"

# ---- state ----
$script:state = 'idle'
$script:settings = @{
  enabled = $true
  position = 'bottom-right'
  size = 'medium'
  layout = 'vertical'
  chaseMs = 400
  blinkMs = 500
  breathMs = 3000
  glow = 'high'
  # Matches the Host's DEFAULT_SETTINGS.opacity, so the first frame before the
  # first poll looks identical to the steady state instead of snapping brighter.
  opacity = 1.0
  brightness = 'medium'
}
$script:lit = @(0.62, 0.62, 0.62)  # Red / yellow / green in both layouts.
$script:lastPoll = -10000
$script:sw = [System.Diagnostics.Stopwatch]::StartNew()
$script:scratch = $null
# Reused ARGB transfer buffer for the LockBits copy (see Render-Pixels).
$script:frameBuf = $null
$script:surface = $null
$script:geo = $null
$script:dims = $null
$script:lastPosition = $script:settings.position
$script:form = $null
$script:winX = 0
$script:winY = 0
$script:lastSig = ''
$script:userMoved = $false
$script:forceRedraw = $true
$script:dragging = $false
$script:dragDx = 0
$script:dragDy = 0
$script:prevDown = $false
$script:renderCount = 0
# Render-cost sampling for the periodic timing log.
$script:perfN = 0
$script:perfMs = 0.0
# The last tick (ms) at which we re-asserted the topmost z-order. Layered
# topmost windows can silently drift below other topmost windows (auto-hide
# trays, overlay toys, fullscreen apps) or below normal windows when the shell
# reorders the desktop; unconditionally re-raising every couple of seconds is
# the standard cure for a floating always-on-top widget.
$script:lastTopRestore = -10000
# The last tick (ms) at which we scanned the z-order above the light for a
# visible window actually overlapping us (buried check). The scan itself runs
# every ~1s; SetWindowPos is only called when the scan finds we are covered.
$script:lastTopScan = -10000

# ---- right-click menu state ----
# `pinned` mirrors WS_EX_TOPMOST so 置顶/取消置顶 can be honoured without asking
# the Host: it gates the settings-applied raise and the z-order guard below.
# `windowHidden` is the in-process hide flag for 关闭悬浮窗. Hiding the FORM
# rather than killing the process is deliberate: the Host respawns a dead child
# within a few seconds, and the plugin's settings panel has no "show it again"
# control, so a persisted hide would strand the user. Reopening is therefore
# "refresh the page / toggle the plugin", which restarts the process clean.
$script:pinned = $true
$script:windowHidden = $false
# Press-edge gate for the right button, mirroring $script:prevDown for the left
# button: a menu may only OPEN on an up->down transition over the housing.
$script:prevRight = $false
$script:menu = $null

# ---- double-click-to-open state ----
# Double-clicking the light opens the DSH main window and the session that the
# current light colour stands for. Edges are polled at ~60 Hz, so a press is
# timestamped here and the SECOND press within the Windows double-click window
# (500 ms) counts as a double-click. A press that moved the window (a drag) is
# disqualified: only a press-release that left the light in place can open.
$script:lastPressTick = -100000
$script:lastPressX = 0
$script:lastPressY = 0
$script:pressMoved = $false
# Cooldown after a successful open. Activating the app is a global foreground
# change; doing it again a moment later (an impatient second double-click) only
# fights the window the first click just raised.
$script:lastOpenTick = -100000

# Flat palette, top to bottom or left to right.
$script:housingColor = [System.Drawing.Color]::FromArgb(47, 51, 58)
$script:lampOff = @(
  [System.Drawing.Color]::FromArgb(90, 46, 44),
  [System.Drawing.Color]::FromArgb(107, 84, 36),
  [System.Drawing.Color]::FromArgb(44, 74, 58)
)
$script:lampOn = @(
  [System.Drawing.Color]::FromArgb(225, 84, 63),
  [System.Drawing.Color]::FromArgb(245, 193, 30),
  [System.Drawing.Color]::FromArgb(76, 190, 111)
)
# Brightness presets. "high" cannot be a >1 multiplier: the interpolation below
# clamps at 1.0, so 1.15 produced exactly the same pixels as "medium" at full
# brightness and the option silently did nothing. Instead low dims toward the
# unlit colour while high lifts a lit lamp toward white, which is visible.
$script:brightnessScale = @{ low = 0.85; medium = 1.0; high = 1.0 }
$script:brightnessLift = @{ low = 0.0; medium = 0.0; high = 0.18 }

function Get-Dims {
  param([string]$size, [string]$layout = 'vertical', [int]$dpi = 96)
  # Scale the 96-DPI preset once, then put the lamp step on the long axis.
  switch ($size) {
    'small' { $d, $gap, $sidePad, $endPad = 30, 6, 8, 9 }
    'large' { $d, $gap, $sidePad, $endPad = 56, 10, 12, 13 }
    default { $d, $gap, $sidePad, $endPad = 42, 8, 10, 11 }
  }
  $ratio = $dpi / 96.0
  $d = [int]($d * $ratio)
  $step = $d + [int]($gap * $ratio)
  $sidePad = [int]($sidePad * $ratio)
  $endPad = [int]($endPad * $ratio)
  if ($layout -eq 'horizontal') {
    $padX, $padY, $stepX, $stepY = $endPad, $sidePad, $step, 0
  } else {
    $padX, $padY, $stepX, $stepY = $sidePad, $endPad, 0, $step
  }
  return @{
    size = $size; layout = $layout; dpi = $dpi; margin = [int](14 * $ratio)
    d = $d; padX = $padX; padY = $padY; stepX = $stepX; stepY = $stepY
  }
}

function Get-Geo {
  param([hashtable]$dims)
  $margin = $dims.margin
  $hw = $dims.d + 2 * ($dims.padX + $dims.stepX)
  $hh = $dims.d + 2 * ($dims.padY + $dims.stepY)
  $radius = [Math]::Min($hw, $hh) / 2.0
  return @{
    w = $hw + 2 * $margin; h = $hh + 2 * $margin
    housingW = $hw; housingH = $hh; margin = $margin
    radius = $radius; halfX = $hw / 2.0 - $radius; halfY = $hh / 2.0 - $radius
  }
}

function Test-InCapsule {
  param([hashtable]$geo, [int]$x, [int]$y)
  # Distance from the pixel centre to the segment joining the cap centres.
  $dx = [Math]::Max(0.0, [Math]::Abs($x + 0.5 - $geo.w / 2.0) - $geo.halfX)
  $dy = [Math]::Max(0.0, [Math]::Abs($y + 0.5 - $geo.h / 2.0) - $geo.halfY)
  return ($dx * $dx + $dy * $dy -le $geo.radius * $geo.radius)
}

function Get-DesiredLocation {
  param([string]$position, [int]$w, [int]$h, [int]$dpi = 96)
  $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $edge = [int](16 * $dpi / 96.0)
  switch ($position) {
    'top-left'    { return @{ x = $area.Left + $edge; y = $area.Top + $edge } }
    'top-right'   { return @{ x = $area.Right - $w - $edge; y = $area.Top + $edge } }
    'bottom-left' { return @{ x = $area.Left + $edge; y = $area.Bottom - $h - $edge } }
    default       { return @{ x = $area.Right - $w - $edge; y = $area.Bottom - $h - $edge } }
  }
}

function New-CapsulePath {
  param([int]$x, [int]$y, [int]$w, [int]$h)
  $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
  try {
    if ($w -gt $h) {
      $p.AddArc($x, $y, $h, $h, 90, 180)
      $p.AddArc($x + $w - $h, $y, $h, $h, 270, 180)
    } else {
      $p.AddArc($x, $y, $w, $w, 180, 180)
      $p.AddArc($x, $y + $h - $w, $w, $w, 0, 180)
    }
    $p.CloseFigure()
    return $p
  } catch {
    $p.Dispose()
    throw
  }
}

function Render-Pixels {
  $script:perfSw = [System.Diagnostics.Stopwatch]::StartNew()
  $dims = $script:dims
  $geo = $script:geo
  $w = $geo.w
  $h = $geo.h

  $bmp = $script:scratch
  if ($null -eq $bmp -or $bmp.Width -ne $w -or $bmp.Height -ne $h) {
    $bmp = [System.Drawing.Bitmap]::new($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    if ($null -ne $script:scratch) { $script:scratch.Dispose() }
    $script:scratch = $bmp
  }
  $m = $geo.margin
  $level = [string]$script:settings.brightness
  $scale = $script:brightnessScale[$level]
  if ($null -eq $scale) { $scale = 1.0 }
  $lift = $script:brightnessLift[$level]
  if ($null -eq $lift) { $lift = 0.0 }

  $g = $path = $brush = $null
  try {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    # Clear all four channels. Only the silhouette and circle edges need AA.
    $g.Clear([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $path = New-CapsulePath $m $m $geo.housingW $geo.housingH
    $brush = [System.Drawing.SolidBrush]::new($script:housingColor)
    $g.FillPath($brush, $path)

    $d = $dims.d
    for ($i = 0; $i -lt 3; $i++) {
      $fromColor = $script:lampOff[$i]
      $toColor = $script:lampOn[$i]
      $b = [Math]::Min(1.0, [Math]::Max(0.0, [double]$script:lit[$i] * $scale))
      # Blend off->on by the lamp level, then let "high" lift a lit lamp toward
      # white so the preset is visibly brighter instead of a no-op clamp.
      $r = $fromColor.R + ($toColor.R - $fromColor.R) * $b
      $gr = $fromColor.G + ($toColor.G - $fromColor.G) * $b
      $bl = $fromColor.B + ($toColor.B - $fromColor.B) * $b
      if ($lift -gt 0.0 -and $b -gt 0.0) {
        $k = $lift * $b
        $r = $r + (255.0 - $r) * $k
        $gr = $gr + (255.0 - $gr) * $k
        $bl = $bl + (255.0 - $bl) * $k
      }
      $brush.Color = [System.Drawing.Color]::FromArgb(
        [int][Math]::Min(255, [Math]::Max(0, $r)),
        [int][Math]::Min(255, [Math]::Max(0, $gr)),
        [int][Math]::Min(255, [Math]::Max(0, $bl)))
      $x = $m + $dims.padX + $i * $dims.stepX
      $y = $m + $dims.padY + $i * $dims.stepY
      $g.FillEllipse($brush, $x, $y, $d, $d)
    }
  } finally {
    if ($null -ne $brush) { $brush.Dispose() }
    if ($null -ne $path) { $path.Dispose() }
    if ($null -ne $g) { $g.Dispose() }
  }
  $tDraw = $script:perfSw.Elapsed.TotalMilliseconds

  $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
  $data = $null
  try {
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $stride = $data.Stride
    # Reuse the transfer buffer: a fresh byte[] here allocated ~100 KB per frame
    # (60/s) purely to be garbage after the copy.
    $need = $stride * $h
    if ($null -eq $script:frameBuf -or $script:frameBuf.Length -ne $need) {
      $script:frameBuf = New-Object byte[] $need
    }
    $src = $script:frameBuf
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $src, 0, $src.Length)
  } finally {
    if ($null -ne $data) { $bmp.UnlockBits($data) }
  }

  # Hand the raw straight-alpha rows to LayerSurface, which premultiplies in
  # native code. Fully transparent margins stay alpha 0, so no white frame.
  $script:perfPhase = "draw=$([int]$tDraw) copy=$([int]($script:perfSw.Elapsed.TotalMilliseconds - $tDraw))"
  return @{ data = $src; stride = $stride }
}

function Push-Layered {
  param([hashtable]$frame, [int]$x, [int]$y)
  $surface = $script:surface
  if ($null -eq $surface -or -not $surface.Ready -or $surface.Width -ne $script:geo.w -or $surface.Height -ne $script:geo.h) {
    if ($null -ne $surface) { $surface.Dispose() }
    $surface = New-Object LayerSurface([int]$script:geo.w, [int]$script:geo.h)
    $script:surface = $surface
  }
  try {
    $surface.SetPixelsFromArgb($frame.data, [int]$frame.stride)
  } catch {
    # The C# side only throws on a size mismatch, i.e. a programming error; there
    # is no managed premultiply fallback to retry with. Log and keep the previous
    # frame instead of throwing out of the tick.
    Write-Log "SetPixelsFromArgb failed: $($_.Exception.Message)"
  }
  # Clamp as doubles: [Math]::Max(0, 0.1) resolves to the int overload in
  # PowerShell and truncates the opacity to 0, which would blank the light.
  $opacityValue = [double]$script:settings.opacity
  if ($opacityValue -lt 0.0) { $opacityValue = 0.0 }
  if ($opacityValue -gt 1.0) { $opacityValue = 1.0 }
  $opacity = [int][Math]::Round(255.0 * $opacityValue)
  $ok = $surface.Present($script:form.Handle, $x, $y, $opacity)
  $script:renderCount += 1
  if (-not $ok) {
    Write-Log "UpdateLayeredWindow failed err=$($surface.LastPresentError)"
  } elseif ($script:renderCount -le 5) {
    Write-Log "present #$($script:renderCount) opacity=$($script:settings.opacity) constAlpha=$opacity"
  }
}

# ---- create the window WITHOUT showing it, then mark it layered ----
# A layered window must carry WS_EX_LAYERED before it is first shown; setting
# that style on an already-visible window leaves UpdateLayeredWindow with no
# composited content, which renders as an invisible window.
$dpi = [SlWin32]::InitDpi()
$dims = Get-Dims $script:settings.size $script:settings.layout $dpi
$geo = Get-Geo $dims
$loc = Get-DesiredLocation $script:settings.position $geo.w $geo.h $dpi
$script:dims = $dims
$script:geo = $geo
$script:winX = $loc.x
$script:winY = $loc.y

$form = New-Object System.Windows.Forms.Form
$form.Text = 'dsh-status-light-window'
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$form.Location = New-Object System.Drawing.Point($loc.x, $loc.y)
$form.ClientSize = New-Object System.Drawing.Size($geo.w, $geo.h)
$form.MinimumSize = New-Object System.Drawing.Size(0, 0)
$form.ShowInTaskbar = $false
$form.BackColor = [System.Drawing.Color]::Black
$form.Opacity = 1.0
$script:form = $form

# Suppress normal painting: the layered bitmap is the only content.
$form.Add_Paint({ param($sender, $e) })
$form.Add_FormClosed({
  try { [System.Windows.Forms.Application]::ExitThread() } catch { }
})

# Force handle creation (does not show the window), then set the ex-style.
$h = $form.Handle
$ex = [SlWin32]::GetWindowLong($h, [SlWin32]::GWL_EXSTYLE)
[SlWin32]::SetWindowLong($h, [SlWin32]::GWL_EXSTYLE, ($ex -bor [SlWin32]::WS_EX_LAYERED -bor [SlWin32]::WS_EX_TOOLWINDOW)) | Out-Null
Write-Log ("handle=0x{0:X} exStyle=0x{1:X}" -f $h.ToInt64(), [SlWin32]::GetWindowLong($h, [SlWin32]::GWL_EXSTYLE))

# First frame so the window has content the moment it appears.
Push-Layered (Render-Pixels) $script:winX $script:winY

$form.Show()
[SlWin32]::SetWindowPos($h, [SlWin32]::HWND_TOPMOST, 0, 0, 0, 0,
  [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_FRAMECHANGED -bor [SlWin32]::SWP_SHOWWINDOW) | Out-Null
Write-Log ("shown: visible=$($form.Visible) hwnd=0x{0:X}" -f $h.ToInt64())

function Test-LeftButton { return (([SlWin32]::GetAsyncKeyState(0x01) -band 0x8000) -ne 0) }
function Test-RightButton { return (([SlWin32]::GetAsyncKeyState(0x02) -band 0x8000) -ne 0) }
function Get-Cursor {
  $p = New-Object SlWin32+POINT
  [SlWin32]::GetCursorPos([ref]$p) | Out-Null
  return $p
}

function Set-Pinned($value) {
  $script:pinned = [bool]$value
  if ($null -eq $script:form) { return }
  if ($script:pinned) {
    [SlWin32]::SetWindowPos($script:form.Handle, [SlWin32]::HWND_TOPMOST, 0, 0, 0, 0,
      [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_NOACTIVATE) | Out-Null
  } else {
    [SlWin32]::SetWindowPos($script:form.Handle, [SlWin32]::HWND_NOTOPMOST, 0, 0, 0, 0,
      [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_NOACTIVATE) | Out-Null
  }
  Write-Log "pinned=$($script:pinned)"
}

# 关闭悬浮窗: hide the form in-process. The render gate treats a hidden window
# as "nothing to do", so no frames are pushed while it is away.
function Hide-Light {
  $script:windowHidden = $true
  $script:dragging = $false
  if ($null -ne $script:menu) {
    try { $script:menu.Close() } catch { }
    $script:menu.Dispose()
    $script:menu = $null
  }
  if ($null -ne $script:form) { $script:form.Hide() }
  Write-Log 'window hidden by menu'
}

function Show-LightMenu {
  if ($null -ne $script:menu) {
    $script:menu.Dispose()
    $script:menu = $null
  }
  $menu = [SlLightMenu]::new($script:dims.dpi)

  $itemHide = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '关闭悬浮窗'
  $itemHide.Add_Click({ try { Hide-Light } catch { Write-Log "menu hide error: $($_.Exception.Message)" } })
  [void]$menu.Items.Add($itemHide)

  [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

  # Pinning is a two-state toggle, so offer only the action that is currently
  # available instead of two mutually exclusive check items: when the light is
  # pinned the menu shows "取消置顶", otherwise it shows "置顶".
  if ([bool]$script:pinned) {
    $itemPin = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '取消置顶'
    $itemPin.Add_Click({ try { Set-Pinned $false } catch { Write-Log "menu unpin error: $($_.Exception.Message)" } })
  } else {
    $itemPin = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '置顶'
    $itemPin.Add_Click({ try { Set-Pinned $true } catch { Write-Log "menu pin error: $($_.Exception.Message)" } })
  }
  [void]$menu.Items.Add($itemPin)
  $menu.FitItems()

  # The light window itself is WS_EX_TOPMOST, so a normally-created drop-down
  # would be painted *under* the housing and its items would never receive the
  # click. Raise the popup into the topmost band as soon as it exists.
  $menu.Add_Opened({
    try {
      $h = $script:menu.Handle
      [SlWin32]::SetWindowPos($h, [SlWin32]::HWND_TOPMOST, 0, 0, 0, 0,
        [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_NOACTIVATE) | Out-Null
    } catch { }
  })

  $script:menu = $menu
  $p = Get-Cursor
  # Show at the cursor. A layered WS_EX_TOOLWINDOW popup does not necessarily get
  # activation, so bring it forward explicitly; the menu closes itself on the
  # first click outside (ToolStripDropDown auto-close). Note: ContextMenuStrip
  # has no Activate(); ToolStrip.Focus() is the supported nudge.
  $menu.Show($p.X, $p.Y)
  try { $menu.Focus() } catch { }
  Write-Log "menu shown at $($p.X),$($p.Y) pinned=$($script:pinned)"
}

# Tell the Host what the double-click means. The Host turns the CURRENT light
# colour into a concrete session and remembers that choice for the Web page,
# which is the only side that can navigate (it owns the client navigation API).
# The window never guesses a session id itself: the Host sees both live events
# and the client's reports, so it knows which session each colour refers to.
#
# FIRE AND FORGET on purpose. This is called from the 16 ms render tick, so a
# synchronous Invoke-RestMethod (even a fast one, and certainly a 3 s timeout
# when the Host is restarting) would freeze the animation and make the light
# itself look hung - the exact symptom the user reported. The POST is queued on
# a dedicated runspace and the tick returns immediately.
# Polls and actions each own a runspace. Only the UI thread updates these
# records. A retired poll stays in inflight until BOTH async operations finish.
$script:inflight = New-Object System.Collections.Generic.List[object]
$script:actionQueue = New-Object System.Collections.Generic.List[object]
$script:currentAction = $null
$script:currentPoll = $null
$script:pollSequence = 0L
$script:pollRunspace = $null
$script:actionRunspace = $null

function Close-LightResource($resource) {
  if ($resource -is [IDisposable]) {
    try { $resource.Dispose() } catch { Write-Log "dispose failed: $($_.Exception.Message)" }
  }
}

function New-LightRunspace($label) {
  $rs = $null
  try {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    return $rs
  } catch {
    Write-Log "$label runspace unavailable: $($_.Exception.Message)"
    Close-LightResource $rs
  }
}

function Start-LightPipeline($rs, $label, [scriptblock]$work, [object[]]$arguments) {
  $entry = @{ Label = $label; Pipeline = $null; Handle = $null; StopHandle = $null; RetiredRunspace = $null }
  try {
    $ps = $entry.Pipeline = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($work, $true)
    foreach ($argument in $arguments) { [void]$ps.AddArgument($argument) }
    # Register before starting so no successful BeginInvoke goes untracked.
    $script:inflight.Add($entry)
    $entry.Handle = $ps.BeginInvoke()
    return $entry
  } catch {
    Write-Log "$label submit failed: $($_.Exception.Message)"
    [void]$script:inflight.Remove($entry)
    Close-LightResource $entry.Pipeline
  }
}

function Stop-LightPipeline($entry) {
  if ($entry.Handle.IsCompleted -or $null -ne $entry.StopHandle) { return }
  try {
    $entry.StopHandle = $entry.Pipeline.BeginStop($null, $null)
  } catch {
    Write-Log "$($entry.Label) stop failed: $($_.Exception.Message)"
  }
}

function Complete-LightPipeline($entry) {
  $ps = $entry.Pipeline
  $outputBuffer = $null
  try {
    if ($null -ne $entry.StopHandle) {
      try { $ps.EndStop($entry.StopHandle) }
      catch { Write-Log "$($entry.Label) EndStop failed: $($_.Exception.Message)" }
    }
    $outputBuffer = $ps.EndInvoke($entry.Handle)
    if ($ps.Streams.Error.Count -gt 0) {
      foreach ($err in $ps.Streams.Error) { Write-Log "$($entry.Label) error: $err" }
      return $false
    }
    return $true
  } catch {
    $reason = $ps.InvocationStateInfo.Reason
    if ($null -eq $reason) { $reason = $_.Exception }
    Write-Log "$($entry.Label) failed: $($reason.Message)"
    return $false
  } finally {
    Close-LightResource $outputBuffer
    # PS 5.1 async results have no Dispose. EndInvoke/EndStop close their
    # wait handles. Also dispose any result implementing IDisposable.
    Close-LightResource $entry.Handle
    Close-LightResource $entry.StopHandle
    Close-LightResource $ps
    Close-LightResource $entry.RetiredRunspace
  }
}

function Sweep-Pipelines {
  $pollSucceeded = $false
  if ($null -ne $script:currentPoll -and $script:sw.ElapsedMilliseconds -ge $script:currentPoll.Deadline) {
    $expired = $script:currentPoll
    $script:currentPoll = $null
    Write-Log "$($expired.Label) timed out"
    if (-not $expired.Handle.IsCompleted) {
      # Stop/Dispose can wait for synchronous I/O. Detach now, reap later.
      $expired.RetiredRunspace = $script:pollRunspace
      $script:pollRunspace = $null
      Stop-LightPipeline $expired
    }
  }

  for ($i = $script:inflight.Count - 1; $i -ge 0; $i--) {
    $entry = $script:inflight[$i]
    if (-not $entry.Handle.IsCompleted) { continue }
    if ($null -ne $entry.StopHandle -and -not $entry.StopHandle.IsCompleted) { continue }
    $ok = Complete-LightPipeline $entry
    $script:inflight.RemoveAt($i)
    if ($entry -eq $script:currentAction) {
      $script:currentAction = $null
      if ($ok) { Write-Log "$($entry.Label) sent" }
    } elseif ($entry -eq $script:currentPoll) {
      $pollSucceeded = $ok
      if (-not $ok) { $script:currentPoll = $null }
    }
  }
  if ($script:actionQueue.Count -gt 0) { Start-NextAction }
  # Enqueue can precede completion. Cache the payload on its owner, but only
  # EndInvoke can release the slot and authorize applying that payload.
  if (-not $script:pollQueue.IsEmpty) { Receive-PollResults }
  if ($pollSucceeded) {
    $data = $script:currentPoll.Data
    $script:currentPoll = $null
    Apply-PollResult $data
  }
}

function Close-LightPipelines {
  $script:actionQueue.Clear()
  foreach ($entry in $script:inflight) { Stop-LightPipeline $entry }
  foreach ($entry in $script:inflight) { [void](Complete-LightPipeline $entry) }
  $script:inflight.Clear()
  $script:currentAction = $null
  $script:currentPoll = $null
  Close-LightResource $script:pollRunspace
  Close-LightResource $script:actionRunspace
  $script:pollRunspace = $null
  $script:actionRunspace = $null
}

function Start-NextAction {
  if ($null -ne $script:currentAction -or $script:actionQueue.Count -eq 0) { return }
  $request = $script:actionQueue[0]
  $script:actionQueue.RemoveAt(0)
  if ($null -eq $script:actionRunspace -or $script:actionRunspace.RunspaceStateInfo.State -ne 'Opened') {
    Close-LightResource $script:actionRunspace
    $script:actionRunspace = New-LightRunspace 'action'
  }
  if ($null -eq $script:actionRunspace) {
    Write-Log "action failed: $($request.Name) runspace unavailable"
    return
  }
  $script:currentAction = Start-LightPipeline $script:actionRunspace "action $($request.Name)" {
    param($u, $j)
    Invoke-RestMethod -Uri $u -Method Post -TimeoutSec 3 -UseBasicParsing `
      -ContentType 'application/json' -Headers @{ 'x-dsh-status-light-request' = '1' } -Body $j -ErrorAction Stop | Out-Null
  } @($apiUrl, $request.Json)
}

function Send-LightAction {
  param([string]$name, [hashtable]$extra)
  $queue = $script:actionQueue
  # Coalesce pending opens only. A second click during a slow POST still runs.
  if ($name -eq 'open' -and $queue.Name -contains 'open') { return }
  $body = @{ action = $name }
  if ($null -ne $extra) { foreach ($k in $extra.Keys) { $body[$k] = $extra[$k] } }
  $json = $body | ConvertTo-Json -Compress
  if ($queue.Count -ge 8) {
    # Protect the user's one pending open. Everything else is best effort.
    $dropIndex = 0
    if ($queue[0].Name -eq 'open') { $dropIndex = 1 }
    Write-Log "action queue full: dropped $($queue[$dropIndex].Name)"
    $queue.RemoveAt($dropIndex)
  }
  $queue.Add(@{ Name = $name; Json = $json })
  Start-NextAction
}

# Bring the DSH main window to the front. The Host publishes the open target but
# only a real window activation shows the result to the user, and a minimized or
# background window must be restored first.
#
# This runs on the same STA thread as the ~60 fps render timer, so it MUST be
# cheap and non-blocking. Two hard rules follow from that:
#   * Never enumerate windows on every double-click. EnumWindows sends a
#     synchronous WM_GETTEXT to every top-level window's thread; if one of those
#     threads is busy (a Chromium renderer mid-frame) the whole call stalls and
#     the light - plus whatever we were about to activate - appears to freeze.
#     The handle is therefore resolved ONCE and cached, then revalidated with
#     the cheap IsWindow() before every use.
#   * Never call ShowWindow(SW_SHOW) on an already-visible window: an active
#     window that receives SW_SHOW restarts its activation/render path for no
#     benefit, which is exactly what made the DSH UI stutter when it was hit
#     twice in a row.
$script:dshHwnd = [IntPtr]::Zero

function Find-DshWindow {
  $src = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public class SlFocus {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static IntPtr Found = IntPtr.Zero;
  public static int Matches = 0;
  public static void Find() {
    Found = IntPtr.Zero;
    Matches = 0;
    EnumWindows(new EnumProc(Cb), IntPtr.Zero);
  }
  public static bool Cb(IntPtr h, IntPtr l) {
    // Only VISIBLE top-level windows are candidates: the Electron app owns
    // hidden helper windows whose class is unrelated but whose title can still
    // be matched by a suffix test.
    if (!IsWindowVisible(h)) return true;
    StringBuilder sb = new StringBuilder(256);
    GetWindowTextW(h, sb, 256);
    String title = sb.ToString();
    // The main window title is "<session title> - DeepSeek Harness". A separator
    // must precede the suffix so a helper window named exactly "DeepSeek
    // Harness" cannot win the race to be cached.
    if (title.EndsWith("DeepSeek Harness", StringComparison.Ordinal) &&
        (title.Length == 16 || title[title.Length - 17] == ' ' || title[title.Length - 17] == '-')) {
      Found = h;
      Matches++;
      return false;
    }
    return true;
  }
}
'@
  try {
    if (-not ('SlFocus' -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }
    [SlFocus]::Find()
    return [SlFocus]::Found
  } catch {
    Write-Log "focus lookup failed: $($_.Exception.Message)"
    return [IntPtr]::Zero
  }
}

function Focus-DshWindow {
  try {
    # The P/Invoke type is defined inside Find-DshWindow; a cached handle would
    # otherwise reach [SlFocus] before Add-Type has ever run.
    if (-not ('SlFocus' -as [type])) {
      $h = Find-DshWindow
      if ($h -eq [IntPtr]::Zero) { Write-Log 'focus: DSH window not found'; return }
      $script:dshHwnd = $h
      Write-Log ("focus: cached DSH hwnd=0x{0:X}" -f $h.ToInt64())
    }
    $h = $script:dshHwnd
    # IsWindow is a single cheap call; a stale handle (app restarted) forces one
    # re-enumeration, and only then.
    if ($h -eq [IntPtr]::Zero -or -not [SlFocus]::IsWindow($h)) {
      $h = Find-DshWindow
      if ($h -eq [IntPtr]::Zero) { Write-Log 'focus: DSH window not found'; return }
      $script:dshHwnd = $h
      Write-Log ("focus: cached DSH hwnd=0x{0:X}" -f $h.ToInt64())
    }
    # ShowWindow only when the window is actually minimized or hidden; SW_SHOW
    # on an active window would re-enter its activation path for nothing.
    if ([SlFocus]::IsIconic($h)) {
      [SlFocus]::ShowWindow($h, 9) | Out-Null   # SW_RESTORE
    } elseif (-not [SlFocus]::IsWindowVisible($h)) {
      [SlFocus]::ShowWindow($h, 5) | Out-Null   # SW_SHOW
    }
    [SlFocus]::SetForegroundWindow($h) | Out-Null
    Write-Log 'focus: DSH window raised'
  } catch {
    Write-Log "focus failed: $($_.Exception.Message)"
  }
}

# ---- state polling, off the UI thread --------------------------------------
# The tick runs every 16 ms and also samples the mouse buttons. A synchronous
# HTTP GET here (up to TimeoutSec 2) blocked the tick long enough to swallow a
# whole press-release cycle, which is why double-clicks were intermittently
# ignored. Poll on its own runspace and deliver results through a concurrent
# queue that the tick drains; the UI thread never performs I/O.
$script:pollQueue = New-Object System.Collections.Concurrent.ConcurrentQueue[object]

function Submit-Poll {
  if ($null -ne $script:currentPoll) { return }
  # A timed-out worker owns its old runspace until Sweep-Pipelines retires it.
  if ($null -eq $script:pollRunspace -or $script:pollRunspace.RunspaceStateInfo.State -ne 'Opened') {
    Close-LightResource $script:pollRunspace
    $script:pollRunspace = New-LightRunspace 'poll'
  }
  if ($null -eq $script:pollRunspace) { return }
  $script:pollSequence++
  $script:currentPoll = Start-LightPipeline $script:pollRunspace "poll #$script:pollSequence" {
    param($u, $q, $sequence)
    $data = Invoke-RestMethod -Uri $u -TimeoutSec 2 -UseBasicParsing -ErrorAction Stop
    $q.Enqueue(@{ Sequence = $sequence; Data = $data })
  } @($apiUrl, $script:pollQueue, $script:pollSequence)
  if ($null -ne $script:currentPoll) {
    $script:currentPoll.Sequence = $script:pollSequence
    $script:currentPoll.Deadline = $script:sw.ElapsedMilliseconds + 5000
  }
}

function Apply-PollResult {
  param($data)
  if ($null -eq $data) { return }
  $script:state = [string]$data.state
  if ($null -ne $data.settings) {
    $s = $data.settings
    if ($null -ne $s.enabled)  { $script:settings.enabled = [bool]$s.enabled }
    if ($null -ne $s.position) { $script:settings.position = [string]$s.position }
    if ($null -ne $s.size)     { $script:settings.size = [string]$s.size }
    if ($s.layout -cin @('vertical', 'horizontal')) { $script:settings.layout = [string]$s.layout }
    if ($null -ne $s.chaseMs)  { $script:settings.chaseMs = [int]$s.chaseMs }
    if ($null -ne $s.blinkMs)  { $script:settings.blinkMs = [int]$s.blinkMs }
    if ($null -ne $s.breathMs) { $script:settings.breathMs = [int]$s.breathMs }
    if ($null -ne $s.glow)     { $script:settings.glow = [string]$s.glow }
    if ($null -ne $s.opacity)  { $script:settings.opacity = [double]$s.opacity }
    if ($null -ne $s.brightness) { $script:settings.brightness = [string]$s.brightness }
  }
}

function Receive-PollResults {
  $item = $null
  while ($script:pollQueue.TryDequeue([ref]$item)) {
    if ($null -eq $script:currentPoll -or $item.Sequence -ne $script:currentPoll.Sequence) {
      Write-Log "discarded stale poll #$($item.Sequence)"
      continue
    }
    $script:currentPoll.Data = $item.Data
  }
}

function Get-Lit {
  param([string]$state, [long]$elapsed)
  $chase = [Math]::Max(120, [int]$script:settings.chaseMs)
  $blink = [Math]::Max(120, [int]$script:settings.blinkMs)
  # Normalized brightness in red / yellow / green order.
  switch ($state) {
    'idle' {
      # Breathe around the reference frame, starting at 0.62.
      $period = [Math]::Max(800.0, [double]$script:settings.breathMs)
      $phase = ($elapsed % $period) / $period
      $level = 0.62 + 0.38 * [Math]::Sin(2.0 * [Math]::PI * $phase)
      return @($level, $level, $level)
    }
    'running' {
      $beatPos = 3 * ($elapsed % $chase)
      $activeIndex = [int][Math]::Floor($beatPos / $chase)
      $beatPhase = ($beatPos % $chase) / $chase
      $chaseLit = @(0.0, 0.0, 0.0)
      $chaseLit[$activeIndex] = 1.0
      # Snap on, then ease the previous lamp's faint afterglow out over 18% of the beat.
      if ($beatPhase -lt 0.18) {
        $tail = 1.0 - $beatPhase / 0.18
        $chaseLit[($activeIndex + 2) % 3] = 0.16 * $tail * $tail * $tail
      }
      return $chaseLit
    }
    'done'    { $g = 0.0; if (([int]($elapsed / $blink) % 2) -eq 0) { $g = 1.0 }; return @(0.0, 0.0, $g) }
    'waiting' { $y = 0.0; if (([int]($elapsed / $blink) % 2) -eq 0) { $y = 1.0 }; return @(0.0, $y, 0.0) }
    'error'   { $r = 0.0; if (([int]($elapsed / $blink) % 2) -eq 0) { $r = 1.0 }; return @($r, 0.0, 0.0) }
    default   { return @(0.62, 0.62, 0.62) }
  }
}

$timer = New-Object System.Windows.Forms.Timer
# Sample at ~60 Hz. Unchanged brightness levels skip the render below.
$timer.Interval = 16
$timer.Add_Tick({
  try {
    $now = $script:sw.ElapsedMilliseconds
    # Reap every tick, including failures and asynchronously stopped polls.
    Sweep-Pipelines
    if ($now - $script:lastPoll -ge 600) {
      $script:lastPoll = $now
      Submit-Poll
    }
    $dpi = [SlWin32]::WindowDpi($form.Handle)
    if ($dpi -le 0) { $dpi = $script:dims.dpi }
    $sig = "$dpi|$($script:settings.layout)|$($script:settings.enabled)|$($script:settings.size)|$($script:settings.opacity)|$($script:settings.brightness)|$($script:settings.glow)|$($script:settings.position)"
    if ($sig -ne $script:lastSig) {
      $geometry = $script:dims.size -ne $script:settings.size -or
                  $script:dims.layout -ne $script:settings.layout -or $script:dims.dpi -ne $dpi
      $reposition = $script:lastPosition -ne $script:settings.position
      if ($reposition) { $script:userMoved = $false }
      if ($geometry) {
        # Render-Pixels and Push-Layered replace their bitmaps on either dimension change.
        $oldGeo = $script:geo
        $script:dims = Get-Dims $script:settings.size $script:settings.layout $dpi
        $script:geo = Get-Geo $script:dims
        $form.ClientSize = New-Object System.Drawing.Size($script:geo.w, $script:geo.h)
        if ($script:dragging) {
          $script:dragDx = [int]($script:dragDx * $script:geo.w / $oldGeo.w)
          $script:dragDy = [int]($script:dragDy * $script:geo.h / $oldGeo.h)
        } elseif ($script:userMoved) {
          # Keep a manually placed light centred and within its monitor after rotation.
          $center = [System.Drawing.Point]::new($script:winX + $oldGeo.w / 2, $script:winY + $oldGeo.h / 2)
          $area = [System.Windows.Forms.Screen]::FromPoint($center).WorkingArea
          $script:winX = [Math]::Max($area.Left, [Math]::Min($area.Right - $script:geo.w, [int]($center.X - $script:geo.w / 2)))
          $script:winY = [Math]::Max($area.Top, [Math]::Min($area.Bottom - $script:geo.h, [int]($center.Y - $script:geo.h / 2)))
        }
      }
      if (($geometry -or $reposition) -and -not $script:userMoved) {
        $l = Get-DesiredLocation $script:settings.position $script:geo.w $script:geo.h $dpi
        $script:winX = $l.x
        $script:winY = $l.y
      }
      if ($script:settings.enabled -and (-not $script:windowHidden)) {
        if (-not $form.Visible) { $form.Show() }
        if ($geometry -and $script:pinned) {
          [SlWin32]::SetWindowPos($form.Handle, [SlWin32]::HWND_TOPMOST, 0, 0, 0, 0,
            [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_FRAMECHANGED -bor [SlWin32]::SWP_NOACTIVATE) | Out-Null
        }
      } elseif ($form.Visible) {
        # Never force SWP_SHOWWINDOW here: 关闭悬浮窗 keeps the form hidden until
        # the process restarts, and a blind show would resurrect it on the next
        # settings change.
        $form.Hide()
      }
      $script:forceRedraw = $true
      $script:lastPosition = $script:settings.position
      $script:lastSig = $sig
      Write-Log "settings applied enabled=$($script:settings.enabled) size=$($script:settings.size) layout=$($script:settings.layout) dpi=$dpi opacity=$($script:settings.opacity)"
    }

    # Interaction is gated on visibility too: after 关闭悬浮窗 the form is
    # hidden but still occupies its coordinates, so without this check a click
    # on the (now empty) spot would pop the menu, fire a double-click open, or
    # drag the invisible window to a random place.
    if ($script:settings.enabled -and (-not $script:windowHidden)) {
      $down = Test-LeftButton
      $cur = Get-Cursor
      $lx = $cur.X - $script:winX
      $ly = $cur.Y - $script:winY
      $inside = Test-InCapsule $script:geo $lx $ly
      # A drag may only START on the light itself: the left button must go
      # from up to down WHILE the cursor is over the housing. If the button is
      # already held from another window (dragging their scrollbar, selecting
      # text, ...), merely sweeping the cursor across the light must not grab
      # it. Checking only "down && inside" on every frame caused exactly that.
      $pressStarted = $down -and (-not $script:prevDown)
      if ($pressStarted -and $inside) {
        $script:dragging = $true
        $script:dragDx = $lx
        $script:dragDy = $ly
        # A press starts as "in place"; it becomes a drag the moment the window
        # actually moves under it, which disqualifies it from being a click.
        $script:pressMoved = $false
      }
      if ($down -and $script:dragging) {
        $nx = $cur.X - $script:dragDx
        $ny = $cur.Y - $script:dragDy
        if ($nx -ne $script:winX -or $ny -ne $script:winY) {
          $script:winX = $nx
          $script:winY = $ny
          $script:userMoved = $true
          $script:pressMoved = $true
          $script:forceRedraw = $true
        }
      }
      # ---- double-click => open the DSH window ----
      # Counted on the RELEASE edge, and only when the press never moved the
      # window, so dragging the light around can't open anything. Two qualifying
      # presses within the Windows double-click interval open; a third press
      # starts a fresh pair because the timestamp resets.
      if ($down -and (-not $script:prevDown)) {
        if ($inside -and (-not $script:menu -or -not $script:menu.Visible)) {
          $sinceLast = $now - $script:lastPressTick
          if ($sinceLast -le 500) {
            # Second press of a double-click: act now, at the press edge, so the
            # response feels immediate rather than waiting for the release.
            $script:lastPressTick = -100000
            # Ignore a double-click that lands right after the previous open
            # not long ago: the app is already being raised / the page is already
            # navigating, so a second activation pass buys nothing and only makes
            # the two actions collide. 1.2 s is long enough to absorb an impatient
            # repeat click and short enough to never block a real second request.
            if (($now - $script:lastOpenTick) -ge 1200) {
              $script:lastOpenTick = $now
              # Raise the app FIRST (no network) so the window is in front even
              # when the Host or the page is slow to answer; the page then
              # navigates to the session the Host resolved.
              Focus-DshWindow
              Send-LightAction 'open'
            } else {
              Write-Log 'open ignored: cooldown'
            }
          } else {
            $script:lastPressTick = $now
          }
        }
      }
      if ($script:pressMoved) { $script:lastPressTick = -100000 }
      if (-not $down) { $script:dragging = $false }
      $script:prevDown = $down

      # ---- right-click context menu ----
      # Same press-edge rule as the drag: the menu opens only when the right
      # button goes up->down while the cursor is over the housing. Holding the
      # button down (or sweeping across the light with it already held) does
      # nothing. A left-drag in progress takes precedence.
      $rdown = Test-RightButton
      $menuOpen = ($null -ne $script:menu) -and $script:menu.Visible
      if ($rdown -and (-not $script:prevRight) -and $inside -and (-not $script:dragging) -and (-not $menuOpen)) {
        Show-LightMenu
      }
      $script:prevRight = $rdown
    } else {
      $script:dragging = $false
      $script:prevDown = $false
      $script:prevRight = $false
    }

    # ---- topmost z-order guard (on-demand, not blind re-raising) ----
    # WS_EX_TOPMOST is only an *entitlement* to live in the topmost band; the
    # band's internal order is set by whoever was most recently activated or
    # re-z-ordered. Another topmost window (auto-hide tray, overlay toys,
    # fullscreen app) can therefore end up above us, and a normal window can
    # cover us while it is maximized/fullscreen. So we periodically *scan* the
    # z-order above the light; only when a visible window actually overlaps us
    # (or 30s of pure safety-net time has passed) do we raise ourselves back
    # with SetWindowPos. SWP_NOACTIVATE keeps input focus where it is.
    if ($script:settings.enabled -and $script:pinned -and (-not $script:windowHidden)) {
      $scanAge = $now - $script:lastTopScan
      if ($scanAge -ge 1000) {
        $script:lastTopScan = $now
        $buried = $false
        $scan = [SlWin32]::GetWindow($form.Handle, [SlWin32]::GW_HWNDPREV)
        while ($scan -ne [IntPtr]::Zero) {
          if ([SlWin32]::IsWindowVisible($scan)) {
            $r = New-Object SlWin32+RECT
            if ([SlWin32]::GetWindowRect($scan, [ref]$r)) {
              $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
              $overlaps = $w -gt 0 -and $h -gt 0 -and
                ($r.Left -lt ($script:winX + $script:geo.w)) -and
                ($r.Right -gt $script:winX) -and
                ($r.Top -lt ($script:winY + $script:geo.h)) -and
                ($r.Bottom -gt $script:winY)
              if ($overlaps) {
                # Click-through windows (WS_EX_TRANSPARENT overlays) never
                # actually hide us from sight; skip them so the guard stays calm
                # while e.g. a screen recorder floats over the corner.
                $x = [SlWin32]::GetWindowLong($scan, [SlWin32]::GWL_EXSTYLE)
                if (($x -band [SlWin32]::WS_EX_TRANSPARENT) -eq 0) {
                  $buried = $true
                  break
                }
              }
            }
          }
          $scan = [SlWin32]::GetWindow($scan, [SlWin32]::GW_HWNDPREV)
        }
        if ($buried -or (($now - $script:lastTopRestore) -ge 30000)) {
          $script:lastTopRestore = $now
          [SlWin32]::SetWindowPos($form.Handle, [SlWin32]::HWND_TOPMOST, 0, 0, 0, 0,
            [SlWin32]::SWP_NOMOVE -bor [SlWin32]::SWP_NOSIZE -bor [SlWin32]::SWP_NOACTIVATE) | Out-Null
        }
      }
    }

    $next = Get-Lit $script:state $now
    # Compare against the last drawn levels, so sub-threshold changes accumulate.
    $changed = [Math]::Abs($next[0] - $script:lit[0]) -ge 0.002 -or
               [Math]::Abs($next[1] - $script:lit[1]) -ge 0.002 -or
               [Math]::Abs($next[2] - $script:lit[2]) -ge 0.002

    if ($script:settings.enabled -and (-not $script:windowHidden) -and ($changed -or $script:forceRedraw)) {
      $script:lit = $next
      $script:forceRedraw = $false
      $rt = [System.Diagnostics.Stopwatch]::StartNew()
      Push-Layered (Render-Pixels) $script:winX $script:winY
      $rt.Stop()
      $script:perfN = $script:perfN + 1
      $script:perfMs = $script:perfMs + $rt.Elapsed.TotalMilliseconds
      if ($script:perfN -ge 60) {
        Write-Log ("render avg {0:N2}ms over {1} frames  last $($script:perfPhase)" -f ($script:perfMs / $script:perfN), $script:perfN)
        $script:perfN = 0
        $script:perfMs = 0.0
      }
    }
  } catch {
    Write-Log "tick error: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)"
  }
})
try {
  $script:pollRunspace = New-LightRunspace 'poll'
  $script:actionRunspace = New-LightRunspace 'action'
  $timer.Start()
  Write-Log 'timer started'

  [System.Windows.Forms.Application]::Run($form) | Out-Null
  Write-Log 'message loop exited'
} finally {
  try { $timer.Stop() } finally { Close-LightPipelines }
}
$timer.Dispose()
if ($null -ne $script:scratch) { $script:scratch.Dispose() }
if ($null -ne $script:surface) { $script:surface.Dispose() }
if ($null -ne $script:menu) {
  # The ContextMenuStrip owns a Win32 popup window; dispose it before the form.
  try { $script:menu.Dispose() } catch { }
  $script:menu = $null
}
$form.Dispose()
try { $mutex.ReleaseMutex(); $mutex.Dispose() } catch { }
exit 0
