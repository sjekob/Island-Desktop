<script setup>
import { computed, onBeforeUnmount, ref } from 'vue'
import Icon from '../components/Icon.vue'
import { media, currentSource, positionOf, sendCommand } from '../stores/media'
import { onTick } from '../lib/ticker'

// Smooth progress bar: re-read the position on the shared tick.
const tickNow = ref(Date.now())
const stop = onTick(() => (tickNow.value = Date.now()))
onBeforeUnmount(stop)

const s = computed(() => currentSource.value)
const position = computed(() => positionOf(s.value, tickNow.value))
const hasTimeline = computed(() => (s.value?.duration ?? 0) > 1)
const others = computed(() => media.sources.filter((x) => x.key !== s.value?.key))

const dragging = ref(null)
const shownPosition = computed(() => dragging.value ?? position.value)

function fmt(sec) {
  sec = Math.max(0, Math.floor(sec || 0))
  const h = Math.floor(sec / 3600)
  const m = Math.floor((sec % 3600) / 60)
  const r = String(sec % 60).padStart(2, '0')
  return h ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`
}

function onSeekInput(e) {
  dragging.value = Number(e.target.value)
}

function onSeekChange(e) {
  sendCommand(s.value, 'seek', Number(e.target.value))
  dragging.value = null
}

function choose(source) {
  media.pinnedKey = source.key
}

function followPlaying() {
  media.pinnedKey = null
}
</script>

<template>
  <div class="music">
    <!-- Extension not installed -->
    <div v-if="!media.extension && !media.system" class="music-setup">
      <span class="setup-icon"><Icon name="puzzle" :size="22" /></span>
      <strong>Connect your music</strong>
      <p class="muted small">
        Install the free <b>Island Media Bridge</b> extension so Island can see YouTube, YouTube Music,
        Spotify (web player) and SoundCloud tabs and control them.
      </p>
      <ol class="muted tiny steps">
        <li>Open <code>chrome://extensions</code> (or <code>edge://extensions</code>) and turn on <b>Developer mode</b>.</li>
        <li>Click <b>Load unpacked</b> and choose the <code>island\web\extension</code> folder.</li>
        <li>Reload this page.</li>
      </ol>
    </div>

    <!-- Nothing playing -->
    <div v-else-if="!s" class="music-setup">
      <span class="setup-icon"><Icon name="music" :size="22" /></span>
      <strong>Nothing playing</strong>
      <p class="muted small">
        {{
          media.system
            ? 'Play something in Spotify, YouTube or any app and it appears here.'
            : 'Play something on YouTube, YouTube Music, Spotify Web or SoundCloud and it appears here.'
        }}
      </p>
    </div>

    <!-- Player -->
    <template v-else>
      <div class="player">
        <div class="art" :class="{ video: s.site === 'youtube' }">
          <img v-if="s.art" :src="s.art" alt="" />
          <Icon v-else name="music" :size="34" />
        </div>
        <div class="player-info">
          <span class="source-label tiny">
            {{ s.siteLabel }}<template v-if="!s.playing"> · paused</template>
          </span>
          <strong class="track truncate" :title="s.title">{{ s.title || 'Unknown title' }}</strong>
          <span class="muted small truncate" :title="s.artist">{{ s.artist }}</span>

          <div v-if="hasTimeline" class="seek">
            <input
              type="range"
              class="range"
              min="0"
              :max="Math.floor(s.duration)"
              step="1"
              :value="Math.floor(shownPosition)"
              :style="{ '--fill': (100 * shownPosition) / s.duration + '%' }"
              :disabled="!s.seekable"
              :title="s.seekable ? 'Seek' : 'Seeking isn\'t available for this player'"
              aria-label="Seek"
              @input="onSeekInput"
              @change="onSeekChange"
            />
            <div class="row between muted tiny">
              <span>{{ fmt(shownPosition) }}</span>
              <span>{{ fmt(s.duration) }}</span>
            </div>
          </div>

          <div class="controls">
            <button type="button" class="icon-btn" aria-label="Previous" title="Previous" @click="sendCommand(s, 'prev')">
              <Icon name="prev" :size="18" />
            </button>
            <button
              type="button"
              class="icon-btn play"
              :aria-label="s.playing ? 'Pause' : 'Play'"
              :title="s.playing ? 'Pause' : 'Play'"
              @click="sendCommand(s, 'toggle')"
            >
              <Icon :name="s.playing ? 'pause' : 'play'" :size="20" />
            </button>
            <button type="button" class="icon-btn" aria-label="Next" title="Next" @click="sendCommand(s, 'next')">
              <Icon name="next" :size="18" />
            </button>
            <button
              v-if="s.kind !== 'system'"
              type="button"
              class="icon-btn sm open-tab"
              aria-label="Go to this tab"
              title="Go to this tab"
              @click="sendCommand(s, 'focus')"
            >
              <Icon name="external" :size="14" />
            </button>
          </div>
        </div>
      </div>

      <div v-if="others.length" class="sources">
        <span class="muted tiny">Also open:</span>
        <button v-for="o in others" :key="o.key" type="button" class="chip" :title="o.title" @click="choose(o)">
          <span class="chip-dot" :class="{ on: o.playing }" />{{ o.siteLabel }} · {{ o.title }}
        </button>
        <button v-if="media.pinnedKey" type="button" class="link tiny" @click="followPlaying">Follow what's playing</button>
      </div>
    </template>
  </div>
</template>
