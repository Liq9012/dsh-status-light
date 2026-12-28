import { homedir } from 'node:os'
import { isIP } from 'node:net'
import { dirname, join } from 'node:path'
import { access, mkdir, readFile, rename, unlink, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { spawn, execFile } from 'node:child_process'

export const inject = ['webServer']

const API_PATH = '/api/dsh-status-light/state'
const REQUEST_HEADER = 'x-dsh-status-light-request'
const MAX_BODY_BYTES = 64 * 1024

const STATES = ['idle', 'running', 'done', 'waiting', 'error']
const POSITIONS = ['top-left', 'top-right', 'bottom-left', 'bottom-right']
const SIZES = ['small', 'medium', 'large']
const LAYOUTS = ['vertical', 'horizontal']
const BRIGHTNESS = ['low', 'medium', 'high']
const GLOW_LEVELS = ['off', 'low', 'high']

const DEFAULT_SETTINGS = Object.freeze({
  position: 'bottom-right',
  size: 'medium',
  layout: 'vertical',
  chaseMs: 400,
  blinkMs: 500,
  breathMs: 3000,
  glow: 'high',
  doneHoldMs: -1,
  errorHoldMs: 0,
  opacity: 1,
  brightness: 'medium',
  previewTimeoutMs: 8000,
})

function clampNumber(value, min, max, fallback) {
  const n = Number(value)
  return Number.isFinite(n) ? Math.min(max, Math.max(min, Math.round(n))) : fallback
}

function sanitizeSettings(input, current) {
  const src = input !== null && typeof input === 'object' && !Array.isArray(input) ? input : {}
  const next = { ...current }
  if (POSITIONS.indexOf(src.position) >= 0) next.position = src.position
  if (SIZES.indexOf(src.size) >= 0) next.size = src.size
  if (LAYOUTS.indexOf(src.layout) >= 0) next.layout = src.layout
  if (Object.prototype.hasOwnProperty.call(src, 'chaseMs')) {
    next.chaseMs = clampNumber(src.chaseMs, 200, 2000, current.chaseMs)
  }
  if (Object.prototype.hasOwnProperty.call(src, 'blinkMs')) {
    next.blinkMs = clampNumber(src.blinkMs, 200, 2000, current.blinkMs)
  }
  if (Object.prototype.hasOwnProperty.call(src, 'breathMs')) {
    // Idle breathing cycle. Three presets in the UI, but the host accepts any
    // value in range so the setting stays scriptable.
    next.breathMs = clampNumber(src.breathMs, 800, 8000, current.breathMs)
  }
  if (Object.prototype.hasOwnProperty.call(src, 'glow')) {
    // Halo around each lit lamp: one 3-step control (off / low / high).
    // Legacy booleans from older settings files still map onto it.
    if (src.glow === true) next.glow = 'high'
    else if (src.glow === false || src.glow === 'false' || src.glow === 0) next.glow = 'off'
    else if (GLOW_LEVELS.indexOf(src.glow) >= 0) next.glow = src.glow
  }
  if (Object.prototype.hasOwnProperty.call(src, 'doneHoldMs')) {
    // -1 = hold until the DSH window regains focus; 0 = clear immediately.
    next.doneHoldMs = clampNumber(src.doneHoldMs, -1, 30000, current.doneHoldMs)
  }
  if (Object.prototype.hasOwnProperty.call(src, 'errorHoldMs')) {
    next.errorHoldMs = clampNumber(src.errorHoldMs, 0, 60000, current.errorHoldMs)
  }
  if (Object.prototype.hasOwnProperty.call(src, 'previewTimeoutMs')) {
    next.previewTimeoutMs = clampNumber(src.previewTimeoutMs, 0, 60000, current.previewTimeoutMs)
  }
  if (BRIGHTNESS.indexOf(src.brightness) >= 0) next.brightness = src.brightness
  if (Object.prototype.hasOwnProperty.call(src, 'opacity')) {
    const o = Number(src.opacity)
    // 0..1: a slider maps 0%..100% directly onto lamp alpha.
    next.opacity = Number.isFinite(o) ? Math.min(1, Math.max(0, Math.round(o * 100) / 100)) : current.opacity
  }
  return next
}

function readHeader(request, name) {
  const value = request.headers ? request.headers[name] : undefined
  return Array.isArray(value) ? value[0] : value
}

function isLoopback(value) {
  if (typeof value !== 'string') return false
  const address = value.toLowerCase()
  return (
    address === 'localhost' ||
    address === 'localhost.' ||
    address === '::1' ||
    address === '[::1]' ||
    (isIP(address) === 4 && address.startsWith('127.'))
  )
}

// [fix #1] 先校验原始主机名，避免 URL 解析把非标准地址归一化成回环 IP。
function isLoopbackHost(host) {
  if (typeof host !== 'string') return false
  const match = /^(\[::1\]|[^:]+)(?::([0-9]+))?$/.exec(host)
  return match !== null && isLoopback(match[1]) && (match[2] === undefined || Number(match[2]) <= 65535)
}

function isTrustedRequest(request) {
  const address = request.socket ? request.socket.remoteAddress : undefined
  if (!isLoopback(address)) return false
  const site = readHeader(request, 'sec-fetch-site')
  if (site !== undefined && site !== 'same-origin' && site !== 'none') return false
  const host = readHeader(request, 'host')
  if (!isLoopbackHost(host)) return false
  const origin = readHeader(request, 'origin')
  if (origin === undefined || origin === '') return true
  const match = typeof origin === 'string' && /^https?:\/\/([^/?#]+)\/?$/i.exec(origin)
  if (!match || !isLoopbackHost(match[1])) return false
  try {
    return new URL(origin).host === host
  } catch {
    return false
  }
}

// ---- Desktop always-on-top window process ---------------------------------
// The traffic light must float over the whole Windows desktop, not only inside
// the Web GUI (a GUI-only overlay loses its monitoring value when DSH is not
// focused). We run a small STA PowerShell/WinForms process that draws three
// perfect circles and polls this plugin's API.
function createWindowController(instanceStartedAt, packageDir, resolveApiUrl) {
  const scriptPath = join(packageDir, 'window.ps1')
  // Resolved once: pause() needs the same absolute launcher to sweep orphans.
  const powershellPath =
    process.platform === 'win32'
      ? join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
      : null
  let child = null
  let watcher = null
  let stopped = false
  let paused = false
  // [fix #10] 记录本次启动的 PID 和时间，限频仍按启动尝试计算。
  let lastLaunch = { pid: null, startedAt: 0 }

  function isAlive() {
    return child !== null && child.exitCode === null
  }

  function start() {
    if (powershellPath === null) return
    if (stopped || paused || isAlive()) return
    const now = Date.now()
    if (now - lastLaunch.startedAt < 1500) return
    // Re-read the origin on every launch: the Web server can rebind to a new
    // port (a restart inside the same app process), and a respawned window with
    // the stale URL would poll nothing and freeze on its last colour.
    const apiUrl = resolveApiUrl()
    if (apiUrl === null) return
    lastLaunch = { pid: null, startedAt: now }

    const env = { ...process.env, DSH_STATUS_LIGHT_API: apiUrl }
    try {
      const spawned = spawn(powershellPath, [
        '-NoProfile',
        '-NonInteractive',
        '-STA',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
      ], {
        windowsHide: true,
        stdio: 'ignore',
        env,
      })
      child = spawned
      lastLaunch.pid = spawned.pid
      spawned.on('error', () => {
        // Spawn failure: 'exit' may never fire for a failed spawn, so clear the
        // slot here as well - otherwise isAlive() keeps reporting true and the
        // watcher never retries.
        if (child === spawned) child = null
      })
      spawned.on('exit', () => {
        // Only clear the slot when it is still ours: a late exit event from a
        // replaced child must not make the controller forget a live one and
        // spawn a second window.
        if (child === spawned) child = null
      })
    } catch {
      child = null
    }
  }

  function ensure() {
    if (stopped || paused) return
    if (!isAlive()) start()
  }

  function watch() {
    if (stopped || paused || watcher !== null) return
    watcher = setInterval(ensure, 4000)
  }

  function pause() {
    paused = true
    if (watcher !== null) {
      clearInterval(watcher)
      watcher = null
    }
    // [fix #10] 优先用本实例持有的进程句柄终止窗口，避免按 PID 误杀。
    if (isAlive() && lastLaunch.pid != null && child.pid === lastLaunch.pid) {
      try {
        child.kill()
      } catch {
        // Ignore a racing exit.
      }
    }
    child = null
    if (powershellPath === null) return

    // [fix #10] 只清理本实例启动前的同脚本孤儿，拿到句柄后再核对启动时间。
    const marker = scriptPath.replace(/'/g, "''")
    const sweep = String.raw`
      $cutoff = [DateTimeOffset]::FromUnixTimeMilliseconds(${instanceStartedAt}).UtcDateTime
      $file = [regex]::Escape('${marker}')
      $pattern = '\s-File\s+(?:"' + $file + '"|' + $file + ')\s*$'
      Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object {
          $_.CreationDate -and $_.CreationDate.ToUniversalTime() -lt $cutoff -and
          $_.CommandLine -match $pattern
        } | ForEach-Object {
          try {
            $p = Get-Process -Id $_.ProcessId -ErrorAction Stop
            $null = $p.Handle
            if ($p.StartTime.ToUniversalTime() -lt $cutoff) { $p.Kill() }
          } catch {}
        }`
    return new Promise((resolve) => {
      execFile(powershellPath, ['-NoProfile', '-NonInteractive', '-Command', sweep],
        { windowsHide: true, timeout: 5000 }, () => resolve())
    })
  }

  function resume() {
    paused = false
  }

  function stop() {
    stopped = true
    return pause()
  }

  return { start, ensure, watch, pause, resume, stop, isAlive }
}

function sendJson(response, statusCode, value, includeBody = true) {
  const body = includeBody ? JSON.stringify(value) : ''
  response.writeHead(statusCode, {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'content-length': Buffer.byteLength(body),
  })
  response.end(body)
}

function readJsonBody(request) {
  return new Promise((resolve) => {
    const chunks = []
    let bytes = 0
    let settled = false
    const finish = (value) => {
      if (settled) return
      settled = true
      resolve(value)
    }
    request.on('data', (chunk) => {
      if (settled) return
      const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)
      bytes += buffer.length
      if (bytes > MAX_BODY_BYTES) {
        // Stop reading the stream too, otherwise a huge uploader keeps
        // streaming into a request nobody will answer.
        finish({ ok: false, status: 413 })
        request.destroy()
        return
      }
      chunks.push(buffer)
    })
    request.on('end', () => {
      if (bytes === 0) {
        finish({ ok: false, status: 400 })
        return
      }
      try {
        const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'))
        if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
          finish({ ok: false, status: 400 })
          return
        }
        finish({ ok: true, value: parsed })
      } catch {
        finish({ ok: false, status: 400 })
      }
    })
    request.on('error', () => finish({ ok: false, status: 400 }))
  })
}

export async function apply(ctx, config) {
  const instanceStartedAt = Date.now() // [fix #10] 孤儿扫描以本实例加载时刻为界。
  // [fix #11] 每个实例独立管理卸载状态，初始化等待期间也能安全退出。
  let disposed = false
  let disposal = null
  const disposers = []
  let windowController = null
  let previewTimer = null
  let doneTimer = null
  let errorTimer = null
  let persistChain = Promise.resolve()
  ctx.effect?.(() => dispose)

  const configuredProfileDirectory = process.env.DSH_PROFILE_DIR
  const baseDirectory =
    typeof configuredProfileDirectory === 'string' && configuredProfileDirectory.length > 0
      ? configuredProfileDirectory
      : join(homedir(), '.dsh')
  const settingsPath = join(baseDirectory, 'status-light', 'settings.json')
  const packageDir = dirname(fileURLToPath(import.meta.url))

  let settings = { ...DEFAULT_SETTINGS }
  try {
    const raw = await readFile(settingsPath, 'utf8')
    if (disposed) return dispose
    settings = sanitizeSettings(JSON.parse(raw), DEFAULT_SETTINGS)
  } catch {
    if (disposed) return dispose
    // Missing, unreadable, or corrupt file: fall back to defaults.
  }

  // [fix #11] 卸载后取消尚未提交的写入，沿用原有的保存失败响应。
  function requireActive() {
    if (disposed) throw new Error('dsh-status-light disposed')
  }

  // [fix #12] 在队列内合并最新已提交的设置，失败的修改不会混入下一次保存。
  function persistSettings(patch) {
    const run = async () => {
      requireActive()
      const next = sanitizeSettings(patch, settings)
      await mkdir(dirname(settingsPath), { recursive: true })
      requireActive()
      const tempPath = `${settingsPath}.${process.pid}.${Date.now()}.tmp`
      try {
        await writeFile(tempPath, JSON.stringify(next, null, 2), 'utf8')
        requireActive()
        await rename(tempPath, settingsPath)
      } catch (error) {
        // A failed rename must not leave the temp file behind.
        await unlink(tempPath).catch(() => {})
        throw error
      }
      // [fix #12] 替换文件成功后才一并提交内存和版本号。
      settings = next
      settingsRevision += 1
    }
    persistChain = persistChain.then(run, run)
    return persistChain
  }

  // The desktop window needs an absolute URL it can poll from its own process.  // Resolved lazily on every spawn so a Web-server port change is picked up by
  // the next respawn instead of leaving the window polling a dead origin.
  function resolveApiUrl() {
    try {
      const origin = ctx.webServer.getOrigin?.()
      if (typeof origin === 'string' && origin.length > 0) {
        return origin.replace(/\/$/, '') + API_PATH
      }
    } catch {
      // Fall through: no origin means the window cannot be driven.
    }
    return null
  }

  if (resolveApiUrl() === null) {
    ctx.logger?.warn?.('dsh-status-light: web server origin unavailable; desktop window disabled')
  } else {
    try {
      await access(join(packageDir, 'window.ps1'))
      if (disposed) return dispose
      windowController = createWindowController(instanceStartedAt, packageDir, resolveApiUrl)
    } catch {
      if (disposed) return dispose
      ctx.logger?.warn?.('dsh-status-light: window.ps1 missing; desktop window disabled')
    }
  }

  // The window lives exactly as long as this plugin is active: activating the
  // plugin shows it, disabling/unloading the plugin tears it down along with
  // the status tracking below.
  function syncWindow() {
    if (windowController === null) return
    windowController.resume()
    windowController.start()
    windowController.watch()
  }

  // ---- Status machine ----------------------------------------------------
  const runningSessions = new Set()
  let errorActive = false
  // Total waiters shown by the light; always liveWaiting + recoveredWaiting.
  let waitingCount = 0
  // Requests this plugin watched being raised (exact, real-time).
  let liveWaiting = 0
  // Cards already open at load time, visible only through the projection.
  let recoveredWaiting = 0
  // Pending interactions reported by the Web client (authoritative, all sessions).
  let clientPending = 0
  // Running sessions reported by the Web client, merged with the live event set.
  let clientRunning = new Set()
  // True once any run has been observed (by either channel). Gates the
  // "everything went quiet => completed" transition so a quiet startup never
  // lights green by mistake.
  let sawWork = false
  let doneActive = false
  let previewState = null
  let revision = 0
  let settingsRevision = 0
  let updatedAt = Date.now()
  let currentState = 'idle'

  // ---- double-click => open-target handshake ---------------------------------
  // The desktop window sees the double-click but cannot navigate the Web UI; the
  // page can navigate but cannot see the desktop window. So the window posts
  // {action:'open'} and the Host records WHICH session that colour refers to:
  //   idle     -> no session, just bring the DSH window forward
  //   running  -> the running session that sits highest in the sidebar list
  //   done     -> the most recently finished session
  //   waiting  -> the most recently raised pending interaction's session
  //   error    -> the most recently failed session
  // The page polls the snapshot, sees openRevision change and opens that target.
  let openRevision = 0
  let openRequest = null            // { state, sessionId, auto:true } | null
  // Session each colour points at, most recent wins. Filled by the events below.
  let lastDoneSession = null        // session that finished most recently
  let lastWaitingSession = null     // session that raised a pending interaction
  // The failed sessions already live in `errorSessions`; the freshest is tracked
  // separately because that set is unordered.
  let lastErrorSession = null
  function createdAtOf(session) {
    const header = session && session.header ? session.header : null
    const value = header && typeof header.createdAt === 'number' ? header.createdAt : 0
    return value
  }
  function sessionList() {
    const sessions = ctx.get('sessions')
    if (sessions === undefined || typeof sessions.list !== 'function') return []
    try {
      const list = sessions.list()
      return Array.isArray(list) ? list : []
    } catch {
      return []
    }
  }
  // The sidebar sorts newest first, so the OLDEST running session is the topmost
  // one on screen, which is what "列表中靠上的会话" asks for.
  function runningTarget() {
    const ids = new Set([...runningSessions, ...clientRunning])
    if (ids.size === 0) return null
    let best = null
    let bestCreated = Infinity
    for (const session of sessionList()) {
      const id = String(session.id)
      if (!ids.has(id)) continue
      const created = createdAtOf(session) || Infinity
      if (best === null || created < bestCreated) {
        best = id
        bestCreated = created
      }
    }
    // A running id the store no longer lists still beats opening nothing, as
    // long as it is a plausible session id.
    if (best === null) {
      for (const id of ids) if (id.startsWith('session-')) { best = id; break }
    }
    return best
  }

  // Priority, highest first: error (red) > waiting-for-user (yellow) >
  // running (chase) > done (green) > idle (all steady).
  //
  // Runs come from two sources: the live events this plugin observed, and the
  // set the Web client reports. The union matters because a turn already in
  // flight at load time only ever appears in the latter.
  function anyRunning() {
    if (runningSessions.size > 0) return true
    return clientRunning.size > 0
  }

  function derivedState() {
    if (errorActive) return 'error'
    if (waitingCount > 0) return 'waiting'
    if (anyRunning()) return 'running'
    if (doneActive) return 'done'
    return 'idle'
  }
  // Re-evaluate after a client report. A run the client discovers must clear a
  // stale "done"; when its snapshot finally goes empty (and the event set is
  // empty too) that is the moment the last task ended, so latch the completion
  // here - the final running=false may have arrived while the client still
  // listed another session, leaving nothing else to set it.
  function syncRunning(previousClientRunning) {
    let gained = false
    for (const id of clientRunning) {
      if (!previousClientRunning.has(id)) {
        gained = true
        break
      }
    }
    if (gained) {
      doneActive = false
      clearDoneTimer()
      sawWork = true
    } else if (sawWork && !anyRunning() && !errorActive && waitingCount === 0 && clientPending === 0 && !doneActive) {
      // Work was in flight and has now gone quiet: that is a completion. The
      // sawWork guard keeps a plugin that simply started on a quiet machine
      // from lighting green as if something had just finished.
      //
      // This channel has no "which session finished" event of its own, so the
      // green light's double-click target is resolved from the sessions that
      // were running in the PREVIOUS client snapshot. Prefer the most recently
      // created one (the one the user most likely just watched finish).
      doneActive = true
      if (previousClientRunning.size > 0) {
        // Build the id -> createdAt map once; the previous version called
        // sessionList() (a fresh array from the store) inside the loop.
        const createdAt = new Map()
        for (const session of sessionList()) createdAt.set(String(session.id), createdAtOf(session))
        let best = null
        let bestCreated = -Infinity
        for (const id of previousClientRunning) {
          const created = createdAt.has(id) ? createdAt.get(id) : 0
          if (best === null || created >= bestCreated) {
            best = id
            bestCreated = created
          }
        }
        if (best !== null) lastDoneSession = best
      }
      scheduleDone()
    }
    recompute()
  }

  // State transitions are hard to observe after the fact (the light only shows
  // the current colour), so keep a short ring buffer that the settings page and
  // the HTTP snapshot can expose when something looks wrong.
  const traceLines = []
  function trace(kind, sessionId, detail, extra) {
    const id = String(sessionId ?? '')
    // Truncate on the string boundary, not on a byte/UTF-16-unit boundary: a
    // blind slice can split a surrogate pair and put U+FFFD into the log, which
    // made the open target look corrupt in the settings page trace.
    const short = id.length > 24 ? Array.from(id).slice(0, 24).join('') + '…' : id
    const line = `${new Date().toISOString()} ${kind} ${short} ${detail}${extra ? ' ' + extra : ''}`
    traceLines.push(line)
    if (traceLines.length > 40) traceLines.shift()
  }

  function recompute() {
    if (disposed) return
    const next = previewState !== null ? previewState : derivedState()
    if (next !== currentState) {
      currentState = next
      revision += 1
      updatedAt = Date.now()
    }
  }

  function bump() {
    revision += 1
    updatedAt = Date.now()
  }

  function snapshot(includeTrace = false) {
    const value = {
      ok: true,
      state: currentState,
      revision,
      settingsRevision,
      updatedAt,
      settings: { ...settings },
      previewState,
      windowRunning: windowController !== null && windowController.isAlive(),
      // Diagnostics: which sessions the machine believes are still running.
      // Without this an orphaned id would silently pin the light at "running".
      runningSessions: Array.from(new Set([...runningSessions, ...clientRunning])),
      flags: { errorActive, waitingCount, doneActive },
      // Double-click handshake: the page opens `openRequest.sessionId` (or just
      // focuses the app when it is null) exactly once per openRevision bump.
      openRevision,
      openRequest: openRequest === null ? null : { ...openRequest },
    }
    // The trace ring buffer is ~40 lines; both consumers (the desktop window at
    // 600 ms and the page at 600 ms) ignore it, so it is opt-in via ?trace=1
    // instead of riding along on every poll.
    if (includeTrace) value.trace = traceLines.slice()
    return value
  }

  function clearPreviewTimer() {
    if (previewTimer !== null) {
      clearTimeout(previewTimer)
      previewTimer = null
    }
  }

  // [fix #14] 预览只作短时演示，收到真实会话状态时优先恢复真实灯色。
  function clearPreview() {
    clearPreviewTimer()
    if (previewState !== null) {
      previewState = null
      recompute()
    }
  }

  function setPreview(state) {
    if (disposed) return
    const ms = Number(settings.previewTimeoutMs)
    // [fix #14] 0 表示不显示预览，保存为 0 时也立即撤掉已有预览。
    if (state === null || !Number.isFinite(ms) || ms <= 0) return clearPreview()
    clearPreviewTimer()
    previewState = state
    recompute()
    previewTimer = setTimeout(() => {
      previewTimer = null
      clearPreview()
      bump()
    }, ms)
  }

  function clearDoneTimer() {
    if (doneTimer !== null) {
      clearTimeout(doneTimer)
      doneTimer = null
    }
  }

  function clearErrorTimer() {
    if (errorTimer !== null) {
      clearTimeout(errorTimer)
      errorTimer = null
    }
  }

  function scheduleDone() {
    if (disposed) return
    clearDoneTimer()
    // -1 means "hold until the DSH window regains focus" (the default): the
    // completion light must survive while the user is away from the app.
    // A generous safety net still retires it if no client ever reports focus,
    // so the light cannot blink forever with the page closed.
    if (settings.doneHoldMs < 0) {
      doneTimer = setTimeout(() => {
        doneTimer = null
        doneActive = false
        recompute()
      }, 30 * 60 * 1000)
      return
    }
    if (settings.doneHoldMs === 0) {
      // 0 = "clear immediately" (the settings page labels it that way). A
      // timer of 0ms fires on the next event-loop turn: the completion light
      // flashes one blink's worth and stands down, instead of latching forever.
      doneTimer = setTimeout(() => {
        doneTimer = null
        doneActive = false
        recompute()
      }, 0)
      return
    }
    doneTimer = setTimeout(() => {
      doneTimer = null
      doneActive = false
      recompute()
    }, settings.doneHoldMs)
  }

  function scheduleError() {
    if (disposed) return
    clearErrorTimer()
    if (settings.errorHoldMs <= 0) return
    errorTimer = setTimeout(() => {
      errorTimer = null
      errorActive = false
      recompute()
    }, settings.errorHoldMs)
  }

  // A red light means the turn was interrupted (quota exhausted, tool failure,
  // user abort). That is a real outcome, not noise, so it stays latched until a
  // new task starts, the user opens the failed session, or the user clears it;
  // errorHoldMs > 0 adds an optional self-dismissing expiry.
  //
  // `errorSessions` records which sessions the red light is about. Opening one
  // of them in the UI acknowledges the interruption: the user has seen what
  // happened, so the red light stands down regardless of whether they fix,
  // retry, or simply leave it. Everything else keeps being monitored.
  let errorSessions = new Set()

  function raiseError(sessionId) {
    if (disposed) return
    clearPreview()
    errorActive = true
    doneActive = false
    clearDoneTimer()
    if (sessionId !== undefined && sessionId !== null) {
      errorSessions.add(String(sessionId))
      // Freshest failure wins: the red light's double-click opens THIS session.
      lastErrorSession = String(sessionId)
    }
    scheduleError()
    recompute()
  }

  // ---- double-click => resolve which session the current colour refers to ----
  // Returns the session id for this light colour, or null to mean "the app
  // window only". `previewState` intentionally does NOT influence the choice:
  // a legend preview is a demo, but the user's double-click still means "take me
  // where the real state is".
  function openTargetForState(state) {
    switch (state) {
      case 'running':
        return runningTarget()
      case 'done':
        return lastDoneSession
      case 'waiting':
        return lastWaitingSession
      case 'error':
        // The freshest failed session, falling back to any still-recorded one.
        if (lastErrorSession !== null && errorSessions.has(lastErrorSession)) return lastErrorSession
        for (const id of errorSessions) return id
        return null
      default:
        return null
    }
  }

  function requestOpen() {
    // Resolve against the REAL state, not currentState: a legend preview can
    // have temporarily overridden it, and the user's double-click means "take
    // me where the actual task is", never "take me to my own demo".
    const state = derivedState()
    const sessionId = state === 'idle' ? null : openTargetForState(state)
    openRequest = { state, sessionId }
    openRevision += 1
    bump()
    trace('open', sessionId ?? '-', state, 'revision=' + openRevision)
    // Opening a session the red light is about is the same acknowledgement as
    // viewing it in the page: the user has now seen the interruption.
    if (state === 'error' && sessionId !== null) {
      const id = String(sessionId)
      if (errorSessions.size === 0 || errorSessions.has(id)) {
        errorSessions = new Set()
        errorActive = false
        clearErrorTimer()
        recompute()
      }
    }
    // Likewise, opening the finished session retires the green hold: the user is
    // now looking at the result that light announced.
    if (state === 'done') {
      doneActive = false
      clearDoneTimer()
      recompute()
    }
  }

  // Retire the red light once the user has looked at the session it concerns.
  function acknowledgeError(viewing) {
    if (!errorActive || viewing === null || viewing === undefined) return
    const id = String(viewing)
    // With no session recorded (an unscoped failure), any navigation counts.
    if (errorSessions.size === 0 || errorSessions.has(id)) {
      errorSessions = new Set()
      errorActive = false
      clearErrorTimer()
      recompute()
    }
  }

  function onStatus(sessionId, running) {
    if (disposed) return
    // Any genuine activity outranks a manual demo: drop the preview so a real
    // run can never be masked by a leftover legend click.
    clearPreview()
    if (running) {
      const wasEmpty = runningSessions.size === 0
      runningSessions.add(sessionId)
      sawWork = true
      if (wasEmpty) {
        // A fresh task starts: drop the completed/error hold so the light
        // reflects the new work immediately.
        doneActive = false
        clearDoneTimer()
        errorActive = false
        clearErrorTimer()
      }
      trace('status', sessionId, 'running', 'sessions=' + runningSessions.size)
    } else {
      // [fix #3] 删除前检查两个来源，陌生或重复的停止事件不能触发完成。
      const tracked = runningSessions.has(sessionId) || clientRunning.has(sessionId)
      runningSessions.delete(sessionId)
      // A stop event is authoritative for this session in the CLIENT view too:
      // a page that closed mid-run will never send another report, so without
      // this removal its stale id would pin the light at "running" forever.
      // (Starts can be missed by the client channel; stops are Host-side
      // emissions and always observed here.)
      clientRunning.delete(sessionId)
      // Completion is keyed on the session that actually finished, not on a
      // global "was anything running" flag: a stray running=false for an id we
      // never tracked must not fake a completion, and a real finish must latch
      // even if this plugin missed the matching running=true (e.g. a restart
      // mid-turn).
      //
      // A turn that stops to wait for the user also emits running=false, then
      // running=true again once answered. Treating that pause as completion
      // latched "done" during the wait and left the light green/idle for the
      // seconds before the resumed run was reported. While anything is still
      // waiting for the user, a stop is a pause, not a finish.
      const pausedForUser = waitingCount > 0 || clientPending > 0
      // Completion needs BOTH channels to agree that nothing is running. The
      // event set alone is not enough: a session that was already in flight at
      // load time never re-emits running=true, so it exists only in the client
      // view. Latching "done" on the empty event set alone showed green while
      // another agent was still working - the reported bug. The reverse risk (a
      // client snapshot lagging just behind a finish) is harmless: the next
      // report clears it, and `done` is re-latched only when work truly ended.
      const stillRunningByEvents = runningSessions.size > 0
      const stillRunningByClient = clientRunning.size > 0
      if (tracked && !stillRunningByEvents && !stillRunningByClient && !errorActive && !pausedForUser) {
        doneActive = true
        // Remember WHICH session just finished: the green light's double-click
        // must reopen the most recent completion, not just any session.
        lastDoneSession = sessionId
        scheduleDone()
      }
      trace('status', sessionId, 'idle', 'sessions=' + runningSessions.size + ' client=' + clientRunning.size + ' wasTracked=' + tracked + ' paused=' + pausedForUser + ' done=' + doneActive)
    }
    recompute()
  }

  async function onWaitingWaterfall(request, next) {
    if (disposed) return typeof next === 'function' ? next() : undefined
    // Waiting for the user is a real state and must win over a demo.
    const kind = request && typeof request === 'object'
      ? (Array.isArray(request.questions) ? 'questions' : 'approval')
      : 'unknown'
    // Remember which session raised this wait so a double-click on the yellow
    // light can reopen exactly that conversation. `approval/request` always
    // carries the agent; `user-questions/request` makes it optional, so fall
    // back to the scope-filtered `this` the dispatch was delivered to.
    let waitedSession = request && request.agent && request.agent.id !== undefined
      ? request.agent.id
      : undefined
    if (waitedSession === undefined) {
      const scopedAgent = this && this.agent ? this.agent : this
      if (scopedAgent && scopedAgent.id !== undefined) waitedSession = scopedAgent.id
    }
    if (waitedSession !== undefined) lastWaitingSession = String(waitedSession)
    trace('waiting', kind, 'enter', 'live=' + (liveWaiting + 1) + ' recovered=' + recoveredWaiting)
    clearPreview()
    liveWaiting += 1
    syncWaiting()
    try {
      return typeof next === 'function' ? await next() : undefined
    } finally {
      // [fix #11] 等待跨过卸载时保留 next 的结果或异常，跳过状态更新。
      if (!disposed) finishWaiting(kind)
    }
  }

  function finishWaiting(kind) {
    liveWaiting = Math.max(0, liveWaiting - 1)
    trace('waiting', kind, 'leave', 'live=' + liveWaiting + ' recovered=' + recoveredWaiting)
    // 回答后仍可能继续运行，清除暂停期间遗留的完成状态。
    if (liveWaiting === 0 && doneActive) {
      doneActive = false
      clearDoneTimer()
    }
    syncWaiting()
    // 重新读取投影，撤掉加载前已经打开、现在已处理的卡片。
    try {
      resyncOpenQuestions()
    } catch (error) {
      trace('waiting', 'projection', 'resync-failed', String(error && error.message ? error.message : error))
    }
  }

  // A waterfall listener only sees requests raised while THIS plugin is loaded.
  // A card that was already open before a reload would therefore stay invisible
  // and the light would show green/amber-wrong. DSH folds open questions into
  // each session's `userQuestions` projection, which survives reloads, so read
  // it once on startup (and again whenever a wait ends) to recover the truth.
  let openQuestionSessions = new Set()

  let projectionUnavailableLogged = false

  // Read one Session's `userQuestions` projection. Newer DSH replaced the
  // per-unit `stateOf(session, key)` face with a single
  // `getProjections(session, keys)` snapshot; both shapes are accepted so the
  // plugin keeps working across releases. Returns the unit state or undefined.
  function projectionStateOf(projections, session) {
    try {
      if (typeof projections.getProjections === 'function') {
        const snap = projections.getProjections(session, ['userQuestions'])
        const values = snap && snap.values ? snap.values : null
        return values ? values.userQuestions : undefined
      }
      if (typeof projections.stateOf === 'function') {
        return projections.stateOf(session, 'userQuestions')
      }
    } catch (error) {
      trace('waiting', 'projection', 'read-failed', String(error && error.message ? error.message : error))
    }
    return undefined
  }

  function countOpenQuestions() {
    const sessions = ctx.get('sessions')
    const projections = ctx.get('sessionProjections')
    if (sessions === undefined || projections === undefined) {
      if (!projectionUnavailableLogged) {
        projectionUnavailableLogged = true
        trace('waiting', 'projection', 'unavailable', 'sessions=' + (sessions !== undefined) + ' projections=' + (projections !== undefined))
      }
      return null
    }
    projectionUnavailableLogged = false
    let count = 0
    const ids = new Set()
    let list
    try {
      list = typeof sessions.list === 'function' ? sessions.list() : []
    } catch {
      return null
    }
    for (const session of list) {
      const state = projectionStateOf(projections, session)
      const active = state && state.questions && Array.isArray(state.questions.active) ? state.questions.active : []
      const open = active.filter((q) => q && (q.state === 'open' || q.state === undefined)).length
      // Log a session's projection only when it changes, so a "card is visible
      // but the light says idle" report can be traced without flooding.
      const sig = String(session.id) + '|' + active.length + '|' + open + '|' + (state === undefined ? 'u' : active.map((q) => q && q.state).join(','))
      if (!projectionSeen.has(sig)) {
        if (projectionSeen.size > 60) projectionSeen.clear()
        projectionSeen.add(sig)
        // Include the settled count and the raw state shape: a question that was
        // answered lives under `settled`, and an empty `active` there proves the
        // projection really has nothing pending rather than our filter hiding it.
        let shape = 'unknown'
        try {
          shape = state === undefined ? 'UNDEFINED' : JSON.stringify({ active: active.length, settled: Array.isArray(state.questions?.settled) ? state.questions.settled.length : 'n/a' })
        } catch {
          shape = 'unserializable'
        }
        trace('waiting', 'projection', 'session', String(session.id) + ' ' + shape + ' open=' + open)
      }
      if (open > 0) {
        count += open
        ids.add(String(session.id))
      }
    }
    openQuestionSessions = ids
    return count
  }

  let resyncRanOnce = false
  const projectionSeen = new Set()

  // `liveWaiting` counts requests this plugin saw raised (exact, real-time).
  // `recoveredWaiting` counts cards that were already open when it loaded and
  // which only the session projection can reveal. They are tracked separately
  // because the projection lags a freshly raised question by a few hundred ms:
  // letting it drive the total would extinguish the yellow light mid-wait.
  // `clientPending` is the authoritative count reported by the Web client,
  // which alone can see leftover and pre-load cards.
  function syncWaiting() {
    const next = Math.max(liveWaiting + recoveredWaiting, clientPending)
    if (next !== waitingCount) {
      waitingCount = next
      recompute()
    }
  }

  function resyncOpenQuestions() {
    const projected = countOpenQuestions()
    if (projected === null) return
    if (!resyncRanOnce) {
      resyncRanOnce = true
      const sessions = ctx.get('sessions')
      let total = 0
      try {
        total = sessions && typeof sessions.list === 'function' ? sessions.list().length : -1
      } catch {
        total = -2
      }
      trace('waiting', 'projection', 'first-run', 'sessions=' + total + ' open=' + projected)
    }
    // Only the surplus beyond what the live listener already accounts for is
    // attributed to recovered cards; a projection behind the live count never
    // reduces it.
    const recovered = Math.max(0, projected - liveWaiting)
    if (recovered !== recoveredWaiting) {
      trace('waiting', 'projection', 'recovered', projected + ' projected - ' + liveWaiting + ' live = ' + recovered)
      recoveredWaiting = recovered
      syncWaiting()
    }
    // A card recovered from the projection was raised before this plugin loaded,
    // so no waterfall event ever named its session and the yellow light's
    // double-click target would stay empty. Prefer the most recently created
    // open session, which is the one nearest the top of the sidebar list.
    if (openQuestionSessions.size > 0 &&
        (lastWaitingSession === null || !openQuestionSessions.has(lastWaitingSession))) {
      let best = null
      let bestCreated = -Infinity
      for (const session of sessionList()) {
        const id = String(session.id)
        if (!openQuestionSessions.has(id)) continue
        const created = createdAtOf(session)
        if (best === null || created >= bestCreated) {
          best = id
          bestCreated = created
        }
      }
      if (best !== null) lastWaitingSession = best
    }
  }
  disposers.push(ctx.on('api-session/status', (sessionId, running) => onStatus(String(sessionId), running === true)))
  // api-session/error carries the failing session id first, so the red light
  // can be tied to the session the user must open to acknowledge it.
  disposers.push(ctx.on('api-session/error', (sessionId) => raiseError(sessionId)))
  disposers.push(ctx.on('agent/error', (payload) => {
    const agent = payload && payload.agent
    raiseError(agent && agent.id !== undefined ? agent.id : undefined)
  }))
  disposers.push(ctx.on('agent-loop/config-start-failed', () => raiseError()))
  // These two are waterfall events, and the browser UI is an answerer that
  // consumes the request without calling next(). A listener registered with
  // the default (append) position therefore NEVER runs once the UI answers,
  // which is why the waiting light stayed dark. prepend puts us first in the
  // chain, where we observe the request and then hand it on untouched.
  disposers.push(ctx.on('approval/request', onWaitingWaterfall, { prepend: true }))
  disposers.push(ctx.on('user-questions/request', onWaitingWaterfall, { prepend: true }))

  // `api-session/status` is a TRANSITION event: an Agent announces itself only
  // when it enters or leaves `running`. A turn already in flight when this
  // plugin loads therefore never reports itself, which is why disabling and
  // re-enabling the plugin left the light breathing (idle) while agents were
  // really working. The turn boundary is part of the committed Session log, so
  // read it once at startup: an open turn means running.
  function resyncRunningSessions() {
    let sessions
    let agents
    try {
      sessions = ctx.get('sessions')
    } catch {
      sessions = undefined
    }
    try {
      agents = ctx.get('agents')
    } catch {
      agents = undefined
    }
    if (sessions === undefined || typeof sessions.list !== 'function') {
      trace('status', 'startup', 'recover-unavailable', 'sessions=absent')
      return
    }
    if (agents === undefined || typeof agents.turnBoundaryOf !== 'function') {
      trace('status', 'startup', 'recover-unavailable', 'agents=absent')
      return
    }
    let list
    try {
      list = sessions.list()
    } catch {
      return
    }
    if (!Array.isArray(list)) return
    let recovered = 0
    for (const session of list) {
      const id = String(session.id)
      // Only a session with a LIVE agent can be running: a turn left open by a
      // crash is not work in progress, and counting it would pin the light at
      // "running" until that session is opened again.
      let live = false
      try {
        live = agents.get(id) !== undefined
      } catch {
        live = false
      }
      if (!live) continue
      let boundary
      try {
        boundary = agents.turnBoundaryOf(session)
      } catch {
        continue
      }
      const openStart = boundary ? boundary.openTurnStartSeq : null
      if (openStart === null || openStart === undefined) continue
      if (!runningSessions.has(id)) {
        runningSessions.add(id)
        recovered += 1
      }
      sawWork = true
    }
    trace('status', 'startup', 'recover-running', 'sessions=' + list.length + ' added=' + recovered + ' total=' + runningSessions.size)
    recompute()
  }

  // Recover cards that were already open before this plugin loaded. Without it
  // a reload silently drops a pending question and the light falls back to
  // green/idle even though the UI is still showing a card.
  //
  // This runs ONCE, not on a timer: after startup the waterfall listeners below
  // are the authoritative source, so polling would only burn CPU and memory on
  // every session without adding information.
  try {
    resyncOpenQuestions()
  } catch (error) {
    trace('waiting', 'projection', 'startup-failed', String(error && error.message ? error.message : error))
  }

  // Same idea for runs: adopt what is already in flight at load time.
  try {
    resyncRunningSessions()
  } catch (error) {
    trace('status', 'startup', 'replace-failed', String(error && error.message ? error.message : error))
  }

  // ---- HTTP API ----------------------------------------------------------
  const disposeRoute = ctx.webServer.register({
    kind: 'exact',
    path: API_PATH,
    // Newer DSH made the Web server authenticate every route by default
    // ('required'), which answered this plugin's own polling — and the desktop
    // window's — with 401 unauthorized. 'anonymous' opts out and keeps the old
    // behaviour; isTrustedRequest below still enforces loopback + same-origin,
    // and every mutating POST must carry the request header. Older releases
    // ignore the unknown field.
    auth: 'anonymous',
    handler: async (request, response) => {
      if (disposed || !isTrustedRequest(request)) {
        sendJson(response, 403, { ok: false, error: 'forbidden' })
        return
      }
      const method = request.method
      // Diagnostics are opt-in: `?trace=1` adds the transition ring buffer that
      // neither the desktop window nor the settings page consumes.
      const wantsTrace = typeof request.url === 'string' && /[?&]trace=1(?:&|$)/.test(request.url)
      if (method === 'GET' || method === 'HEAD') {
        sendJson(response, 200, snapshot(wantsTrace), method !== 'HEAD')
        return
      }
      if (method !== 'POST') {
        response.writeHead(405, { allow: 'GET, HEAD, POST' })
        response.end()
        return
      }
      if (readHeader(request, REQUEST_HEADER) !== '1') {
        sendJson(response, 403, { ok: false, error: 'forbidden' })
        return
      }
      const body = await readJsonBody(request)
      if (disposed) return sendJson(response, 403, { ok: false, error: 'forbidden' })
      if (!body.ok) {
        sendJson(response, body.status, {
          ok: false,
          error: body.status === 413 ? 'body-too-large' : 'invalid-body',
        })
        return
      }
      const action = body.value.action
      try {
        if (action === 'settings') {
          await persistSettings(body.value.settings)
          // [fix #11] 文件替换期间可能已卸载，此时只返回保存结果。
          if (disposed) return sendJson(response, 200, snapshot(wantsTrace))
          if (doneActive) scheduleDone()
          if (errorActive) scheduleError()
          if (previewState !== null) setPreview(previewState)
          bump()
        } else if (action === 'preview') {
          const requested = body.value.state
          if (requested === null || STATES.indexOf(requested) >= 0) {
            setPreview(requested)
            bump()
          } else {
            sendJson(response, 400, { ok: false, error: 'invalid-state' })
            return
          }
        } else if (action === 'clearError') {
          errorActive = false
          clearErrorTimer()
          recompute()
          bump()
        } else if (action === 'open') {
          // The desktop window's double-click. Resolve it against the CURRENT
          // light colour and publish the result for the page to act on.
          requestOpen()
          sendJson(response, 200, snapshot(wantsTrace))
          return
        } else if (action === 'ack' || action === 'focus') {
          // The user clicked somewhere in the DSH page: a "done" light that was
          // waiting for attention has now been seen, so retire it. 'focus' is
          // kept as an alias so a stale cached client keeps working.
          if (doneActive) {
            doneActive = false
            clearDoneTimer()
            recompute()
            bump()
          }
        } else if (action === 'pending') {
          // The Web client reports how many sessions are showing a pending
          // interaction. That surface sees cards the Host cannot: one raised
          // before this plugin loaded, or one whose agent has already stopped
          // and left the card behind. The projection cannot answer either
          // question because it only folds committed events.
          const raw = body.value.count
          const count = Number.isFinite(Number(raw)) ? Math.max(0, Math.floor(Number(raw))) : 0
          if (count !== clientPending) {
            trace('waiting', 'client', 'pending', 'from=' + clientPending + ' to=' + count)
            clientPending = count
            syncWaiting()
            // The client is the only side that can see a card raised before this
            // plugin loaded and then answered. When it reports nothing pending
            // while we still count a recovered card, re-read the projection so
            // the amber light can actually go out.
            if (count === 0 && recoveredWaiting > 0) {
              try {
                resyncOpenQuestions()
              } catch (error) {
                trace('waiting', 'projection', 'resync-failed', String(error && error.message ? error.message : error))
              }
            }
          }
          // Same idea for running sessions: a turn that was already in flight
          // when the plugin loaded never re-emits running=true, so adopt the
          // client's view instead of waiting for an event that will not come.
          const reported = Array.isArray(body.value.running) ? body.value.running : null
          if (reported !== null) {
            const next = new Set(reported.map((id) => String(id)))
            let changed = next.size !== clientRunning.size
            if (!changed) {
              for (const id of next) if (!clientRunning.has(id)) { changed = true; break }
            }
            if (changed) {
              trace('status', 'client', 'running', 'from=' + clientRunning.size + ' to=' + next.size)
              const previous = clientRunning
              clientRunning = next
              syncRunning(previous)
            }
          }
          // Opening the failed session acknowledges its red light.
          if (body.value.viewing !== undefined) {
            acknowledgeError(body.value.viewing)
          }
        } else {
          sendJson(response, 400, { ok: false, error: 'unsupported-action' })
          return
        }
        sendJson(response, 200, snapshot(wantsTrace))
      } catch (error) {
        ctx.logger?.warn?.(`dsh-status-light: request failed: ${String(error)}`)
        sendJson(response, 500, { ok: false, error: 'write-failed' })
      }
    },
  })

  disposers.push(disposeRoute)
  syncWindow()
  return dispose

  // [fix #11] effect 和返回值共用一次清理，先停定时器，再等写入和窗口清理结束。
  function dispose() {
    if (disposed) return disposal
    disposed = true
    clearPreviewTimer()
    clearDoneTimer()
    clearErrorTimer()
    disposal = Promise.all([windowController?.stop(), persistChain.catch(() => {})]).then(() => {})
    for (const unregister of disposers) {
      try {
        if (typeof unregister === 'function') unregister()
      } catch {
        // Ignore teardown failures during unload.
      }
    }
    return disposal
  }
}
