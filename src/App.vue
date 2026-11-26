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

// One-line installer: browsers never run downloads by themselves, so we copy a command the user pastes into PowerShell.
const site = location.protocol === 'https:' ? location.origin : 'https://sjekob-island.vercel.app'
const installCommand = `irm ${site}/install.ps1 | iex`
const copied = ref(false)
let copiedTimer = null

async function copyInstall() {
  try {
    await navigator.clipboard.writeText(installCommand)
    copied.value = true
    clearTimeout(copiedTimer)
    copiedTimer = setTimeout(() => (copied.value = false), 6000)
  } catch {
    // Clipboard blocked: select the command so Ctrl+C works.
    const code = document.querySelector('.install-cmd')
    if (code) window.getSelection()?.selectAllChildren(code)
  }
}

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

    <section v-if="!desktop && !inPip" class="download" aria-labelledby="download-title">
      <h1 id="download-title" class="download-title">Island for Windows</h1>
      <p class="download-lead">
        Keep the island floating at the top of your desktop, over every app, with your music, timer, notes and clipboard
        one click away.
      </p>
      <button type="button" class="download-btn" @click="copyInstall">
        <Icon name="windows" :size="16" /> {{ copied ? 'Copied! Now paste it in PowerShell' : 'Install for Windows' }}
      </button>
      <code class="install-cmd" aria-label="Install command">{{ installCommand }}</code>
      <ol class="install-steps" :class="{ highlight: copied }">
        <li>Press the <b>Windows key</b>, type <b>PowerShell</b> and press <b>Enter</b>.</li>
        <li>Press <b>Ctrl + V</b>, then <b>Enter</b>. Island downloads, installs and opens by itself.</li>
      </ol>
      <p class="download-meta">
        Free · Windows 10 and 11 · no admin, no account ·
        <a href="/downloads/Island-Windows.zip" download="Island-Windows.zip">download the zip instead</a>
      </p>
      <details class="download-steps">
        <summary>Installing from the zip</summary>
        <ol>
          <li>Right-click the zip, choose <b>Properties</b>, tick <b>Unblock</b> if you see it, then <b>OK</b>.</li>
          <li>Right-click the zip and choose <b>Extract All</b>.</li>
          <li>
            In the <b>Island</b> folder, double-click <b>Install Island.cmd</b>. If Windows says it protected your PC,
            choose <b>More info</b>, then <b>Run anyway</b>.
          </li>
          <li>Island appears at the top of your screen. To remove it later, use <b>Uninstall Island</b> in the Start menu.</li>
        </ol>
      </details>
    </section>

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
