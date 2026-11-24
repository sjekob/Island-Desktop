import { reactive } from 'vue'
import { notify } from './inbox'

// Battery and network info the browser is willing to share.
export const device = reactive({
  battery: null, // { level, charging, chargingTime, dischargingTime } or null if not available
  online: navigator.onLine,
  connection: null,
  startedAt: Date.now(),
})

let lowWarned = false

function readConnection() {
  const c = navigator.connection
  device.connection = c ? { type: c.effectiveType, downlink: c.downlink, rtt: c.rtt, saveData: c.saveData } : null
}

export async function startDeviceWatch() {
  window.addEventListener('online', () => {
    device.online = true
    notify({ app: 'Network', title: 'Back online', icon: 'wifi', widget: 'device' })
  })
  window.addEventListener('offline', () => {
    device.online = false
    notify({ app: 'Network', title: "You're offline", icon: 'wifi', widget: 'device' })
  })
  readConnection()
  navigator.connection?.addEventListener('change', readConnection)

  if (!navigator.getBattery) return
  try {
    const battery = await navigator.getBattery()
    const read = () =>
      (device.battery = {
        level: battery.level,
        charging: battery.charging,
        chargingTime: battery.chargingTime,
        dischargingTime: battery.dischargingTime,
      })
    read()
    battery.addEventListener('levelchange', () => {
      read()
      const pct = Math.round(battery.level * 100)
      if (!battery.charging && pct <= 20 && !lowWarned) {
        lowWarned = true
        notify({ app: 'Battery', title: 'Battery low', body: `${pct}% left. Plug in soon.`, icon: 'battery', widget: 'device' })
      }
    })
    battery.addEventListener('chargingchange', () => {
      read()
      if (battery.charging) lowWarned = false
      const pct = Math.round(battery.level * 100)
      notify({
        app: 'Battery',
        title: battery.charging ? 'Charging' : 'On battery',
        body: `${pct}%`,
        icon: battery.charging ? 'bolt' : 'battery',
        widget: 'device',
      })
    })
    battery.addEventListener('chargingtimechange', read)
    battery.addEventListener('dischargingtimechange', read)
  } catch {
    /* not available */
  }
}
