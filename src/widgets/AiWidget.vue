<script setup>
import { computed, ref } from 'vue'
import Icon from '../components/Icon.vue'
import { ai, usedSources, combine, formatTokens, aiBusy } from '../stores/ai'
import { useNow, formatDate } from '../lib/time'

const now = useNow()
const picked = ref('all')

const shown = computed(() => {
  const list = usedSources.value.filter((s) => picked.value === 'all' || s.id === picked.value)
  return combine(list.length ? list : usedSources.value)
})

const PARTS = [
  { key: 'input', label: 'Input', hint: 'Fresh text sent to the model' },
  { key: 'output', label: 'Output', hint: 'Text the model wrote, including thinking' },
  { key: 'cacheWrite', label: 'Cache write', hint: 'Context saved for reuse' },
  { key: 'cacheRead', label: 'Cache read', hint: 'Saved context reused. Usually the largest, and the cheapest.' },
]

const days = computed(() => {
  const values = shown.value.days
  const max = Math.max(1, ...values)
  return values.map((value, i) => {
    const date = new Date(now.value)
    date.setDate(date.getDate() - (6 - i))
    return {
      value,
      height: value ? Math.max(6, (100 * value) / max) : 0,
      label: i === 6 ? 'Today' : formatDate(date, { weekday: 'short' }),
      title: `${formatDate(date, { month: 'short', day: 'numeric' })}: ${value.toLocaleString()} tokens`,
    }
  })
})

const exact = (n) => `${Number(n || 0).toLocaleString()} tokens`

const lastSeen = computed(() => {
  const at = shown.value.lastAt
  if (!at) return ''
  const mins = Math.floor((now.value - at) / 60000)
  if (mins < 1) return 'just now'
  if (mins < 60) return `${mins}m ago`
  const hours = Math.floor(mins / 60)
  return hours < 24 ? `${hours}h ago` : `${Math.floor(hours / 24)}d ago`
})
</script>

<template>
  <div class="ai">
    <div v-if="!ai.available" class="music-setup">
      <span class="setup-icon"><Icon name="spark" :size="22" /></span>
      <strong>Token usage needs Island for Windows</strong>
      <p class="muted small">
        The counts come from logs that Claude Code, Codex CLI and Gemini CLI keep on your PC. A website isn't allowed to
        read them.
      </p>
    </div>

    <div v-else-if="!usedSources.length" class="music-setup">
      <span class="setup-icon"><Icon name="spark" :size="22" /></span>
      <strong>{{ ai.ready && !ai.scanning ? 'No usage in the last 7 days' : 'Reading your AI logs…' }}</strong>
      <p class="muted small">Use Claude Code, Codex CLI or Gemini CLI and the tokens show up here by themselves.</p>
    </div>

    <div v-else class="ai-body scroll">
      <div v-if="usedSources.length > 1" class="chips" role="group" aria-label="Source">
        <button type="button" class="chip" :class="{ on: picked === 'all' }" @click="picked = 'all'">All</button>
        <button v-for="s in usedSources" :key="s.id" type="button" class="chip" :class="{ on: picked === s.id }" @click="picked = s.id">
          {{ s.name }}
        </button>
      </div>

      <div class="ai-hero">
        <div class="card ai-stat">
          <span class="muted tiny">Today <span v-if="aiBusy" class="ai-live">● working</span></span>
          <strong class="ai-big" :title="exact(shown.today.total)">{{ formatTokens(shown.today.total) }}</strong>
          <span class="muted tiny">{{ shown.today.replies }} replies<template v-if="lastSeen"> · last {{ lastSeen }}</template></span>
        </div>
        <div class="card ai-stat">
          <span class="muted tiny">Last 5 hours</span>
          <strong class="ai-big" :title="exact(shown.window.total)">{{ formatTokens(shown.window.total) }}</strong>
          <span class="muted tiny">{{ formatTokens(shown.window.output) }} written by the AI</span>
        </div>
      </div>

      <dl class="ai-parts">
        <div v-for="p in PARTS" :key="p.key" class="card" :title="`${p.hint} (${exact(shown.today[p.key])} today)`">
          <dt class="muted tiny">{{ p.label }}</dt>
          <dd>{{ formatTokens(shown.today[p.key]) }}</dd>
        </div>
      </dl>

      <div class="card ai-chart">
        <span class="muted tiny">Last 7 days</span>
        <ol class="ai-bars">
          <li v-for="(d, i) in days" :key="i" :title="d.title" :class="{ today: i === 6 }">
            <span class="ai-col"><span :style="{ height: d.height + '%' }" /></span>
            <span class="muted tiny">{{ d.label }}</span>
            <span class="sr-only">{{ d.title }}</span>
          </li>
        </ol>
      </div>

      <ul v-if="shown.models.length" class="ai-models">
        <li v-for="m in shown.models" :key="m.name" class="row between tiny">
          <span class="truncate">{{ m.name }}</span>
          <span class="muted" :title="exact(m.total)">{{ formatTokens(m.total) }} today</span>
        </li>
      </ul>

      <p v-if="shown.context" class="muted tiny">
        Latest conversation is carrying {{ formatTokens(shown.context.tokens) }} tokens of context ({{ shown.context.model }}).
      </p>
      <p class="muted tiny">
        <template v-if="ai.scanning">Still reading older logs… </template>
        Counted from the logs on this PC. Chats on claude.ai, ChatGPT or Gemini in a browser aren't logged here, and this
        isn't your plan's remaining limit.
      </p>
    </div>
  </div>
</template>
