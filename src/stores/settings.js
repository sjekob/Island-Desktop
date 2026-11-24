import { reactive, watch } from 'vue'
import { load, save } from '../lib/storage'

const KEY = 'island.settings.v1'

export const WIDGET_IDS = ['clock', 'music', 'timer', 'notes', 'clipboard', 'inbox', 'device']

/** How the expanded island shows widgets. */
export const LAYOUTS = [
  { id: 'tabs', title: 'Tabs', hint: 'One widget at a time, switch with the icons.' },
  { id: 'scroll', title: 'Scroll', hint: 'Every widget in one scrollable feed.' },
  { id: 'carousel', title: 'Carousel', hint: 'Swipe or scroll sideways between widgets.' },
]

const defaults = () => ({
  layout: 'tabs',
  peekOnTrack: true,
  order: [...WIDGET_IDS],
  disabled: [],
  clocks: [
    { label: 'London', tz: 'Europe/London' },
    { label: 'New York', tz: 'America/New_York' },
    { label: 'Tokyo', tz: 'Asia/Tokyo' },
  ],
  use24h: false,
  focusMin: 25,
  breakMin: 5,
  sound: true,
  dnd: false,
  hoverExpand: false,
  autoClipboard: false,
})

function loadSettings() {
  const s = { ...defaults(), ...load(KEY, {}) }
  // Keep the widget list in step with this version.
  s.order = s.order.filter((id) => WIDGET_IDS.includes(id))
  for (const id of WIDGET_IDS) if (!s.order.includes(id)) s.order.push(id)
  s.disabled = s.disabled.filter((id) => WIDGET_IDS.includes(id))
  if (!LAYOUTS.some((l) => l.id === s.layout)) s.layout = 'tabs'
  return s
}

export const settings = reactive(loadSettings())

watch(settings, (value) => save(KEY, value), { deep: true })
