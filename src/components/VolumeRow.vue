<script setup>
import Icon from './Icon.vue'

defineProps({
  name: { type: String, required: true },
  sub: { type: String, default: '' },
  icon: { type: String, default: 'volume' },
  art: { type: String, default: '' },
  volume: { type: Number, default: 0 },
  muted: { type: Boolean, default: false },
  active: { type: Boolean, default: false },
  big: { type: Boolean, default: false },
})
defineEmits(['volume', 'mute'])
</script>

<template>
  <div class="card mix" :class="{ big, muted }">
    <span class="mix-icon">
      <img v-if="art" :src="art" alt="" />
      <Icon v-else :name="icon" :size="16" />
      <span v-if="active && !muted" class="mix-live" title="Playing sound" />
    </span>
    <span class="mix-name">
      <strong class="truncate" :title="name">{{ name }}</strong>
      <span v-if="sub" class="muted tiny truncate" :title="sub">{{ sub }}</span>
    </span>
    <input
      type="range"
      class="range"
      min="0"
      max="100"
      step="1"
      :value="volume"
      :style="{ '--fill': volume + '%' }"
      :aria-label="`${name} volume`"
      @input="$emit('volume', Number($event.target.value))"
    />
    <span class="mix-value tiny">{{ muted ? 'Muted' : volume + '%' }}</span>
    <button
      type="button"
      class="icon-btn sm"
      :class="{ active: muted }"
      :title="muted ? 'Unmute' : 'Mute'"
      :aria-label="`${muted ? 'Unmute' : 'Mute'} ${name}`"
      :aria-pressed="muted"
      @click="$emit('mute')"
    >
      <Icon :name="muted || volume === 0 ? 'mute' : 'volume'" :size="15" />
    </button>
  </div>
</template>
