<script setup>
import { onMounted, onBeforeUnmount } from 'vue'
import Icon from '../components/Icon.vue'
import { inbox, clearInbox } from '../stores/inbox'

onMounted(() => (inbox.unread = 0))
onBeforeUnmount(() => (inbox.unread = 0))

const time = (t) => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
</script>

<template>
  <div class="inbox">
    <div class="row between">
      <p class="muted tiny">Alerts from the timer, battery and network.</p>
      <button type="button" class="btn small" :disabled="!inbox.items.length" @click="clearInbox">Clear all</button>
    </div>
    <ul class="list scroll" aria-label="Alerts">
      <li v-for="item in inbox.items" :key="item.id" class="card alert">
        <span class="alert-icon"><Icon :name="item.icon" :size="15" /></span>
        <div class="alert-text">
          <span class="muted tiny">{{ item.app }}</span>
          <strong class="truncate">{{ item.title }}</strong>
          <span v-if="item.body" class="muted small">{{ item.body }}</span>
        </div>
        <span class="muted tiny">{{ time(item.time) }}</span>
      </li>
      <li v-if="!inbox.items.length" class="empty muted small">You're all caught up.</li>
    </ul>
  </div>
</template>
