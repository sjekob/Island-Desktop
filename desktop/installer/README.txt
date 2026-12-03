ISLAND FOR WINDOWS
==================

A small black "island" at the top of your screen with a clock, now playing music
(Spotify, YouTube, any app), focus timer, notes, clipboard history and more.
Free. Windows 10 or 11.

INSTALL
1. Right-click the downloaded zip > Properties > tick "Unblock" (if you see it) > OK.
   This stops Windows from asking about every file.
2. Right-click the zip > Extract All.
3. Open the extracted "Island" folder and double-click "Install Island.cmd".
   If Windows shows "Windows protected your PC", click "More info" > "Run anyway".
4. Island appears at the top of your screen. Click it to open.

USING IT
- Click the island to open it; click anywhere else or press Esc to close it.
- Tray icon (bottom-right, near the clock): left-click opens Island,
  right-click for Hide, Start with Windows, Reload and Quit.
- Settings (gear icon inside the island): Look (theme, your own island colour,
  layout), General, Widgets (order, world clocks, timer) and AI tokens.
- AI tokens: if you use Claude Code, Antigravity, Codex CLI or Gemini CLI, Island counts your
  tokens and shows them in a small bar at the edge of the screen (drag it where
  you like). The Claude ring shows your 5-hour or weekly limit; choose which in
  Settings. Don't use AI? Settings > AI tokens > untick "Track AI tokens".
- Island steps aside while a game or video fills the screen.

UNINSTALL
Start menu > "Uninstall Island", or run "Uninstall Island.cmd" in
%LOCALAPPDATA%\Programs\Island.

PRIVACY
Everything stays on your PC. Notes, settings and clipboard history are stored in
%LOCALAPPDATA%\Island. For AI tokens, only counts, model names, times and project
folder names are kept, never your prompts or the replies. Island sends nothing
anywhere. For live Claude limits it asks your Claude Code to run its /usage
command, which contacts Anthropic; turn that off under Settings > AI tokens.

HOW IT RUNS
Island uses only parts Microsoft signs: Windows PowerShell, Windows Forms and the
Microsoft Edge WebView2 runtime (plus Microsoft's WebView2 files in host\webview2).
That's why it works even with Smart App Control turned on.
