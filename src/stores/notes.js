import { reactive } from 'vue'
import { load, save, uid } from '../lib/storage'
import { sanitize, textToHtml, htmlToText } from '../lib/richtext'

const KEY = 'island.notes.v2'
const OLD_KEY = 'island.notes.v1' // the single plain-text scratchpad

const blank = () => ({ id: uid(), html: '', updated: Date.now() })

function loadNotes() {
  const saved = load(KEY, null)
  if (saved?.notes?.length) {
    const list = saved.notes.map((n) => ({ id: n.id || uid(), html: sanitize(n.html), updated: n.updated || Date.now() }))
    return { notes: list, activeId: list.some((n) => n.id === saved.activeId) ? saved.activeId : list[0].id }
  }
  // First run of this version: carry the old scratchpad over. The original is left where it is.
  const old = load(OLD_KEY, '')
  const first = { ...blank(), html: old ? textToHtml(old) : '' }
  return { notes: [first], activeId: first.id }
}

export const notes = reactive(loadNotes())

export const activeNote = () => notes.notes.find((n) => n.id === notes.activeId) ?? notes.notes[0]

export const persist = () => save(KEY, { notes: notes.notes, activeId: notes.activeId })

export function titleOf(note) {
  const line = htmlToText(note.html)
    .split('\n')
    .map((l) => l.replace(/^(\[[ x]\]|•|\d+\.)\s*/, '').trim())
    .find(Boolean)
  return line ? line.slice(0, 40) : 'Empty note'
}

export function addNote() {
  const note = blank()
  notes.notes.unshift(note)
  notes.activeId = note.id
  persist()
}

export function selectNote(id) {
  notes.activeId = id
  persist()
}

export function deleteNote(id) {
  const index = notes.notes.findIndex((n) => n.id === id)
  if (index < 0) return
  notes.notes.splice(index, 1)
  if (!notes.notes.length) notes.notes.push(blank())
  if (!notes.notes.some((n) => n.id === notes.activeId)) notes.activeId = notes.notes[Math.min(index, notes.notes.length - 1)].id
  persist()
}
