import { ref } from 'vue'
import { onTick } from './ticker'

// ---- A shared "now" that changes once per second ----
const now = ref(Date.now())
let started = false

export function useNow() {
  if (!started) {
    started = true
    onTick(() => {
      const t = Date.now()
      if (Math.floor(t / 1000) !== Math.floor(now.value / 1000)) now.value = t
    })
  }
  return now
}

// ---- Formatting ----
const cache = new Map()
function fmt(key, options) {
  if (!cache.has(key)) cache.set(key, new Intl.DateTimeFormat(undefined, options))
  return cache.get(key)
}

/** { time: '1:54', period: 'PM' } — period is empty in 24-hour mode. */
export function timeParts(date, { tz, h24 } = {}) {
  const parts = fmt(`t|${tz}|${h24}`, { hour: 'numeric', minute: '2-digit', hour12: !h24, timeZone: tz })
    .formatToParts(date)
  const period = parts.find((p) => p.type === 'dayPeriod')?.value ?? ''
  const time = parts
    .filter((p) => p.type !== 'dayPeriod')
    .map((p) => p.value)
    .join('')
    .trim()
  return { time, period }
}

export function formatTime(date, opts) {
  const { time, period } = timeParts(date, opts)
  return period ? `${time} ${period}` : time
}

export function formatDate(date, options) {
  return fmt(`d|${JSON.stringify(options)}`, options).format(date)
}

export const localZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone

/** Minutes ahead of UTC for a time zone at a given moment. */
export function tzOffsetMinutes(tz, date = new Date()) {
  const parts = Object.fromEntries(
    fmt(`o|${tz}`, {
      timeZone: tz,
      hourCycle: 'h23',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    })
      .formatToParts(date)
      .map((p) => [p.type, p.value]),
  )
  const asUtc = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour % 24, parts.minute, parts.second)
  return Math.round((asUtc - Math.floor(date.getTime() / 1000) * 1000) / 60000)
}

export function formatOffset(minutes) {
  const sign = minutes < 0 ? '-' : '+'
  const abs = Math.abs(minutes)
  const h = Math.floor(abs / 60)
  const m = abs % 60
  return m ? `${sign}${h}:${String(m).padStart(2, '0')}` : `${sign}${h}`
}

/** 'Today' / 'Tomorrow' / 'Yesterday' for that zone compared with here. */
export function dayLabel(tz, date = new Date()) {
  const key = (zone) => fmt(`k|${zone}`, { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(date)
  const there = key(tz)
  const here = key(localZone())
  if (there === here) return 'Today'
  return there > here ? 'Tomorrow' : 'Yesterday'
}

export function formatDuration(ms) {
  const s = Math.max(0, Math.ceil(ms / 1000))
  const h = Math.floor(s / 3600)
  const m = Math.floor((s % 3600) / 60)
  const sec = s % 60
  const pad = (n) => String(n).padStart(2, '0')
  return h ? `${h}:${pad(m)}:${pad(sec)}` : `${pad(m)}:${pad(sec)}`
}

export function allTimeZones() {
  try {
    return Intl.supportedValuesOf('timeZone')
  } catch {
    return ['UTC', 'Europe/London', 'America/New_York', 'America/Los_Angeles', 'Asia/Tokyo', 'Asia/Manila', 'Australia/Sydney']
  }
}
