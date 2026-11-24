<script setup>
import { computed, onMounted, ref } from 'vue'
import { device } from '../stores/device'
import { useNow } from '../lib/time'

const now = useNow()
const storage = ref(null)

onMounted(async () => {
  try {
    const { usage } = await navigator.storage.estimate()
    storage.value = usage
  } catch {
    /* not available */
  }
})

const battery = computed(() => {
  const b = device.battery
  if (!b) return { value: '—', pct: 0, sub: 'Not shared by this browser' }
  const pct = Math.round(b.level * 100)
  let sub = b.charging ? (pct >= 99 ? 'Plugged in, full' : 'Charging') : 'On battery'
  const secs = b.charging ? b.chargingTime : b.dischargingTime
  if (Number.isFinite(secs) && secs > 0) {
    const h = Math.floor(secs / 3600)
    const m = Math.round((secs % 3600) / 60)
    sub += b.charging ? ` · full in ${h}h ${m}m` : ` · ${h}h ${m}m left`
  }
  return { value: `${pct}%`, pct, sub }
})

const network = computed(() => {
  if (!device.online) return { value: 'Offline', sub: 'No connection' }
  const c = device.connection
  if (!c) return { value: 'Online', sub: 'Connected' }
  return {
    value: 'Online',
    sub: [c.type?.toUpperCase(), c.downlink ? `~${c.downlink} Mbps` : null, c.rtt ? `${c.rtt} ms` : null]
      .filter(Boolean)
      .join(' · '),
  }
})

const hardware = computed(() => ({
  value: `${navigator.hardwareConcurrency || '?'} cores`,
  sub: [navigator.deviceMemory ? `${navigator.deviceMemory}+ GB RAM` : null, `${screen.width}×${screen.height}`]
    .filter(Boolean)
    .join(' · '),
}))

const session = computed(() => {
  const mins = Math.floor((now.value - device.startedAt) / 60000)
  const value = mins < 60 ? `${mins}m` : `${Math.floor(mins / 60)}h ${mins % 60}m`
  const kb = storage.value != null ? `${Math.max(1, Math.round(storage.value / 1024))} KB saved here` : ''
  return { value, sub: kb || 'Time since you opened Island' }
})
</script>

<template>
  <div class="tiles">
    <div class="card tile">
      <span class="muted tiny">Battery</span>
      <strong class="tile-value">{{ battery.value }}</strong>
      <div class="bar"><span :style="{ width: battery.pct + '%' }" /></div>
      <span class="muted tiny truncate">{{ battery.sub }}</span>
    </div>
    <div class="card tile">
      <span class="muted tiny">Network</span>
      <strong class="tile-value">{{ network.value }}</strong>
      <span class="muted tiny truncate">{{ network.sub }}</span>
    </div>
    <div class="card tile">
      <span class="muted tiny">This device</span>
      <strong class="tile-value">{{ hardware.value }}</strong>
      <span class="muted tiny truncate">{{ hardware.sub }}</span>
    </div>
    <div class="card tile">
      <span class="muted tiny">Open for</span>
      <strong class="tile-value">{{ session.value }}</strong>
      <span class="muted tiny truncate">{{ session.sub }}</span>
    </div>
  </div>
</template>
