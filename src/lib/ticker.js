// One shared 250 ms tick for clocks and the timer.
// When the island is popped out, the tick runs on the pop-out window, whose timers
// aren't slowed down like a background tab's are.
const subscribers = new Set()
let host = window
let handle = null

function run() {
  for (const fn of subscribers) fn()
}

function ensure() {
  if (handle == null && subscribers.size) handle = host.setInterval(run, 250)
}

export function onTick(fn) {
  subscribers.add(fn)
  ensure()
  return () => subscribers.delete(fn)
}

export function setTickWindow(win) {
  if (handle != null) {
    try { host.clearInterval(handle) } catch { /* window already closed */ }
  }
  handle = null
  host = win
  ensure()
}
