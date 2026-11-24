// Present only when Island runs as the desktop overlay (desktop/preload.js). Null on the website.
export const desktop = typeof window !== 'undefined' && window.islandDesktop ? window.islandDesktop : null
