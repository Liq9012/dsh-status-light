window.__ModuleLoader__.load({
  id: '@local/dsh-status-light',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const NS = 'dsh-status-light'
    const API = '/api/dsh-status-light/state'
    const REQUEST_HEADER = 'x-dsh-status-light-request'
    const POLL_MS = 600

    const STATES = ['idle', 'running', 'done', 'waiting', 'error']
    const SIZES = ['small', 'medium', 'large']
    const LAYOUTS = ['vertical', 'horizontal']
    const BRIGHTNESS = ['low', 'medium', 'high']
    const GLOW_LEVELS = ['off', 'low', 'high']
    // 10% per step: the dropdown keeps the body visible at every choice while
    // still letting the user dim it right down.
    const OPACITY_STEPS = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
    // -1 holds the green blink until the DSH window regains focus, so a
    // completion can never scroll past unseen.
    const DONE_HOLD_OPTIONS = [-1, 0, 3000, 10000, 30000]
    // Idle breathing cycle presets: brisk / standard / slow.
    const BREATH_OPTIONS = [2000, 3000, 5000]

    const ZH = {
      'panel.title': '运行状态灯',
      'panel.subtitle': 'Windows 桌面显示一个置顶的红绿灯窗口，状态自动跟随会话运行、完成、等待确认与报错切换。',
      'panel.sectionDisplay': '显示设置',
      'panel.sectionTiming': '灯效参数',
      'panel.sectionLegend': '灯效说明',
      'panel.legendHint': '点击任一灯效即可在桌面红绿灯上模拟显示。',
      'panel.legendSimulate': '在桌面窗口模拟此灯效',
      'panel.legendRestore': '恢复自动',
      'panel.legendRestoreHint': '恢复自动状态，跟随真实运行状态',
      'panel.size': '尺寸',
      'panel.layout': '布局',
      'panel.layoutVertical': '纵向',
      'panel.layoutHorizontal': '横向',
      'panel.opacity': '不透明度（红绿灯主体）',
      'panel.brightness': '亮度',
      'panel.glow': '光晕',
      'glow.low': '弱',
      'glow.high': '强',
      'glow.off': '关',
      'brightness.low': '低',
      'brightness.medium': '中',
      'brightness.high': '高',
      'panel.chaseMs': '跑马灯周期（毫秒）',
      'panel.blinkMs': '闪烁间隔（毫秒）',
      'panel.breathMs': '呼吸周期',
      'breath.2000': '快（2 秒）',
      'breath.3000': '标准（3 秒）',
      'breath.5000': '慢（5 秒）',
      'panel.doneHoldMs': '「完成」保持时长',
      'panel.doneHoldFocus': '直到 DSH 窗口重新聚焦',
      'panel.doneHoldNever': '立即结束',
      'panel.errorHoldMs': '「报错」保持时长（毫秒，0 = 持续到下次任务或手动清除）',
      'panel.loadFailed': '无法连接状态服务，请重试。',
      'panel.saveFailed': '操作失败，请重试。',
      'panel.retry': '重试',
      'state.idle': '空闲',
      'state.running': '任务执行中',
      'state.done': '任务完成',
      'state.waiting': '等待用户确认',
      'state.error': '报错 / 任务中断',
      'legend.idle': '三灯呼吸',
      'legend.running': '红黄绿跑马灯',
      'legend.done': '绿灯闪烁',
      'legend.waiting': '黄灯闪烁',
      'legend.error': '红灯闪烁',
      'size.small': '小',
      'size.medium': '中',
      'size.large': '大',
    }

    const EN = {
      'panel.title': 'Agent status light',
      'panel.subtitle': 'Shows an always-on-top traffic-light window on the Windows desktop; the state follows session running, done, waiting-for-confirmation and error automatically.',
      'panel.sectionDisplay': 'Display',
      'panel.sectionTiming': 'Light timing',
      'panel.sectionLegend': 'Light effects',
      'panel.legendHint': 'Click any effect to simulate it on the desktop traffic light.',
      'panel.legendSimulate': 'Simulate this effect on the desktop window',
      'panel.legendRestore': 'Resume auto',
      'panel.legendRestoreHint': 'Return to the real run state',
      'panel.size': 'Size',
      'panel.layout': 'Layout',
      'panel.layoutVertical': 'Vertical',
      'panel.layoutHorizontal': 'Horizontal',
      'panel.opacity': 'Opacity (traffic-light body)',
      'panel.brightness': 'Brightness',
      'panel.glow': 'Glow',
      'glow.low': 'Low',
      'glow.high': 'High',
      'glow.off': 'Off',
      'brightness.low': 'Low',
      'brightness.medium': 'Medium',
      'brightness.high': 'High',
      'panel.chaseMs': 'Chase cycle (ms)',
      'panel.blinkMs': 'Blink interval (ms)',
      'panel.breathMs': 'Breathing cycle',
      'breath.2000': 'Fast (2s)',
      'breath.3000': 'Standard (3s)',
      'breath.5000': 'Slow (5s)',
      'panel.doneHoldMs': 'Done light holds',
      'panel.doneHoldFocus': 'Until the DSH window regains focus',
      'panel.doneHoldNever': 'Clear immediately',
      'panel.errorHoldMs': 'Error hold (ms, 0 = until next task or manual clear)',
      'panel.loadFailed': "Couldn't reach the state service. Try again.",
      'panel.saveFailed': 'The operation failed. Try again.',
      'panel.retry': 'Retry',
      'state.idle': 'Idle',
      'state.running': 'Running',
      'state.done': 'Done',
      'state.waiting': 'Waiting for confirmation',
      'state.error': 'Error / interrupted',
      'legend.idle': 'All three breathing',
      'legend.running': 'Red-yellow-green chase',
      'legend.done': 'Green blink',
      'legend.waiting': 'Yellow blink',
      'legend.error': 'Red blink',
      'size.small': 'Small',
      'size.medium': 'Medium',
      'size.large': 'Large',
    }

    // Artwork-only lamp colors (not theme tokens). Everything else uses --dsw-alias-*.
    const CSS = `
.dshsl-root{--dshsl-green:#3a9d5d;--dshsl-yellow:#e0a046;--dshsl-red:#e05555;--dshsl-off:rgba(127,127,127,.22);--dshsl-chase:400ms;--dshsl-blink:500ms;--dshsl-fs:var(--dsh-content-font-size,14px);--dshsl-glow:6px}
body[data-ds-dark-theme] .dshsl-root{--dshsl-green:#57c37d;--dshsl-yellow:#f0b45c;--dshsl-red:#f07070}

/* ---- traffic light ---- */
.dshsl-light{display:inline-flex;align-items:center;gap:8px}
.dshsl-housing{box-sizing:border-box;display:flex;flex-direction:column;align-items:center;width:var(--dshsl-short);border-radius:999px;background:#2b2f36;border:1px solid #4a505a;box-shadow:var(--dsw-shadow-lv2,0 6px 18px rgba(0,0,0,.24))}
.dshsl-horizontal .dshsl-housing{flex-direction:row;width:auto;height:var(--dshsl-short)}
.dshsl-lamp{display:block;border-radius:50%;background:var(--dshsl-off);box-shadow:inset 0 0 3px rgba(0,0,0,.35)}
.dshsl-size-small .dshsl-housing{--dshsl-short:26px;padding:6px;gap:3px}
.dshsl-size-small .dshsl-lamp{width:12px;height:12px}
.dshsl-size-medium .dshsl-housing{--dshsl-short:34px;padding:7px;gap:4px}
.dshsl-size-medium .dshsl-lamp{width:17px;height:17px}
.dshsl-size-large .dshsl-housing{--dshsl-short:46px;padding:10px;gap:5px}
.dshsl-size-large .dshsl-lamp{width:24px;height:24px}
.dshsl-lamp-green{background:var(--dshsl-off)}
.dshsl-lamp-yellow{background:var(--dshsl-off)}
.dshsl-lamp-red{background:var(--dshsl-off)}

/* idle: all three breathe together (3s cycle, matching window.ps1's idle ramp) */
.dshsl-mode-idle .dshsl-lamp{animation:dshsl-breathe var(--dshsl-breath,3s) ease-in-out infinite}
.dshsl-mode-idle .dshsl-lamp-green,.dshsl-mode-running .dshsl-lamp-green{background:var(--dshsl-green);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-green)}
.dshsl-mode-idle .dshsl-lamp-yellow,.dshsl-mode-running .dshsl-lamp-yellow{background:var(--dshsl-yellow);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-yellow)}
.dshsl-mode-idle .dshsl-lamp-red,.dshsl-mode-running .dshsl-lamp-red{background:var(--dshsl-red);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-red)}
@keyframes dshsl-breathe{0%,100%{opacity:.2;filter:brightness(.55)}50%{opacity:1;filter:brightness(1.12)}}

/* Approximate the desktop cosine with peaks at 0, 1/3 and 2/3 of chaseMs. */
.dshsl-mode-running .dshsl-lamp{animation:dshsl-chase var(--dshsl-chase) cubic-bezier(.37,0,.63,1) infinite}
.dshsl-mode-running .dshsl-lamp-yellow{animation-delay:calc(var(--dshsl-chase) * -2 / 3)}
.dshsl-mode-running .dshsl-lamp-green{animation-delay:calc(var(--dshsl-chase) / -3)}
@keyframes dshsl-chase{0%,100%{opacity:1}50%{opacity:0}}

/* blink effects: one animation cycle = on + off, i.e. 2 x blinkMs, which is
   exactly the desktop window's period. */
.dshsl-mode-done .dshsl-lamp-green{animation:dshsl-blink-g calc(var(--dshsl-blink) * 2) steps(1,end) infinite}
.dshsl-mode-error .dshsl-lamp-red{animation:dshsl-blink-r calc(var(--dshsl-blink) * 2) steps(1,end) infinite}
@keyframes dshsl-blink-g{0%,49%{background:var(--dshsl-green);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-green)}50%,100%{background:var(--dshsl-off);box-shadow:none}}
@keyframes dshsl-blink-r{0%,49%{background:var(--dshsl-red);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-red)}50%,100%{background:var(--dshsl-off);box-shadow:none}}

/* waiting: yellow blink, same cadence as done/error (one cycle = 2 x blinkMs) */
.dshsl-mode-waiting .dshsl-lamp-yellow{animation:dshsl-blink-y calc(var(--dshsl-blink) * 2) steps(1,end) infinite}
@keyframes dshsl-blink-y{0%,49%{background:var(--dshsl-yellow);box-shadow:0 0 var(--dshsl-glow) var(--dshsl-yellow)}50%,100%{background:var(--dshsl-off);box-shadow:none}}

@media (prefers-reduced-motion: reduce){
  .dshsl-mode-idle .dshsl-lamp{animation:none;opacity:1;filter:none}
  .dshsl-mode-running .dshsl-lamp{animation:none}
  .dshsl-mode-done .dshsl-lamp-green,.dshsl-mode-error .dshsl-lamp-red,.dshsl-mode-waiting .dshsl-lamp-yellow{animation:none;background:var(--dshsl-yellow)}
  .dshsl-mode-done .dshsl-lamp-green{background:var(--dshsl-green)}
  .dshsl-mode-error .dshsl-lamp-red{background:var(--dshsl-red)}
}

/* ---- settings page ---- */
.dshsl-page{box-sizing:border-box;display:flex;flex-direction:column;gap:18px;width:100%;height:100%;min-height:0;overflow:auto;padding:clamp(16px,2.4vw,32px) clamp(16px,3vw,40px);color:var(--dsw-alias-label-primary,#1f1f1f);font-size:var(--dshsl-fs);line-height:1.55}
.dshsl-page *,.dshsl-page *::before,.dshsl-page *::after{box-sizing:border-box}
.dshsl-head{display:flex;flex-direction:column;gap:3px}
.dshsl-title{margin:0;font-size:calc(var(--dshsl-fs) + 6px);font-weight:600;line-height:1.3}
.dshsl-subtitle{margin:0;color:var(--dsw-alias-label-secondary,#666);font-size:calc(var(--dshsl-fs) - 1px)}
.dshsl-banner{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:8px 12px;border:1px solid var(--dsw-alias-state-error-primary,#e05555);border-radius:8px;background:var(--dsw-alias-bg-layer-1,#fff);color:var(--dsw-alias-state-error-primary,#e05555);font-size:calc(var(--dshsl-fs) - 1px)}
.dshsl-banner-ok{border-color:var(--dsw-alias-state-success-primary,#3a9d5d);color:var(--dsw-alias-state-success-primary,#3a9d5d)}
.dshsl-banner-close{border:0;background:transparent;color:inherit;cursor:pointer;font-family:inherit;font-size:inherit}
.dshsl-card{border:1px solid var(--dsw-alias-border-l1,#e3e3e3);border-radius:10px;background:var(--dsw-alias-bg-layer-1,#fff);padding:16px 18px;display:flex;flex-direction:column;gap:14px}
.dshsl-card-title{margin:0;font-size:var(--dshsl-fs);font-weight:600}
.dshsl-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px 20px}
@media (max-width:640px){.dshsl-grid{grid-template-columns:1fr}}
.dshsl-field{display:flex;flex-direction:column;gap:4px;min-width:0}
.dshsl-label{font-size:calc(var(--dshsl-fs) - 2px);color:var(--dsw-alias-label-secondary,#666)}
.dshsl-input,.dshsl-select{box-sizing:border-box;width:100%;min-width:0;padding:6px 9px;border:1px solid var(--dsw-alias-border-l2,#c9c9c9);border-radius:7px;background:var(--dsw-alias-bg-base,#fff);color:var(--dsw-alias-label-primary,#1f1f1f);font-family:inherit;font-size:calc(var(--dshsl-fs) - 1px);line-height:1.45;outline:none}
.dshsl-input:focus,.dshsl-select:focus{border-color:var(--dsw-alias-brand-primary,#247bbf);box-shadow:0 0 0 2px rgba(36,123,191,.15)}
.dshsl-input::placeholder{color:var(--dsw-alias-label-secondary,#aaa)}
.dshsl-hint{margin:2px 0 0;font-size:calc(var(--dshsl-fs) - 3px);color:var(--dsw-alias-label-secondary,#888)}
.dshsl-seg{display:inline-flex;width:max-content;border:1px solid var(--dsw-alias-border-l2,#c9c9c9);border-radius:7px;overflow:hidden}
.dshsl-seg-btn{padding:5px 14px;border:0;border-left:1px solid var(--dsw-alias-border-l2,#c9c9c9);background:var(--dsw-alias-bg-layer-1,#fff);color:var(--dsw-alias-label-secondary,#666);font-family:inherit;font-size:calc(var(--dshsl-fs) - 1px);line-height:1.45;cursor:pointer}
.dshsl-seg-btn:first-child{border-left:0}
.dshsl-seg-btn:hover{background:var(--dsw-alias-bg-layer-2,#f2f2f2)}
.dshsl-seg-btn:focus-visible{outline:2px solid var(--dsw-alias-brand-primary,#247bbf);outline-offset:-2px}
.dshsl-seg-on{background:var(--dsw-alias-brand-primary,#247bbf);color:#fff}
.dshsl-legend{display:flex;flex-wrap:wrap;gap:8px;margin:0;padding:0;list-style:none}
.dshsl-legend li{display:flex}
.dshsl-legend-item{display:inline-flex;align-items:center;gap:8px;padding:8px 10px;border:1px solid var(--dsw-alias-border-l1,#e3e3e3);border-radius:8px;background:var(--dsw-alias-bg-base,#fafafa);color:inherit;font-family:inherit;font-size:calc(var(--dshsl-fs) - 1px);line-height:1.4;cursor:pointer;transition:border-color .12s ease,background-color .12s ease}
.dshsl-legend-item:hover{border-color:var(--dsw-alias-brand-primary,#247bbf);background:var(--dsw-alias-bg-layer-2,#f2f2f2)}
.dshsl-legend-item:focus-visible{outline:2px solid var(--dsw-alias-brand-primary,#247bbf);outline-offset:1px}
.dshsl-legend-on{border-color:var(--dsw-alias-brand-primary,#247bbf);box-shadow:0 0 0 1px var(--dsw-alias-brand-primary,#247bbf) inset}
.dshsl-noglow .dshsl-lamp{box-shadow:none!important}
.dshsl-legend-reset{align-self:center;color:var(--dsw-alias-label-secondary,#666)}
.dshsl-legend-reset.dshsl-legend-on{color:var(--dsw-alias-brand-primary,#247bbf)}
.dshsl-legend-text{color:var(--dsw-alias-label-secondary,#666)}
`

    function TrafficLight(props) {
      const state = STATES.indexOf(props.state) >= 0 ? props.state : 'idle'
      const settings = props.settings || {}
      const size = SIZES.indexOf(settings.size) >= 0 ? settings.size : 'medium'
      const style = {
        '--dshsl-chase': (Number(settings.chaseMs) || 400) + 'ms',
        '--dshsl-blink': (Number(settings.blinkMs) || 500) + 'ms',
        '--dshsl-breath': (Number(settings.breathMs) || 3000) + 'ms',
        '--dshsl-glow':
          ({ off: '0px', low: '4px' }[settings.glow] || '6px'),
      }
      return h(
        'div',
        {
          className:
            'dshsl-root dshsl-light dshsl-size-' + size + ' dshsl-mode-' + state +
            (settings.layout === 'horizontal' ? ' dshsl-horizontal' : '') +
            (settings.glow === 'off' ? ' dshsl-noglow' : ''),
          style,
          role: 'img',
          'aria-label': props.label || state,
        },
        h(
          'div',
          { className: 'dshsl-housing', 'aria-hidden': true },
          h('span', { className: 'dshsl-lamp dshsl-lamp-red' }),
          h('span', { className: 'dshsl-lamp dshsl-lamp-yellow' }),
          h('span', { className: 'dshsl-lamp dshsl-lamp-green' }),
        ),
        props.children || null,
      )
    }

    function StatusIcon(props) {
      const size = props && typeof props.size === 'number' ? props.size : 18
      const active = props && props.active === true
      return h(
        'svg',
        {
          width: size,
          height: size,
          viewBox: '0 0 24 24',
          fill: 'none',
          stroke: 'currentColor',
          strokeWidth: active ? 2 : 1.6,
          'aria-hidden': true,
          focusable: 'false',
          style: { display: 'block' },
        },
        h('rect', { x: 6, y: 2, width: 12, height: 20, rx: 4 }),
        h('circle', { cx: 12, cy: 7, r: 2, fill: '#e05555', stroke: 'none' }),
        h('circle', { cx: 12, cy: 12, r: 2, fill: '#e0a046', stroke: 'none' }),
        h('circle', { cx: 12, cy: 17, r: 2, fill: '#3a9d5d', stroke: 'none' }),
      )
    }

    // ---- shared snapshot store --------------------------------------------
    function createStore() {
      let snapshot = {
        state: 'idle',
        settings: {
          position: 'bottom-right',
          size: 'medium',
          layout: 'vertical',
          chaseMs: 400,
          blinkMs: 500,
          breathMs: 3000,
          doneHoldMs: -1,
          errorHoldMs: 0,
          opacity: 1,
          brightness: 'medium',
          previewTimeoutMs: 8000,
        },
        previewState: null,
        settingsRevision: 0,
        revision: 0,
        // Double-click handshake with the desktop window. `openRevision` counts
        // requests; `openRequest` says which session the click meant (null =
        // just show the app). Each new revision is acted on exactly once.
        openRevision: 0,
        openRequest: null,
      }
      let error = null
      let lastKey = ''
      const listeners = new Set()
      let inFlight = false
      // Consumers of open requests. A request is dispatched at most once because
      // takeOpenRequest only runs on a strict openRevision increase.
      let openHandlers = []
      // Highest open counter this page has already processed. null until the
      // first successful poll, so a page that loads while the counter is already
      // nonzero does not fire a stale request.
      let lastOpenRevision = null
      function takeOpenRequest(request) {
        // Handlers stay registered: this is a plain pub-sub dispatch. Each
        // request is still delivered exactly once because takeOpenRequest only
        // runs on a strict openRevision increase; clearing the list here (an
        // earlier version) would unregister the page's only navigator and every
        // double-click after the first would silently do nothing.
        for (const fn of openHandlers) {
          try {
            fn(request)
          } catch {
            // A failing navigator must not break polling.
          }
        }
      }

      function notify() {
        for (const fn of listeners) {
          try {
            fn()
          } catch {
            // A broken subscriber must not stop the poller.
          }
        }
      }

      async function poll() {
        if (inFlight) return
        inFlight = true
        try {
          const response = await fetch(API, { cache: 'no-store' })
          const payload = await response.json()
          if (!response.ok || payload === null || payload.ok !== true) throw new Error('http-' + response.status)
          const prev = snapshot
          const openRev = Number(payload.openRevision) || 0
          snapshot = {
            state: STATES.indexOf(payload.state) >= 0 ? payload.state : 'idle',
            settings: { ...prev.settings, ...(payload.settings || {}) },
            previewState: STATES.indexOf(payload.previewState) >= 0 ? payload.previewState : null,
            settingsRevision: Number(payload.settingsRevision) || 0,
            revision: Number(payload.revision) || 0,
            openRevision: openRev,
            openRequest: payload.openRequest && typeof payload.openRequest === 'object' ? payload.openRequest : null,
          }
          const hadError = error === true
          error = null
          const key = snapshot.state + '|' + snapshot.settingsRevision + '|' + snapshot.revision
          // Notify on a state change OR on recovery: the error banner reads the
          // same store, and a connection that heals without a state change
          // would otherwise leave the banner stuck on screen.
          if (key !== lastKey || hadError) {
            lastKey = key
            notify()
          }
          // A new open counter means the desktop window was double-clicked while
          // this page was running. Honour it only on a strict increase: the first
          // poll after a refresh sees the current value and must not replay an
          // old request.
          if (lastOpenRevision === null) lastOpenRevision = openRev
          if (openRev > lastOpenRevision) {
            lastOpenRevision = openRev
            takeOpenRequest(snapshot.openRequest)
          } else if (openRev < lastOpenRevision) {
            lastOpenRevision = openRev
          }
        } catch {
          if (error === null) {
            error = true
            notify()
          }
        } finally {
          inFlight = false
        }
      }

      async function post(body) {
        const response = await fetch(API, {
          method: 'POST',
          cache: 'no-store',
          headers: { 'content-type': 'application/json', [REQUEST_HEADER]: '1' },
          body: JSON.stringify(body),
        })
        const payload = await response.json()
        if (!response.ok || payload === null || payload.ok !== true) {
          throw new Error((payload && payload.error) || 'http-' + response.status)
        }
        await poll()
        return payload
      }

      function subscribe(fn) {
        listeners.add(fn)
        return () => listeners.delete(fn)
      }

      return {
        getSnapshot: () => snapshot,
        getError: () => error,
        subscribe,
        poll,
        post,
        // Register a consumer for double-click requests. Returns an unsubscribe.
        onOpen: (fn) => {
          openHandlers.push(fn)
          return () => {
            openHandlers = openHandlers.filter((item) => item !== fn)
          }
        },
      }
    }

    function useStore(store) {
      // The state update is the entire point: a changed counter re-renders the
      // panel, whose body then reads the store snapshot directly.
      const [, setTick] = React.useState(0)
      React.useEffect(() => store.subscribe(() => setTick((n) => n + 1)), [store])
      return { snapshot: store.getSnapshot(), error: store.getError() }
    }

    function installStyles(ctx) {
      ctx.effect(() => {
        const element = document.createElement('style')
        element.id = 'dsh-status-light-style'
        element.textContent = CSS
        const parent = document.head || document.documentElement
        if (parent) parent.appendChild(element)
        return () => {
          if (element.parentNode) element.parentNode.removeChild(element)
        }
      })
    }

    function registerLocales(ctx) {
      const snapshot = ctx.locale.getLocale()
      const definitions = snapshot && Array.isArray(snapshot.locales) ? snapshot.locales : []
      const registered = new Set()
      const register = (id) => {
        if (id === undefined || id === null || registered.has(id)) return
        const dictionary = String(id).toLowerCase().indexOf('zh') === 0 ? ZH : EN
        ctx.effect(() => ctx.locale.register(NS, id, dictionary))
        registered.add(id)
      }
      for (const definition of definitions) register(definition ? definition.id : undefined)
      if (registered.size === 0) {
        register('en')
        register('zh')
      }
      return ctx.locale.bind(NS)
    }

    return {
      // `uiSession` is deliberately NOT declared: newer DSH releases removed
      // that Client service, and a hard inject made the whole Client half fail
      // to load ("cannot get property uiSession.sessionStatus without inject").
      // The reporting effect below reaches it through the optional ctx.get, so
      // the page works on both the old service shape and the new one.
      inject: ['slots', 'locale'],
      apply(ctx) {
        const t = registerLocales(ctx)
        installStyles(ctx)
        const store = createStore()

        ctx.effect(() => {
          store.poll()
          const id = setInterval(() => store.poll(), POLL_MS)
          return () => clearInterval(id)
        })

        // ---- double-click on the desktop light ----
        // The Host resolves the click against the light colour and publishes the
        // target; opening it is a purely client-side navigation, so it must
        // happen here. A null target still means "show me the app": the page is
        // necessarily already visible for this code to run, so it focuses the
        // document instead of navigating anywhere.
        ctx.effect(() => {
          const off = store.onOpen((request) => {
            // ctx.get throws for a service this half did not inject, so the
            // lookup is guarded: a release without `uiWorkspace` must fall back
            // to the focus path instead of breaking the double-click.
            let workspace = null
            try {
              workspace = ctx.get('uiWorkspace')
            } catch {
              workspace = null
            }
            const sessionId = request && typeof request.sessionId === 'string' ? request.sessionId : null
            if (sessionId !== null && workspace && typeof workspace.openSession === 'function') {
              try {
                workspace.openSession(sessionId)
                return
              } catch {
                // Fall through to the generic focus path below.
              }
            }
            try {
              if (typeof document !== 'undefined' && typeof document.hasFocus === 'function' && !document.hasFocus()) {
                window.focus()
              }
            } catch {
              // Focus is best-effort only.
            }
          })
          return () => {
            if (typeof off === 'function') off()
          }
        })

        // Older DSH releases exposed a Client service `uiSession`, whose
        // sessionStatus store let this half adopt a card that was already open
        // before the Host loaded (a waterfall listener only fires for requests
        // raised while it is registered, and the session projection folds
        // committed events only, so a pending question left no trace there).
        //
        // DSH 0.3 removed that service. It is NOT merely absent here: reading it
        // through ctx.get('uiSession') still throws "cannot get property
        // uiSession.sessionStatus without inject", which failed the whole Client
        // half. The Host's own api-session/status events remain the primary
        // channel, so this refinement is dropped rather than probed for.

        // A finished task keeps the green blink until the user actually
        // interacts with this page. Keying off focus alone was wrong: when the
        // window never lost focus during the run, no focus event follows, so
        // the light blinked until the user switched away and back. A real
        // click is the unambiguous "I have seen it" signal and works the same
        // whether this page was foreground or background at the time.
        ctx.effect(() => {
          let last = 0
          const ack = () => {
            // Collapse the burst of pointerdown/mousedown/click into one POST.
            const now = Date.now()
            if (now - last < 500) return
            last = now
            store.post({ action: 'ack' }).catch(() => {})
          }
          // pointerdown covers mouse, touch and pen; click alone would be
          // swallowed by drags and by elements calling preventDefault.
          window.addEventListener('pointerdown', ack, true)
          window.addEventListener('click', ack, true)
          return () => {
            window.removeEventListener('pointerdown', ack, true)
            window.removeEventListener('click', ack, true)
          }
        })

        // ---- settings page ----
        function SettingsPanel() {
          const { snapshot, error } = useStore(store)
          const settings = snapshot.settings
          const [notice, setNotice] = React.useState(null)
          const pending = React.useRef(null)
          const timer = React.useRef(null)

          // A settings file written by another version can hold a value that is
          // not one of the presets (e.g. breathMs 4000). Binding such a value to
          // a <select> makes the control render with nothing selected, so show the
          // nearest preset instead; the stored value is left untouched until the
          // user actually changes it.
          const nearest = (value, options) => {
            const n = Number(value)
            if (!Number.isFinite(n)) return options[0]
            let best = options[0]
            for (const option of options) {
              if (Math.abs(option - n) < Math.abs(best - n)) best = option
            }
            return best
          }

          // Every control writes straight through to the Host, coalescing rapid
          // changes (a slider drag) into one request.
          const applySetting = React.useCallback((patch) => {
            pending.current = { ...(pending.current || {}), ...patch }
            if (timer.current !== null) clearTimeout(timer.current)
            timer.current = setTimeout(async () => {
              const body = pending.current
              pending.current = null
              timer.current = null
              if (body === null) return
              try {
                await store.post({ action: 'settings', settings: body })
                setNotice(null)
              } catch {
                setNotice({ kind: 'error', text: t('panel.saveFailed') })
              }
            }, 120)
          }, [store, t])

          // Preview drives the real desktop window so the effect is judged at
          // actual size, not in a scaled-down swatch.
          const preview = React.useCallback(async (state) => {
            try {
              await store.post({ action: 'preview', state })
              setNotice(null)
            } catch {
              setNotice({ kind: 'error', text: t('panel.saveFailed') })
            }
          }, [store, t])

          React.useEffect(() => () => {
            if (timer.current !== null) clearTimeout(timer.current)
          }, [])

          const fieldNumber = (key, label, min, max) =>
            h(
              'label',
              { className: 'dshsl-field', key: 'field-' + key },
              h('span', { className: 'dshsl-label' }, label),
              h('input', {
                className: 'dshsl-input',
                type: 'number',
                min: String(min),
                max: String(max),
                step: '50',
                value: settings[key],
                onChange: (event) => {
                  if (event.target.value === '') return
                  applySetting({ [key]: Number(event.target.value) })
                },
              }),
            )

          const banner = error === true
            ? h(
                'div',
                { className: 'dshsl-banner', key: 'err' },
                h('span', null, t('panel.loadFailed')),
                h('button', { type: 'button', className: 'dshsl-banner-close', onClick: () => store.poll() }, t('panel.retry')),
              )
            : notice !== null
              ? h(
                  'div',
                  {
                    className: 'dshsl-banner' + (notice.kind === 'ok' ? ' dshsl-banner-ok' : ''),
                    key: 'notice',
                  },
                  h('span', null, notice.text),
                  h('button', {
                    type: 'button',
                    className: 'dshsl-banner-close',
                    onClick: () => setNotice(null),
                  }, '×'),
                )
              : null

          return h(
            'div',
            { className: 'dshsl-root dshsl-page' },
            h(
              'div',
              { className: 'dshsl-head' },
              h('h1', { className: 'dshsl-title' }, t('panel.title')),
              h('p', { className: 'dshsl-subtitle' }, t('panel.subtitle')),
            ),
            banner,

            // display settings - every control applies immediately
            h(
              'div',
              { className: 'dshsl-card' },
              h('h2', { className: 'dshsl-card-title' }, t('panel.sectionDisplay')),
              h(
                'div',
                { className: 'dshsl-grid' },
                h(
                  'div',
                  { className: 'dshsl-field' },
                  h(
                    'span',
                    { className: 'dshsl-label' },
                    t('panel.size'),
                  ),
                  h(
                    'div',
                    { className: 'dshsl-seg' },
                    SIZES.map((size) =>
                      h(
                        'button',
                        {
                          key: 'size-' + size,
                          type: 'button',
                          className: 'dshsl-seg-btn' + (settings.size === size ? ' dshsl-seg-on' : ''),
                          'aria-pressed': settings.size === size,
                          onClick: () => applySetting({ size }),
                        },
                        t('size.' + size),
                      ),
                    ),
                  ),
                ),
                h(
                  'div',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.layout')),
                  h(
                    'div',
                    { className: 'dshsl-seg' },
                    LAYOUTS.map((layout) =>
                      h(
                        'button',
                        {
                          key: 'layout-' + layout,
                          type: 'button',
                          className: 'dshsl-seg-btn' + (settings.layout === layout ? ' dshsl-seg-on' : ''),
                          'aria-pressed': settings.layout === layout,
                          onClick: () => applySetting({ layout }),
                        },
                        t(layout === 'vertical' ? 'panel.layoutVertical' : 'panel.layoutHorizontal'),
                      ),
                    ),
                  ),
                ),
                h(
                  'div',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.brightness')),
                  h(
                    'div',
                    { className: 'dshsl-seg' },
                    BRIGHTNESS.map((level) =>
                      h(
                        'button',
                        {
                          key: 'bright-' + level,
                          type: 'button',
                          className: 'dshsl-seg-btn' + (settings.brightness === level ? ' dshsl-seg-on' : ''),
                          'aria-pressed': settings.brightness === level,
                          onClick: () => applySetting({ brightness: level }),
                        },
                        t('brightness.' + level),
                      ),
                    ),
                  ),
                ),
                h(
                  'div',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.glow')),
                  h(
                    'div',
                    { className: 'dshsl-seg' },
                    GLOW_LEVELS.map((level) =>
                      h(
                        'button',
                        {
                          key: 'glow-' + level,
                          type: 'button',
                          className:
                            'dshsl-seg-btn' +
                            ((settings.glow || 'high') === level ? ' dshsl-seg-on' : ''),
                          'aria-pressed': (settings.glow || 'high') === level,
                          onClick: () => applySetting({ glow: level }),
                        },
                        t('glow.' + level),
                      ),
                    ),
                  ),
                ),
                h(
                  'label',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.opacity')),
                  h(
                    'select',
                    {
                      className: 'dshsl-select',
                      value: String(nearest(Math.round((Number(settings.opacity) || 0) * 100), OPACITY_STEPS)),
                      onChange: (event) => applySetting({ opacity: Number(event.target.value) / 100 }),
                    },
                    OPACITY_STEPS.map((pct) =>
                      h('option', { key: 'op-' + pct, value: String(pct) }, pct + '%'),
                    ),
                  ),
                ),
              ),
              h('h2', { className: 'dshsl-card-title' }, t('panel.sectionTiming')),
              h(
                'div',
                { className: 'dshsl-grid' },
                fieldNumber('chaseMs', t('panel.chaseMs'), 200, 2000),
                fieldNumber('blinkMs', t('panel.blinkMs'), 200, 2000),
                h(
                  'label',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.breathMs')),
                  h(
                    'select',
                    {
                      className: 'dshsl-select',
                      value: String(nearest(settings.breathMs, BREATH_OPTIONS)),
                      onChange: (event) => applySetting({ breathMs: Number(event.target.value) }),
                    },
                    BREATH_OPTIONS.map((ms) =>
                      h('option', { key: 'br-' + ms, value: String(ms) }, t('breath.' + ms)),
                    ),
                  ),
                ),
                h(
                  'label',
                  { className: 'dshsl-field' },
                  h('span', { className: 'dshsl-label' }, t('panel.doneHoldMs')),
                  h(
                    'select',
                    {
                      className: 'dshsl-select',
                      value: String(nearest(settings.doneHoldMs, DONE_HOLD_OPTIONS)),
                      onChange: (event) => applySetting({ doneHoldMs: Number(event.target.value) }),
                    },
                    DONE_HOLD_OPTIONS.map((value) =>
                      h(
                        'option',
                        { key: 'dh-' + value, value: String(value) },
                        value < 0 ? t('panel.doneHoldFocus') : (value === 0 ? t('panel.doneHoldNever') : (value / 1000) + 's'),
                      ),
                    ),
                  ),
                ),
                fieldNumber('errorHoldMs', t('panel.errorHoldMs'), 0, 60000),
              ),
            ),

            // legend - each row previews its effect on the real desktop window
            h(
              'div',
              { className: 'dshsl-card' },
              h('h2', { className: 'dshsl-card-title' }, t('panel.sectionLegend')),
              h('p', { className: 'dshsl-hint' }, t('panel.legendHint')),
              h(
                'ul',
                { className: 'dshsl-legend' },
                STATES.map((state) =>
                  h(
                    'li',
                    { key: 'legend-' + state },
                    h(
                      'button',
                      {
                        type: 'button',
                        className: 'dshsl-legend-item' + (snapshot.previewState === state ? ' dshsl-legend-on' : ''),
                        title: t('panel.legendSimulate'),
                        'aria-pressed': snapshot.previewState === state,
                        onClick: () => preview(state),
                      },
                      h(TrafficLight, { state, settings: { ...settings, size: 'small' }, label: t('state.' + state) }),
                      h(
                        'span',
                        null,
                        h('strong', null, t('state.' + state)),
                        h('span', { className: 'dshsl-legend-text' }, ' · ' + t('legend.' + state)),
                      ),
                    ),
                  ),
                ),
                h(
                  'li',
                  { key: 'legend-reset' },
                  h(
                    'button',
                    {
                      type: 'button',
                      className: 'dshsl-legend-item dshsl-legend-reset' + (snapshot.previewState === null ? ' dshsl-legend-on' : ''),
                      title: t('panel.legendRestoreHint'),
                      'aria-pressed': snapshot.previewState === null,
                      onClick: () => preview(null),
                    },
                    h('span', null, t('panel.legendRestore')),
                  ),
                ),
              ),
            ),
          )
        }

        // ---- slot registrations ----
        ctx.effect(() =>
          ctx.slots.inject('sidebar.panellist', () =>
            ctx.slots.register(
              {
                name: 'sidebar.panellist',
                id: 'status-light',
                order: 60,
                label: () => t('panel.title'),
              },
              StatusIcon,
            ),
          ),
        )

        ctx.effect(() =>
          ctx.slots.inject('main', () =>
            ctx.slots.register({ name: 'main', key: 'status-light' }, SettingsPanel),
          ),
        )

      },
    }
  },
})
