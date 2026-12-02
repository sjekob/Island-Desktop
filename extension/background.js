// Keeps the list of media tabs and relays it to open Island pages.
const MEDIA_URLS = [
  'https://www.youtube.com/*',
  'https://music.youtube.com/*',
  'https://open.spotify.com/*',
  'https://soundcloud.com/*',
]
const ALLOWED_COMMANDS = new Set(['toggle', 'next', 'prev', 'seek', 'volume', 'mute', 'focus'])

const states = new Map() // tabId -> state
const islandPorts = new Set()

function list() {
  return [...states.entries()].map(([tabId, s]) => ({ tabId, ...s }))
}

function broadcast() {
  const msg = { type: 'state', sources: list() }
  for (const port of islandPorts) {
    try {
      port.postMessage(msg)
    } catch {
      islandPorts.delete(port)
    }
  }
}

chrome.runtime.onMessage.addListener((msg, sender) => {
  if (!msg || msg.type !== 'media-state' || !sender.tab) return
  const tabId = sender.tab.id
  if (!msg.state) {
    if (states.delete(tabId)) broadcast()
    return
  }
  const previous = states.get(tabId)
  states.set(tabId, {
    ...msg.state,
    favicon: sender.tab.favIconUrl || '',
    lastActive: msg.state.playing ? Date.now() : previous?.lastActive ?? Date.now(),
  })
  broadcast()
})

chrome.runtime.onConnect.addListener((port) => {
  if (port.name !== 'island') return
  islandPorts.add(port)
  port.postMessage({ type: 'state', sources: list() })

  port.onMessage.addListener(async (msg) => {
    if (!msg || msg.type !== 'command' || !states.has(msg.tabId) || !ALLOWED_COMMANDS.has(msg.cmd)) return
    if (msg.cmd === 'focus') {
      const tab = await chrome.tabs.update(msg.tabId, { active: true })
      if (tab) chrome.windows.update(tab.windowId, { focused: true })
      return
    }
    chrome.tabs.sendMessage(msg.tabId, { type: 'media-cmd', cmd: msg.cmd, value: msg.value }).catch(() => {})
  })
  port.onDisconnect.addListener(() => islandPorts.delete(port))
})

chrome.tabs.onRemoved.addListener((tabId) => {
  if (states.delete(tabId)) broadcast()
})

// Tabs that were already open when the extension was installed don't have the scripts yet.
chrome.runtime.onInstalled.addListener(async () => {
  const mediaTabs = await chrome.tabs.query({ url: MEDIA_URLS })
  for (const tab of mediaTabs) {
    chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['media-bridge.js'] }).catch(() => {})
    chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['media-main.js'], world: 'MAIN' }).catch(() => {})
  }
  const islandTabs = await chrome.tabs.query({ url: ['http://localhost/*', 'http://127.0.0.1/*'] })
  for (const tab of islandTabs) {
    chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['island-bridge.js'] }).catch(() => {})
  }
})
