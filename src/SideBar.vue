<script setup>
import { computed, ref, watch } from 'vue'
import Icon from './components/Icon.vue'
import { ai, isBusy, formatTokens, usageOf, usedSources } from './stores/ai'
import { settings, accentColor } from './stores/settings'
import { desktop } from './lib/desktop'

// The AI side bar: one small ring per AI tool, sitting against the left or right edge of the screen.
// It is drawn like the island itself, and the desktop host cuts its window to the same outline
// (desktop/host/sidebar.ps1), so keep the numbers in step.
const WIDTH = 52
const FLARE = 16
const CORNER = 18
const ITEM = 50
const GAP = 2
const PAD = 6
const FOOT = 30
const RING = 2 * Math.PI * 14

const LOOK = {
  claude: { color: '#ff6a33', glyph: '<path d="M12 3.5v17M3.500 12h17M6 6l12 12M18 6 6 18"/>' },
  codex: { color: '#2fe08f', glyph: '<path d="m12 3 7.800 4.500v9L12 21l-7.800-4.500v-9z"/><path d="m12 8 3.500 2v4L12 16l-3.500-2v-4z"/>' },
  antigravity: { color: '#4aa8ff', glyph: '<path d="M4 19c3-9 5-14 8-14s5 5 8 14"/><path d="M8.500 14h7"/>' },
  gemini: { color: '#e8ee4a', glyph: '<path d="M12 3c.9 5 4 8.100 9 9-5 .9-8.100 4-9 9-.9-5-4-8.100-9-9 5-.9 8.100-4 9-9z"/>' },
}

// Only tools you have actually used get a ring.
const items = computed(() => {
  const list = usedSources.value.length ? usedSources.value : [{ id: 'claude', name: 'Claude Code' }]
  return list.map((s) => {
    const use = usageOf(s)
    return {
      id: s.id,
      busy: isBusy(s.lastAt),
      ...(LOOK[s.id] ?? LOOK.claude),
      label: use.label,
      tag: use.tag,
      fill: Math.min(100, use.percent ?? 0),
      level: ['', 'near', 'over'][use.level],
      title: `${s.name}\n${use.text}\nClick for details, drag to move`,
    }
  })
})

const height = computed(() => 2 * FLARE + 2 * PAD + items.value.length * ITEM + (items.value.length - 1) * GAP + FOOT)

// While being dragged the host says which edge the bar is on; afterwards the saved setting does.
const dragEdge = ref(null)
desktop?.onSideDock?.((edge) => (dragEdge.value = edge === 'left' ? 'left' : edge === 'right' ? 'right' : null))
const edge = computed(() => dragEdge.value ?? settings.sideEdge)

// Drawn for the right edge, and mirrored for the left.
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
  ].join(' ')
})

watch(
  [height, () => settings.sideHidden],
  ([h, hidden]) => desktop?.sideShape?.({ w: WIDTH, h, hidden }),
  { immediate: true },
)

const act = (name) => desktop?.sideAction?.(name)
const today = (item) => formatTokens(ai.sources.find((s) => s.id === item.id)?.today?.total ?? 0)

// ---- Dragging ----
// The host moves the window with the mouse; the page only has to notice that a drag began.
let press = null
let dragged = false

function onDown(e) {
  dragged = false
  press = e.button === 0 && !e.target.closest('.side-btn') ? { x: e.screenX, y: e.screenY } : null
}

function onMove(e) {
  if (!press || !(e.buttons & 1)) return
  if (Math.hypot(e.screenX - press.x, e.screenY - press.y) < 5) return
  press = null
  dragged = true
  desktop?.sideDrag?.()
}

function open(id) {
  if (!dragged) act('open:' + id)
}
</script>

<template>
  <aside
    class="side"
    :class="['theme-' + settings.theme, 'edge-' + edge]"
    :style="{ '--accent': accentColor(), '--tint': settings.glassTint / 100 }"
    aria-label="AI usage"
  >
    <button
      v-if="settings.sideHidden"
      type="button"
      class="side-tab"
      :style="{ top: height / 2 - 30 + 'px' }"
      title="Show AI usage (Ctrl+Alt+A)"
      aria-label="Show AI usage"
      @click="act('show')"
    />

    <div v-else class="side-bar" :style="{ height: height + 'px' }" @pointerdown="onDown" @pointermove="onMove" @pointerup="press = null">
      <svg class="side-shape" :width="WIDTH" :height="height" aria-hidden="true">
        <defs>
          <linearGradient id="side-fill" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" class="fill-top" />
            <stop offset="0.55" class="fill-bottom" />
          </linearGradient>
          <radialGradient id="side-glow" gradientUnits="userSpaceOnUse" :cx="WIDTH / 2" cy="0" r="120">
            <stop offset="0" class="glow-in" />
            <stop offset="1" class="glow-out" />
          </radialGradient>
        </defs>
        <g :transform="edge === 'left' ? `matrix(-1 0 0 1 ${WIDTH} 0)` : undefined">
          <path :d="outline + ' Z'" fill="url(#side-fill)" />
          <path :d="outline + ' Z'" fill="url(#side-glow)" />
          <path :d="outline" class="rim" />
        </g>
      </svg>

      <ul class="side-list">
        <li v-for="item in items" :key="item.id">
          <button type="button" class="side-item" :class="item.level" :title="item.title" :aria-label="`${item.title}. ${item.label}`" @click="open(item.id)">
            <span class="side-ring" :class="{ busy: item.busy }">
              <svg width="32" height="32" viewBox="0 0 32 32" aria-hidden="true">
                <circle class="track" cx="16" cy="16" r="14" />
                <circle
                  v-if="item.fill"
                  class="used"
                  cx="16"
                  cy="16"
                  r="14"
                  :style="settings.sideBrandColors && !item.level ? { stroke: item.color } : undefined"
                  :stroke-dasharray="`${(RING * item.fill) / 100} ${RING}`"
                  transform="rotate(-90 16 16)"
                />
                <svg x="9" y="9" width="14" height="14" viewBox="0 0 24 24" class="glyph" v-html="item.glyph" />
              </svg>
            </span>
            <span class="side-label"><small v-if="item.tag">{{ item.tag }}</small>{{ item.label }}</span>
            <span class="sr-only">{{ today(item) }} tokens today</span>
          </button>
        </li>
      </ul>

      <div class="side-buttons">
        <button type="button" class="side-btn" title="Island settings" aria-label="Island settings" @click="act('settings')">
          <Icon name="settings" :size="13" />
        </button>
        <button type="button" class="side-btn" title="Hide AI usage (Ctrl+Alt+A)" aria-label="Hide AI usage" @click="act('hide')">
          <Icon :name="edge === 'left' ? 'chevron-left' : 'chevron-right'" :size="13" />
        </button>
      </div>
    </div>
  </aside>
</template>
