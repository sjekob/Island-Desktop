import { computed, reactive, watch } from 'vue'
import { settings, isSideView } from './settings'
import { useNow } from '../lib/time'
import { desktop } from '../lib/desktop'

// Token counts come from the desktop app, which reads the logs your AI tools write on this PC
// (desktop/ai-watch.ps1). A website can't read those files, so on the web this stays empty.

export const ai = reactive({
  available: !!desktop?.onAi,
  /** True once the first numbers have arrived. */
  ready: false,
  /** True while older logs are still being read. */
  scanning: false,
  sources: [],
})

const FIELDS = ['input', 'output', 'cacheRead', 'cacheWrite', 'total', 'replies']

function sum(list) {
  const out = Object.fromEntries(FIELDS.map((f) => [f, 0]))
  for (const item of list) for (const f of FIELDS) out[f] += Number(item?.[f]) || 0
  return out
}

/** Several sources added up into one, in the same shape as a single source. */
export function combine(sources) {
  const newest = [...sources].sort((a, b) => (b.context?.at ?? 0) - (a.context?.at ?? 0))[0]
  return {
    today: sum(sources.map((s) => s.today)),
    window: sum(sources.map((s) => s.window)),
    days: Array.from({ length: 7 }, (_, i) => sources.reduce((n, s) => n + (Number(s.days?.[i]) || 0), 0)),
    models: sources.flatMap((s) => s.models ?? []).sort((a, b) => b.total - a.total),
    lastAt: Math.max(0, ...sources.map((s) => s.lastAt || 0)),
    context: newest?.context ?? null,
    contextFrom: newest?.name ?? '',
  }
}

/** Sources that have used something in the last 7 days. */
export const usedSources = computed(() => ai.sources.filter((s) => s.days?.some((n) => n > 0)))
export const totals = computed(() => combine(usedSources.value))

/** An AI replied in the last minute and a half. */
const now = useNow()
export const aiBusy = computed(() => totals.value.lastAt > 0 && now.value - totals.value.lastAt < 90_000)

export function formatTokens(n) {
  n = Number(n) || 0
  const short = (value, unit) => `${value >= 100 ? Math.round(value) : value.toFixed(1).replace(/\.0$/, '')}${unit}`
  if (n >= 999_500_000) return short(n / 1e9, 'B')
  if (n >= 999_500) return short(n / 1e6, 'M')
  if (n >= 1000) return short(n / 1e3, 'K')
  return String(Math.round(n))
}

/** How full a source's ring is: today against your daily budget, or against its busiest day this week. */
export function usageOf(source) {
  const today = Number(source?.today?.total) || 0
  const peak = Math.max(0, ...(source?.days ?? []))
  const budget = settings.aiBudget * 1e6
  const full = budget || peak
  if (!full) return { percent: null, text: 'No tokens recorded in the last 7 days' }
  const percent = Math.round((100 * today) / full)
  const against = budget ? `your ${formatTokens(budget)} daily budget` : 'your busiest day this week'
  return { percent, text: `${formatTokens(today)} tokens today, ${percent}% of ${against}` }
}

export function startAiWatch() {
  if (!ai.available) return
  desktop.onAi((data) => {
    if (!data || !Array.isArray(data.sources)) return
    ai.sources = data.sources
    ai.scanning = !!data.scanning
    ai.ready = true
  })
  if (isSideView) return // the island window decides when to read; the side bar just listens
  // Reading logs costs a little work, so only do it while something shows the numbers.
  watch(
    () => !settings.disabled.includes('ai') || settings.sideDock,
    (on) => {
      desktop.aiWatch(on)
      if (!on) {
        ai.ready = false
        ai.sources = []
      }
    },
    { immediate: true },
  )
}
