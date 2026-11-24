<script setup>
import { inject, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { load, save } from '../lib/storage'

const KEY = 'island.notes.v1'
const text = ref(load(KEY, ''))
const status = ref('Saves automatically')
const box = ref(null)
let saveTimer = null

function saveNow() {
  clearTimeout(saveTimer)
  save(KEY, text.value)
  status.value = `Saved ${new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`
}

watch(text, () => {
  status.value = 'Editing…'
  clearTimeout(saveTimer)
  saveTimer = setTimeout(saveNow, 600)
})

const layout = inject('islandLayout', null)

onMounted(() => {
  const el = box.value
  // Only grab the keyboard when Notes is the one widget on screen.
  if (!el || (layout && layout.value !== 'tabs')) return
  el.focus({ preventScroll: true })
  el.setSelectionRange(el.value.length, el.value.length)
})
onBeforeUnmount(() => {
  if (status.value === 'Editing…') saveNow()
})

async function copyAll() {
  try {
    await box.value.ownerDocument.defaultView.navigator.clipboard.writeText(text.value)
    status.value = 'Copied'
  } catch {
    status.value = "Couldn't copy"
  }
}

function clearAll() {
  const el = box.value
  el.focus()
  el.select()
  // insertText keeps it undoable with Ctrl+Z.
  const doc = el.ownerDocument
  if (!doc.execCommand || !doc.execCommand('insertText', false, '')) text.value = ''
}
</script>

<template>
  <div class="notes">
    <label for="notes-box" class="sr-only">Notes</label>
    <textarea id="notes-box" ref="box" v-model="text" class="textarea" placeholder="Jot something down…" spellcheck="true" />
    <div class="row between">
      <span class="muted tiny" aria-live="polite">{{ status }}</span>
      <span class="row gap-sm">
        <button type="button" class="btn small" @click="copyAll">Copy</button>
        <button type="button" class="btn small" title="Clear (Ctrl+Z to undo)" @click="clearAll">Clear</button>
      </span>
    </div>
  </div>
</template>
