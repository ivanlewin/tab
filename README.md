# Tab

A personal macOS window switcher, inspired by AltTab (alt-tab.app). Shows every window, not only every app.

## Use

1. `./install.sh` (builds, copies to `/Applications/Tab.app`, starts it)
2. Grant **Accessibility** (required) and **Screen Recording** (for previews) in System Settings → Privacy & Security.
3. Hold `⌥`, press `Tab`. Release `⌥` to switch.

| Key (while open) | Action |
|---|---|
| `Tab` / `⇧Tab`, arrows | Next / previous window |
| release `⌥`, `Return`, click | Switch to window |
| `Esc` | Cancel |
| `W` / `M` | Close / minimize window |
| `H` / `Q` | Hide / quit app |

Debug: `build/Tab.app/Contents/MacOS/Tab --list` prints the window list (the terminal needs Accessibility).

## Known limits (MVP)

- Ad-hoc signing: each rebuild changes the code signature, so macOS may forget the permissions. Remove and add Tab again in System Settings after a rebuild. Fix: sign with a stable certificate (`SIGN_IDENTITY="name" ./build.sh`).
- Only windows on the current Space. Other Spaces need private CGS/SkyLight APIs.
- Order is screen z-order, not true most-recently-used.
- Shortcut is fixed to `⌥Tab`.

## AltTab feature map

| AltTab feature | Tab MVP |
|---|---|
| Every window, incl. minimized and hidden | Yes (current Space) |
| Windows on other Spaces, with badge | Later |
| Thumbnail previews | Yes |
| Release to switch / keep open and browse | Release only |
| Close / minimize / hide / quit from switcher | Keys only (no hover buttons) |
| Mouse hover + click | Yes |
| Full-size preview of selected window | Later |
| Custom shortcuts, filters per app/Space/screen | Later |
| Styles: thumbnails, app icons, title list | Thumbnails only |
| Search by title or app name | Later |
| Excluded apps (VMs, remote desktops) | Later |
| Light / dark | Yes (system material) |
| Open at login | Yes |
| Trackpad swipe, CLI, multi-shortcut | Later |
