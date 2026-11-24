// Passes messages between the page script (media-main.js) and the extension.
document.addEventListener('island-media-state', (e) => {
  try {
    chrome.runtime.sendMessage({ type: 'media-state', state: JSON.parse(e.detail) })
  } catch {
    /* extension was reloaded; this tab will reconnect when it is reloaded */
  }
})

chrome.runtime.onMessage.addListener((msg) => {
  if (msg && msg.type === 'media-cmd') {
    document.dispatchEvent(
      new CustomEvent('island-media-cmd', { detail: JSON.stringify({ cmd: msg.cmd, value: msg.value }) }),
    )
  }
})
