import { computed, reactive, watch } from 'vue'
import { settings, isSideView } from './settings'
import { notify } from './inbox'
import { useNow } from '../lib/time'
import { load, save } from '../lib/storage'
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
  /** Which tool the AI tab is showing: a source id, or 'all'. */
  pick: 'all',
})

const FIELDS = ['input', 'output', 'cacheRead', 'cacheWrite', 'total', 'replies', 'cost', 'unpriced']
const PROJECT_FIELDS = ['today', 'week', 'todayCost', 'weekCost']

function sum(list) {
  const out = Object.fromEntries(FIELDS.map((f) => [f, 0]))
  for (const item of list) for (const f of FIELDS) out[f] += Number(item?.[f]) || 0
  return out
}

/** The same folder used from two tools is one project. */
function mergeProjects(sources) {
  const byName = new Map()
  for (const p of sources.flatMap((s) => s.projects ?? [])) {
    const into = byName.get(p.name) ?? { name: p.name, today: 0, week: 0, todayCost: 0, weekCost: 0 }
    for (const f of PROJECT_FIELDS) into[f] += Number(p[f]) || 0
    byName.set(p.name, into)
  }
  return [...byName.values()].sort((a, b) => b.today - a.today || b.week - a.week)
}

/** Several sources added up into one, in the same shape as a single source. */
export function combine(sources) {
  const newest = [...sources].sort((a, b) => (b.context?.at ?? 0) - (a.context?.at ?? 0))[0]
  return {
    today: sum(sources.map((s) => s.today)),
    window: sum(sources.map((s) => s.window)),
    week: sum(sources.map((s) => s.week)),
    days: Array.from({ length: 7 }, (_, i) => sources.reduce((n, s) => n + (Number(s.days?.[i]) || 0), 0)),
    models: sources.flatMap((s) => s.models ?? []).sort((a, b) => b.total - a.total),
    projects: mergeProjects(sources),
    limits: sources.flatMap((s) => (s.limits ?? []).map((l) => ({ ...l, source: s.name, behind: isBehind(l, s.lastAt) }))),
    lastAt: Math.max(0, ...sources.map((s) => s.lastAt || 0)),
    context: newest?.context ?? null,
    contextFrom: newest?.name ?? '',
  }
}

/** Sources that have used something in the last 7 days. */
export const usedSources = computed(() => ai.sources.filter((s) => s.days?.some((n) => n > 0)))
export const totals = computed(() => combine(usedSources.value))

const now = useNow()
/** Replied in the last minute and a half. */
export const isBusy = (lastAt) => lastAt > 0 && now.value - lastAt < 90_000
/** Any AI is working. */
export const aiBusy = computed(() => isBusy(totals.value.lastAt))

export function formatTokens(n) {
  n = Number(n) || 0
  const short = (value, unit) => `${value >= 100 ? Math.round(value) : value.toFixed(1).replace(/\.0$/, '')}${unit}`
  if (n >= 999_500_000) return short(n / 1e9, 'B')
  if (n >= 999_500) return short(n / 1e6, 'M')
  if (n >= 1000) return short(n / 1e3, 'K')
  return String(Math.round(n))
}

export function formatCost(n) {
  n = Number(n) || 0
  if (n > 0 && n < 0.01) return 'under $0.01'
  return '$' + n.toLocaleString('en-US', { minimumFractionDigits: n < 100 ? 2 : 0, maximumFractionDigits: n < 100 ? 2 : 0 })
}

/** 0 fine, 1 from 80%, 2 from 100%. */
const levelOf = (percent) => (percent >= 100 ? 2 : percent >= 80 ? 1 : 0)

/** Today's tokens, all tools together, as a percentage of your daily budget (null without a budget). */
export const budgetPercent = computed(() =>
  settings.aiBudget > 0 ? Math.floor((100 * totals.value.today.total) / (settings.aiBudget * 1e6)) : null,
)

/** A plan limit read before the tool's latest reply: the real figure can only be the same or higher. */
export const isBehind = (limit, lastAt) => lastAt > limit.seenAt + 10 * 60_000

/**
 * How full a source's ring is. Your plan's real limit when the tool tells us, otherwise today against your
 * daily budget, or against its busiest day this week.
 */
export function usageOf(source) {
  const today = Number(source?.today?.total) || 0
  const open = (source?.limits ?? []).filter((l) => l.resetsAt > now.value)
  const limit = open.find((l) => !isBehind(l, source.lastAt))
  // An out-of-date limit doesn't drive the ring, but it is still worth knowing.
  const older = limit ? '' : open.map((l) => `\nAt least ${Math.round(l.used)}% of your ${l.label.toLowerCase()} used`).join('')
  if (limit) {
    const percent = Math.round(limit.used)
    return { percent, level: levelOf(percent), text: `${percent}% of your ${limit.label.toLowerCase()} used\n${formatTokens(today)} tokens today` }
  }
  const peak = Math.max(0, ...(source?.days ?? []))
  const budget = settings.aiBudget * 1e6
  // On the very first read the older days are still missing, so there is nothing fair to compare with yet.
  if (!budget && ai.scanning) return { percent: null, level: 0, text: `${formatTokens(today)} tokens today\nStill reading older logs…${older}` }
  const full = budget || peak
  if (!full) return { percent: null, level: 0, text: `No tokens recorded in the last 7 days${older}` }
  const percent = Math.round((100 * today) / full)
  const against = budget ? `your ${formatTokens(budget)} daily budget` : 'your busiest day this week'
  // The budget is shared by all tools, so the warning colour follows the total.
  const level = budget ? levelOf(budgetPercent.value) : 0
  const shared = budget && usedSources.value.length > 1 ? `\nAll tools together: ${budgetPercent.value}% of the budget` : ''
  return { percent, level, text: `${formatTokens(today)} tokens today, ${percent}% of ${against}${shared}${older}` }
}

// ---- Budget alerts: once at 80% and once at 100%, each day ----
const ALERT_KEY = 'island.ai.alerts'

function checkBudget() {
  if (!settings.aiOn || !settings.aiAlerts || !ai.ready || ai.scanning) return
  const percent = budgetPercent.value
  if (percent == null) return
  const level = percent >= 100 ? 100 : percent >= 80 ? 80 : 0
  const day = new Date().toDateString()
  let seen = load(ALERT_KEY, null)
  if (seen?.day !== day || seen.budget !== settings.aiBudget) seen = { day, budget: settings.aiBudget, level: 0 }
  if (level <= seen.level) return
  save(ALERT_KEY, { ...seen, level })
  notify({
    app: 'AI tokens',
    title: level >= 100 ? 'AI budget used up for today' : '80% of your AI budget used',
    body: `${formatTokens(totals.value.today.total)} of ${formatTokens(settings.aiBudget * 1e6)} tokens today`,
    icon: 'spark',
    widget: 'ai',
    force: true,
  })
}

export function startAiWatch() {
  if (!ai.available) return
  desktop.onAi((data) => {
    if (!settings.aiOn || !data || !Array.isArray(data.sources)) return
    ai.sources = data.sources
    ai.scanning = !!data.scanning
    ai.ready = true
  })
  if (isSideView) return // the island window decides when to read; the side bar just listens

  // Tracking switched off means no log reading at all, and the saved totals are deleted.
  watch(
    () => settings.aiOn,
    (on) => desktop.aiFeature?.(on),
    { immediate: true },
  )
  // Otherwise read only while something uses the numbers, since reading costs a little work.
  watch(
    () => settings.aiOn && (!settings.disabled.includes('ai') || settings.sideDock || (settings.aiAlerts && settings.aiBudget > 0)),
    (on) => {
      desktop.aiWatch(on)
      if (!on) {
        ai.ready = false
        ai.sources = []
      }
    },
    { immediate: true },
  )
  watch([budgetPercent, () => ai.scanning, () => settings.aiAlerts, () => settings.aiBudget], checkBudget)
}
