$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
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
  [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dd, ref POINT pd, ref SIZE sz, IntPtr sd, ref POINT ps, uint key, ref BLEND bl, uint flags);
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
        if (a == 0) { o += 4; continue; }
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
    return UpdateLayeredWindow(hwnd, IntPtr.Zero, ref pd, ref sz, memDc, ref ps, 0, ref bl, 2);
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
$mutex = New-Object System.Threading.Mutex($true, 'Local\dsh-status-light-window', [ref]$createdNew)
if (-not $createdNew) {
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
  chaseMs = 400
  blinkMs = 500
  breathMs = 3000
  glow = 'high'
  # Matches the Host's DEFAULT_SETTINGS.opacity, so the first frame before the
  # first poll looks identical to the steady state instead of snapping brighter.
  opacity = 1.0
  brightness = 'medium'
}
$script:lit = @(3, 3, 3)          # intensity 0..3; start idle so the first frame is visible
$script:lastPoll = -10000
$script:sw = [System.Diagnostics.Stopwatch]::StartNew()
$script:pollBusy = $false
$script:scratch = $null
$script:hiScratch = $null
$script:baseHi = $null
$script:baseKey = ''
# 1x buffer the halo rings are composited into before being upscaled into the
# 3x canvas; see Render-Pixels.
$script:glowBmp = $null
$script:glowKey = ''
# Reused ARGB transfer buffer for the LockBits copy (see Render-Pixels).
$script:frameBuf = $null
$script:surface = $null
$script:geo = $null
$script:dims = $null
# Size preset the cached dims/geo were built for; a change forces one geometry
# rebuild instead of rebuilding on every frame.
$script:lastSize = ''
$script:resizePending = $false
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
# Render-cost sampling, used to pick a tick rate the machine can actually keep
# up with. A 3x supersampled frame is not free; if the tick interval is shorter
# than one frame's cost the animation stutters worse than at a slower, steady
# rate.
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

# Brightness presets. low is the earlier, softer palette; high is the current
# vivid one; medium sits between them. Index order is red,yellow,green so it
# lines up with $COLORS below (0 green top, 1 yellow, 2 red).
# Glow: `glowSteps` concentric rings, each `glowRing` px wider. Alpha falls off
# with a squared curve so the halo hugs the lamp and fades quickly instead of
# smearing across the housing.
$BRIGHTNESS = @{
  low = @{
    colors = @(
      [System.Drawing.Color]::FromArgb(58, 157, 93),
      [System.Drawing.Color]::FromArgb(224, 160, 70),
      [System.Drawing.Color]::FromArgb(224, 85, 85)
    )
    glowPeak = 54
    glowSteps = 8
    glowRing = 1.6
  }
  medium = @{
    colors = @(
      [System.Drawing.Color]::FromArgb(61, 189, 112),
      [System.Drawing.Color]::FromArgb(240, 179, 72),
      [System.Drawing.Color]::FromArgb(240, 97, 93)
    )
    glowPeak = 68
    glowSteps = 8
    glowRing = 1.8
  }
  high = @{
    colors = @(
      [System.Drawing.Color]::FromArgb(64, 221, 130),
      [System.Drawing.Color]::FromArgb(255, 197, 74),
      [System.Drawing.Color]::FromArgb(255, 108, 100)
    )
    glowPeak = 84
    glowSteps = 8
    glowRing = 2.0
  }
}

# Lamps use the selected brightness palette's colours directly (see Render-Pixels);
# only the housing tint and border are global.
$BG = [System.Drawing.Color]::FromArgb(43, 47, 54)
$BORDER = [System.Drawing.Color]::FromArgb(74, 80, 90)

function Get-Dims {
  param([string]$size)
  # Lamps fill the housing: large diameter, tight padding and gaps so the
  # three circles dominate the body instead of sitting in a wide bezel.
  switch ($size) {
    'small' { return @{ d = 30; gap = 6; padH = 8; padV = 9; radius = 14; rim = 1 } }
    'large' { return @{ d = 56; gap = 10; padH = 12; padV = 13; radius = 22; rim = 2 } }
    default { return @{ d = 42; gap = 8; padH = 10; padV = 11; radius = 18; rim = 1 } }
  }
}

function Get-Geo {
  param([hashtable]$dims)
  $margin = 14
  $hw = $dims.d + 2 * $dims.padH
  $hh = 3 * $dims.d + 2 * $dims.gap + 2 * $dims.padV
  return @{ w = $hw + 2 * $margin; h = $hh + 2 * $margin; housingW = $hw; housingH = $hh; margin = $margin }
}

function Get-DesiredLocation {
  param([string]$position, [int]$w, [int]$h)
  $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $edge = 16
  switch ($position) {
    'top-left'    { return @{ x = $area.Left + $edge; y = $area.Top + $edge } }
    'top-right'   { return @{ x = $area.Right - $w - $edge; y = $area.Top + $edge } }
    'bottom-left' { return @{ x = $area.Left + $edge; y = $area.Bottom - $h - $edge } }
    default       { return @{ x = $area.Right - $w - $edge; y = $area.Bottom - $h - $edge } }
  }
}

function New-RoundedPath {
  param([int]$x, [int]$y, [int]$w, [int]$h, [int]$r)
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = 2 * $r
  $p.AddArc($x, $y, $d, $d, 180, 90)
  $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}

function Render-Pixels {
  $script:perfSw = [System.Diagnostics.Stopwatch]::StartNew()
  $dims = $script:dims
  $geo = $script:geo
  $w = $geo.w
  $h = $geo.h

  # Supersample the whole frame at 3x and downscale with a high-quality
  # bicubic filter. Drawing the housing directly at 1x left its rounded
  # corners visibly stair-stepped and "fuzzy"; a rectangle SetClip used to
  # square off those corners entirely. Supersampling gives every edge
  # (housing, lamps, glow) real subpixel anti-aliasing with no hard cut.
  # The user's global opacity is NOT applied here: it is handed to
  # UpdateLayeredWindow as SourceConstantAlpha, so it takes effect exactly once.
  [int]$SS = 3
  [int]$hiW = $w * $SS
  [int]$hiH = $h * $SS
  if ($null -eq $script:hiScratch -or $script:hiScratch.Width -ne $hiW -or $script:hiScratch.Height -ne $hiH) {
    if ($null -ne $script:hiScratch) { $script:hiScratch.Dispose() }
    $script:hiScratch = New-Object System.Drawing.Bitmap($hiW, $hiH, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  }
  $hiBmp = $script:hiScratch
  $glowKey = "$w|$h"
  if ($null -eq $script:glowBmp -or $script:glowKey -ne $glowKey) {
    if ($null -ne $script:glowBmp) { $script:glowBmp.Dispose() }
    $script:glowBmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $script:glowKey = $glowKey
  }
  $m = $geo.margin
  $hw = $geo.housingW
  $hh = $geo.housingH

  # The housing never changes between frames -- only the lamps do. Rebuilding
  # its two anti-aliased rounded paths (plus the 3x fill) on every frame was the
  # single largest cost in the render, and it capped the animation rate. Cache
  # the finished housing at 3x and blit it as the frame's background instead.
  $baseKey = "$w|$h|$($dims.radius)|$($dims.rim)|$m|$hw|$hh"
  if ($null -eq $script:baseHi -or $script:baseKey -ne $baseKey) {
    if ($null -ne $script:baseHi) { $script:baseHi.Dispose() }
    $script:baseHi = New-Object System.Drawing.Bitmap($hiW, $hiH, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    # Named $housingG on purpose: PowerShell variable names are case-insensitive,
    # so the old `$bg` here silently replaced the global $BG housing colour for
    # the rest of this function. Every later `$BG.R/.G/.B` then read from a
    # Graphics object - $null - which made the housing interior and all lamp
    # tint/halo blending compute from BLACK instead of the real housing colour.
    $housingG = [System.Drawing.Graphics]::FromImage($script:baseHi)
    $housingG.Clear([System.Drawing.Color]::Transparent)
    $housingG.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $housingG.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $housingG.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $housingG.ScaleTransform($SS, $SS)

    # No rectangular clip: the rounded path itself defines the silhouette, so
    # the four corners stay genuinely round and the AA edge is not sliced off.
    $path = New-RoundedPath $m $m $hw $hh $dims.radius
    $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, [int]$BORDER.R, [int]$BORDER.G, [int]$BORDER.B))
    $housingG.FillPath($brush, $path)
    $brush.Dispose()
    $inner = New-RoundedPath ($m + $dims.rim) ($m + $dims.rim) ($hw - 2 * $dims.rim) ($hh - 2 * $dims.rim) ([Math]::Max(2, $dims.radius - $dims.rim))
    $brush2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, [int]$BG.R, [int]$BG.G, [int]$BG.B))
    $housingG.FillPath($brush2, $inner)
    $brush2.Dispose()
    $inner.Dispose()
    $path.Dispose()
    $housingG.Dispose()
    $script:baseKey = $baseKey
  }

  $g = [System.Drawing.Graphics]::FromImage($hiBmp)
  # SourceCopy replaces every pixel including alpha, so the cached housing can
  # be blitted straight over the previous frame with no Clear() first.
  $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
  $g.DrawImage($script:baseHi, 0, 0, $hiW, $hiH)
  $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  # All drawing below uses logical (1x) coordinates; the transform scales it.
  $g.ScaleTransform($SS, $SS)

  # GDI+ locals, pre-nulled so the finally below disposes exactly what was
  # created even when an exception cuts the draw short (a persistent render
  # error would otherwise leak one Graphics + brushes per frame). The inline
  # Dispose calls stay; a double dispose is a safe no-op for GDI+ objects.
  $gg = $null
  $glow = $null
  $coreBrush = $null
  $og = $null
  try {

  # Pick the palette + halo parameters for the selected brightness.
  $level = [string]$script:settings.brightness
  if (-not $BRIGHTNESS.ContainsKey($level)) { $level = 'medium' }
  $palette = $BRIGHTNESS[$level]
  $lampColors = $palette.colors
  $glowPeak = [int]$palette.glowPeak
  $glowSteps = [int]$palette.glowSteps
  $glowRing = [double]$palette.glowRing
  # Halo strength is one 3-step control: off / low / high. The palette's
  # glowPeak is only a baseline; 'low' is the old weak step and 'high' matches
  # the old medium step (the old strong step was reported as too bright).
  # Scaling both alpha and reach matters: alpha alone compresses badly once the
  # rings composite over each other and the steps become indistinguishable.
  switch ([string]$script:settings.glow) {
    'off'    { $glowPeak = 0 }
    'low'    { $glowPeak = [int][Math]::Round($glowPeak * 0.30); $glowRing = $glowRing * 0.70 }
    default  { $glowPeak = [int][Math]::Round($glowPeak * 0.65); $glowRing = $glowRing * 1.00 }   # high
  }
  if ($glowPeak -gt 255) { $glowPeak = 255 }
  if ($glowPeak -lt 0) { $glowPeak = 0 }

  $d = $dims.d
  $cx = $m + $dims.padH + [int]($d / 2)

  # Pass 1: halos. All three lamps' rings go into one 1x buffer, which is then
  # upscaled once into the 3x canvas. Eight large translucent ellipses per lamp
  # were the dominant frame cost, and a halo is a soft low-frequency gradient:
  # a bicubic upscale reproduces it while filling 9x fewer pixels. Rings must be
  # composited together before the upscale so overlapping lamps still blend.
  $halos = $false
  if ($glowPeak -gt 0 -and $glowSteps -gt 0) {
    for ($i = 0; $i -lt 3; $i++) { if ($script:lit[$i] -gt 0) { $halos = $true; break } }
  }
  if ($halos) {
    $gg = [System.Drawing.Graphics]::FromImage($script:glowBmp)
    $gg.Clear([System.Drawing.Color]::Transparent)
    $gg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    for ($i = 0; $i -lt 3; $i++) {
      # [double] casts ints and doubles alike, so one cast replaces the former
      # -is [int] / -is [double] ladder.
      $level = [double]$script:lit[$i]
      if ($level -gt 3.0) { $level = 3.0 }
      if ($level -le 0.0) { continue }
      $strength = $level / 3.0
      $c = $lampColors[$i]
      $lr = [int]($BG.R + ($c.R - $BG.R) * $strength)
      $lg = [int]($BG.G + ($c.G - $BG.G) * $strength)
      $lb = [int]($BG.B + ($c.B - $BG.B) * $strength)
      $cy = $m + $dims.padV + $i * ($d + $dims.gap) + [int]($d / 2)
      # Tight halo: many thin rings, alpha falling off so the brightest part
      # stays right against the lamp and the edge fades out quickly. Drawing
      # large->small keeps earlier (dimmer) rings underneath.
      # Rings use the lamp's own blended colour ($lr/$lg/$lb), not the saturated
      # source colour: otherwise the core fades toward the housing while the halo
      # stays vivid, and at low levels the outer edge reads brighter than the
      # centre.
      # One brush per lamp, recoloured per ring: the previous code allocated up to
      # 24 SolidBrush objects per frame for the same pixels.
      $glow = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(1, $lr, $lg, $lb))
      for ($k = $glowSteps; $k -ge 1; $k--) {
        $falloff = $k / [double]$glowSteps          # 1 at the outermost ring
        $extra = [int][Math]::Round($falloff * $glowRing * $glowSteps)
        $ga = [int]($glowPeak * $strength * (1.0 - $falloff))
        if ($ga -gt 255) { $ga = 255 }
        if ($ga -gt 0) {
          $glow.Color = [System.Drawing.Color]::FromArgb($ga, $lr, $lg, $lb)
          $gg.FillEllipse($glow, $cx - $d / 2 - $extra, $cy - $d / 2 - $extra, $d + 2 * $extra, $d + 2 * $extra)
        }
      }
      $glow.Dispose()
    }
    $gg.Dispose()
    # The halo buffer is already 1x device pixels, so it must bypass the 3x
    # logical transform: drawing it inside that transform would scale it up a
    # second time and blow the halo far past the housing.
    $saved = $g.Transform
    $g.ResetTransform()
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.DrawImage($script:glowBmp, 0, 0, $hiW, $hiH)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::Default
    $g.Transform = $saved
    $saved.Dispose()
  }

  # Pass 2: the lamp cores, drawn opaque on top of their halos.
  # One brush for all three cores, recoloured in place.
  $coreBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Black)
  for ($i = 0; $i -lt 3; $i++) {
    $cy = $m + $dims.padV + $i * ($d + $dims.gap) + [int]($d / 2)
    $c = $lampColors[$i]
    # Level 0 = off, 1..3 = dim..full. A non-zero level blends the lamp color
    # toward the housing so the breathing ramp is a real gradient rather than a
    # hard on/off switch.
    $level = [double]$script:lit[$i]
    if ($level -gt 3.0) { $level = 3.0 }
    if ($level -lt 0.0) { $level = 0.0 }
    if ($level -gt 0) {
      $strength = $level / 3.0
      $lr = [int]($BG.R + ($c.R - $BG.R) * $strength)
      $lg = [int]($BG.G + ($c.G - $BG.G) * $strength)
      $lb = [int]($BG.B + ($c.B - $BG.B) * $strength)
      $lamp = [System.Drawing.Color]::FromArgb(255, $lr, $lg, $lb)
    } else {
      # Unlit lamps sit at the shared 0.18 tint. The idle breath's trough uses
      # exactly this value (see the idle branch of Get-Lit), so "fully dimmed"
      # and "not lit in another state" are the same appearance. The tint keeps an
      # off lamp reading as a dark coloured bulb rather than a hole in the
      # housing.
      $dr = [int]($BG.R + ($c.R - $BG.R) * 0.18)
      $dg = [int]($BG.G + ($c.G - $BG.G) * 0.18)
      $db = [int]($BG.B + ($c.B - $BG.B) * 0.18)
      $lamp = [System.Drawing.Color]::FromArgb(255, $dr, $dg, $db)
    }
    $coreBrush.Color = $lamp
    $g.FillEllipse($coreBrush, $cx - $d / 2, $cy - $d / 2, $d, $d)
  }
  $coreBrush.Dispose()
  $g.Dispose()
  $tDraw = $script:perfSw.Elapsed.TotalMilliseconds

  # Downsample the 3x canvas into a 1x 32bpp Argb bitmap. HighQualityBicubic
  # keeps the subpixel alpha ramp; CompositingQuality HighQuality prevents a
  # dark fringe where partially transparent pixels meet the clear margin.
  if ($null -eq $script:scratch -or $script:scratch.Width -ne $w -or $script:scratch.Height -ne $h) {
    if ($null -ne $script:scratch) { $script:scratch.Dispose() }
    $script:scratch = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  }
  $bmp = $script:scratch
  $og = [System.Drawing.Graphics]::FromImage($bmp)
  $og.Clear([System.Drawing.Color]::Transparent)
  $og.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $og.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $og.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $og.DrawImage($hiBmp, 0, 0, $w, $h)
  $og.Dispose()
  $tDown = $script:perfSw.Elapsed.TotalMilliseconds

  $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
  $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  try {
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
    $bmp.UnlockBits($data)
  }
  } finally {
    if ($null -ne $glow) { try { $glow.Dispose() } catch { } }
    if ($null -ne $coreBrush) { try { $coreBrush.Dispose() } catch { } }
    if ($null -ne $gg) { try { $gg.Dispose() } catch { } }
    if ($null -ne $og) { try { $og.Dispose() } catch { } }
    if ($null -ne $g) { try { $g.Dispose() } catch { } }
  }

  # Hand the raw straight-alpha rows to LayerSurface, which premultiplies in
  # native code. Fully transparent margins stay alpha 0, so no white frame.
  $script:perfPhase = "draw=$([int]$tDraw) down=$([int]($tDown - $tDraw)) copy=$([int]($script:perfSw.Elapsed.TotalMilliseconds - $tDown))"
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
    $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    Write-Log "UpdateLayeredWindow failed err=$err"
  } elseif ($script:renderCount -le 5) {
    Write-Log "present #$($script:renderCount) opacity=$($script:settings.opacity) constAlpha=$opacity"
  }
}

# ---- create the window WITHOUT showing it, then mark it layered ----
# A layered window must carry WS_EX_LAYERED before it is first shown; setting
# that style on an already-visible window leaves UpdateLayeredWindow with no
# composited content, which renders as an invisible window.
$dims = Get-Dims $script:settings.size
$geo = Get-Geo $dims
$loc = Get-DesiredLocation $script:settings.position $geo.w $geo.h
$script:dims = $dims
$script:geo = $geo
$script:lastSize = $script:settings.size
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
  $menu = New-Object System.Windows.Forms.ContextMenuStrip
  $menu.ShowImageMargin = $false
  $menu.ShowCheckMargin = $false
  $menu.RenderMode = [System.Windows.Forms.ToolStripRenderMode]::System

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
# TWO runspaces, one for polls and one for actions: a runspace runs at most one
# pipeline at a time, and a double-click fires exactly when a poll is most
# likely still in flight, so sharing one would make the colliding BeginInvoke
# throw and silently drop the user's open action.
try {
  $script:pollRunspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
  $script:pollRunspace.Open()
} catch {
  $script:pollRunspace = $null
  Write-Log "poll runspace unavailable: $($_.Exception.Message)"
}
try {
  $script:actionRunspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
  $script:actionRunspace.Open()
} catch {
  $script:actionRunspace = $null
  Write-Log "action runspace unavailable: $($_.Exception.Message)"
}

# Pipelines created for fire-and-forget work. BeginInvoke returns immediately
# and a PowerShell pipeline object does NOT dispose itself when its script ends
# (an earlier comment here claimed it did): without a sweep, one pipeline object
# per poll (every 600 ms) accumulates as pure garbage-collector pressure. Each
# finished pipeline is disposed by Sweep-Pipelines on the next tick.
# Only the UI thread touches this list, so a plain List is safe.
$script:inflight = New-Object System.Collections.Generic.List[object]

function Sweep-Pipelines {
  if ($script:inflight.Count -eq 0) { return }
  for ($i = $script:inflight.Count - 1; $i -ge 0; $i--) {
    $done = $false
    try {
      $state = $script:inflight[$i].InvocationStateInfo.State
      $done = ($state -eq 'Completed') -or ($state -eq 'Failed') -or ($state -eq 'Stopped')
    } catch { $done = $true }
    if ($done) {
      try { $script:inflight[$i].Dispose() } catch { }
      $script:inflight.RemoveAt($i)
    }
  }
}

function Send-LightAction {
  param([string]$name, [hashtable]$extra)
  $body = @{ action = $name }
  if ($null -ne $extra) { foreach ($k in $extra.Keys) { $body[$k] = $extra[$k] } }
  $json = $body | ConvertTo-Json -Compress
  $uri = $apiUrl
  $logTarget = $logPath
  $label = $name
  # A fresh pipeline per request: the shared runspace serialises them, so a slow
  # Host cannot pile them up on the UI thread. Never reference outer-scope
  # objects from inside it; the pipeline is disposed by Sweep-Pipelines.
  $ps = [System.Management.Automation.Powershell]::Create()
  $ps.Runspace = $script:actionRunspace
  if ($null -eq $ps.Runspace) { try { $ps.Dispose() } catch { } ; return }
  [void]$ps.AddScript({
    param($u, $j, $lp, $label)
    try {
      Invoke-RestMethod -Uri $u -Method Post -TimeoutSec 3 -UseBasicParsing `
        -ContentType 'application/json' -Headers @{ 'x-dsh-status-light-request' = '1' } -Body $j | Out-Null
      Add-Content -LiteralPath $lp -Value ("{0:yyyy-MM-dd HH:mm:ss.fff} action sent: {1}" -f (Get-Date), $label)
    } catch {
      Add-Content -LiteralPath $lp -Value ("{0:yyyy-MM-dd HH:mm:ss.fff} action failed: {1} {2}" -f (Get-Date), $label, $_.Exception.Message)
    }
  }).AddArgument($uri).AddArgument($json).AddArgument($logTarget).AddArgument($label)
  try { [void]$ps.BeginInvoke() ; $script:inflight.Add($ps) } catch { try { $ps.Dispose() } catch { } }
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
$script:pollBusy = $false
$script:pollDeadline = 0

function Submit-Poll {
  if ($script:pollBusy) { return }
  if ($null -eq $script:pollRunspace) { return }
  $script:pollBusy = $true
  $uri = $apiUrl
  $queue = $script:pollQueue
  $ps = [System.Management.Automation.Powershell]::Create()
  $ps.Runspace = $script:pollRunspace
  [void]$ps.AddScript({
    param($u, $q)
    try {
      $data = Invoke-RestMethod -Uri $u -TimeoutSec 2 -UseBasicParsing
      $q.Enqueue($data)
    } catch {
      # keep last known state; Host may be restarting or moved to another port
      $q.Enqueue($null)
    }
  }).AddArgument($uri).AddArgument($queue)
  try { [void]$ps.BeginInvoke() ; $script:inflight.Add($ps) } catch { try { $ps.Dispose() } catch { } ; $script:pollBusy = $false ; return }
  # Safety net: if the result never arrives (runspace died, request wedged), the
  # busy flag would otherwise stop polling forever. The tick clears it once the
  # deadline passes.
  $script:pollDeadline = $script:sw.ElapsedMilliseconds + 5000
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
    if ($null -ne $s.chaseMs)  { $script:settings.chaseMs = [int]$s.chaseMs }
    if ($null -ne $s.blinkMs)  { $script:settings.blinkMs = [int]$s.blinkMs }
    if ($null -ne $s.breathMs) { $script:settings.breathMs = [int]$s.breathMs }
    if ($null -ne $s.glow)     { $script:settings.glow = [string]$s.glow }
    if ($null -ne $s.opacity)  { $script:settings.opacity = [double]$s.opacity }
    if ($null -ne $s.brightness) { $script:settings.brightness = [string]$s.brightness }
  }
}

# Drain everything the poller finished since the last tick. Draining all results
# (not just the newest) also clears the busy flag for a pipelined request.
function Receive-PollResults {
  if (-not $script:pollBusy) { return }
  $latest = $null
  $got = $false
  $item = $null
  while ($script:pollQueue.TryDequeue([ref]$item)) {
    $got = $true
    $latest = $item
  }
  if ($got) {
    $script:pollBusy = $false
    Apply-PollResult $latest
    return
  }
  # A wedged request must not stop polling for the rest of the session.
  if ($script:pollDeadline -gt 0 -and $script:sw.ElapsedMilliseconds -ge $script:pollDeadline) {
    $script:pollBusy = $false
  }
}

function Get-Lit {
  param([string]$state, [long]$elapsed)
  $chase = [Math]::Max(120, [int]$script:settings.chaseMs)
  $blink = [Math]::Max(120, [int]$script:settings.blinkMs)
  # Values are intensity levels: 0 = off, 3 = full.
  switch ($state) {
    'idle' {
      # Idle breathes: all three lamps rise and fall together on a smooth
      # sinusoid. The trough is the same brightness as a lamp that is simply not
      # lit in another state (the shared 0.18 tint), NOT full black -- a black
      # trough reads as a hole in the housing and makes the ramp look like it
      # snaps off. Peak is full brightness.
      $period = [Math]::Max(800.0, [double]$script:settings.breathMs)
      $phase = ($elapsed % $period) / $period
      $s = (1.0 - [Math]::Cos(2.0 * [Math]::PI * $phase)) / 2.0
      # 0.18 == the unlit-lamp tint fraction used by Render-Pixels.
      $level = 0.54 + $s * (3.0 - 0.54)
      # Quantise to 0.05: ~50 steps per breath instead of the old 25, i.e. the
      # brightness ramp now updates ~15x/s rather than ~7x/s. Rendering every
      # 16 ms tick would be visually identical to this but burn several times the
      # CPU, since a frame still costs ~12 ms.
      $level = [Math]::Round($level * 20.0) / 20.0
      return @($level, $level, $level)
    }
    'running' {
      # Floor the phase: at a boundary [int] would yield 3 (e.g. 2.999), which
      # matches no branch and blanks all three lamps for a frame.
      $phase = [int][Math]::Floor(($elapsed / ($chase / 3.0)) % 3)
      if ($phase -lt 0) { $phase = 0 }
      if ($phase -gt 2) { $phase = 2 }
      $g = 0; $y = 0; $r = 0
      if ($phase -eq 0) { $g = 3 }
      if ($phase -eq 1) { $y = 3 }
      if ($phase -eq 2) { $r = 3 }
      return @($g, $y, $r)
    }
    'done'    { $g = 0; if (([int]($elapsed / $blink) % 2) -eq 0) { $g = 3 }; return @($g, 0, 0) }
    'waiting' { $y = 0; if (([int]($elapsed / $blink) % 2) -eq 0) { $y = 3 }; return @(0, $y, 0) }
    'error'   { $r = 0; if (([int]($elapsed / $blink) % 2) -eq 0) { $r = 3 }; return @(0, 0, $r) }
    default   { return @(3, 3, 3) }
  }
}

$timer = New-Object System.Windows.Forms.Timer
# ~60 fps. One frame now costs ~12 ms (the housing is cached and the halo is a
# single radial gradient), so a 16 ms tick keeps up and the breath/chase/blink
# animation is limited by the display rather than by the renderer. A static
# state still renders nothing: change detection sees identical integer levels.
$timer.Interval = 16
$timer.Add_Tick({
  try {
    $now = $script:sw.ElapsedMilliseconds
    if ($now - $script:lastPoll -ge 600) {
      $script:lastPoll = $now
      Submit-Poll
    }
    Receive-PollResults
    # Retire pipelines finished since the last tick. This MUST run every tick:
    # the inflight list roots every pipeline object ever created, so skipping
    # the sweep would leak them all.
    Sweep-Pipelines

    # dims/geo depend only on the size preset, so rebuild them on change instead
    # of allocating two fresh hashtables on every 16 ms frame.
    if ($null -eq $script:dims -or $script:lastSize -ne $script:settings.size) {
      $script:lastSize = $script:settings.size
      $script:dims = Get-Dims $script:settings.size
      $script:geo = Get-Geo $script:dims
      $script:resizePending = $true
    }
    $sig = "$($script:settings.enabled)|$($script:settings.size)|$($script:settings.opacity)|$($script:settings.brightness)|$($script:settings.glow)|$($script:settings.position)"
    if ($sig -ne $script:lastSig) {
      $script:lastSig = $sig
      # Only a size change needs new client geometry (and therefore a re-raise
      # with FRAMECHANGED); opacity or brightness changes are pixel-only.
      $geometry = [bool]$script:resizePending
      $script:resizePending = $false
      if ($geometry) {
        # WinForms ClientSize is in physical pixels here, matching Get-Geo, so a
        # position only needs recomputing for the new extent.
        $form.ClientSize = New-Object System.Drawing.Size($script:geo.w, $script:geo.h)
        if (-not $script:userMoved) {
          $l = Get-DesiredLocation $script:settings.position $script:geo.w $script:geo.h
          $script:winX = $l.x
          $script:winY = $l.y
        }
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
      Write-Log "settings applied enabled=$($script:settings.enabled) size=$($script:settings.size) opacity=$($script:settings.opacity)"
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
      $m = $script:geo.margin
      $inside = ($lx -ge $m) -and ($lx -le ($m + $script:geo.housingW)) -and ($ly -ge $m) -and ($ly -le ($m + $script:geo.housingH))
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
    $changed = ($next[0] -ne $script:lit[0]) -or ($next[1] -ne $script:lit[1]) -or ($next[2] -ne $script:lit[2])
    if ($changed) { $script:lit = $next }

    if ($script:settings.enabled -and (-not $script:windowHidden) -and ($changed -or $script:forceRedraw)) {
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
$timer.Start()
Write-Log 'timer started'

[System.Windows.Forms.Application]::Run($form) | Out-Null
Write-Log 'message loop exited'
$timer.Stop()
$timer.Dispose()
if ($null -ne $script:scratch) { $script:scratch.Dispose() }
if ($null -ne $script:hiScratch) { $script:hiScratch.Dispose() }
if ($null -ne $script:baseHi) { $script:baseHi.Dispose() }
if ($null -ne $script:glowBmp) { $script:glowBmp.Dispose() }
if ($null -ne $script:surface) { $script:surface.Dispose() }
if ($null -ne $script:menu) {
  # The ContextMenuStrip owns a Win32 popup window; dispose it before the form.
  try { $script:menu.Dispose() } catch { }
  $script:menu = $null
}
foreach ($rs in @($script:pollRunspace, $script:actionRunspace)) {
  if ($null -ne $rs) {
    # A queued POST may still be in flight; closing the runspace waits for it, and
    # a failure here must not prevent the mutex release below.
    try { $rs.Close(); $rs.Dispose() } catch { }
  }
}
$form.Dispose()
try { $mutex.ReleaseMutex(); $mutex.Dispose() } catch { }
exit 0
