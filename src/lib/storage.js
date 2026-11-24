// Everything is kept in this browser's localStorage. Nothing is sent anywhere.
export function load(key, fallback) {
  try {
    const raw = localStorage.getItem(key)
    return raw == null ? fallback : JSON.parse(raw)
  } catch {
    return fallback
  }
}

export function save(key, value) {
  try {
    localStorage.setItem(key, JSON.stringify(value))
  } catch {
    /* storage full or blocked */
  }
}

export const uid = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36)
