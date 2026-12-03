# Island (web)

A personal Dynamic Island–style hub that runs in the browser. It's free to host on Vercel.

## Widgets
- **Clock:** local time plus world clocks.
- **Now Playing:** picks up whatever is playing in YouTube, YouTube Music, Spotify (web player) or SoundCloud tabs, with no clicks needed. It shows artwork and progress, has play/pause, previous, next and seek, and a button to jump to that tab. If several tabs are playing, it follows the newest one, or you can pick one. Needs the free extension below.
- **Focus Timer:** focus and break cycles, presets or a custom length, a chime, and alerts even when you're in another tab. It keeps running if you reload the page.
- **Volume Mixer:** in the Windows app, the speakers ("Home") and every app that plays sound, such as Google Chrome. On the website, YouTube, YouTube Music and SoundCloud volume through the extension.
- **AI Tokens** (Windows app): tokens used today, in the last 5 hours and over 7 days, read from the logs Claude Code, Google Antigravity, Codex CLI and Gemini CLI keep on your PC, split by model and, where the log names it, project folder (Antigravity's doesn't). Today's count can also show in the pill.
- **AI side bar** (Windows app): a small tab on the edge of the screen, drawn in the island's theme, with a ring and percentage for each AI tool you've used. Drag it up, down or to the left edge. Click a ring for that tool's numbers. Hide it with its arrow button or **Ctrl+Alt+A**, or turn it off in Settings or the tray menu.
- **Notes:** several notes with a formatting toolbar: heading, bold, italic, underline, strikethrough, highlight, bulleted, numbered and check lists, undo and redo. They save themselves.
- **Clipboard:** history with search and pins. Click an item to copy it again.
- **Inbox:** alerts from the timer, battery and network.
- **Device:** battery, network, hardware, and how long the page has been open.

## AI tokens
- **Don't use AI?** Settings → AI tokens → untick **Track AI tokens**. The AI tab, side bar, pill count and alerts disappear, Island stops reading AI logs and deletes its saved totals.
- **Daily budget:** set one in millions of tokens and the island tells you at 80% and 100%; the ring turns amber, then red. With several tools the budget covers them together. Plan limits, where a tool reports them, take the ring's place.
- **Estimated cost:** what the Claude tokens would cost at Anthropic's API prices (as of 3 December 2026, in `desktop/ai-watch.ps1`). It's an estimate, not your bill; a subscription doesn't charge per token. Models without a listed price, including Codex and Gemini, are left out.
- **Plan limits, live:** every few minutes Island runs Claude Code's own `/usage` command in the background (every 2 minutes while Claude is working, otherwise every 5, and when you open the AI tab) and shows the 5-hour and weekly figures. Claude Code asks Anthropic with your sign-in, which Island never reads. It makes no model call, so it costs no tokens, and runs in safe mode without your plugins or hooks. Turn it off under Settings → AI tokens → **Live limits**; Island then shows the copy Claude Code last saved in `%USERPROFILE%\.claude.json`, marked "≥" with its time when it is older than your latest reply. Both rely on Claude Code details that an update could change.
- **Side ring:** choose the **5-hour limit** or the **weekly limit** in Settings or in the AI tab. The ring is labelled `5h` or `wk`. Tools that report no limit show today's token count (or the percentage of your daily budget).
- **Status line (optional):** Claude Code in a terminal also passes the limits to its status line. To use that, add this to `%USERPROFILE%\.claude\settings.json`, with your user name and forward slashes (it replaces any status line you already have):

  ```json
  "statusLine": {
    "type": "command",
    "command": "powershell -NoProfile -ExecutionPolicy Bypass -File C:/Users/YOU/AppData/Local/Programs/Island/claude-limits.ps1"
  }
  ```

  The numbers appear after the first reply in a session, for claude.ai Pro, Max and Ultra plans, and drop away once their window resets. Codex CLI writes its limits into its logs, so those need no setup (not yet tried against a real Codex install).

## Look and hiding
- **Themes** (Settings → Look): Midnight, Graphite and Glass, plus six accent colours. In the Windows app Glass really is see-through; it isn't blurred there, so use the **See-through** slider if the text gets hard to read.
- **Island colour** (Settings → Look): pick a preset or mix your own with the hue, colour and light sliders, or type a colour code. The side bar follows, and the writing turns dark on light colours.
- **Settings** are in four pages: Look, General, Widgets and AI tokens.
- **Hide:** the arrow button or **Ctrl+Alt+H** shrinks the island to a thin bar at the top; click it to bring it back. **Hide automatically** slides it away until you point at the top edge.
- **Full screen** (Windows app): the island and side bar step aside while a game or video fills the main screen, and important alerts wait until you're back. Turn this off under Settings → Hiding.

## Expanded view: three layouts
Choose one in **Settings → Expanded view**, or with the layout button in the island's header:
- **Tabs:** one widget at a time, chosen with the icons.
- **Scroll:** every widget in one feed you scroll down.
- **Carousel:** one widget per slide. Swipe, use the mouse wheel or ← → keys, or click the dots.

## Music extension (Island Media Bridge, free)
A website isn't allowed to see your other tabs, so a tiny extension in `extension/` passes along what's playing.

1. In Chrome or Edge, open `chrome://extensions` (or `edge://extensions`) and turn on **Developer mode**.
2. Click **Load unpacked** and choose the `extension` folder.
3. Reload the Island page.

The extension only runs on YouTube, YouTube Music, open.spotify.com and soundcloud.com. It only sends the title, artist, artwork, play state, position and volume, and only to Island pages on `localhost` / `127.0.0.1`. If you had it installed before volume control was added, click its reload icon in `chrome://extensions`.

**After deploying to Vercel:** add your exact address (for example `https://your-island.vercel.app/*`) to `host_permissions` and to the `island-bridge.js` entry under `content_scripts` in `extension/manifest.json`. Then click the reload icon on the extension. Don't use a wildcard like `*.vercel.app`, because that would share your now-playing info with every Vercel site.

**Spotify desktop app:** it isn't visible to the extension, so play in open.spotify.com instead. Since February 2026, Spotify's own API needs a Premium account, so this setup doesn't use it.

## Desktop island (Windows)
The see-through overlay at the top of your screen lives in `desktop/host/island-host.ps1`. It's built only from parts Microsoft signs (Windows PowerShell, Windows Forms and the Edge WebView2 runtime plus its three DLLs in `desktop/host/webview2`), so Smart App Control allows it.

- It shows the same island page, from `dist/`. After changing the page, run `npm run build` and choose **Reload island** in the tray.
- Music comes from any app through Windows (`desktop/media-watch.ps1`), and the clipboard history records everything you copy.
- Shortcuts: **Ctrl+Alt+Space** opens the island (**Ctrl+Alt+I** if another app already uses that), **Ctrl+Alt+H** hides it.
- The volume mixer (`desktop/audio.ps1`) and token counter (`desktop/ai-watch.ps1`) are part of the host. The token counter keeps only counts, model names, times and the names of project folders, never prompts or replies, and sends nothing anywhere. It saves the last 7 days in `%LOCALAPPDATA%\Island\ai-cache.tsv` so the next start is quick.
- Tray menu: Open, Hide, Start with Windows, Add desktop shortcut, Reload, Quit.
- To recreate the shortcuts, run `desktop\make-shortcuts.ps1`; add `-Startup` to also start Island when you sign in.
- If something goes wrong, the log is at `%LOCALAPPDATA%\Island\host.log`.
- `desktop/main.js` is the older Electron version. Smart App Control blocks Electron's unsigned engine, so it only works if Smart App Control is off.

## Pop-out and install
- **Pop out** (Chrome / Edge): the island moves into a small window that stays on top of all your apps.
- **Install as an app:** appears at the bottom of the page in Chrome / Edge. Island then gets its own window and icon, and opens offline.

## Shortcuts
**Ctrl+K** opens and closes the island, **Esc** closes it, and **Ctrl+Alt+H** hides it.

## Your data
Everything is saved in your browser's localStorage, so nothing is sent anywhere. Each browser or device keeps its own copy.

## Run locally

```powershell
npm install
npm run dev
```

Then open http://localhost:5173.

## Put it on Vercel (free Hobby plan)

**Option A: from your computer**

```powershell
npx vercel
npx vercel --prod
```

The first command asks you to log in and set up the project; accept the defaults, since Vite is detected automatically. The second publishes the live version.

**Option B: from GitHub**

Push this folder to a GitHub repository. In vercel.com, choose **Add New → Project** and import the repo, with **Root Directory** set to `web`. After that, every push deploys automatically.

## What a browser can't do
Websites can't read other apps, so these parts of the Windows version aren't possible here:
- Music from desktop apps (browser tabs work through the extension)
- The speaker and per-app volume mixer
- AI token counts
- Windows notifications
- Hiding over full-screen games
