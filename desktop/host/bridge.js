// Injected into the island page by island-host.ps1 (Edge WebView2).
// Gives the page the same `window.islandDesktop` API the Electron version had.
;(() => {
  const webview = window.chrome && window.chrome.webview
  if (!webview || window.islandDesktop) return

  const handlers = { media: [], clip: [], blur: [], toggle: [], hide: [], volume: [], ai: [], side: [], sidemove: [], sidedock: [], fullscreen: [] }
  webview.addEventListener('message', (event) => {
    const msg = event.data
    if (!msg || !handlers[msg.type]) return
    for (const handler of handlers[msg.type]) {
      try {
        handler(msg.data)
      } catch (error) {
        console.error(error)
      }
    }
  })

  const send = (type, data) => webview.postMessage({ type, data })

  window.islandDesktop = {
    host: 'webview2',
    // The window is cut to the island's shape, so there's nothing to do on hover.
    setMouseOver: () => {},
    collapsed: () => send('collapsed'),
    // dpr + vw let the host match its window cut-out to the page exactly, whatever the display scaling.
    // r = corner radius, top = gap above the island (0 when it is hidden against the screen edge).
    setSize: (w, h, r, top) =>
      send('size', {
        w: Number(w) || 0,
        h: Number(h) || 0,
        r: Number(r) || 0,
        top: Number(top) || 0,
        dpr: window.devicePixelRatio || 1,
        vw: window.innerWidth,
      }),
    setGlass: (on) => send('glass', !!on),
    volumeWatch: (on) => send('volume-watch', !!on),
    volumeCommand: (id, cmd, value) => send('volume-cmd', { id: String(id), cmd: String(cmd), value: Number(value) || 0 }),
    aiWatch: (on) => send('ai-watch', !!on),
    // Off: the host drops its saved totals and the tray item for the side bar.
    aiLive: (on) => send('ai-live', !!on),
    // Someone is looking at the numbers: read the limits again now.
    aiRefresh: () => send('ai-refresh'),
    aiFeature: (on) => send('ai-feature', !!on),
    // Step aside while a game or video fills the screen.
    fullscreenHide: (on) => send('fullscreen-hide', !!on),
    // The AI side bar: the island switches it on; the bar itself reports its shape and button presses.
    sideBar: (on) => send('side', !!on),
    sideReady: () => send('side-ready'),
    sideShape: (shape) => send('side-shape', { w: Number(shape.w), h: Number(shape.h), hidden: !!shape.hidden }),
    sideAction: (name) => send('side-action', String(name)),
    sidePlace: (edge, pos) => send('side-place', { edge: String(edge), pos: Number(pos) }),
    sideDrag: () => send('side-drag'),
    mediaCommand: (id, cmd, value) => send('media-cmd', { id: String(id), cmd: String(cmd), value: Number(value) || 0 }),
    onMedia: (cb) => handlers.media.push(cb),
    onClip: (cb) => handlers.clip.push(cb),
    onBlur: (cb) => handlers.blur.push(cb),
    onToggle: (cb) => handlers.toggle.push(cb),
    onHide: (cb) => handlers.hide.push(cb),
    onVolume: (cb) => handlers.volume.push(cb),
    onAi: (cb) => handlers.ai.push(cb),
    onSide: (cb) => handlers.side.push(cb),
    onSideMove: (cb) => handlers.sidemove.push(cb),
    onSideDock: (cb) => handlers.sidedock.push(cb),
    onFullscreen: (cb) => handlers.fullscreen.push(cb),
  }
})()
