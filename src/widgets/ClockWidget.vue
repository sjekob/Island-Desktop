<script setup>
import { computed } from 'vue'
import { settings } from '../stores/settings'
import { useNow, timeParts, formatDate, formatTime, tzOffsetMinutes, formatOffset, dayLabel, localZone } from '../lib/time'

const now = useNow()

const main = computed(() => {
  const date = new Date(now.value)
  const { time, period } = timeParts(date, { h24: settings.use24h })
  const offset = -date.getTimezoneOffset()
  return {
    time,
    period,
    date: formatDate(date, { weekday: 'long', month: 'long', day: 'numeric' }),
    zone: `${localZone().replace(/_/g, ' ')} · UTC${formatOffset(offset)}`,
  }
})

const zones = computed(() => {
  const date = new Date(now.value)
  const here = -date.getTimezoneOffset()
  return settings.clocks.flatMap((clock) => {
    try {
      const diff = tzOffsetMinutes(clock.tz, date) - here
      return [{
        key: clock.label + clock.tz,
        label: clock.label,
        time: formatTime(date, { tz: clock.tz, h24: settings.use24h }),
        sub: `${dayLabel(clock.tz, date)}, ${diff === 0 ? 'same time' : formatOffset(diff) + 'h'}`,
      }]
    } catch {
      return []
    }
  })
})
</script>

<template>
  <div class="clock">
    <div class="clock-main">
      <p class="big-time">
        {{ main.time }}<span v-if="main.period" class="period">{{ main.period }}</span>
      </p>
      <p class="clock-date">{{ main.date }}</p>
      <p class="muted small">{{ main.zone }}</p>
    </div>
    <ul class="zones scroll" aria-label="World clocks">
      <li v-for="z in zones" :key="z.key" class="card zone">
        <div class="zone-name">
          <span class="truncate">{{ z.label }}</span>
          <span class="muted tiny">{{ z.sub }}</span>
        </div>
        <span class="zone-time">{{ z.time }}</span>
      </li>
      <li v-if="!zones.length" class="muted small">Add world clocks in Settings.</li>
    </ul>
  </div>
</template>
