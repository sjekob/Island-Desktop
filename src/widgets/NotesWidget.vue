<script setup>
import { computed, inject, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import Icon from '../components/Icon.vue'
import { notes, activeNote, persist, titleOf, addNote, selectNote, deleteNote } from '../stores/notes'
import { sanitize, htmlToText, CURSOR_SPACER } from '../lib/richtext'

const editor = ref(null)
const status = ref('Saves automatically')
const confirmDelete = ref(false)
const empty = ref(true)
const words = ref(0)
const on = reactive({})
let saveTimer = null
let confirmTimer = null
let editingId = null

const doc = () => editor.value.ownerDocument

// Formatting buttons, in toolbar order. null draws a divider.
const TOOLS = [
  { id: 'heading', title: 'Heading', run: () => block('h3') },
  { id: 'bold', title: 'Bold (Ctrl+B)', run: () => exec('bold') },
  { id: 'italic', title: 'Italic (Ctrl+I)', run: () => exec('italic') },
  { id: 'underline', title: 'Underline (Ctrl+U)', run: () => exec('underline') },
  { id: 'strike', title: 'Strikethrough', run: () => exec('strikeThrough') },
  { id: 'highlight', title: 'Highlight', run: highlight },
  null,
  { id: 'bullets', title: 'Bulleted list', run: () => list('bullets') },
  { id: 'numbers', title: 'Numbered list', run: () => list('numbers') },
  { id: 'todo', title: 'Checklist (click a box to tick it)', run: () => list('todo') },
  null,
  { id: 'undo', title: 'Undo (Ctrl+Z)', run: () => exec('undo') },
  { id: 'redo', title: 'Redo (Ctrl+Y)', run: () => exec('redo') },
]

// execCommand is old, but it is the one way to format that keeps the browser's own undo history.
function exec(command, value) {
  editor.value.focus({ preventScroll: true })
  doc().execCommand(command, false, value)
  changed()
  readState()
}

/** The element of this kind around the cursor, if it is inside the editor. */
function around(selector) {
  const node = doc().getSelection()?.anchorNode
  const el = node && (node.nodeType === 1 ? node : node.parentElement)
  const found = el?.closest(selector)
  return found && editor.value.contains(found) && found !== editor.value ? found : null
}

function block(tag) {
  exec('formatBlock', around(tag) ? 'div' : tag)
}

function listKind() {
  const found = around('ul, ol')
  if (!found) return null
  if (found.nodeName === 'OL') return 'numbers'
  return found.classList.contains('todo') ? 'todo' : 'bullets'
}

function list(kind) {
  editor.value.focus({ preventScroll: true })
  const now = listKind()
  if (kind === 'numbers') return exec('insertOrderedList')
  // Switching between bullets and checkboxes only changes the list's style.
  if ((now === 'bullets' && kind === 'todo') || (now === 'todo' && kind === 'bullets')) {
    around('ul').classList.toggle('todo', kind === 'todo')
    changed()
    return readState()
  }
  exec('insertUnorderedList')
  const ul = around('ul')
  if (ul) ul.classList.toggle('todo', kind === 'todo')
  changed()
  readState()
}

const YELLOW = 'rgba(255, 214, 10, 0.35)'

/** The highlighted stretch around the cursor, if any. */
function highlighted() {
  const node = doc().getSelection()?.anchorNode
  let el = node && (node.nodeType === 1 ? node : node.parentElement)
  while (el && el !== editor.value && editor.value.contains(el)) {
    const color = el.style.backgroundColor
    if (color && color !== 'transparent') return el
    el = el.parentElement
  }
  return null
}

// Highlighting marks the selected text, or the word under the cursor. Doing it again removes it.
function highlight() {
  editor.value.focus({ preventScroll: true })
  const selection = doc().getSelection()
  const existing = highlighted()
  if (selection.isCollapsed) {
    if (existing) selection.selectAllChildren(existing)
    else {
      selection.modify('move', 'backward', 'word')
      selection.modify('extend', 'forward', 'word')
      // Leave a trailing space out of the highlight.
      if (/\s$/.test(selection.toString())) selection.modify('extend', 'backward', 'character')
    }
    if (selection.isCollapsed) {
      status.value = 'Select some text to highlight'
      return
    }
  }
  exec('hiliteColor', existing ? 'transparent' : YELLOW)
  selection.collapseToEnd()
  if (!existing) stepOutOfHighlight()
  readState()
}

// The browser keeps typing in the highlight's colour at its end, so park the cursor just past it.
// The invisible character that holds the cursor there is removed when the note is saved.
function stepOutOfHighlight() {
  const mark = highlighted()
  if (!mark) return
  const selection = doc().getSelection()
  const rest = doc().createRange()
  rest.selectNodeContents(mark)
  rest.setStart(selection.anchorNode, selection.anchorOffset)
  if (rest.toString()) return // more highlighted text follows: leave the cursor where it is
  const spacer = doc().createTextNode(CURSOR_SPACER)
  mark.after(spacer)
  selection.collapse(spacer, 1)
}

/** Saved highlights are <mark>; while editing they are styled spans, which the browser can switch off again. */
const editable = (html) =>
  html.replace(/<mark>/g, `<span style="background-color: ${YELLOW}">`).replace(/<\/mark>/g, '</span>')

function readState() {
  if (!editor.value) return
  const d = doc()
  const inside = editor.value.contains(d.getSelection()?.anchorNode)
  const state = (command) => inside && d.queryCommandState(command)
  on.bold = state('bold') && !around('h3')
  on.italic = state('italic')
  on.underline = state('underline')
  on.strike = state('strikeThrough')
  on.heading = inside && !!around('h3')
  on.highlight = inside && !!highlighted()
  const kind = inside ? listKind() : null
  on.bullets = kind === 'bullets'
  on.numbers = kind === 'numbers'
  on.todo = kind === 'todo'
}

function measure() {
  const text = editor.value.innerText.replaceAll(CURSOR_SPACER, '').trim()
  empty.value = !text && !editor.value.querySelector('li, h3')
  words.value = text ? text.split(/\s+/).length : 0
}

function changed() {
  measure()
  status.value = 'Editing…'
  clearTimeout(saveTimer)
  saveTimer = setTimeout(saveNow, 500)
}

function saveNow() {
  clearTimeout(saveTimer)
  saveTimer = null
  const note = notes.notes.find((n) => n.id === editingId)
  if (!note || !editor.value) return
  const html = sanitize(editor.value.innerHTML)
  if (html !== note.html) {
    note.html = html
    note.updated = Date.now()
  }
  persist()
  status.value = `Saved ${new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`
}

function show(note) {
  editingId = note.id
  editor.value.innerHTML = editable(note.html)
  confirmDelete.value = false
  measure()
  readState()
}

function choose(id) {
  if (saveTimer) saveNow()
  selectNote(id)
}

function create() {
  if (saveTimer) saveNow()
  addNote()
  editor.value.focus({ preventScroll: true })
}

// Two clicks to delete (a system dialog would take focus and close the island).
function remove() {
  clearTimeout(confirmTimer)
  if (!confirmDelete.value && !empty.value) {
    confirmDelete.value = true
    confirmTimer = setTimeout(() => (confirmDelete.value = false), 3000)
    return
  }
  clearTimeout(saveTimer)
  saveTimer = null
  deleteNote(editingId)
}

// Pasting and dropping bring in plain text only.
function insertPlain(data) {
  const text = data?.getData('text/plain')
  if (text) exec('insertText', text.replace(/\r\n/g, '\n'))
}

// A click in the margin of a checklist item ticks it.
function onClick(e) {
  const item = e.target.closest?.('ul.todo > li')
  if (!item || e.clientX - item.getBoundingClientRect().left > 2) return
  item.toggleAttribute('data-done')
  changed()
}

function onKey(e) {
  if (e.key === 'Tab' && around('li')) {
    e.preventDefault()
    exec(e.shiftKey ? 'outdent' : 'indent')
  }
  if (e.key === 'Enter') setTimeout(cleanNewLine)
}

// A new line starts clean: unticked and not highlighted.
function cleanNewLine() {
  if (!editor.value) return
  const line = around('li, div, p')
  if (!line || line.textContent) return
  line.removeAttribute('data-done')
  if (line.querySelector('[style]')) {
    line.innerHTML = '<br>'
    doc().getSelection().collapse(line, 0)
  }
}

async function copyNote() {
  const win = doc().defaultView
  const html = sanitize(editor.value.innerHTML)
  const text = htmlToText(html)
  try {
    try {
      await win.navigator.clipboard.write([
        new win.ClipboardItem({
          'text/plain': new win.Blob([text], { type: 'text/plain' }),
          'text/html': new win.Blob([html], { type: 'text/html' }),
        }),
      ])
    } catch {
      await win.navigator.clipboard.writeText(text)
    }
    status.value = 'Copied'
  } catch {
    status.value = "Couldn't copy"
  }
}

const options = computed(() => notes.notes.map((n) => ({ id: n.id, title: titleOf(n) })))

const layout = inject('islandLayout', null)
let selectionDoc = null

watch(
  () => notes.activeId,
  () => editor.value && editingId !== notes.activeId && show(activeNote()),
)

onMounted(() => {
  show(activeNote())
  selectionDoc = doc()
  selectionDoc.addEventListener('selectionchange', readState)
  selectionDoc.execCommand('defaultParagraphSeparator', false, 'div')
  // Only grab the keyboard when Notes is the one widget on screen.
  if (layout && layout.value !== 'tabs') return
  editor.value.focus({ preventScroll: true })
  const range = selectionDoc.createRange()
  range.selectNodeContents(editor.value)
  range.collapse(false)
  selectionDoc.getSelection().removeAllRanges()
  selectionDoc.getSelection().addRange(range)
})

onBeforeUnmount(() => {
  if (saveTimer) saveNow()
  clearTimeout(confirmTimer)
  selectionDoc?.removeEventListener('selectionchange', readState)
})

// Don't lose the last keystrokes if the window closes before the save timer fires.
const flush = () => saveTimer && saveNow()
onMounted(() => window.addEventListener('pagehide', flush))
onBeforeUnmount(() => window.removeEventListener('pagehide', flush))
</script>

<template>
  <div class="notes">
    <div class="note-bar">
      <label for="note-pick" class="sr-only">Choose a note</label>
      <select id="note-pick" class="input note-pick" :value="notes.activeId" @change="choose($event.target.value)">
        <option v-for="o in options" :key="o.id" :value="o.id">{{ o.title }}</option>
      </select>
      <button type="button" class="btn small" title="New note" @click="create"><Icon name="plus" :size="14" /> New</button>
      <button type="button" class="icon-btn sm" title="Copy this note" aria-label="Copy this note" @click="copyNote">
        <Icon name="copy" :size="14" />
      </button>
      <button
        type="button"
        class="icon-btn sm"
        :class="{ confirm: confirmDelete }"
        :title="confirmDelete ? 'Click again to delete' : 'Delete this note'"
        :aria-label="confirmDelete ? 'Click again to delete' : 'Delete this note'"
        @click="remove"
      >
        <Icon name="trash" :size="14" />
      </button>
    </div>

    <div class="toolbar" role="toolbar" aria-label="Formatting">
      <template v-for="(tool, i) in TOOLS" :key="tool?.id ?? i">
        <span v-if="!tool" class="tool-sep" aria-hidden="true" />
        <button
          v-else
          type="button"
          class="tool"
          :class="{ on: on[tool.id] }"
          :title="tool.title"
          :aria-label="tool.title"
          :aria-pressed="tool.id === 'undo' || tool.id === 'redo' ? undefined : !!on[tool.id]"
          @mousedown.prevent
          @click="tool.run()"
        >
          <Icon :name="tool.id" :size="15" />
        </button>
      </template>
    </div>

    <div
      ref="editor"
      class="editor scroll"
      :class="{ blank: empty }"
      contenteditable="true"
      role="textbox"
      aria-multiline="true"
      aria-label="Note"
      data-placeholder="Jot something down…"
      spellcheck="true"
      @input="changed"
      @keydown="onKey"
      @click="onClick"
      @paste.prevent="insertPlain($event.clipboardData)"
      @drop.prevent="insertPlain($event.dataTransfer)"
    />

    <div class="row between muted tiny">
      <span aria-live="polite">{{ confirmDelete ? 'Click the bin again to delete this note' : status }}</span>
      <span>{{ words }} {{ words === 1 ? 'word' : 'words' }}</span>
    </div>
  </div>
</template>
