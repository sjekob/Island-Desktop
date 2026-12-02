<script setup>
import { computed, onBeforeUnmount, onMounted } from 'vue'
import Icon from '../components/Icon.vue'
import VolumeRow from '../components/VolumeRow.vue'
import { mixer, watchVolume, setVolume, toggleMute } from '../stores/volume'
import { media, sendCommand } from '../stores/media'

let stop = null
onMounted(() => (stop = watchVolume()))
onBeforeUnmount(() => stop?.())

const BROWSERS = { 'google chrome': 'chrome', 'microsoft edge': 'edge', firefox: 'firefox', 'brave browser': 'brave' }

// What's playing in that app, so "Google Chrome" shows which video or song its slider controls.
function playingIn(name) {
  const lower = name.toLowerCase()
  const key = BROWSERS[lower] ?? lower
  const source = media.sources.find((s) => s.playing && `${s.appId} ${s.siteLabel}`.toLowerCase().includes(key))
  return source?.title ?? ''
}

const apps = computed(() =>
  [...mixer.apps]
    .sort((a, b) => a.system - b.system || b.active - a.active || a.name.localeCompare(b.name))
    .map((app) => ({
      ...app,
      sub: playingIn(app.name),
      icon: app.system ? 'bell' : BROWSERS[app.name.toLowerCase()] ? 'globe' : 'music',
    })),
)

const tabs = computed(() => media.sources.filter((s) => s.kind !== 'system'))
const controllable = (s) => typeof s.volume === 'number'
</script>

<template>
  <div class="mixer">
    <!-- Desktop app: the real Windows mixer -->
    <template v-if="mixer.system">
      <p v-if="mixer.error" class="empty muted small">{{ mixer.error }}</p>
      <p v-else-if="!mixer.master" class="empty muted small">Reading your sound devices…</p>
      <template v-else>
        <VolumeRow
          big
          name="Home"
          :sub="mixer.device"
          icon="home"
          :volume="mixer.master.volume"
          :muted="mixer.master.muted"
          @volume="setVolume('', $event)"
          @mute="toggleMute('')"
        />
        <div class="mix-list scroll">
          <VolumeRow
            v-for="a in apps"
            :key="a.id"
            :name="a.name"
            :sub="a.sub"
            :icon="a.icon"
            :volume="a.volume"
            :muted="a.muted"
            :active="a.active"
            @volume="setVolume(a.id, $event)"
            @mute="toggleMute(a.id)"
          />
          <p v-if="!apps.length" class="empty muted small">No apps are using sound right now.</p>
          <p class="muted tiny mix-note">
            YouTube in a browser follows that browser's slider. Apps appear here once they play something.
          </p>
        </div>
      </template>
    </template>

    <!-- Website: the players the extension can see -->
    <template v-else>
      <div v-if="tabs.length" class="mix-list scroll">
        <VolumeRow
          v-for="s in tabs"
          :key="s.key"
          :name="s.siteLabel"
          :sub="controllable(s) ? s.title : 'Volume can\'t be set for this player. Reload the extension if you just updated.'"
          :art="s.art"
          icon="music"
          :volume="controllable(s) ? s.volume : 0"
          :muted="!!s.muted"
          :active="s.playing"
          :class="{ off: !controllable(s) }"
          @volume="controllable(s) && sendCommand(s, 'volume', $event)"
          @mute="controllable(s) && sendCommand(s, 'mute', s.muted ? 0 : 1)"
        />
      </div>
      <div v-else class="music-setup">
        <span class="setup-icon"><Icon name="volume" :size="22" /></span>
        <strong>No players to mix</strong>
        <p class="muted small">
          {{
            media.extension
              ? 'Play something on YouTube, YouTube Music or SoundCloud and its volume appears here.'
              : 'Install the Island Media Bridge extension to set YouTube volume from here.'
          }}
        </p>
        <p class="muted tiny">Speaker and per-app volume (Chrome, Spotify, games) need Island for Windows.</p>
      </div>
    </template>
  </div>
</template>
