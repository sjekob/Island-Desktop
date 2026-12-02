import { createApp, watch } from 'vue'
import App from './App.vue'
import SideBar from './SideBar.vue'
import './style.css'
import { watchWindow, addClip } from './stores/clipboard'
import { startDeviceWatch } from './stores/device'
import { startMediaBridge } from './stores/media'
import { startAiWatch } from './stores/ai'
import { settings, isSideView } from './stores/settings'
import { desktop } from './lib/desktop'

function startSideBar() {
  document.documentElement.classList.add('side-view')
  createApp(SideBar).mount('#app')
  startAiWatch()
  desktop?.sideReady?.()
}

function startIsland() {
  if (desktop) {
    document.documentElement.classList.add('desktop')
    if (desktop.host === 'webview2') document.documentElement.classList.add('webview')
    // The desktop app sees everything you copy, in any app.
    desktop.onClip((text) => addClip(text))
  }

  // The page around the island (and the desktop window behind it) follows the Glass theme.
  watch(
    () => settings.theme === 'glass',
    (on) => {
      document.documentElement.classList.toggle('glass', on)
      desktop?.setGlass?.(on)
    },
    { immediate: true },
  )

  // The AI side bar is a second desktop window; the island switches it on and off, and remembers where you put it.
  watch(
    () => [settings.sideEdge, settings.sidePos],
    ([edge, pos]) => desktop?.sidePlace?.(edge, pos),
    { immediate: true },
  )
  watch(
    () => settings.aiOn && settings.sideDock,
    (on) => desktop?.sideBar?.(on),
    { immediate: true },
  )
  desktop?.onSideMove?.(({ edge, pos }) => Object.assign(settings, { sideEdge: edge, sidePos: pos }))
  watch(
    () => settings.hideFullscreen,
    (on) => desktop?.fullscreenHide?.(on),
    { immediate: true },
  )

  createApp(App).mount('#app')

  watchWindow(window)
  startDeviceWatch()
  startMediaBridge()
  startAiWatch()

  // Offline support + "Install as an app" (production builds only).
  if (import.meta.env.PROD && !desktop && 'serviceWorker' in navigator) {
    window.addEventListener('load', () => navigator.serviceWorker.register('/sw.js').catch(() => {}))
  }
}

if (isSideView) startSideBar()
else startIsland()
