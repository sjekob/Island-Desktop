import { reactive } from 'vue'
import { desktop } from '../lib/desktop'

// The desktop app reads and sets the real Windows mixer (desktop/audio.ps1).
// On the web, the mixer controls the players the browser extension can see instead.

export const mixer = reactive({
  system: !!desktop?.onVolume,
  device: '',
  master: null,
  apps: [],
  error: '',
})

// While you drag a slider, ignore what Windows reports for that row, so the thumb doesn't jump back.
const held = new Map()
const isHeld = (id) => (held.get(id) ?? 0) > Date.now()
const hold = (id) => held.set(id, Date.now() + 1500)

function onVolume(data) {
  if (!data) return
  if (data.error) {
    mixer.error = data.error
    mixer.master = null
    mixer.apps = []
    return
  }
  mixer.error = ''
  mixer.device = data.device
  mixer.master = isHeld('') && mixer.master ? mixer.master : data.master
  mixer.apps = (data.apps ?? []).map((app) => (isHeld(app.id) ? mixer.apps.find((a) => a.id === app.id) ?? app : app))
}

let listening = false
let viewers = 0

/** Call while the mixer is on screen; returns a function that stops it. */
export function watchVolume() {
  if (!mixer.system) return () => {}
  if (!listening) {
    listening = true
    desktop.onVolume(onVolume)
  }
  if (viewers++ === 0) desktop.volumeWatch(true)
  return () => {
    if (--viewers === 0) desktop.volumeWatch(false)
  }
}

// At most one message every 60 ms per row while dragging, and always the final position.
const pending = new Map()
function send(id, value) {
  const waiting = pending.has(id)
  pending.set(id, value)
  if (waiting) return
  desktop.volumeCommand(id, 'volume', value)
  const flush = (sent) => {
    const latest = pending.get(id)
    if (latest === sent) return pending.delete(id)
    desktop.volumeCommand(id, 'volume', latest)
    setTimeout(flush, 60, latest)
  }
  setTimeout(flush, 60, value)
}

/** id '' is the speakers. */
export function setVolume(id, value) {
  const row = id ? mixer.apps.find((a) => a.id === id) : mixer.master
  if (!row) return
  hold(id)
  row.volume = value
  send(id, value)
}

export function toggleMute(id) {
  const row = id ? mixer.apps.find((a) => a.id === id) : mixer.master
  if (!row) return
  hold(id)
  row.muted = !row.muted
  desktop.volumeCommand(id, 'mute', row.muted ? 1 : 0)
}
