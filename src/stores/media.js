import { computed, reactive, watch } from 'vue'
import { notify } from './inbox'
import { settings } from './settings'

// Now-playing info comes from the "Island Media Bridge" browser extension (see /extension).
// It watches YouTube, YouTube Music, Spotify Web, SoundCloud... tabs and posts their state to this page.

const SITE_LABELS = {
  youtube: 'YouTube',
  ytmusic: 'YouTube Music',
  spotify: 'Spotify',
  soundcloud: 'SoundCloud',
  web: 'Browser',
}

export const media = reactive({
  /** True once the extension has said hello. */
  extension: false,
  sources: [],
  /** A source the user picked by hand; otherwise the most recently playing one wins. */
  pinnedKey: null,
})

export const currentSource = computed(() => {
  const list = media.sources
  if (media.pinnedKey) {
    const pinned = list.find((s) => s.key === media.pinnedKey)
    if (pinned) return pinned
  }
  const playing = list.filter((s) => s.playing).sort((a, b) => b.lastActive - a.lastActive)
  if (playing.length) return playing[0]
  return [...list].sort((a, b) => b.lastActive - a.lastActive)[0] ?? null
})

export const isPlaying = () => !!currentSource.value?.playing

/** Current position in seconds, moving forward smoothly between updates. */
export function positionOf(source, now = Date.now()) {
  if (!source) return 0
  let pos = source.position || 0
  if (source.playing) pos += (now - source.sampledAt) / 1000
  return source.duration ? Math.min(Math.max(pos, 0), source.duration) : Math.max(pos, 0)
}

export function sendCommand(source, cmd, value) {
  if (!source) return
  window.postMessage({ source: 'island-page', type: 'command', tabId: source.tabId, cmd, value }, location.origin)
  // Update right away; the next report from the tab confirms it.
  if (cmd === 'toggle') {
    source.position = positionOf(source)
    source.sampledAt = Date.now()
    source.playing = !source.playing
  }
  if (cmd === 'seek') {
    source.position = value
    source.sampledAt = Date.now()
  }
}

export function startMediaBridge() {
  window.addEventListener('message', (e) => {
    if (e.source !== window || e.data?.source !== 'island-ext') return
    const data = e.data
    if (data.type === 'hello') media.extension = true
    if (data.type === 'state' && Array.isArray(data.sources)) {
      media.extension = true
      const now = Date.now()
      media.sources = data.sources.map((s) => ({
        ...s,
        key: `tab-${s.tabId}`,
        siteLabel: SITE_LABELS[s.site] ?? s.site,
        sampledAt: now,
      }))
    }
  })
  // Ask the extension (if installed) to introduce itself.
  window.postMessage({ source: 'island-page', type: 'ping' }, location.origin)
}

// A short peek when a new song or video starts.
let lastTrack = null
watch(
  () => {
    const s = currentSource.value
    return s?.playing && s.title ? `${s.key}|${s.title}|${s.artist}` : null
  },
  (key) => {
    if (!key || key === lastTrack) return
    lastTrack = key
    const s = currentSource.value
    if (!settings.peekOnTrack) return
    notify({
      app: s.siteLabel,
      title: s.title,
      body: s.artist || s.siteLabel,
      icon: 'music',
      art: s.art,
      widget: 'music',
      keep: false,
    })
  },
)
