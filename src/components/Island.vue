<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, provide, ref, watch } from 'vue'
import Icon from './Icon.vue'
import SettingsPanel from './SettingsPanel.vue'
import { WIDGETS } from '../widgets'
import { settings, LAYOUTS, accentColor } from '../stores/settings'
import { ai, totals, aiBusy, formatTokens } from '../stores/ai'
import { inbox } from '../stores/inbox'
import { timer, isActive } from '../stores/timer'
import { currentSource } from '../stores/media'
import { useNow, formatTime, formatDate, formatDuration } from '../lib/time'
import { load, save } from '../lib/storage'
import { desktop } from '../lib/desktop'

const props = defineProps({
  pip: { type: Boolean, default: false },
  pipSupported: { type: Boolean, default: false },
})
const emit = defineEmits(['popout', 'popin'])

const root = ref(null)
const body = ref(null)
const state = ref('collapsed') // collapsed | peek | expanded
const tucked = ref(false) // auto-hide has slid the pill away
const peek = ref(null)
const banner = ref(null)
const showSettings = ref(false)
const current = ref(load('island.lastWidget', 'clock'))
const now = useNow()

const layout = computed(() => settings.layout)
provide('islandLayout', layout)

const enabled = computed(() =>
  settings.order
    .filter((id) => !settings.disabled.includes(id) && (id !== 'ai' || settings.aiOn))
    .map((id) => WIDGETS[id])
    .filter(Boolean),
)
const currentDef = computed(() => enabled.value.find((w) => w.id === current.value) ?? enabled.value[0])
const view = computed(() => {
  if (props.pip) return 'expanded'
  if (state.value === 'collapsed' && (settings.hidden || tucked.value)) return 'hidden'
  return state.value
})
const layoutDef = computed(() => LAYOUTS.find((l) => l.id === layout.value))

watch(current, (id) => save('island.lastWidget', id))
watch(currentDef, (def) => {
  if (def && def.id !== current.value) current.value = def.id
})

// ---- The pill's content ----
const tokenChip = computed(() => {
  if (!settings.aiOn || settings.tokenPill === 'off' || settings.disabled.includes('ai') || !totals.value.today.total) return ''
  return settings.tokenPill === 'always' || aiBusy.value ? formatTokens(totals.value.today.total) : ''
})

const pill = computed(() => {
  const base = pillContent.value
  return tokenChip.value ? { ...base, tokens: tokenChip.value, width: base.width + 70 } : base
})

const pillContent = computed(() => {
  const date = new Date(now.value)
  if (isActive()) {
    return {
      icon: 'timer',
      text: timer.mode === 'focus' ? 'Focus' : 'Break',
      right: formatDuration(timer.remainingMs) + (timer.running ? '' : ' · paused'),
      bright: true,
      width: timer.running ? 200 : 250,
    }
  }
  const music = currentSource.value
  if (music?.playing) {
    // Song on the left, little "playing" bars and the clock on the right; artist is in the expanded view.
    return {
      art: music.art,
      icon: 'music',
      text: music.title || music.siteLabel,
      right: formatTime(date, { h24: settings.use24h }),
      bars: true,
      bright: false,
      width: 300,
    }
  }
  const unread = inbox.unread > 0
  return {
    icon: unread ? 'bell' : null,
    text: formatTime(date, { h24: settings.use24h }),
    right: formatDate(date, { weekday: 'short', day: 'numeric' }),
    bright: false,
    width: unread ? 200 : 172,
  }
})

const size = computed(() => {
  if (view.value === 'expanded') return { w: 560, h: 450, r: 30 }
  if (view.value === 'peek') return { w: 390, h: 76, r: 30 }
  if (view.value === 'hidden') return { w: 132, h: 8, r: 4 }
  return { w: pill.value.width, h: 38, r: 19 }
})

// The Windows host cuts its window to this shape, so tell it whenever the island grows or shrinks.
watch(
  size,
  ({ w, h, r }) => {
    const hidden = view.value === 'hidden'
    document.documentElement.classList.toggle('tucked', hidden) // sit flush against the top edge
    desktop?.setSize?.(w, h, r, hidden ? 0 : 6)
  },
  { immediate: true },
)

const boxStyle = computed(() => {
  if (props.pip) return {}
  const { w, h, r } = size.value
  return {
    width: `min(${w}px, calc(100vw - 16px))`,
    height: `${h}px`,
    borderRadius: `${r}px`,
  }
})

const themeStyle = computed(() => ({ '--accent': accentColor(), '--tint': settings.glassTint / 100 }))

// ---- Hiding ----
let tuckTimer = null

function scheduleTuck(delay = 4000) {
  clearTimeout(tuckTimer)
  if (!settings.autoHide) return
  tuckTimer = setTimeout(() => {
    if (!hovering && state.value === 'collapsed') tucked.value = true
  }, delay)
}

function hide() {
  collapse()
  settings.hidden = true
}

function reveal() {
  settings.hidden = false
  tucked.value = false
  scheduleTuck()
}

function toggleHidden() {
  if (view.value === 'hidden') reveal()
  else hide()
}

watch(
  () => settings.autoHide,
  (on) => {
    if (on) return scheduleTuck()
    clearTimeout(tuckTimer)
    tucked.value = false
  },
)
watch(state, (s) => {
  if (s !== 'collapsed') {
    clearTimeout(tuckTimer)
    tucked.value = false
  } else scheduleTuck()
})

// ---- State changes ----
function expand(id) {
  if (id && WIDGETS[id]) current.value = id
  showSettings.value = false
  peek.value = null
  state.value = 'expanded'
}

function collapse() {
  if (props.pip) return
  state.value = 'collapsed'
  showSettings.value = false
  desktop?.collapsed() // give the keyboard back to the app you were using
}

function select(id) {
  current.value = id
  showSettings.value = false
  if (layout.value !== 'tabs') nextTick(() => scrollToWidget(id, true))
}

function cycleLayout() {
  const i = LAYOUTS.findIndex((l) => l.id === layout.value)
  settings.layout = LAYOUTS[(i + 1) % LAYOUTS.length].id
  showSettings.value = false
}

// Buttons on the AI side bar, its tray item and its shortcut.
function onSide(action) {
  if (action === 'settings') {
    expand()
    showSettings.value = true
  }
  if (!settings.aiOn) return
  const [name, tool] = action.split(':')
  if (name === 'open') {
    // A ring opens that tool's own numbers.
    ai.pick = tool || 'all'
    settings.disabled = settings.disabled.filter((id) => id !== 'ai')
    expand('ai')
  }
  if (action === 'hide') settings.sideHidden = true
  if (action === 'show') settings.sideHidden = false
  if (action === 'toggle') settings.sideDock = !settings.sideDock
  if (action === 'toggle-hidden') {
    settings.sideHidden = settings.sideDock && !settings.sideHidden
    settings.sideDock = true
  }
}

// ---- Scroll & carousel layouts ----
function scrollToWidget(id, smooth) {
  const el = body.value?.querySelector(`[data-widget="${id}"]`)
  if (!el) return
  const behavior = smooth ? 'smooth' : 'instant'
  if (layout.value === 'carousel') body.value.scrollTo({ left: el.offsetLeft, behavior })
  else body.value.scrollTo({ top: el.offsetTop, behavior })
}

let observer = null
function observe() {
  observer?.disconnect()
  observer = null
  if (!body.value || layout.value === 'tabs' || showSettings.value) return
  const win = body.value.ownerDocument.defaultView
  observer = new win.IntersectionObserver(
    (entries) => {
      const best = entries.filter((e) => e.isIntersecting).sort((a, b) => b.intersectionRatio - a.intersectionRatio)[0]
      if (best) current.value = best.target.dataset.widget
    },
    { root: body.value, threshold: 0.55 },
  )
  body.value.querySelectorAll('[data-widget]').forEach((el) => observer.observe(el))
}

watch(
  [body, layout, showSettings, () => props.pip, () => enabled.value.map((w) => w.id).join()],
  async () => {
    await nextTick()
    if (body.value) scrollToWidget(current.value, false)
    observe()
  },
  { flush: 'post' },
)

function step(dir) {
  const ids = enabled.value.map((w) => w.id)
  const i = ids.indexOf(current.value)
  const next = ids[Math.min(ids.length - 1, Math.max(0, i + dir))]
  if (next && next !== current.value) select(next)
}

// In the carousel, a normal mouse wheel flips between widgets (inner lists still scroll).
let wheelLock = 0
function onWheel(e) {
  if (layout.value !== 'carousel' || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return
  const inner = e.target.closest?.('.scroll, textarea, [contenteditable]')
  if (inner && inner.scrollHeight > inner.clientHeight + 1) return
  e.preventDefault()
  const t = Date.now()
  if (t < wheelLock || Math.abs(e.deltaY) < 6) return
  wheelLock = t + 450
  step(e.deltaY > 0 ? 1 : -1)
}

function onPanelKey(e) {
  if (layout.value !== 'carousel' || e.target.closest?.('input, textarea, select, [contenteditable]')) return
  if (e.key === 'ArrowRight') step(1)
  if (e.key === 'ArrowLeft') step(-1)
}

// ---- Peeks (short alerts) ----
let peekTimer = null
// While a game or video fills the screen the island is out of the way; important alerts wait until it's back.
let fullscreen = false
let waiting = null
function onFullscreen(on) {
  fullscreen = !!on
  if (fullscreen || !waiting) return
  inbox.peek = waiting
  waiting = null
}

watch(
  () => inbox.peek,
  (p) => {
    if (!p) return
    inbox.peek = null
    if (fullscreen) {
      if (p.seconds >= 8) waiting = p
      return
    }
    clearTimeout(peekTimer)
    if (view.value === 'expanded') {
      // Already open: show a slim banner inside the panel instead (but not for songs you can already see).
      if (p.widget === 'music' && current.value === 'music') return
      banner.value = p
      peekTimer = setTimeout(() => (banner.value = null), p.seconds * 1000)
      return
    }
    // A hidden island stays hidden, except for things you asked to be told about (the timer).
    if (settings.hidden && p.seconds < 8) return
    peek.value = p
    state.value = 'peek'
    peekTimer = setTimeout(() => {
      if (state.value === 'peek' && !hovering) state.value = 'collapsed'
    }, p.seconds * 1000)
  },
)

// ---- Mouse & keyboard ----
let hovering = false
let hoverTimer = null

function onEnter() {
  hovering = true
  desktop?.setMouseOver(true) // the island catches clicks only while the pointer is on it
  clearTimeout(tuckTimer)
  if (view.value === 'hidden') {
    // Auto-hidden slides back when you point at it; an island you hid yourself waits for a click.
    if (!settings.hidden) tucked.value = false
    return
  }
  if (settings.hoverExpand && state.value === 'collapsed') hoverTimer = setTimeout(() => expand(), 300)
}

function onLeave() {
  hovering = false
  desktop?.setMouseOver(false)
  clearTimeout(hoverTimer)
  if (state.value === 'peek') peekTimer = setTimeout(() => (state.value = 'collapsed'), 1500)
  if (state.value === 'collapsed') scheduleTuck(1800)
}

function onPointerDown(e) {
  if (state.value === 'expanded' && !props.pip && root.value && !root.value.contains(e.target)) collapse()
}

function onKey(e) {
  if (e.key === 'Escape' && state.value === 'expanded' && !props.pip) collapse()
  if (e.ctrlKey && e.altKey && e.code === 'KeyH' && !props.pip) {
    e.preventDefault()
    return toggleHidden()
  }
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault()
    state.value === 'expanded' ? collapse() : expand()
  }
}

onMounted(() => {
  document.addEventListener('pointerdown', onPointerDown)
  document.addEventListener('keydown', onKey)
  if (desktop) {
    // Clicking any other app closes the island; Ctrl+Alt+Space or the tray icon toggles it.
    desktop.onBlur(() => {
      if (state.value === 'expanded') collapse()
    })
    desktop.onToggle(() => (state.value === 'expanded' ? collapse() : expand()))
    desktop.onHide?.(toggleHidden)
    desktop.onSide?.(onSide)
    desktop.onFullscreen?.(onFullscreen)
  }
  scheduleTuck()
})
onBeforeUnmount(() => {
  document.removeEventListener('pointerdown', onPointerDown)
  document.removeEventListener('keydown', onKey)
  observer?.disconnect()
  clearTimeout(peekTimer)
  clearTimeout(hoverTimer)
  clearTimeout(tuckTimer)
})

defineExpose({ expand, collapse })
</script>

<template>
  <section
    ref="root"
    class="island"
    :class="[view, 'theme-' + settings.theme, { pip }]"
    :style="[boxStyle, themeStyle]"
    aria-label="Island"
    @mouseenter="onEnter"
    @mouseleave="onLeave"
  >
    <!-- Hidden: a slim handle at the top of the screen -->
    <button
      v-if="view === 'hidden'"
      class="handle fade-in"
      type="button"
      title="Show island (Ctrl+Alt+H)"
      aria-label="Show island"
      @click="reveal"
    />

    <!-- Collapsed pill -->
    <button
      v-else-if="view === 'collapsed'"
      class="pill fade-in"
      type="button"
      :aria-label="`Open island. ${pill.text}, ${pill.right}`"
      @click="expand(pill.art || pill.icon === 'music' ? 'music' : undefined)"
    >
      <img v-if="pill.art" class="pill-art" :src="pill.art" alt="" />
      <span v-else-if="pill.icon" class="pill-icon"><Icon :name="pill.icon" :size="15" /></span>
      <span class="pill-text">{{ pill.text }}</span>
      <span v-if="pill.bars" class="eq" aria-hidden="true"><i /><i /><i /></span>
      <span class="pill-right" :class="{ bright: pill.bright, 'with-bars': pill.bars }">{{ pill.right }}</span>
      <span v-if="pill.tokens" class="pill-tokens" :class="{ busy: aiBusy }" title="AI tokens used today">
        <Icon name="spark" :size="11" />{{ pill.tokens }}
      </span>
    </button>

    <!-- Peek -->
    <button v-else-if="view === 'peek' && peek" class="peek fade-in" type="button" @click="expand(peek.widget)">
      <img v-if="peek.art" class="peek-art" :src="peek.art" alt="" />
      <span v-else class="peek-icon"><Icon :name="peek.icon" :size="20" /></span>
      <span class="peek-text">
        <strong>{{ peek.title }}</strong>
        <span>{{ peek.body || peek.app }}</span>
      </span>
    </button>

    <!-- Expanded panel -->
    <div v-else class="panel fade-in" :class="'layout-' + layout" @keydown="onPanelKey">
      <header class="panel-head">
        <span class="panel-badge" aria-hidden="true">
          <Icon :name="showSettings ? 'settings' : currentDef?.icon ?? 'clock'" :size="15" />
        </span>
        <h2 class="panel-title">{{ showSettings ? 'Settings' : currentDef?.title }}</h2>
        <div class="head-actions">
          <button
            type="button"
            class="icon-btn"
            :title="`Layout: ${layoutDef?.title}. Click to switch.`"
            :aria-label="`Layout: ${layoutDef?.title}. Switch layout`"
            @click="cycleLayout"
          >
            <Icon :name="'layout-' + layout" />
          </button>
          <button
            v-if="pipSupported"
            type="button"
            class="icon-btn"
            :title="pip ? 'Put back in the page' : 'Pop out: stays on top of your other apps'"
            :aria-label="pip ? 'Put back in the page' : 'Pop out'"
            @click="pip ? emit('popin') : emit('popout')"
          >
            <Icon name="popout" />
          </button>
          <button
            type="button"
            class="icon-btn"
            :class="{ active: showSettings }"
            title="Settings"
            aria-label="Settings"
            @click="showSettings = !showSettings"
          >
            <Icon name="settings" />
          </button>
          <button v-if="!pip" type="button" class="icon-btn" title="Hide island (Ctrl+Alt+H)" aria-label="Hide island" @click="hide">
            <Icon name="hide" />
          </button>
          <button v-if="!pip" type="button" class="icon-btn" title="Close (Esc)" aria-label="Close" @click="collapse">
            <Icon name="x" />
          </button>
        </div>
      </header>

      <button
        v-if="banner"
        type="button"
        class="banner fade-in"
        @click="select(banner.widget); banner = null"
      >
        <Icon :name="banner.icon" :size="14" />
        <strong>{{ banner.title }}</strong>
        <span>{{ banner.body }}</span>
      </button>

      <div v-if="showSettings" class="panel-body">
        <SettingsPanel />
      </div>
      <div v-else-if="!enabled.length" class="panel-body">
        <p class="muted center">All widgets are turned off. Turn some on in Settings.</p>
      </div>

      <!-- Tabs: one widget at a time -->
      <div v-else-if="layout === 'tabs'" class="panel-body">
        <component :is="currentDef.component" :key="currentDef.id" />
      </div>

      <!-- Scroll / Carousel: every widget, one after another -->
      <template v-else>
        <div ref="body" class="panel-body feed" :class="layout" @wheel="onWheel">
          <section
            v-for="w in enabled"
            :key="w.id"
            :data-widget="w.id"
            class="feed-item"
            :class="'h-' + w.id"
            :aria-label="w.title"
          >
            <h3 v-if="layout === 'scroll'" class="feed-title"><Icon :name="w.icon" :size="13" /> {{ w.title }}</h3>
            <div class="feed-body"><component :is="w.component" /></div>
          </section>
          <p v-if="layout === 'scroll'" class="feed-end muted tiny">That's everything.</p>
        </div>
      </template>

      <nav v-if="enabled.length" class="dock" aria-label="Widgets">
        <button
          v-for="w in enabled"
          :key="w.id"
          type="button"
          class="dock-btn"
          :class="{ active: !showSettings && w.id === currentDef?.id }"
          :title="w.title"
          :aria-label="w.title"
          :aria-current="!showSettings && w.id === currentDef?.id ? 'true' : undefined"
          @click="select(w.id)"
        >
          <Icon :name="w.icon" :size="17" />
          <span v-if="w.id === 'inbox' && inbox.unread" class="dot" aria-hidden="true" />
          <span v-if="w.id === 'music' && currentSource?.playing" class="dot" aria-hidden="true" />
          <span v-if="w.id === 'ai' && aiBusy" class="dot" aria-hidden="true" />
        </button>
      </nav>
    </div>
  </section>
</template>
