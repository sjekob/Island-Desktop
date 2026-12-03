<script setup>
import { computed, onMounted, ref } from 'vue'
import Icon from '../components/Icon.vue'
import { ai, usedSources, combine, formatTokens, formatCost, isBusy, isOpen, budgetPercent, refreshLimits } from '../stores/ai'
import { settings, LIMIT_CHOICES } from '../stores/settings'
import { desktop } from '../lib/desktop'
import { useNow, formatDate, formatTime } from '../lib/time'

const now = useNow()

// The tool picked here, or by clicking its ring on the side bar.
const picked = computed(() => (usedSources.value.some((s) => s.id === ai.pick) ? ai.pick : 'all'))
const shown = computed(() => combine(usedSources.value.filter((s) => picked.value === 'all' || s.id === picked.value)))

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

// ---- Estimated cost ----
const cost = computed(() => {
  const { today, week } = shown.value
  if (!(week.total > week.unpriced)) return null // none of these models has a known price
  return { today: today.cost, week: week.cost, partial: week.unpriced > 0 }
})

// ---- Plan limits and budget ----
const resets = (at) => {
  if (!at) return 'no window running'
  const date = new Date(at)
  const time = formatTime(date, { h24: settings.use24h })
  return at - now.value < 20 * 3600_000 ? time : `${formatDate(date, { weekday: 'short' })} ${time}`
}

const when = (at) => {
  const date = new Date(at)
  const time = formatTime(date, { h24: settings.use24h })
  return date.toDateString() === new Date(now.value).toDateString() ? time : `${formatDate(date, { weekday: 'short' })} ${time}`
}

const meters = computed(() => {
  const list = shown.value.limits
    .filter(isOpen)
    .map((l) => ({
      key: l.source + l.label,
      label: usedSources.value.length > 1 ? `${l.source} ${l.label.toLowerCase()}` : l.label,
      percent: Math.round(l.used),
      atLeast: l.behind,
      note: [l.behind ? `as of ${when(l.seenAt)}` : '', l.resetsAt ? `resets ${resets(l.resetsAt)}` : resets(0)].filter(Boolean).join(' · '),
    }))
  if (budgetPercent.value != null && picked.value === 'all') {
    list.push({ key: 'budget', label: 'Daily budget', percent: budgetPercent.value, note: `of ${formatTokens(settings.aiBudget * 1e6)} tokens` })
  }
  return list.map((m) => ({ ...m, level: m.percent >= 100 ? 'over' : m.percent >= 80 ? 'near' : '' }))
})

const canPickRing = computed(() => !!desktop?.sideShape && settings.sideDock && shown.value.limits.some(isOpen))

// ---- Where the Claude limits come from ----
onMounted(refreshLimits)

const liveNote = computed(() => {
  const claude = (picked.value === 'all' || picked.value === 'claude') && usedSources.value.some((s) => s.id === 'claude')
  if (!claude || !desktop?.aiRefresh) return null
  if (!settings.aiLive) return { warn: true, text: "Live limits are off, so Claude's figures can be old or missing.", action: 'on' }
  const state = ai.live?.state
  if (state === 'ok') return { text: `Live from Claude Code, checked ${when(ai.live.at)}`, action: 'check' }
  if (state === 'failed') return { warn: true, text: "Claude Code didn't answer. Showing its last saved figures.", action: 'check' }
  if (state === 'missing') return { warn: true, text: "Claude Code's program wasn't found. Showing its last saved figures." }
  if (state === 'blocked') return { warn: true, text: 'Live check stopped: this Claude Code version would spend tokens on it.' }
  return { text: 'Checking the live limits…' }
})

// ---- Projects ----
const allProjects = ref(false)
const projects = computed(() => shown.value.projects)
const visibleProjects = computed(() => (allProjects.value ? projects.value : projects.value.slice(0, 4)))
const busiest = computed(() => Math.max(1, ...projects.value.map((p) => p.week)))
</script>

<template>
  <div class="ai">
    <div v-if="!ai.available" class="music-setup">
      <span class="setup-icon"><Icon name="spark" :size="22" /></span>
      <strong>Token usage needs Island for Windows</strong>
      <p class="muted small">
        The counts come from logs that Claude Code, Antigravity, Codex CLI and Gemini CLI keep on your PC. A website isn't
        allowed to read them.
      </p>
      <button type="button" class="chip" @click="settings.aiOn = false">I don't need AI tracking</button>
    </div>

    <div v-else-if="!usedSources.length" class="music-setup">
      <span class="setup-icon"><Icon name="spark" :size="22" /></span>
      <strong>{{ ai.ready && !ai.scanning ? 'No usage in the last 7 days' : 'Reading your AI logs…' }}</strong>
      <p class="muted small">Use Claude Code, Antigravity, Codex CLI or Gemini CLI and the tokens show up here by themselves.</p>
      <button type="button" class="chip" @click="settings.aiOn = false">I don't use AI, turn this off</button>
    </div>

    <div v-else class="ai-body scroll">
      <div v-if="usedSources.length > 1" class="chips" role="group" aria-label="Source">
        <button type="button" class="chip" :class="{ on: picked === 'all' }" @click="ai.pick = 'all'">All</button>
        <button v-for="s in usedSources" :key="s.id" type="button" class="chip" :class="{ on: picked === s.id }" @click="ai.pick = s.id">
          {{ s.name }}
        </button>
      </div>

      <div class="ai-hero">
        <div class="card ai-stat">
          <span class="muted tiny">Today <span v-if="isBusy(shown.lastAt)" class="ai-live">● working</span></span>
          <strong class="ai-big" :title="exact(shown.today.total)">{{ formatTokens(shown.today.total) }}</strong>
          <span class="muted tiny">{{ shown.today.replies }} replies<template v-if="lastSeen"> · last {{ lastSeen }}</template></span>
        </div>
        <div class="card ai-stat">
          <span class="muted tiny">{{ shown.windowFrom ? 'This 5-hour window' : 'Last 5 hours' }}</span>
          <strong class="ai-big" :title="exact(shown.window.total)">{{ formatTokens(shown.window.total) }}</strong>
          <span class="muted tiny">{{ formatTokens(shown.window.output) }} written by the AI</span>
        </div>
      </div>

      <div v-if="meters.length || liveNote" class="card ai-meters">
        <div v-for="m in meters" :key="m.key" class="ai-meter" :class="m.level">
          <span class="row between tiny">
            <span>{{ m.label }}</span>
            <span><b>{{ m.atLeast ? '≥ ' : '' }}{{ m.percent }}%</b> <span class="muted">{{ m.note }}</span></span>
          </span>
          <span class="ai-track"><span :style="{ width: Math.min(100, m.percent) + '%' }" /></span>
        </div>
        <div v-if="liveNote" class="row between tiny ai-live-note">
          <span :class="liveNote.warn ? 'warn' : 'muted'">{{ liveNote.text }}</span>
          <button v-if="liveNote.action === 'on'" type="button" class="chip" @click="settings.aiLive = true">Turn on</button>
          <button v-else-if="liveNote.action === 'check'" type="button" class="chip" @click="refreshLimits">Check now</button>
        </div>
        <div v-if="canPickRing" class="chips tiny" role="group" aria-label="Side bar ring shows">
          <span class="muted">Side ring shows</span>
          <button
            v-for="c in LIMIT_CHOICES"
            :key="c.id"
            type="button"
            class="chip"
            :class="{ on: settings.sideLimit === c.id }"
            :aria-pressed="settings.sideLimit === c.id"
            @click="settings.sideLimit = c.id"
          >
            {{ c.title }}
          </button>
        </div>
      </div>

      <div v-if="cost" class="card ai-cost">
        <span class="muted tiny">Estimated cost at API prices</span>
        <span><b>≈ {{ formatCost(cost.today) }}</b> <span class="muted tiny">today</span></span>
        <span><b>≈ {{ formatCost(cost.week) }}</b> <span class="muted tiny">7 days</span></span>
        <span class="muted tiny ai-cost-note">
          An estimate, not your bill: a subscription doesn't charge per token.<template v-if="cost.partial"> Models without a known price are left out.</template>
        </span>
      </div>

      <dl class="ai-parts">
        <div v-for="p in PARTS" :key="p.key" class="card" :title="`${p.hint} (${exact(shown.today[p.key])} today)`">
          <dt class="muted tiny">{{ p.label }}</dt>
          <dd>{{ formatTokens(shown.today[p.key]) }}</dd>
        </div>
      </dl>

      <div v-if="projects.length" class="card ai-projects">
        <div class="ai-project head muted tiny">
          <span>Projects</span>
          <span>Today</span>
          <span>7 days</span>
        </div>
        <div v-for="p in visibleProjects" :key="p.name" class="ai-project tiny">
          <span class="ai-project-name" :title="p.weekCost ? `${p.name}: about ${formatCost(p.weekCost)} at API prices over 7 days` : p.name">
            <span class="truncate">{{ p.name }}</span>
            <span class="ai-share" :style="{ width: (100 * p.week) / busiest + '%' }" />
          </span>
          <span :title="exact(p.today)">{{ p.today ? formatTokens(p.today) : '–' }}</span>
          <span class="muted" :title="exact(p.week)">{{ formatTokens(p.week) }}</span>
        </div>
        <button v-if="projects.length > 4" type="button" class="chip ai-more" @click="allProjects = !allProjects">
          {{ allProjects ? 'Show fewer' : `Show all ${projects.length}` }}
        </button>
      </div>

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
          <span class="muted" :title="exact(m.total)">
            {{ formatTokens(m.total) }} today<template v-if="m.cost"> · ≈ {{ formatCost(m.cost) }}</template>
          </span>
        </li>
      </ul>

      <p v-if="shown.context" class="muted tiny">
        Latest conversation is carrying {{ formatTokens(shown.context.tokens) }} tokens of context ({{ shown.context.model }}).
      </p>
      <p class="muted tiny">
        <template v-if="ai.scanning">Still reading older logs… </template>
        Counted from the logs on this PC. Chats on claude.ai, ChatGPT or Gemini in a browser aren't logged here.
        <template v-if="!shown.limits.length"> Your plan's remaining limit isn't in these logs.</template>
      </p>
    </div>
  </div>
</template>
