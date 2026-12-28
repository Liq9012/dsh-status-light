window.__ModuleLoader__.load({
  id: '@liq9012/dsh-status-light',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const NS = 'dsh-status-light'
    const API = '/api/dsh-status-light/state'
    const REQUEST_HEADER = 'x-dsh-status-light-request'
    const POLL_MS = 600
    const POLL_TIMEOUT_MS = 5000

    const STATES = ['idle', 'running', 'done', 'waiting', 'error']
    const SIZES = ['small', 'medium', 'large']
    const LAYOUTS = ['vertical', 'horizontal']
    const BRIGHTNESS = ['low', 'medium', 'high']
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
      'panel.subtitle': '桌面红绿灯始终置顶，自动跟随当前会话的运行状态。',
      'panel.sectionDisplay': '显示设置',
      'panel.sectionTiming': '灯效参数',
      'panel.sectionLegend': '灯效说明',
      'panel.legendHint': '点击下方状态，在桌面红绿灯上预览灯效。',
      'panel.previewing': '正在预览',
      'panel.automatic': '自动跟随',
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
      'panel.chaseMs': '跑马灯周期',
      'panel.blinkMs': '闪烁间隔',
      'panel.milliseconds': '毫秒',
      'panel.breathMs': '呼吸周期',
      'breath.2000': '快（2 秒）',
      'breath.3000': '标准（3 秒）',
      'breath.5000': '慢（5 秒）',
      'panel.doneHoldMs': '「完成」保持时长',
      'panel.doneHoldFocus': '直到 DSH 窗口重新聚焦',
      'panel.doneHoldNever': '立即结束',
      'panel.errorHoldMs': '「报错」保持时长',
      'panel.errorHoldHint': '设为 0 时，报错会保持到下次任务开始或手动清除。',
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
      'panel.subtitle': 'The desktop light stays on top and follows the current session automatically.',
      'panel.sectionDisplay': 'Display',
      'panel.sectionTiming': 'Light timing',
      'panel.sectionLegend': 'Light effects',
      'panel.legendHint': 'Select a state to preview its effect on the desktop light.',
      'panel.previewing': 'Previewing',
      'panel.automatic': 'Auto',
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
      'panel.chaseMs': 'Chase cycle',
      'panel.blinkMs': 'Blink interval',
      'panel.milliseconds': 'ms',
      'panel.breathMs': 'Breathing cycle',
      'breath.2000': 'Fast (2s)',
      'breath.3000': 'Standard (3s)',
      'breath.5000': 'Slow (5s)',
      'panel.doneHoldMs': 'Done light holds',
      'panel.doneHoldFocus': 'Until DSH regains focus',
      'panel.doneHoldNever': 'Clear immediately',
      'panel.errorHoldMs': 'Error hold duration',
      'panel.errorHoldHint': 'Set to 0 to keep the error light on until the next task or until cleared manually.',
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

    const CSS = `
.dshsl-page {
  --sl-text:var(--dsw-alias-label-primary,CanvasText);
  --sl-muted:var(--dsw-alias-label-secondary,GrayText);
  --sl-card:var(--dsw-alias-bg-layer-1,Canvas);
  --sl-base:var(--dsw-alias-bg-base,Canvas);
  --sl-line:var(--dsw-alias-border-l1,ButtonBorder);
  --sl-border:var(--dsw-alias-border-l2,ButtonBorder);
  --sl-accent:var(--dsw-alias-brand-primary,var(--dsw-alias-link,Highlight));
  --sl-hover:var(--dsw-alias-interactive-bg-hover,var(--dsw-alias-bg-layer-2,ButtonFace));
  --sl-selected:color-mix(in srgb,var(--sl-accent) 11%,var(--sl-card));
  --sl-red:var(--dsw-alias-state-error-primary,CanvasText);
  --sl-yellow:var(--dsw-alias-state-warning-primary,Mark);
  --sl-green:var(--dsw-alias-state-success-primary,CanvasText);
  --sl-fs:var(--dsh-content-font-size,14px);
  --sl-control:max(36px,2.6em);
  container:dshsl / inline-size;
  box-sizing:border-box;width:100%;height:100%;min-height:0;overflow:auto;
  color:var(--sl-text);font-size:var(--sl-fs);line-height:1.5;
}
body[data-ds-dark-theme] .dshsl-page{color-scheme:dark}
.dshsl-page *,.dshsl-page *::before,.dshsl-page *::after{box-sizing:border-box}
.dshsl-content{
  --sl-inset:clamp(12px,2.5cqi,32px);
  display:grid;grid-template-columns:minmax(0,1fr);gap:16px;overflow-wrap:anywhere;
  max-width:calc(960px + 2 * var(--sl-inset));margin-inline:auto;padding:var(--sl-inset);
}
.dshsl-title,.dshsl-card-title,.dshsl-state-name{margin:0;line-height:1.4;font-weight:600}
.dshsl-title{font-size:calc(var(--sl-fs) + 7px)}
.dshsl-subtitle,.dshsl-hint,.dshsl-legend-text,.dshsl-range,.dshsl-unit,.dshsl-status{
  margin:0;color:var(--sl-muted);font-size:calc(var(--sl-fs) - 1px);
}
.dshsl-subtitle{margin-top:4px}
.dshsl-banner{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:8px 12px;border:1px solid currentColor;border-radius:8px;background:var(--sl-card);color:var(--sl-red)}
.dshsl-banner-ok{color:var(--sl-green)}
.dshsl-banner-close{border:0;background:transparent;color:inherit;cursor:pointer;font:inherit}

.dshsl-card{--sl-pad:clamp(14px,2.5cqi,22px);border:1px solid var(--sl-line);border-radius:12px;background:var(--sl-card)}
.dshsl-card-head{display:flex;align-items:center;flex-wrap:wrap;gap:8px 16px;padding:12px var(--sl-pad);border-bottom:1px solid var(--sl-line)}
.dshsl-card-title{font-size:calc(var(--sl-fs) + 1px);margin-inline-end:auto}
.dshsl-grid,.dshsl-effects{display:grid;gap:14px 22px;padding:16px var(--sl-pad) 18px}
.dshsl-grid{grid-template-columns:repeat(2,minmax(0,1fr));align-items:end}
.dshsl-field{display:grid;grid-template-columns:minmax(0,1fr);gap:6px;min-width:0}
.dshsl-wide{grid-column:1 / -1}
.dshsl-label{display:flex;align-items:baseline;flex-wrap:wrap;justify-content:space-between;gap:2px 8px;font-weight:500}
.dshsl-range{font-size:calc(var(--sl-fs) - 2px);font-weight:400}
.dshsl-page :is(button,select,input){font:inherit;color:inherit;margin:0}
.dshsl-page :is(button,select){cursor:pointer}
.dshsl-seg,.dshsl-select,.dshsl-number,.dshsl-legend-reset{
  display:flex;align-items:center;width:100%;min-width:0;height:var(--sl-control);
  border:1px solid var(--sl-border);border-radius:8px;background:var(--sl-base);font-variant-numeric:tabular-nums;
}
.dshsl-select{display:block;padding:0 10px;text-overflow:ellipsis}
.dshsl-select option{color:var(--sl-text);background:var(--sl-card)}
.dshsl-input{min-width:0;flex:1;height:100%;padding:0 10px;background:transparent;border:0;appearance:textfield;outline:none}
.dshsl-input::-webkit-inner-spin-button,.dshsl-input::-webkit-outer-spin-button{-webkit-appearance:none;margin:0}
.dshsl-unit{padding-inline-end:12px;white-space:nowrap}
.dshsl-seg{padding:3px;gap:3px}
.dshsl-seg-btn{flex:1;min-width:0;height:100%;padding:0 4px;background:transparent;border:1px solid transparent;border-radius:5px}
.dshsl-seg-btn:hover,.dshsl-legend-item:hover,.dshsl-legend-reset:hover{background:var(--sl-hover)}
.dshsl-seg-btn[aria-pressed=true],.dshsl-legend-item[aria-pressed=true]{
  background:var(--sl-selected);border-color:var(--sl-accent);
}
.dshsl-seg-btn[aria-pressed=true]{font-weight:600}
.dshsl-select:hover,.dshsl-number:hover,.dshsl-legend-item:hover,.dshsl-legend-reset:hover{border-color:var(--sl-accent)}
.dshsl-page :is(button,select):focus-visible,.dshsl-number:focus-within{
  outline:2px solid var(--dsw-focus-ring-color,var(--sl-accent));outline-offset:1px;
}

/* The mode and reset action stay together even when the header wraps. */
.dshsl-preview{display:flex;align-items:center;flex-wrap:wrap;gap:8px 14px}
.dshsl-status{display:flex;gap:2px 8px;flex-wrap:wrap;align-items:baseline}
.dshsl-status strong{color:var(--sl-text);font-weight:600}
.dshsl-legend-reset{width:auto;justify-content:center;padding:0 12px}
.dshsl-effects{grid-template-columns:minmax(0,1fr);gap:12px}
.dshsl-legend{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:10px;margin:0;padding:0;list-style:none}
.dshsl-legend-item{
  display:flex;flex-direction:column;align-items:center;gap:10px;width:100%;height:100%;
  padding:14px 6px;border:1px solid var(--sl-line);border-radius:9px;background:var(--sl-base);text-align:center;
}
.dshsl-legend-item[aria-pressed=true]{outline:1px solid var(--sl-accent);outline-offset:-2px}
.dshsl-legend-copy{display:grid;gap:3px}
.dshsl-legend-text{font-size:calc(var(--sl-fs) - 2px)}

/* Fixed vertical thumbnails. Only the selected effect animates. */
.dshsl-housing{
  display:grid;flex:none;gap:3px;padding:5px;border-radius:999px;
  background:var(--sl-text);border:1px solid var(--sl-border);
}
body[data-ds-dark-theme] .dshsl-housing{background:var(--sl-base)}
.dshsl-lamp{width:11px;height:11px;border-radius:50%;background:var(--sl-lamp);opacity:.22}
.dshsl-lamp-red{--sl-lamp:var(--sl-red)}
.dshsl-lamp-yellow{--sl-lamp:var(--sl-yellow)}
.dshsl-lamp-green{--sl-lamp:var(--sl-green)}
.dshsl-mode-idle .dshsl-lamp{opacity:.8}
.dshsl-mode-running .dshsl-lamp-red,.dshsl-mode-done .dshsl-lamp-green,
.dshsl-mode-waiting .dshsl-lamp-yellow,.dshsl-mode-error .dshsl-lamp-red{opacity:1}
.dshsl-mode-running .dshsl-lamp-yellow{opacity:.62}
.dshsl-mode-running .dshsl-lamp-green{opacity:.36}
@media (prefers-reduced-motion:no-preference){
  .dshsl-legend-item[aria-pressed=true] .dshsl-mode-idle .dshsl-lamp{animation:dshsl-pulse var(--sl-breath) ease-in-out infinite}
  .dshsl-legend-item[aria-pressed=true] .dshsl-mode-running .dshsl-lamp{animation:dshsl-pulse var(--sl-chase) ease-in-out infinite}
  .dshsl-legend-item[aria-pressed=true] .dshsl-mode-running .dshsl-lamp-yellow{animation-delay:calc(var(--sl-chase) * -2 / 3)}
  .dshsl-legend-item[aria-pressed=true] .dshsl-mode-running .dshsl-lamp-green{animation-delay:calc(var(--sl-chase) / -3)}
  .dshsl-legend-item[aria-pressed=true] :is(.dshsl-mode-done .dshsl-lamp-green,.dshsl-mode-waiting .dshsl-lamp-yellow,.dshsl-mode-error .dshsl-lamp-red){
    animation:dshsl-pulse calc(var(--sl-blink) * 2) steps(1,end) infinite;
  }
}
@keyframes dshsl-pulse{0%,100%{opacity:1}50%{opacity:.22}}
/* Align the captions even when a translated state name wraps. */
@supports (grid-template-rows:subgrid){
  @container dshsl (width > 800px){
    .dshsl-legend li,.dshsl-legend-item{display:grid;grid-row:span 3;grid-template-rows:subgrid}
    .dshsl-legend-item{justify-items:center;align-items:start;row-gap:4px}
    .dshsl-housing{margin-bottom:6px}
    .dshsl-legend-copy{display:contents}
  }
}
@container dshsl (max-width:800px){
  .dshsl-legend{grid-template-columns:minmax(0,1fr);gap:6px}
  .dshsl-legend-item{flex-direction:row;text-align:start;padding:7px 12px;gap:14px}
  .dshsl-legend-copy{flex:1;grid-template-columns:repeat(2,minmax(0,1fr));align-items:center;gap:4px 12px}
}
@container dshsl (max-width:570px){
  .dshsl-grid,.dshsl-legend-copy{grid-template-columns:minmax(0,1fr)}
  .dshsl-content{gap:12px}
  .dshsl-preview{width:100%;justify-content:space-between}
}
@container dshsl (max-width:320px){
  .dshsl-page .dshsl-seg-btn{padding:0 1px;font-size:calc(var(--sl-fs) - 1px)}
}
`

    function TrafficLight({ state, settings }) {
      return h(
        'span',
        {
          className: 'dshsl-housing dshsl-mode-' + state,
          'aria-hidden': true,
          style: {
            '--sl-chase': settings.chaseMs + 'ms',
            '--sl-blink': settings.blinkMs + 'ms',
            '--sl-breath': settings.breathMs + 'ms',
          },
        },
        h('span', { className: 'dshsl-lamp dshsl-lamp-red' }),
        h('span', { className: 'dshsl-lamp dshsl-lamp-yellow' }),
        h('span', { className: 'dshsl-lamp dshsl-lamp-green' }),
      )
    }

    // Keep partial edits visible while the Host is still returning the previous value.
    function TimingInput({ value, min, max, unit, onChange }) {
      const [draft, setDraft] = React.useState(null)
      return h(
        'span',
        { className: 'dshsl-number' },
        h('input', {
          className: 'dshsl-input',
          type: 'number',
          min, max, step: 50,
          value: draft === null ? value : draft,
          onChange: (event) => {
            const next = event.target.value
            setDraft(next)
            if (next !== '') onChange(Number(next))
          },
          onBlur: () => setDraft(null),
        }),
        h('span', { className: 'dshsl-unit' }, unit),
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
      let inFlight = null
      let disposed = false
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
          if (disposed) break
          try {
            fn(request)
          } catch {
            // A failing navigator must not break polling.
          }
        }
      }

      function notify() {
        for (const fn of listeners) {
          if (disposed) break
          try {
            fn()
          } catch {
            // A broken subscriber must not stop the poller.
          }
        }
      }

      async function poll() {
        if (disposed || inFlight) return
        const controller = new AbortController()
        inFlight = controller
        // Keep the deadline active while the response body is being read.
        const timeout = setTimeout(() => controller.abort(), POLL_TIMEOUT_MS)
        try {
          const response = await fetch(API, { cache: 'no-store', signal: controller.signal })
          const payload = await response.json()
          if (disposed) return
          if (controller.signal.aborted) throw new Error('poll-timeout')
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
          const key = snapshot.state + '|' + snapshot.previewState + '|' + snapshot.settingsRevision + '|' + snapshot.revision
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
          if (!disposed && error === null) {
            error = true
            notify()
          }
        } finally {
          clearTimeout(timeout)
          inFlight = null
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
        dispose() {
          disposed = true
          if (inFlight) inFlight.abort()
        },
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
          return () => {
            clearInterval(id)
            store.dispose()
          }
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

          const section = (title, content, actions) =>
            h(
              'section',
              { className: 'dshsl-card' },
              h(
                'div',
                { className: 'dshsl-card-head' },
                h('h2', { className: 'dshsl-card-title' }, t(title)),
                actions,
              ),
              content,
            )

          const segmented = (key, options, optionLabel, wide = false) =>
            h(
              'div',
              { className: 'dshsl-field' + (wide ? ' dshsl-wide' : '') },
              h('span', { className: 'dshsl-label' }, t('panel.' + key)),
              h(
                'div',
                { className: 'dshsl-seg', role: 'group', 'aria-label': t('panel.' + key) },
                options.map((value) =>
                  h(
                    'button',
                    {
                      key: value,
                      type: 'button',
                      className: 'dshsl-seg-btn',
                      'aria-pressed': settings[key] === value,
                      onClick: () => applySetting({ [key]: value }),
                    },
                    optionLabel(value),
                  ),
                ),
              ),
            )

          const fieldNumber = (key, min, max, hint) =>
            h(
              'label',
              { className: 'dshsl-field' + (hint ? ' dshsl-wide' : '') },
              h(
                'span',
                { className: 'dshsl-label' },
                t('panel.' + key),
                h('span', { className: 'dshsl-range' }, min + ' – ' + max),
              ),
              h(TimingInput, {
                value: settings[key], min, max, unit: t('panel.milliseconds'),
                onChange: (value) => applySetting({ [key]: value }),
              }),
              hint && h('span', { className: 'dshsl-hint' }, hint),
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

          const fieldSelect = (key, options, optionLabel) => {
            const opacity = key === 'opacity'
            const value = opacity ? Math.round(Number(settings.opacity) * 100) : settings[key]
            return h(
              'label',
              { className: 'dshsl-field' + (opacity ? ' dshsl-wide' : '') },
              h('span', { className: 'dshsl-label' }, t('panel.' + key)),
              h(
                'select',
                {
                  className: 'dshsl-select',
                  value: nearest(value, options),
                  onChange: (event) => {
                    const selected = Number(event.target.value)
                    applySetting({ [key]: opacity ? selected / 100 : selected })
                  },
                },
                options.map((option) => h('option', { key: option, value: option }, optionLabel(option))),
              ),
            )
          }

          const display = h(
            'div',
            { className: 'dshsl-grid' },
            segmented('size', SIZES, (size) => t('size.' + size)),
            segmented('layout', LAYOUTS, (layout) => t(layout === 'vertical' ? 'panel.layoutVertical' : 'panel.layoutHorizontal')),
            segmented('brightness', BRIGHTNESS, (level) => t('brightness.' + level), true),
            fieldSelect('opacity', OPACITY_STEPS, (pct) => pct + '%'),
          )

          const timing = h(
            'div',
            { className: 'dshsl-grid' },
            fieldNumber('chaseMs', 200, 2000),
            fieldNumber('blinkMs', 200, 2000),
            fieldSelect('breathMs', BREATH_OPTIONS, (ms) => t('breath.' + ms)),
            fieldSelect('doneHoldMs', DONE_HOLD_OPTIONS, (ms) => {
              if (ms < 0) return t('panel.doneHoldFocus')
              if (ms === 0) return t('panel.doneHoldNever')
              return (ms / 1000) + 's'
            }),
            fieldNumber('errorHoldMs', 0, 60000, t('panel.errorHoldHint')),
          )

          const previewing = snapshot.previewState !== null
          const actions = h(
            'div',
            { className: 'dshsl-preview' },
            h(
              'span',
              { className: 'dshsl-status', role: 'status', 'aria-atomic': true },
              t(previewing ? 'panel.previewing' : 'panel.automatic'),
              h('strong', null, t('state.' + (snapshot.previewState || snapshot.state))),
            ),
            h(
              'button',
              {
                type: 'button',
                className: 'dshsl-legend-reset',
                title: t('panel.legendRestoreHint'),
                'aria-pressed': !previewing,
                onClick: () => preview(null),
              },
              t('panel.legendRestore'),
            ),
          )

          const legend = h(
            'div',
            { className: 'dshsl-effects' },
            h('p', { className: 'dshsl-hint' }, t('panel.legendHint')),
            h(
              'ul',
              { className: 'dshsl-legend' },
              STATES.map((state) =>
                h(
                  'li',
                  { key: state },
                  h(
                    'button',
                    {
                      type: 'button',
                      className: 'dshsl-legend-item',
                      title: t('panel.legendSimulate'),
                      'aria-pressed': snapshot.previewState === state,
                      onClick: () => preview(state),
                    },
                    h(TrafficLight, { state, settings }),
                    h(
                      'span',
                      { className: 'dshsl-legend-copy' },
                      h('strong', { className: 'dshsl-state-name' }, t('state.' + state)),
                      h('span', { className: 'dshsl-legend-text' }, t('legend.' + state)),
                    ),
                  ),
                ),
              ),
            ),
          )

          return h(
            'div',
            { className: 'dshsl-page' },
            h(
              'div',
              { className: 'dshsl-content' },
              h(
                'header',
                null,
                h('h1', { className: 'dshsl-title' }, t('panel.title')),
                h('p', { className: 'dshsl-subtitle' }, t('panel.subtitle')),
              ),
              banner,
              section('panel.sectionDisplay', display),
              section('panel.sectionTiming', timing),
              section('panel.sectionLegend', legend, actions),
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
