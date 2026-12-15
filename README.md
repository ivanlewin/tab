# Tab

A personal macOS window switcher, inspired by AltTab (alt-tab.app). Shows every window, not only every app.

## Use

1. `./install.sh` (builds, copies to `/Applications/Tab.app`, starts it)
2. Grant **Accessibility** (required) and **Screen Recording** (for previews) in System Settings → Privacy & Security.
3. Hold `⌘`, press `Tab`. Release `⌘` to switch. While Tab runs, it turns off the macOS ⌘Tab app switcher (in memory only); it turns it on again when Tab quits.

| Key (while open) | Action |
|---|---|
| `Tab` / `⇧Tab`, arrows | Next / previous window |
| release `⌘`, `Return`, click | Switch to window |
| `Esc` | Cancel |
| `W` / `M` | Close / minimize window |
| `H` / `Q` | Hide / quit app |

Debug: `build/Tab.app/Contents/MacOS/Tab --list` prints the window list (the terminal needs Accessibility).

## Known limits (MVP)

- Signing uses a local self-signed identity (`scripts/make-signing-cert.sh`, stored in `.signing/`, not the login keychain). The signature stays the same across rebuilds, so macOS keeps the permissions.
- Only windows on the current Space. Other Spaces need private CGS/SkyLight APIs.
- Order is screen z-order, not true most-recently-used.
- Shortcut is fixed to `⌘Tab`. If Tab crashes, the macOS ⌘Tab switcher stays off until Tab runs again or you log out.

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
