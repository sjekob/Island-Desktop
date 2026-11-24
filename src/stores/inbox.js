import { reactive } from 'vue'
import { settings } from './settings'

// The island's own alerts (timer finished, battery, ...).
export const inbox = reactive({
  items: [],
  unread: 0,
  /** Latest alert to show as a peek; the island watches this. */
  peek: null,
})

let nextId = 1

/**
 * keep: add to the inbox list (false for passing things like "now playing").
 * art: image URL shown in the peek instead of an icon.
 */
export function notify({ app, title, body = '', icon = 'bell', widget = 'inbox', force = false, peek = true, keep = true, art = null }) {
  const item = { id: nextId++, app, title, body, icon, art, time: Date.now() }
  if (keep) {
    inbox.items.unshift(item)
    if (inbox.items.length > 50) inbox.items.length = 50
    inbox.unread++
  }

  const allowed = force || !settings.dnd
  if (peek && allowed) inbox.peek = { ...item, widget, seconds: force ? 8 : 4 }

  // If you're in another tab or app, also use a system notification (when allowed).
  if (keep && allowed && document.visibilityState === 'hidden') systemNotification(title, body)
}

export function clearInbox() {
  inbox.items.splice(0)
  inbox.unread = 0
}

function systemNotification(title, body) {
  if (!('Notification' in window) || Notification.permission !== 'granted') return
  try {
    new Notification(title, { body, icon: '/icon.svg', tag: 'island' })
  } catch {
    /* some browsers only allow this from a service worker */
  }
}

export async function requestNotifications() {
  if (!('Notification' in window)) return 'unsupported'
  if (Notification.permission !== 'default') return Notification.permission
  return Notification.requestPermission()
}
