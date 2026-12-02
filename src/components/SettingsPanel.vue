<script setup>
import { computed, ref } from 'vue'
import Icon from './Icon.vue'
import { WIDGETS } from '../widgets'
import { settings, LAYOUTS, THEMES, ACCENTS, TOKEN_PILL } from '../stores/settings'
import { media } from '../stores/media'
import { desktop } from '../lib/desktop'
import { requestNotifications } from '../stores/inbox'
import { reset as resetTimer, isActive } from '../stores/timer'
import { allTimeZones } from '../lib/time'

const zones = allTimeZones()
const newLabel = ref('')
const newZone = ref('')
const notif = ref('Notification' in window ? Notification.permission : 'unsupported')

const zoneValid = computed(() => zones.includes(newZone.value))

function move(index, delta) {
  const target = index + delta
  if (target < 0 || target >= settings.order.length) return
  const list = settings.order
  ;[list[index], list[target]] = [list[target], list[index]]
}

function toggleWidget(id, on) {
  settings.disabled = on ? settings.disabled.filter((x) => x !== id) : [...settings.disabled, id]
}

function addClock() {
  if (!zoneValid.value) return
  const label = newLabel.value.trim() || newZone.value.split('/').pop().replace(/_/g, ' ')
  settings.clocks.push({ label, tz: newZone.value })
  newLabel.value = ''
  newZone.value = ''
}

function setMinutes(key, value) {
  const n = parseInt(value, 10)
  if (n >= 1 && n <= 600) {
    settings[key] = n
    if (!isActive()) resetTimer()
  }
}

const hasSideBar = !!desktop?.sideBar

async function allowNotifications() {
  notif.value = await requestNotifications()
}

async function allowClipboard() {
  try {
    await navigator.clipboard.readText()
  } catch {
    /* the browser shows its own prompt; nothing else to do */
  }
}

function eraseEverything() {
  if (!confirm('Delete your notes, pinned clips and settings from this browser?')) return
  Object.keys(localStorage)
    .filter((k) => k.startsWith('island.'))
    .forEach((k) => localStorage.removeItem(k))
  location.reload()
}
</script>

<template>
  <div class="settings scroll">
    <section>
      <h3>Theme</h3>
      <div class="layout-choices" role="radiogroup" aria-label="Theme">
        <label v-for="t in THEMES" :key="t.id" class="layout-choice" :class="{ on: settings.theme === t.id }">
          <input v-model="settings.theme" type="radio" name="theme" :value="t.id" class="sr-only" />
          <span class="swatch" :class="'swatch-' + t.id" aria-hidden="true" />
          <strong>{{ t.title }}</strong>
          <span class="muted tiny">{{ t.hint }}</span>
        </label>
      </div>
      <div class="row gap" role="radiogroup" aria-label="Accent colour">
        <span class="small">Accent</span>
        <label v-for="a in ACCENTS" :key="a.id" class="accent-dot" :class="{ on: settings.accent === a.id }" :style="{ background: a.color }" :title="a.title">
          <input v-model="settings.accent" type="radio" name="accent" :value="a.id" class="sr-only" />
          <span class="sr-only">{{ a.title }}</span>
        </label>
      </div>
      <label v-if="settings.theme === 'glass'" class="row gap small">
        <span>See-through</span>
        <input
          class="range"
          type="range"
          min="35"
          max="92"
          :value="127 - settings.glassTint"
          :style="{ '--fill': (100 * (92 - settings.glassTint)) / 57 + '%' }"
          @input="settings.glassTint = 127 - Number($event.target.value)"
        />
      </label>
    </section>

    <section>
      <h3>Hiding</h3>
      <label class="check"><input v-model="settings.autoHide" type="checkbox" /> Hide automatically; point at the top edge to bring it back</label>
      <p class="muted tiny">Or hide it yourself with the arrow button or <b>Ctrl + Alt + H</b>, then click the thin bar to bring it back.</p>
    </section>

    <section>
      <h3>AI tokens</h3>
      <label class="row gap-sm small">
        <span>Show today's tokens in the pill</span>
        <select v-model="settings.tokenPill" class="input pick">
          <option v-for="o in TOKEN_PILL" :key="o.id" :value="o.id">{{ o.title }}</option>
        </select>
      </label>
      <template v-if="hasSideBar">
        <label class="check"><input v-model="settings.sideDock" type="checkbox" /> AI side bar on the right of the screen</label>
        <label v-if="settings.sideDock" class="check">
          <input v-model="settings.sideHidden" type="checkbox" /> Tuck the side bar into the edge (Ctrl + Alt + A)
        </label>
        <div class="row gap-sm small">
          <label for="s-budget">Daily budget</label>
          <input
            id="s-budget"
            class="input narrow"
            inputmode="decimal"
            :value="settings.aiBudget || ''"
            placeholder="auto"
            @change="settings.aiBudget = Math.max(0, parseFloat($event.target.value) || 0)"
          />
          <span class="muted">million tokens</span>
        </div>
        <p class="muted tiny">
          The side bar's percentages are today's tokens against this budget. Left empty, they compare today with your
          busiest day this week. Neither is your plan's limit.
        </p>
      </template>
    </section>

    <section>
      <h3>Expanded view</h3>
      <div class="layout-choices" role="radiogroup" aria-label="Expanded view">
        <label v-for="l in LAYOUTS" :key="l.id" class="layout-choice" :class="{ on: settings.layout === l.id }">
          <input v-model="settings.layout" type="radio" name="layout" :value="l.id" class="sr-only" />
          <Icon :name="'layout-' + l.id" :size="20" />
          <strong>{{ l.title }}</strong>
          <span class="muted tiny">{{ l.hint }}</span>
        </label>
      </div>
    </section>

    <section>
      <h3>Music</h3>
      <p class="muted small">
        <template v-if="media.system">Music comes straight from Windows: Spotify, YouTube in any browser, Media Player and more.</template>
        <template v-else-if="media.extension">Island Media Bridge is connected.</template>
        <template v-else>
          Install the Island Media Bridge extension (folder <code>island\web\extension</code>, “Load unpacked” in
          chrome://extensions) to detect YouTube and Spotify Web.
        </template>
      </p>
      <label class="check"><input v-model="settings.peekOnTrack" type="checkbox" /> Show the song briefly when it changes</label>
    </section>

    <section>
      <h3>Widgets</h3>
      <ul class="setting-list">
        <li v-for="(id, i) in settings.order" :key="id" class="row between">
          <label class="check">
            <input type="checkbox" :checked="!settings.disabled.includes(id)" @change="toggleWidget(id, $event.target.checked)" />
            <Icon :name="WIDGETS[id].icon" :size="14" /> {{ WIDGETS[id].title }}
          </label>
          <span class="row">
            <button type="button" class="icon-btn sm" :disabled="i === 0" :aria-label="`Move ${WIDGETS[id].title} up`" @click="move(i, -1)">
              <Icon name="up" :size="14" />
            </button>
            <button
              type="button"
              class="icon-btn sm"
              :disabled="i === settings.order.length - 1"
              :aria-label="`Move ${WIDGETS[id].title} down`"
              @click="move(i, 1)"
            >
              <Icon name="down" :size="14" />
            </button>
          </span>
        </li>
      </ul>
    </section>

    <section>
      <h3>World clocks</h3>
      <ul class="setting-list">
        <li v-for="(c, i) in settings.clocks" :key="c.label + c.tz" class="row between">
          <span class="truncate">{{ c.label }} <span class="muted tiny">{{ c.tz }}</span></span>
          <button type="button" class="icon-btn sm" :aria-label="`Remove ${c.label}`" @click="settings.clocks.splice(i, 1)">
            <Icon name="x" :size="14" />
          </button>
        </li>
      </ul>
      <div class="row gap-sm">
        <input v-model="newLabel" class="input" placeholder="Label (optional)" aria-label="Clock label" />
        <input
          v-model="newZone"
          class="input"
          list="tz-list"
          placeholder="Search a city, e.g. Asia/Manila"
          aria-label="Time zone"
          @keydown.enter="addClock"
        />
        <datalist id="tz-list">
          <option v-for="z in zones" :key="z" :value="z" />
        </datalist>
        <button type="button" class="btn small" :disabled="!zoneValid" @click="addClock"><Icon name="plus" :size="14" /> Add</button>
      </div>
    </section>

    <section>
      <h3>Behaviour</h3>
      <label class="check"><input v-model="settings.use24h" type="checkbox" /> 24-hour clock</label>
      <label class="check"><input v-model="settings.sound" type="checkbox" /> Chime when the timer ends</label>
      <label class="check"><input v-model="settings.dnd" type="checkbox" /> Do not disturb (no pop-ups except the timer)</label>
      <label class="check"><input v-model="settings.hoverExpand" type="checkbox" /> Open on hover</label>
      <label class="check">
        <input v-model="settings.autoClipboard" type="checkbox" /> Add what I copy elsewhere when I come back to Island
      </label>
      <button v-if="settings.autoClipboard" type="button" class="link tiny" @click="allowClipboard">
        Allow clipboard access
      </button>
      <div class="row gap-sm">
        <span>Alerts in other tabs and apps:</span>
        <button v-if="notif === 'default'" type="button" class="btn small" @click="allowNotifications">Turn on</button>
        <span v-else class="muted small">{{ notif === 'granted' ? 'On' : notif === 'denied' ? 'Blocked in browser settings' : 'Not supported' }}</span>
      </div>
    </section>

    <section>
      <h3>Focus timer</h3>
      <div class="row gap-sm">
        <label for="s-focus">Focus</label>
        <input id="s-focus" class="input narrow" :value="settings.focusMin" inputmode="numeric" @change="setMinutes('focusMin', $event.target.value)" />
        <span class="muted">min</span>
        <label for="s-break">Break</label>
        <input id="s-break" class="input narrow" :value="settings.breakMin" inputmode="numeric" @change="setMinutes('breakMin', $event.target.value)" />
        <span class="muted">min</span>
      </div>
    </section>

    <section>
      <h3>Your data</h3>
      <p class="muted small">Notes, pinned clips and settings are saved only in this browser. Nothing is sent anywhere.</p>
      <button type="button" class="btn small danger" @click="eraseEverything"><Icon name="trash" :size="14" /> Erase everything</button>
    </section>
  </div>
</template>
