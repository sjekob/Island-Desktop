import { createApp } from 'vue'
import App from './App.vue'
import './style.css'
import { watchWindow } from './stores/clipboard'
import { startDeviceWatch } from './stores/device'
import { startMediaBridge } from './stores/media'

createApp(App).mount('#app')

watchWindow(window)
startDeviceWatch()
startMediaBridge()

// Offline support + "Install as an app" (production builds only).
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => navigator.serviceWorker.register('/sw.js').catch(() => {}))
}
