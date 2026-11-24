<script setup>
import { onMounted, ref } from 'vue'
import Island from './components/Island.vue'
import Icon from './components/Icon.vue'
import { setTickWindow } from './lib/ticker'
import { watchWindow } from './stores/clipboard'
import { desktop } from './lib/desktop'

const stage = ref(null)
const island = ref(null)
const inPip = ref(false)
// The desktop app is already always on top, so no pop-out there.
const pipSupported = !desktop && 'documentPictureInPicture' in window
const installPrompt = ref(null)
let pipWindow = null

onMounted(() => {
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault()
    installPrompt.value = e
  })
  window.addEventListener('appinstalled', () => (installPrompt.value = null))
})

async function install() {
  if (!installPrompt.value) return
  installPrompt.value.prompt()
  await installPrompt.value.userChoice
  installPrompt.value = null
}

// Document Picture-in-Picture: an always-on-top mini window that can hold real HTML.
async function popOut() {
  if (!pipSupported || pipWindow) return
  const el = island.value?.$el
  if (!el) return
  pipWindow = await window.documentPictureInPicture.requestWindow({ width: 440, height: 400 })

  // Bring the page's styles along.
  for (const sheet of document.styleSheets) {
    try {
      const style = pipWindow.document.createElement('style')
      style.textContent = [...sheet.cssRules].map((r) => r.cssText).join('\n')
      pipWindow.document.head.append(style)
    } catch {
      if (sheet.href) {
        const link = pipWindow.document.createElement('link')
        link.rel = 'stylesheet'
        link.href = sheet.href
        pipWindow.document.head.append(link)
      }
    }
  }
  pipWindow.document.title = 'Island'
  pipWindow.document.body.classList.add('pip-body')
  pipWindow.document.body.append(el)
  inPip.value = true
  setTickWindow(pipWindow)
  watchWindow(pipWindow)

  pipWindow.addEventListener('pagehide', () => {
    stage.value?.append(el)
    inPip.value = false
    pipWindow = null
    setTickWindow(window)
  })
}

function popIn() {
  pipWindow?.close()
}
</script>

<template>
  <main class="page">
    <div ref="stage" class="stage">
      <Island ref="island" :pip="inPip" :pip-supported="pipSupported" @popout="popOut" @popin="popIn" />
    </div>

    <div v-if="inPip" class="popped">
      <p>The island is in its own window, on top of your other apps.</p>
      <button type="button" class="page-btn" @click="popIn">Bring it back here</button>
    </div>

    <footer v-if="!desktop" class="hint">
      <p>
        Click the island to open it<span v-if="pipSupported">. Use <Icon name="popout" :size="13" /> to keep it on top of other apps</span>.
        <kbd>Ctrl</kbd>+<kbd>K</kbd> opens it, <kbd>Esc</kbd> closes it.
      </p>
      <button v-if="installPrompt" type="button" class="page-btn" @click="install">
        <Icon name="install" :size="14" /> Install as an app
      </button>
    </footer>
  </main>
</template>
