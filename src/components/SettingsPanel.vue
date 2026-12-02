<script setup>
import { computed, ref } from 'vue'
import Icon from './Icon.vue'
import { WIDGETS } from '../widgets'
import { settings, LAYOUTS, THEMES, ACCENTS, TOKEN_PILL, LIMIT_CHOICES } from '../stores/settings'
import { media } from '../stores/media'
import { ai, totals, formatTokens } from '../stores/ai'
import { desktop } from '../lib/desktop'
import { requestNotifications } from '../stores/inbox'
import { reset as resetTimer, isActive } from '../stores/timer'
import { allTimeZones } from '../lib/time'

const zones = allTimeZones()
const newLabel = ref('')
const newZone = ref('')
const notif = ref('Notification' in window ? Notification.permission : 'unsupported')

const zoneValid = computed(() => zones.includes(newZone.value))

function move(id, delta) {
  const other = widgetList.value[widgetList.value.indexOf(id) + delta]
  if (!other) return
  const list = settings.order
  const a = list.indexOf(id)
  const b = list.indexOf(other)
  ;[list[a], list[b]] = [list[b], list[a]]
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
const hidesForFullscreen = !!desktop?.fullscreenHide
const widgetList = computed(() => settings.order.filter((id) => id !== 'ai' || settings.aiOn))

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
      <label v-if="hidesForFullscreen" class="check">
        <input v-model="settings.hideFullscreen" type="checkbox" /> Get out of the way while a game or video fills the screen
      </label>
    </section>

    <section>
      <h3>AI tokens</h3>
      <label class="check"><input v-model="settings.aiOn" type="checkbox" /> Track AI tokens</label>
      <p v-if="!settings.aiOn" class="muted tiny">
        Off: no AI tab, side bar or alerts, and Island doesn't read any AI logs. Turn it on if you start using AI tools.
      </p>
      <template v-else>
        <label class="row gap-sm small">
          <span>Show today's tokens in the pill</span>
          <select v-model="settings.tokenPill" class="input pick">
            <option v-for="o in TOKEN_PILL" :key="o.id" :value="o.id">{{ o.title }}</option>
          </select>
        </label>
        <template v-if="ai.available">
          <div class="row gap-sm small">
            <label for="s-budget">Daily budget</label>
            <input
              id="s-budget"
              class="input narrow"
              inputmode="decimal"
              :value="settings.aiBudget || ''"
              placeholder="none"
              @change="settings.aiBudget = Math.min(100000, Math.max(0, parseFloat($event.target.value) || 0))"
            />
            <span class="muted">million tokens</span>
          </div>
          <label class="check"><input v-model="settings.aiLive" type="checkbox" /> Live Claude plan limits</label>
          <p class="muted tiny">
            Asks Claude Code for its <code>/usage</code> figures every few minutes. It uses no tokens.
          </p>
          <label v-if="settings.aiBudget" class="check">
            <input v-model="settings.aiAlerts" type="checkbox" /> Tell me at 80% and 100%
          </label>
          <p class="muted tiny">
            Today so far: {{ formatTokens(totals.today.total) }}, mostly context re-read from the cache. The budget is
            your own target, not your plan's limit.
          </p>
        </template>
        <template v-if="hasSideBar">
          <label class="check"><input v-model="settings.sideDock" type="checkbox" /> AI side bar at the edge of the screen</label>
          <template v-if="settings.sideDock">
            <label class="check">
              <input v-model="settings.sideHidden" type="checkbox" /> Tuck the side bar into the edge (Ctrl + Alt + A)
            </label>
            <label class="row gap-sm small">
              <span>Ring shows</span>
              <select v-model="settings.sideLimit" class="input pick">
                <option v-for="c in LIMIT_CHOICES" :key="c.id" :value="c.id">{{ c.title }}</option>
              </select>
            </label>
            <label class="check"><input v-model="settings.sideBrandColors" type="checkbox" /> Give each AI its own ring colour</label>
            <div class="row gap-sm small">
              <label for="s-edge">Position</label>
              <select id="s-edge" v-model="settings.sideEdge" class="input pick">
                <option value="right">Right edge</option>
                <option value="left">Left edge</option>
              </select>
              <button type="button" class="chip" :disabled="settings.sidePos === 0.5" @click="settings.sidePos = 0.5">Centre it</button>
            </div>
            <p class="muted tiny">Or drag the bar itself up, down or across to the other edge.</p>
          </template>
        </template>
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
        <li v-for="(id, i) in widgetList" :key="id" class="row between">
          <label class="check">
            <input type="checkbox" :checked="!settings.disabled.includes(id)" @change="toggleWidget(id, $event.target.checked)" />
            <Icon :name="WIDGETS[id].icon" :size="14" /> {{ WIDGETS[id].title }}
          </label>
          <span class="row">
            <button type="button" class="icon-btn sm" :disabled="i === 0" :aria-label="`Move ${WIDGETS[id].title} up`" @click="move(id, -1)">
              <Icon name="up" :size="14" />
            </button>
            <button
              type="button"
              class="icon-btn sm"
              :disabled="i === widgetList.length - 1"
              :aria-label="`Move ${WIDGETS[id].title} down`"
              @click="move(id, 1)"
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
