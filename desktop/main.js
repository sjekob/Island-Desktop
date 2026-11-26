// Island desktop: shows the island as a see-through, always-on-top overlay at the top of your screen,
// with a tray icon. It runs the same page as the website, from the local build in ../dist.
const {
  app,
  BrowserWindow,
  Tray,
  Menu,
  nativeImage,
  screen,
  globalShortcut,
  ipcMain,
  protocol,
  net,
  clipboard,
  shell,
  dialog,
} = require('electron')
const path = require('node:path')
const fs = require('node:fs')
const { pathToFileURL } = require('node:url')
const { spawn } = require('node:child_process')

const DIST = path.join(__dirname, '..', 'dist')
const WIDTH = 560
const HEIGHT = 440
const MEDIA_COMMANDS = new Set(['toggle', 'next', 'prev', 'seek'])

app.setName('Island')
app.setAppUserModelId('island.desktop')

protocol.registerSchemesAsPrivileged([
  { scheme: 'island', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true } },
])

if (!app.requestSingleInstanceLock()) app.quit()

let win = null
let tray = null
let mediaProcess = null
let quitting = false

// ---------- Window ----------

function place() {
  if (!win) return
  const { bounds } = screen.getPrimaryDisplay()
  win.setBounds({ x: Math.round(bounds.x + (bounds.width - WIDTH) / 2), y: bounds.y, width: WIDTH, height: HEIGHT })
}

function createWindow() {
  win = new BrowserWindow({
    width: WIDTH,
    height: HEIGHT,
    frame: false,
    transparent: true,
    backgroundColor: '#00000000',
    resizable: false,
    movable: false,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    skipTaskbar: true,
    alwaysOnTop: true,
    hasShadow: false,
    show: false,
    title: 'Island',
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      sandbox: true,
      backgroundThrottling: false,
      spellcheck: true,
    },
  })
  place()
  win.setAlwaysOnTop(true, 'floating')
  // Let clicks go through to the apps underneath, except where the island is (the page tells us).
  win.setIgnoreMouseEvents(true, { forward: true })
  win.loadURL('island://app/')
  win.once('ready-to-show', () => win.showInactive())
  win.on('blur', () => win.webContents.send('island:blur'))

  // Links open in your normal browser, never inside the island.
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/.test(url)) shell.openExternal(url)
    return { action: 'deny' }
  })
  win.webContents.on('will-navigate', (event, url) => {
    if (!url.startsWith('island://')) event.preventDefault()
  })
}

function showIsland() {
  if (!win.isVisible()) win.showInactive()
}

function toggleExpanded() {
  showIsland()
  win.focus()
  win.webContents.send('island:toggle')
}

// ---------- Messages from the page ----------

ipcMain.on('island:mouse', (_event, over) => {
  win?.setIgnoreMouseEvents(!over, { forward: true })
})

ipcMain.on('island:collapsed', () => {
  if (win?.isFocused()) win.blur()
})

ipcMain.on('island:media-cmd', (_event, command) => {
  if (!command || !MEDIA_COMMANDS.has(command.cmd) || !mediaProcess?.stdin.writable) return
  mediaProcess.stdin.write(JSON.stringify({ id: command.id, cmd: command.cmd, value: command.value }) + '\n')
})

// ---------- Now playing (Spotify, Chrome, Edge, Media Player...) via Windows media controls ----------

function startMedia() {
  const script = path.join(__dirname, 'media-watch.ps1')
  mediaProcess = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-File', script], { windowsHide: true })
  let buffer = ''
  mediaProcess.stdout.setEncoding('utf8')
  mediaProcess.stdout.on('data', (chunk) => {
    buffer += chunk
    let newline
    while ((newline = buffer.indexOf('\n')) >= 0) {
      const line = buffer.slice(0, newline).trim()
      buffer = buffer.slice(newline + 1)
      if (!line.startsWith('[')) continue
      try {
        win?.webContents.send('island:media', JSON.parse(line))
      } catch {
        /* partial line */
      }
    }
  })
  mediaProcess.on('exit', () => {
    mediaProcess = null
    if (!quitting) setTimeout(startMedia, 5000)
  })
}

// ---------- Clipboard history (everything you copy, any app) ----------

function watchClipboard() {
  let last = clipboard.readText()
  setInterval(() => {
    try {
      // Password managers mark secrets with these formats; skip them.
      const formats = clipboard.availableFormats()
      if (formats.some((f) => /ExcludeClipboardContentFromMonitorProcessing|Clipboard Viewer Ignore/i.test(f))) return
      const text = clipboard.readText()
      if (text && text !== last) {
        last = text
        win?.webContents.send('island:clip', text)
      }
    } catch {
      /* clipboard busy */
    }
  }, 1000)
}

// ---------- Tray, icon, shortcuts, startup ----------

/** Draws the island pill icon (black capsule, white outline, dot) without any image files. */
function makeIconImage(size = 32) {
  const pixels = Buffer.alloc(size * size * 4)
  const left = size * 0.28
  const right = size * 0.72
  const cy = size / 2
  const radius = size * 0.24
  const clamp = (v) => Math.min(1, Math.max(0, v))
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const px = x + 0.5
      const py = y + 0.5
      const nearest = Math.min(Math.max(px, left), right)
      const dist = Math.hypot(px - nearest, py - cy)
      const outer = clamp(radius + 0.5 - dist)
      const inner = clamp(radius - size / 16 + 0.5 - dist)
      const dot = clamp(size * 0.09 + 0.5 - Math.hypot(px - right, py - cy))
      let value = 255 * (1 - inner)
      value = value * (1 - dot) + 255 * dot
      const i = (y * size + x) * 4
      pixels[i] = pixels[i + 1] = pixels[i + 2] = Math.round(value) // B, G, R
      pixels[i + 3] = Math.round(255 * outer)
    }
  }
  return nativeImage.createFromBitmap(pixels, { width: size, height: size })
}

/** Writes an .ico (PNG inside) for the desktop shortcut. */
function writeIcoFile() {
  const png = makeIconImage(256).toPNG()
  const header = Buffer.alloc(22)
  header.writeUInt16LE(0, 0) // reserved
  header.writeUInt16LE(1, 2) // type: icon
  header.writeUInt16LE(1, 4) // one image
  header.writeUInt8(0, 6) // width 256
  header.writeUInt8(0, 7) // height 256
  header.writeUInt16LE(1, 10) // planes
  header.writeUInt16LE(32, 12) // bits per pixel
  header.writeUInt32LE(png.length, 14)
  header.writeUInt32LE(22, 18)
  const file = path.join(app.getPath('userData'), 'island.ico')
  fs.writeFileSync(file, Buffer.concat([header, png]))
  return file
}

// "Start with Windows" = an Island shortcut in your Startup folder (easy to see and remove yourself).
const startupLink = () =>
  path.join(app.getPath('appData'), 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup', 'Island.lnk')
const startsWithWindows = () => fs.existsSync(startupLink())

function shortcutOptions() {
  const ico = path.join(__dirname, 'island.ico')
  return {
    target: process.execPath,
    args: `"${app.getAppPath()}"`,
    cwd: app.getAppPath(),
    description: 'Island',
    icon: fs.existsSync(ico) ? ico : writeIcoFile(),
    iconIndex: 0,
    appUserModelId: 'island.desktop',
  }
}

function setStartWithWindows(on) {
  try {
    if (on) shell.writeShortcutLink(startupLink(), shortcutOptions())
    else if (startsWithWindows()) fs.unlinkSync(startupLink())
  } catch (error) {
    dialog.showErrorBox('Island', `Couldn't change "Start with Windows": ${error.message}`)
  }
}

function createDesktopShortcut() {
  const target = path.join(app.getPath('desktop'), 'Island.lnk')
  const ok = shell.writeShortcutLink(target, shortcutOptions())
  dialog.showMessageBox({
    type: ok ? 'info' : 'error',
    message: ok ? 'Island shortcut added to your desktop.' : "Couldn't create the desktop shortcut.",
  })
}

function buildTrayMenu() {
  return Menu.buildFromTemplate([
    { label: 'Open island', accelerator: 'Ctrl+Alt+Space', click: toggleExpanded },
    {
      label: 'Hide island',
      type: 'checkbox',
      accelerator: 'Ctrl+Alt+H',
      checked: !win?.isVisible(),
      click: (item) => (item.checked ? win.hide() : win.showInactive()),
    },
    { type: 'separator' },
    {
      label: 'Start with Windows',
      type: 'checkbox',
      checked: startsWithWindows(),
      click: (item) => setStartWithWindows(item.checked),
    },
    { label: 'Add desktop shortcut', click: createDesktopShortcut },
    { label: 'Reload island', click: () => win.reload() },
    { type: 'separator' },
    { label: 'Quit Island', click: () => app.quit() },
  ])
}

function createTray() {
  tray = new Tray(makeIconImage(32))
  tray.setToolTip('Island (Ctrl+Alt+Space)')
  tray.on('click', toggleExpanded)
  tray.on('right-click', () => tray.popUpContextMenu(buildTrayMenu()))
}

function registerShortcuts() {
  globalShortcut.register('Control+Alt+Space', toggleExpanded)
  globalShortcut.register('Control+Alt+H', () => (win.isVisible() ? win.hide() : win.showInactive()))
}

// ---------- Start ----------

app.whenReady().then(() => {
  if (!fs.existsSync(path.join(DIST, 'index.html'))) {
    dialog.showErrorBox('Island', 'The island page has not been built yet. Run "npm run build" in the island\\web folder first.')
    app.quit()
    return
  }

  // Serve ../dist as island://app/ so storage, fetch and modules behave like a real website.
  protocol.handle('island', async (request) => {
    const { pathname } = new URL(request.url)
    const relative = decodeURIComponent(pathname === '/' ? '/index.html' : pathname)
    const file = path.normalize(path.join(DIST, relative))
    if (!file.startsWith(DIST) || !fs.existsSync(file)) return new Response('Not found', { status: 404 })
    return net.fetch(pathToFileURL(file).toString())
  })

  createWindow()
  createTray()
  registerShortcuts()
  startMedia()
  watchClipboard()
  screen.on('display-metrics-changed', place)
  screen.on('display-added', place)
  screen.on('display-removed', place)
})

app.on('second-instance', () => toggleExpanded())
app.on('window-all-closed', () => {}) // keep running in the tray
app.on('before-quit', () => {
  quitting = true
  mediaProcess?.kill()
  globalShortcut.unregisterAll()
})
