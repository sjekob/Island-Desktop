<script setup>
import { computed, inject, onMounted, ref } from 'vue'
import Icon from '../components/Icon.vue'
import { clips, addClip, captureClipboard, copyClip, togglePin, removeClip, clearUnpinned } from '../stores/clipboard'

const root = ref(null)
const query = ref('')
const win = () => root.value?.ownerDocument?.defaultView ?? window

const shown = computed(() => {
  const q = query.value.trim().toLowerCase()
  return q ? clips.items.filter((c) => c.text.toLowerCase().includes(q)) : clips.items
})

const layout = inject('islandLayout', null)

onMounted(() => {
  clips.status = ''
  if (!layout || layout.value === 'tabs') root.value?.focus({ preventScroll: true })
})

// Ctrl+V anywhere in the widget (except the search box) adds to history.
function onPaste(e) {
  if (e.target?.classList?.contains('search')) return
  const text = e.clipboardData?.getData('text/plain')
  if (text) {
    e.preventDefault()
    addClip(text)
    clips.status = ''
  }
}
</script>

<template>
  <div ref="root" class="clipboard" tabindex="-1" @paste="onPaste">
    <div class="row gap-sm">
      <label for="clip-search" class="sr-only">Search clipboard</label>
      <input id="clip-search" v-model="query" class="input search" type="search" placeholder="Search clipboard" />
      <button type="button" class="btn small" title="Add what's on your clipboard now" @click="captureClipboard(win())">
        <Icon name="paste" :size="14" /> Paste
      </button>
      <button type="button" class="btn small" title="Remove everything except pinned items" @click="clearUnpinned">Clear</button>
    </div>
    <p v-if="clips.status" class="muted tiny" role="status">{{ clips.status }}</p>

    <ul class="list scroll" aria-label="Clipboard history">
      <li v-for="c in shown" :key="c.id" class="card clip">
        <button type="button" class="clip-text" :title="c.text" @click="copyClip(c, win())">{{ c.text }}</button>
        <button
          type="button"
          class="icon-btn sm"
          :class="{ active: c.pinned }"
          :aria-label="c.pinned ? 'Unpin' : 'Pin'"
          :title="c.pinned ? 'Unpin' : 'Pin (kept after you close the page)'"
          @click="togglePin(c)"
        >
          <Icon :name="c.pinned ? 'pinned' : 'pin'" :size="14" />
        </button>
        <button type="button" class="icon-btn sm" aria-label="Remove" title="Remove" @click="removeClip(c)">
          <Icon name="x" :size="14" />
        </button>
      </li>
      <li v-if="!shown.length" class="empty muted small">
        {{ query ? 'Nothing matches.' : 'Copy something, then press Paste (or Ctrl+V here).' }}
      </li>
    </ul>
  </div>
</template>
