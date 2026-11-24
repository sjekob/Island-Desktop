// Runs on your Island page and hands it the now-playing list from the extension.
let port = null

function connect() {
  try {
    port = chrome.runtime.connect({ name: 'island' })
  } catch {
    return // extension was reloaded; reload this page to reconnect
  }
  port.onMessage.addListener((msg) => window.postMessage({ source: 'island-ext', ...msg }, location.origin))
  port.onDisconnect.addListener(() => {
    port = null
    setTimeout(connect, 1000) // the background worker went to sleep; wake it again
  })
}

window.addEventListener('message', (e) => {
  if (e.source !== window || !e.data || e.data.source !== 'island-page') return
  if (e.data.type === 'ping') window.postMessage({ source: 'island-ext', type: 'hello' }, location.origin)
  if (e.data.type === 'command' && port) {
    port.postMessage({ type: 'command', tabId: e.data.tabId, cmd: e.data.cmd, value: e.data.value })
  }
})

connect()
window.postMessage({ source: 'island-ext', type: 'hello' }, location.origin)
