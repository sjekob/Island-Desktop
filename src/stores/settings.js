import { reactive, watch } from 'vue'
import { load, save } from '../lib/storage'
import { isHex, isLight, mix } from '../lib/color'

const KEY = 'island.settings.v1'

export const WIDGET_IDS = ['clock', 'music', 'volume', 'timer', 'ai', 'notes', 'clipboard', 'inbox', 'device']

/** How the expanded island shows widgets. */
export const LAYOUTS = [
  { id: 'tabs', title: 'Tabs', hint: 'One widget at a time, switch with the icons.' },
  { id: 'scroll', title: 'Scroll', hint: 'Every widget in one scrollable feed.' },
  { id: 'carousel', title: 'Carousel', hint: 'Swipe or scroll sideways between widgets.' },
]

export const THEMES = [
  { id: 'midnight', title: 'Midnight', hint: 'Deep black with a soft glow.' },
  { id: 'graphite', title: 'Graphite', hint: 'Warm, lifted greys.' },
  { id: 'glass', title: 'Glass', hint: 'See-through, with a bright edge.' },
]

export const ACCENTS = [
  { id: 'iris', title: 'Iris', color: '#9d8cff' },
  { id: 'ocean', title: 'Ocean', color: '#5ab8ff' },
  { id: 'mint', title: 'Mint', color: '#4fe0b0' },
  { id: 'amber', title: 'Amber', color: '#ffbe55' },
  { id: 'rose', title: 'Rose', color: '#ff7fa2' },
  { id: 'pearl', title: 'Pearl', color: '#f2f2f7' },
]

export const TOKEN_PILL = [
  { id: 'active', title: 'While an AI is working' },
  { id: 'always', title: 'Always' },
  { id: 'off', title: 'Never' },
]

const defaults = () => ({
  layout: 'tabs',
  theme: 'midnight',
  accent: 'iris',
  islandColor: '', // your own island colour as #rrggbb; '' keeps the theme's
  glassTint: 80,
  hidden: false,
  autoHide: false,
  tokenPill: 'active',
  aiLive: true, // ask Claude Code for the current plan limits
  sideLimit: 'five', // which plan limit the side ring shows: 'five' (5-hour) or 'week'
  aiOn: true, // false: no AI tab, side bar, alerts or log reading at all
  sideDock: true,
  sideHidden: false,
  sideEdge: 'right',
  sidePos: 0.5, // 0 at the top of the screen, 1 at the bottom
  sideBrandColors: false,
  aiBudget: 0, // millions of tokens a day; 0 compares today with your busiest day
  aiAlerts: true,
  hideFullscreen: true,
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
  // Keep the widget list in step with this version: new widgets slot in where this version puts them.
  s.order = s.order.filter((id) => WIDGET_IDS.includes(id))
  WIDGET_IDS.forEach((id, i) => {
    if (s.order.includes(id)) return
    const before = WIDGET_IDS.slice(0, i).reverse().find((x) => s.order.includes(x))
    s.order.splice(before ? s.order.indexOf(before) + 1 : 0, 0, id)
  })
  s.disabled = s.disabled.filter((id) => WIDGET_IDS.includes(id))
  if (!LAYOUTS.some((l) => l.id === s.layout)) s.layout = 'tabs'
  if (!THEMES.some((t) => t.id === s.theme)) s.theme = 'midnight'
  if (!ACCENTS.some((a) => a.id === s.accent)) s.accent = 'iris'
  if (!isHex(s.islandColor)) s.islandColor = ''
  if (!TOKEN_PILL.some((t) => t.id === s.tokenPill)) s.tokenPill = 'active'
  s.aiBudget = Math.min(100000, Math.max(0, Number(s.aiBudget) || 0))
  if (s.sideLimit !== 'week') s.sideLimit = 'five'
  if (s.sideEdge !== 'left') s.sideEdge = 'right'
  s.sidePos = Number.isFinite(s.sidePos) ? Math.min(1, Math.max(0, s.sidePos)) : 0.5
  s.glassTint = Math.min(92, Math.max(35, Number(s.glassTint) || 80))
  return s
}

/** True in the AI side bar's own little window. */
export const LIMIT_CHOICES = [
  { id: 'five', title: '5-hour limit', short: '5h' },
  { id: 'week', title: 'Weekly limit', short: 'wk' },
]

export const isSideView = typeof location !== 'undefined' && new URLSearchParams(location.search).get('view') === 'side'

export const settings = reactive(loadSettings())

export const accentColor = () => ACCENTS.find((a) => a.id === settings.accent)?.color ?? ACCENTS[0].color

/** Classes and CSS variables that paint the island and the side bar in the chosen colours. */
export function themePaint() {
  const color = settings.islandColor
  const light = !!color && isLight(color)
  return {
    classes: ['theme-' + settings.theme, { tinted: !!color, 'ink-dark': light }],
    style: {
      // The accent colours are pale, so they are deepened on a light island.
      '--accent': light ? mix(accentColor(), '#000000', 0.5) : accentColor(),
      '--tint': settings.glassTint / 100,
      ...(color ? { '--island-color': color } : {}),
    },
  }
}

/** Which page of the settings is open. */
export const settingsView = reactive({ tab: 'look' })

// The island window owns the settings. The side bar only follows along, so the two can't overwrite each other.
if (isSideView) window.addEventListener('storage', (e) => e.key === KEY && Object.assign(settings, loadSettings()))
else watch(settings, (value) => save(KEY, value), { deep: true })
