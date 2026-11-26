// Injected into the island page by island-host.ps1 (Edge WebView2).
// Gives the page the same `window.islandDesktop` API the Electron version had.
;(() => {
  const webview = window.chrome && window.chrome.webview
  if (!webview || window.islandDesktop) return

  const handlers = { media: [], clip: [], blur: [], toggle: [] }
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
    setSize: (w, h) =>
      send('size', { w: Number(w) || 0, h: Number(h) || 0, dpr: window.devicePixelRatio || 1, vw: window.innerWidth }),
    mediaCommand: (id, cmd, value) => send('media-cmd', { id: String(id), cmd: String(cmd), value: Number(value) || 0 }),
    onMedia: (cb) => handlers.media.push(cb),
    onClip: (cb) => handlers.clip.push(cb),
    onBlur: (cb) => handlers.blur.push(cb),
    onToggle: (cb) => handlers.toggle.push(cb),
  }
})()
