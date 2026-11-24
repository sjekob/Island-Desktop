import { reactive } from 'vue'
import { load, save } from '../lib/storage'
import { onTick } from '../lib/ticker'
import { settings } from './settings'
import { notify } from './inbox'

const KEY = 'island.timer.v1'
const minutes = (m) => Math.min(Math.max(Math.round(m) || 1, 1), 600) * 60_000
const today = () => new Date().toDateString()
const lengthFor = (mode) => minutes(mode === 'focus' ? settings.focusMin : settings.breakMin)

export const timer = reactive({
  mode: 'focus',
  totalMs: lengthFor('focus'),
  remainingMs: lengthFor('focus'),
  endAt: null,
  running: false,
  day: today(),
  completed: 0,
  ...load(KEY, {}),
})

// Carry on after a page reload.
if (timer.running && timer.endAt) timer.remainingMs = Math.max(0, timer.endAt - Date.now())

const persist = () => save(KEY, { ...timer })

export const isActive = () => timer.running || timer.remainingMs < timer.totalMs

onTick(() => {
  if (!timer.running) return
  const left = timer.endAt - Date.now()
  if (left <= 0) finish()
  else timer.remainingMs = left
})

export function start() {
  if (timer.remainingMs <= 0) timer.remainingMs = timer.totalMs
  timer.endAt = Date.now() + timer.remainingMs
  timer.running = true
  persist()
}

export function pause() {
  if (!timer.running) return
  timer.remainingMs = Math.max(0, timer.endAt - Date.now())
  timer.running = false
  timer.endAt = null
  persist()
}

function resetTo(mode) {
  timer.running = false
  timer.endAt = null
  timer.mode = mode
  timer.totalMs = lengthFor(mode)
  timer.remainingMs = timer.totalMs
  persist()
}

export const reset = () => resetTo(timer.mode)
export const skip = () => resetTo(timer.mode === 'focus' ? 'break' : 'focus')

export function setDuration(mins) {
  timer.running = false
  timer.endAt = null
  timer.totalMs = minutes(mins)
  timer.remainingMs = timer.totalMs
  persist()
}

export function completedToday() {
  if (timer.day !== today()) {
    timer.day = today()
    timer.completed = 0
  }
  return timer.completed
}

function finish() {
  const done = timer.mode
  if (done === 'focus') {
    completedToday()
    timer.completed++
  }
  resetTo(done === 'focus' ? 'break' : 'focus')
  chime()
  notify({
    app: 'Focus Timer',
    title: done === 'focus' ? 'Focus session complete' : "Break's over",
    body: done === 'focus' ? `Nice work. Take a ${settings.breakMin}-minute break.` : 'Ready for the next focus session?',
    icon: 'timer',
    widget: 'timer',
    force: true,
  })
}

/** A soft three-note chime made with Web Audio (no sound files needed). */
export function chime() {
  if (!settings.sound) return
  try {
    const ctx = new (window.AudioContext || window.webkitAudioContext)()
    const notes = [660, 880, 990]
    notes.forEach((freq, i) => {
      const t = ctx.currentTime + i * 0.18
      const osc = ctx.createOscillator()
      const gain = ctx.createGain()
      osc.type = 'sine'
      osc.frequency.value = freq
      gain.gain.setValueAtTime(0.0001, t)
      gain.gain.exponentialRampToValueAtTime(0.2, t + 0.02)
      gain.gain.exponentialRampToValueAtTime(0.0001, t + 0.5)
      osc.connect(gain).connect(ctx.destination)
      osc.start(t)
      osc.stop(t + 0.55)
    })
    setTimeout(() => ctx.close(), 1500)
  } catch {
    /* audio blocked */
  }
}
