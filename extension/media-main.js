// Runs inside YouTube / Spotify Web / SoundCloud pages (page context) to read what's playing.
// It only reports title, artist, artwork, play state and position. Nothing leaves your computer.
;(() => {
  if (window.__islandMediaBridge) return
  window.__islandMediaBridge = true

  const host = location.hostname
  const site =
    host === 'music.youtube.com' ? 'ytmusic'
    : host.endsWith('youtube.com') ? 'youtube'
    : host === 'open.spotify.com' ? 'spotify'
    : host.endsWith('soundcloud.com') ? 'soundcloud'
    : 'web'

  const $ = (selector) => document.querySelector(selector)
  const clean = (text) => (text || '').replace(/\s+/g, ' ').trim()
  const artSize = (a) => parseInt(String(a.sizes || '0').split('x')[0], 10) || 0
  const parseClock = (text) => {
    const parts = clean(text).split(':').map(Number)
    return parts.some(Number.isNaN) ? 0 : parts.reduce((acc, n) => acc * 60 + n, 0)
  }

  function mediaElement() {
    const all = [...document.querySelectorAll('video, audio')]
    return all.find((el) => !el.paused && el.currentTime > 0) || all.find((el) => el.duration > 0 && el.currentSrc) || null
  }

  function youtubePlayer() {
    if (site !== 'youtube' && site !== 'ytmusic') return null
    const player = $('#movie_player')
    return typeof player?.getVolume === 'function' && typeof player.setVolume === 'function' ? player : null
  }

  function read() {
    // YouTube plays muted previews on the home page; only count real watch pages.
    if (site === 'youtube' && !/^\/(watch|shorts\/|live\/)/.test(location.pathname)) return null

    const session = navigator.mediaSession
    const meta = session && session.metadata
    const el = mediaElement()

    let title = clean(meta && meta.title)
    let artist = clean(meta && meta.artist)
    const album = clean(meta && meta.album)
    let art = ''
    if (meta && meta.artwork && meta.artwork.length) art = [...meta.artwork].sort((a, b) => artSize(b) - artSize(a))[0].src

    let playing = el ? !el.paused : session && session.playbackState === 'playing'
    let position = el && Number.isFinite(el.currentTime) ? el.currentTime : 0
    let duration = el && Number.isFinite(el.duration) ? el.duration : 0
    let seekable = !!el && duration > 0

    if (site === 'youtube') {
      if (!title) title = clean(document.title.replace(/^\(\d+\)\s*/, '').replace(/ - YouTube$/, ''))
      if (!artist) artist = clean($('#owner ytd-channel-name a, ytd-video-owner-renderer ytd-channel-name a')?.textContent)
      if (!art) {
        const id = new URLSearchParams(location.search).get('v')
        if (id) art = `https://i.ytimg.com/vi/${id}/hqdefault.jpg`
      }
      if ($('.html5-video-player.ad-showing')) artist = 'Ad playing'
    }

    if (site === 'spotify') {
      // Spotify's audio element isn't in the page, so read its own player bar.
      playing = (session && session.playbackState === 'playing') || playing
      const pos = $('[data-testid="playback-position"]')
      const dur = $('[data-testid="playback-duration"]')
      if (pos && dur) {
        position = parseClock(pos.textContent)
        duration = parseClock(dur.textContent)
      }
      seekable = false
    }

    if (!title && !el) return null

    // Volume as 0-100. YouTube keeps its own, so ask its player; Spotify's isn't reachable.
    const player = youtubePlayer()
    let volume = null
    let muted = false
    if (player) {
      volume = Math.round(player.getVolume())
      muted = player.isMuted()
    } else if (el && (site === 'soundcloud' || site === 'web')) {
      volume = Math.round(el.volume * 100)
      muted = el.muted
    }
    return { site, title, artist, album, art, playing: !!playing, position, duration, seekable, volume, muted, url: location.href }
  }

  let last = ''
  function report(force) {
    let state = null
    try {
      state = read()
    } catch {
      state = null
    }
    const json = JSON.stringify(state && { ...state, position: Math.round(state.position) })
    if (!force && json === last) return
    last = json
    document.dispatchEvent(new CustomEvent('island-media-state', { detail: json }))
  }

  // ---- Commands from Island ----
  const click = (selector) => {
    const button = $(selector)
    if (!button) return false
    button.click()
    return true
  }

  function run(cmd, value) {
    const el = mediaElement() || $('video, audio')
    const toggleElement = () => el && (el.paused ? el.play() : el.pause())

    if (cmd === 'toggle') {
      if (site === 'spotify') return click('[data-testid="control-button-playpause"]')
      if (site === 'ytmusic') return click('#play-pause-button') || toggleElement()
      if (site === 'soundcloud') return click('.playControl') || toggleElement()
      return toggleElement()
    }
    if (cmd === 'next') {
      if (site === 'spotify') return click('[data-testid="control-button-skip-forward"]')
      if (site === 'youtube') return click('.ytp-next-button')
      if (site === 'ytmusic') return click('.next-button')
      if (site === 'soundcloud') return click('.skipControl__next')
    }
    if (cmd === 'prev') {
      if (site === 'spotify') return click('[data-testid="control-button-skip-back"]')
      if (site === 'ytmusic') return click('.previous-button')
      if (site === 'soundcloud') return click('.skipControl__previous')
      if (el) el.currentTime = 0
    }
    if (cmd === 'seek' && el && Number.isFinite(value)) el.currentTime = value
    if (cmd === 'volume' && Number.isFinite(value)) {
      const level = Math.min(100, Math.max(0, value))
      const player = youtubePlayer()
      if (player) {
        player.unMute()
        player.setVolume(level)
      } else if (el) {
        el.muted = false
        el.volume = level / 100
      }
    }
    if (cmd === 'mute') {
      const player = youtubePlayer()
      if (player) value ? player.mute() : player.unMute()
      else if (el) el.muted = !!value
    }
  }

  document.addEventListener('island-media-cmd', (e) => {
    try {
      const { cmd, value } = JSON.parse(e.detail)
      run(cmd, value)
    } catch {
      /* ignore */
    }
    setTimeout(() => report(true), 300)
  })

  for (const type of ['play', 'pause', 'ended', 'loadedmetadata', 'volumechange']) {
    document.addEventListener(type, () => setTimeout(() => report(false), 100), true)
  }
  setInterval(() => report(false), 1000)
  setInterval(() => report(true), 10000) // heartbeat so Island knows the tab is still there
  report(true)
})()
