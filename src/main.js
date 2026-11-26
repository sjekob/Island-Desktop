import { createApp } from 'vue'
import App from './App.vue'
import './style.css'
import { watchWindow, addClip } from './stores/clipboard'
import { startDeviceWatch } from './stores/device'
import { startMediaBridge } from './stores/media'
import { desktop } from './lib/desktop'

if (desktop) {
  document.documentElement.classList.add('desktop')
  if (desktop.host === 'webview2') document.documentElement.classList.add('webview')
  // The desktop app sees everything you copy, in any app.
  desktop.onClip((text) => addClip(text))
}

createApp(App).mount('#app')

watchWindow(window)
startDeviceWatch()
startMediaBridge()

// Offline support + "Install as an app" (production builds only).
if (import.meta.env.PROD && !desktop && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => navigator.serviceWorker.register('/sw.js').catch(() => {}))
}
