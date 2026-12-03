<script setup>
import { ref, watch } from 'vue'
import { hexToHsl, hslToHex, isHex } from '../lib/color'

// Built into the panel on purpose: the system colour dialog is a separate window, and opening it
// would take focus away and close the island.
const model = defineModel({ type: String, default: '' }) // '' means "use the theme's own colour"

const PRESETS = [
  { color: '#0d1b33', title: 'Navy' },
  { color: '#0c2a22', title: 'Forest' },
  { color: '#26123a', title: 'Plum' },
  { color: '#3a0f1c', title: 'Wine' },
  { color: '#1e2937', title: 'Slate' },
  { color: '#0b5c7a', title: 'Teal' },
  { color: '#3b30a8', title: 'Indigo' },
  { color: '#f3d9e2', title: 'Blush' },
  { color: '#f1ecdf', title: 'Cream' },
  { color: '#f6f7fb', title: 'White' },
]

const open = ref(false)
const hue = ref(230)
const sat = ref(45)
const light = ref(14)
const typed = ref('')

watch(
  model,
  (value) => {
    typed.value = value
    // Keep the sliders where they are when the colour came from them.
    if (value && value !== hslToHex(hue.value, sat.value, light.value)) [hue.value, sat.value, light.value] = hexToHsl(value)
  },
  { immediate: true },
)

const slide = () => (model.value = hslToHex(hue.value, sat.value, light.value))

function toggle() {
  open.value = !open.value
  if (open.value && !model.value) slide()
}

function type(box) {
  const text = box.value.trim().toLowerCase()
  const value = text.startsWith('#') ? text : '#' + text
  if (isHex(value)) model.value = value
  box.value = isHex(value) ? value : model.value // anything that isn't a colour code is undone
}
</script>

<template>
  <div class="picker">
    <div class="swatches" role="group" aria-label="Island colour">
      <button type="button" class="swatch-dot none" :class="{ on: !model }" title="Theme colour" aria-label="Theme colour" :aria-pressed="!model" @click="model = ''; open = false" />
      <button
        v-for="p in PRESETS"
        :key="p.color"
        type="button"
        class="swatch-dot"
        :class="{ on: model === p.color }"
        :style="{ background: p.color }"
        :title="p.title"
        :aria-label="p.title"
        :aria-pressed="model === p.color"
        @click="model = p.color"
      />
      <button type="button" class="chip" :class="{ on: open }" :aria-expanded="open" @click="toggle">Custom…</button>
    </div>

    <div v-if="open" class="picker-custom">
      <label class="picker-row">
        <span>Hue</span>
        <input v-model.number="hue" class="range band" type="range" min="0" max="360" :style="{ '--band': 'linear-gradient(to right, #f33, #ff3, #3f3, #3ff, #33f, #f3f, #f33)' }" @input="slide" />
      </label>
      <label class="picker-row">
        <span>Colour</span>
        <input v-model.number="sat" class="range band" type="range" min="0" max="100" :style="{ '--band': `linear-gradient(to right, ${hslToHex(hue, 0, light)}, ${hslToHex(hue, 100, light)})` }" @input="slide" />
      </label>
      <label class="picker-row">
        <span>Light</span>
        <input v-model.number="light" class="range band" type="range" min="3" max="97" :style="{ '--band': `linear-gradient(to right, #000, ${hslToHex(hue, sat, 50)}, #fff)` }" @input="slide" />
      </label>
      <label class="picker-row">
        <span>Code</span>
        <span class="row gap-sm">
          <span class="swatch-dot preview" :style="{ background: model || 'transparent' }" aria-hidden="true" />
          <input class="input hex" :value="typed" maxlength="7" spellcheck="false" placeholder="#1e2937" @change="type($event.target)" />
        </span>
      </label>
    </div>
  </div>
</template>
