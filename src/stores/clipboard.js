import { reactive, watch } from 'vue'
import { load, save, uid } from '../lib/storage'
import { settings } from './settings'

// History lives in memory; only pinned items are saved (in this browser).
const PINNED_KEY = 'island.clips.pinned.v1'
const MAX_ITEMS = 40

export const clips = reactive({
  items: load(PINNED_KEY, []).map((text) => ({ id: uid(), text, pinned: true, time: Date.now() })),
  status: '',
})

watch(
  () => clips.items.filter((c) => c.pinned).map((c) => c.text),
  (texts) => save(PINNED_KEY, texts),
)

export function addClip(text) {
  if (!text || !text.trim()) return
  text = text.slice(0, 50_000)
  const index = clips.items.findIndex((c) => c.text === text)
  if (index >= 0) {
    const [existing] = clips.items.splice(index, 1)
    existing.time = Date.now()
    clips.items.unshift(existing)
    return
  }
  clips.items.unshift({ id: uid(), text, pinned: false, time: Date.now() })
  const unpinned = clips.items.filter((c) => !c.pinned)
  for (const extra of unpinned.slice(MAX_ITEMS)) clips.items.splice(clips.items.indexOf(extra), 1)
}

/** Read what's on the clipboard now. `win` matters when the island is popped out. */
export async function captureClipboard(win = window, { silent = false } = {}) {
  try {
    const text = await win.navigator.clipboard.readText()
    addClip(text)
    if (!silent) clips.status = text ? '' : 'The clipboard has no text right now.'
  } catch {
    if (!silent) clips.status = 'The browser blocked reading the clipboard. Allow it for this site, or press Ctrl+V here.'
  }
}

export async function copyClip(clip, win = window) {
  try {
    await win.navigator.clipboard.writeText(clip.text)
    addClip(clip.text)
    clips.status = 'Copied. Paste it anywhere with Ctrl+V.'
    return true
  } catch {
    clips.status = "Couldn't copy. Click inside the island first, then try again."
    return false
  }
}

export const togglePin = (clip) => (clip.pinned = !clip.pinned)
export const removeClip = (clip) => clips.items.splice(clips.items.indexOf(clip), 1)
export function clearUnpinned() {
  for (const clip of clips.items.filter((c) => !c.pinned)) removeClip(clip)
}

async function canReadSilently(win) {
  try {
    const status = await win.navigator.permissions.query({ name: 'clipboard-read' })
    return status.state === 'granted'
  } catch {
    return false
  }
}

/** Picks up what you copied in other apps whenever you come back to the island (if allowed). */
export function watchWindow(win) {
  win.addEventListener('focus', async () => {
    if (settings.autoClipboard && (await canReadSilently(win))) captureClipboard(win, { silent: true })
  })
  // Anything copied inside the page itself.
  win.document.addEventListener('copy', () => {
    const text = win.getSelection()?.toString()
    if (text) addClip(text)
  })
}
