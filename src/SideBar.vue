<script setup>
import { computed, watch } from 'vue'
import Icon from './components/Icon.vue'
import { ai, aiBusy, formatTokens, usageOf } from './stores/ai'
import { settings, accentColor } from './stores/settings'
import { desktop } from './lib/desktop'

// The AI side bar: one ring per AI tool, sitting against the right edge of the screen.
// The desktop host cuts its window to the same outline (desktop/host/sidebar.ps1), so keep the numbers in step.
const WIDTH = 72
const FLARE = 22
const CORNER = 24
const ITEM = 68
const GAP = 8

const LOOK = {
  claude: { color: '#ff6a33', glyph: '<path d="M12 3.5v17M3.500 12h17M6 6l12 12M18 6 6 18"/>' },
  codex: { color: '#2fe08f', glyph: '<path d="m12 3 7.800 4.500v9L12 21l-7.800-4.500v-9z"/><path d="m12 8 3.500 2v4L12 16l-3.500-2v-4z"/>' },
  gemini: { color: '#e8ee4a', glyph: '<path d="M12 3c.9 5 4 8.100 9 9-5 .9-8.100 4-9 9-.9-5-4-8.100-9-9 5-.9 8.100-4 9-9z"/>' },
}
const CIRCLE = 2 * Math.PI * 20

const items = computed(() => {
  const found = ai.sources.filter((s) => s.found)
  const list = found.length ? found : [{ id: 'claude', name: 'Claude Code' }]
  return list.map((s) => {
    const use = usageOf(s)
    return {
      id: s.id,
      ...(LOOK[s.id] ?? LOOK.claude),
      label: use.percent == null ? '–' : `${use.percent}%`,
      fill: Math.min(100, use.percent ?? 0),
      title: `${s.name}\n${use.text}`,
    }
  })
})

const height = computed(() => 2 * FLARE + 2 * GAP + items.value.length * ITEM + (items.value.length - 1) * GAP)

const outline = computed(() => {
  const h = height.value
  const w = WIDTH
  const f = FLARE
  const r = CORNER
  return [
    `M${w} 0`,
    `A${f} ${f} 0 0 1 ${w - f} ${f}`,
    `L${r} ${f}`,
    `A${r} ${r} 0 0 0 0 ${f + r}`,
    `L0 ${h - f - r}`,
    `A${r} ${r} 0 0 0 ${r} ${h - f}`,
    `L${w - f} ${h - f}`,
    `A${f} ${f} 0 0 1 ${w} ${h}`,
    'Z',
  ].join(' ')
})

watch(
  [height, () => settings.sideHidden],
  ([h, hidden]) => desktop?.sideShape?.({ w: WIDTH, h, hidden }),
  { immediate: true },
)

const act = (name) => desktop?.sideAction?.(name)

const today = (item) => formatTokens(ai.sources.find((s) => s.id === item.id)?.today?.total ?? 0)
</script>

<template>
  <aside class="side" :class="'theme-' + settings.theme" :style="{ '--accent': accentColor(), '--tint': settings.glassTint / 100 }" aria-label="AI usage">
    <button
      v-if="settings.sideHidden"
      type="button"
      class="side-tab"
      :style="{ top: height / 2 - 36 + 'px' }"
      title="Show AI usage (Ctrl+Alt+A)"
      aria-label="Show AI usage"
      @click="act('show')"
    />

    <template v-else>
      <div class="side-bar" :style="{ height: height + 'px' }">
        <svg class="side-shape" :width="WIDTH" :height="height" aria-hidden="true">
          <path :d="outline" />
        </svg>
        <ul class="side-list">
          <li v-for="item in items" :key="item.id">
            <button type="button" class="side-item" :title="item.title" :aria-label="`${item.title}. ${item.label}`" @click="act('open')">
              <span class="side-ring" :class="{ busy: aiBusy }">
                <svg width="46" height="46" viewBox="0 0 46 46" aria-hidden="true">
                  <circle class="track" cx="23" cy="23" r="20" />
                  <circle
                    v-if="item.fill"
                    cx="23"
                    cy="23"
                    r="20"
                    :stroke="item.color"
                    :stroke-dasharray="`${(CIRCLE * item.fill) / 100} ${CIRCLE}`"
                    transform="rotate(-90 23 23)"
                  />
                  <svg x="13" y="13" width="20" height="20" viewBox="0 0 24 24" class="glyph" v-html="item.glyph" />
                </svg>
              </span>
              <span class="side-label">{{ item.label }}</span>
              <span class="sr-only">{{ today(item) }} tokens today</span>
            </button>
          </li>
        </ul>
      </div>
      <div class="side-buttons">
        <button type="button" class="side-btn" title="Island settings" aria-label="Island settings" @click="act('settings')">
          <Icon name="settings" :size="18" />
        </button>
        <button type="button" class="side-btn" title="Hide AI usage (Ctrl+Alt+A)" aria-label="Hide AI usage" @click="act('hide')">
          <Icon name="chevron-right" :size="18" />
        </button>
      </div>
    </template>
  </aside>
</template>
