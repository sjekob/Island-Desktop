<script setup>
import { computed, ref } from 'vue'
import Icon from '../components/Icon.vue'
import { timer, isActive, start, pause, reset, skip, setDuration, completedToday } from '../stores/timer'
import { requestNotifications } from '../stores/inbox'
import { formatDuration } from '../lib/time'

const presets = [5, 15, 25, 45, 60]
const custom = ref('')
const notifPermission = ref('Notification' in window ? Notification.permission : 'unsupported')

const progress = computed(() => (timer.totalMs ? 100 * (1 - timer.remainingMs / timer.totalMs) : 0))
const startLabel = computed(() => (timer.running ? 'Pause' : isActive() ? 'Resume' : 'Start'))
const done = computed(() => {
  const n = completedToday()
  return n === 1 ? '1 focus session today' : `${n} focus sessions today`
})

function toggle() {
  timer.running ? pause() : start()
}

function setCustom() {
  const n = parseInt(custom.value, 10)
  if (n >= 1 && n <= 600) {
    setDuration(n)
    custom.value = ''
  }
}

async function allowAlerts() {
  notifPermission.value = await requestNotifications()
}
</script>

<template>
  <div class="timer">
    <div class="timer-main">
      <p class="muted tiny caps">{{ timer.mode === 'focus' ? 'Focus' : 'Break' }}</p>
      <p class="timer-big" role="timer" aria-live="off">{{ formatDuration(timer.remainingMs) }}</p>
      <div
        class="bar"
        role="progressbar"
        aria-label="Time used"
        :aria-valuenow="Math.round(progress)"
        aria-valuemin="0"
        aria-valuemax="100"
      >
        <span :style="{ width: progress + '%' }" />
      </div>
      <div class="row center gap">
        <button type="button" class="btn primary" @click="toggle">
          <Icon :name="timer.running ? 'pause' : 'play'" :size="14" /> {{ startLabel }}
        </button>
        <button type="button" class="btn" title="Reset" @click="reset"><Icon name="reset" :size="14" /> Reset</button>
        <button
          type="button"
          class="btn"
          :title="timer.mode === 'focus' ? 'Skip to break' : 'Skip to focus'"
          @click="skip"
        >
          <Icon name="skip" :size="14" /> Skip
        </button>
      </div>
      <p class="muted tiny">{{ done }}</p>
    </div>

    <div class="timer-side">
      <p class="muted tiny">Length</p>
      <div class="chips">
        <button v-for="m in presets" :key="m" type="button" class="btn small" @click="setDuration(m)">{{ m }}m</button>
      </div>
      <label class="muted tiny" for="custom-min">Custom (minutes)</label>
      <div class="row gap-sm">
        <input
          id="custom-min"
          v-model="custom"
          class="input"
          inputmode="numeric"
          placeholder="e.g. 50"
          @keydown.enter="setCustom"
        />
        <button type="button" class="btn small" @click="setCustom">Set</button>
      </div>
      <button v-if="notifPermission === 'default'" type="button" class="link tiny" @click="allowAlerts">
        Alert me in other tabs and apps
      </button>
    </div>
  </div>
</template>
