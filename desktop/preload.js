// The only bridge between the island page and the desktop. The page can't do anything else on your PC.
const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('islandDesktop', {
  setMouseOver: (over) => ipcRenderer.send('island:mouse', !!over),
  collapsed: () => ipcRenderer.send('island:collapsed'),
  mediaCommand: (id, cmd, value) =>
    ipcRenderer.send('island:media-cmd', { id: String(id), cmd: String(cmd), value: Number(value) || 0 }),
  onMedia: (callback) => ipcRenderer.on('island:media', (_event, list) => callback(list)),
  onClip: (callback) => ipcRenderer.on('island:clip', (_event, text) => callback(text)),
  onBlur: (callback) => ipcRenderer.on('island:blur', () => callback()),
  onToggle: (callback) => ipcRenderer.on('island:toggle', () => callback()),
})
