<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, provide, ref, watch } from 'vue'
import Icon from './Icon.vue'
import SettingsPanel from './SettingsPanel.vue'
import { WIDGETS } from '../widgets'
import { settings, LAYOUTS } from '../stores/settings'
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
const peek = ref(null)
const banner = ref(null)
const showSettings = ref(false)
const current = ref(load('island.lastWidget', 'clock'))
const now = useNow()

const layout = computed(() => settings.layout)
provide('islandLayout', layout)

const enabled = computed(() =>
  settings.order.filter((id) => !settings.disabled.includes(id)).map((id) => WIDGETS[id]).filter(Boolean),
)
const currentDef = computed(() => enabled.value.find((w) => w.id === current.value) ?? enabled.value[0])
const view = computed(() => (props.pip ? 'expanded' : state.value))
const layoutDef = computed(() => LAYOUTS.find((l) => l.id === layout.value))

watch(current, (id) => save('island.lastWidget', id))
watch(currentDef, (def) => {
  if (def && def.id !== current.value) current.value = def.id
})

// ---- The pill's content ----
const pill = computed(() => {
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
  if (view.value === 'expanded') return { w: 520, h: 380 }
  if (view.value === 'peek') return { w: 380, h: 76 }
  return { w: pill.value.width, h: 38 }
})

// The Windows host cuts its window to this size, so tell it whenever the island grows or shrinks.
watch(size, ({ w, h }) => desktop?.setSize?.(w, h), { immediate: true })

const boxStyle = computed(() => {
  if (props.pip) return {}
  const { w, h } = size.value
  return {
    width: `min(${w}px, calc(100vw - 16px))`,
    height: `${h}px`,
    borderRadius: `${Math.min(h / 2, 28)}px`,
  }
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
  const inner = e.target.closest?.('.scroll, textarea')
  if (inner && inner.scrollHeight > inner.clientHeight + 1) return
  e.preventDefault()
  const t = Date.now()
  if (t < wheelLock || Math.abs(e.deltaY) < 6) return
  wheelLock = t + 450
  step(e.deltaY > 0 ? 1 : -1)
}

function onPanelKey(e) {
  if (layout.value !== 'carousel' || e.target.closest?.('input, textarea')) return
  if (e.key === 'ArrowRight') step(1)
  if (e.key === 'ArrowLeft') step(-1)
}

// ---- Peeks (short alerts) ----
let peekTimer = null
watch(
  () => inbox.peek,
  (p) => {
    if (!p) return
    inbox.peek = null
    clearTimeout(peekTimer)
    if (view.value === 'expanded') {
      // Already open: show a slim banner inside the panel instead (but not for songs you can already see).
      if (p.widget === 'music' && current.value === 'music') return
      banner.value = p
      peekTimer = setTimeout(() => (banner.value = null), p.seconds * 1000)
      return
    }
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
  if (settings.hoverExpand && state.value === 'collapsed') hoverTimer = setTimeout(() => expand(), 300)
}

function onLeave() {
  hovering = false
  desktop?.setMouseOver(false)
  clearTimeout(hoverTimer)
  if (state.value === 'peek') peekTimer = setTimeout(() => (state.value = 'collapsed'), 1500)
}

function onPointerDown(e) {
  if (state.value === 'expanded' && !props.pip && root.value && !root.value.contains(e.target)) collapse()
}

function onKey(e) {
  if (e.key === 'Escape' && state.value === 'expanded' && !props.pip) collapse()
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
  }
})
onBeforeUnmount(() => {
  document.removeEventListener('pointerdown', onPointerDown)
  document.removeEventListener('keydown', onKey)
  observer?.disconnect()
  clearTimeout(peekTimer)
  clearTimeout(hoverTimer)
})

defineExpose({ expand, collapse })
</script>

<template>
  <section
    ref="root"
    class="island"
    :class="[view, { pip }]"
    :style="boxStyle"
    aria-label="Island"
    @mouseenter="onEnter"
    @mouseleave="onLeave"
  >
    <!-- Collapsed pill -->
    <button
      v-if="view === 'collapsed'"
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
        <h2 class="panel-title">{{ showSettings ? 'Settings' : currentDef?.title }}</h2>
        <nav class="tabs" aria-label="Widgets">
          <button
            v-for="w in enabled"
            :key="w.id"
            type="button"
            class="icon-btn"
            :class="{ active: !showSettings && w.id === currentDef?.id }"
            :title="w.title"
            :aria-label="w.title"
            :aria-current="!showSettings && w.id === currentDef?.id ? 'true' : undefined"
            @click="select(w.id)"
          >
            <Icon :name="w.icon" />
            <span v-if="w.id === 'inbox' && inbox.unread" class="dot" aria-hidden="true" />
            <span v-if="w.id === 'music' && currentSource?.playing" class="dot" aria-hidden="true" />
          </button>
        </nav>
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
        <div v-if="layout === 'carousel'" class="dots" role="tablist" aria-label="Widgets">
          <button
            v-for="w in enabled"
            :key="w.id"
            type="button"
            role="tab"
            class="dot-btn"
            :class="{ on: w.id === currentDef?.id }"
            :aria-selected="w.id === currentDef?.id"
            :aria-label="w.title"
            @click="select(w.id)"
          />
        </div>
      </template>
    </div>
  </section>
</template>
