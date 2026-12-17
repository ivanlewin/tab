# Tab

A personal macOS window switcher, inspired by AltTab (alt-tab.app). Shows every window on every Space, not only every app.

## Install

1. `./install.sh` (builds, signs with a local identity, copies to `/Applications/Tab.app`, starts it)
2. Grant **Accessibility** (required) and **Screen Recording** (for previews) in System Settings → Privacy & Security.
3. Hold `⌘`, press `Tab`. Release `⌘` to switch.

Menu bar icon → **Settings…** turns each feature on or off.

## Keys while the switcher is open

| Key | Action |
|---|---|
| `Tab` / `⇧Tab`, the shortcut key, `→` / `←` | Next / previous window |
| `↓` / `↑` | One row down / up (nearest tile in that row) |
| release the modifier, `Return`, `Space`, click | Switch to window |
| `Esc` | Cancel (in search: clear the search first) |
| `W` / `M` / `F` | Close / minimize / full screen the window |
| `H` / `Q` | Hide / quit the app |
| `/` or `S` | Search: type part of the title or app name |

## Features and where to turn them on or off

| Feature | Settings tab | Default |
|---|---|---|
| Open at login | General | off |
| Search | General | on |
| Keep the switcher open after release | General | off |
| Delay before the switcher shows | General | 100 ms |
| Up to 9 shortcuts (⌘/⌥/⌃ + Tab/\`/Space), each with app, Space and screen filters | Shortcuts | ⌘Tab on, ⌘\` (active app) off |
| Style: previews, app icons, title list; size | Appearance | previews, 100% |
| App badges (red dot or number, read from the Dock) | Appearance | on |
| Space / screen badges | Appearance | on |
| Close / minimize / full-screen buttons on hover | Appearance | on |
| Full-size preview of the selected window | Appearance | off |
| Show minimized windows, windows of hidden apps | Windows | on |
| Handoff: apps and Safari pages open on your iPhone or iPad, pinned in a section on the left. macOS gives only the Mac app that opens it (for example your default browser), not the page title | Windows | on |
| Excluded apps | Windows | none |
| Trackpad swipe (3 or 4 fingers) | Extras | off |
| Command-line tool | Extras | on |

VoiceOver announces the selected window. With "Reduce transparency" on, the switcher has a solid background.

## Command line

```sh
/Applications/Tab.app/Contents/MacOS/Tab list         # id, app, title, badge
/Applications/Tab.app/Contents/MacOS/Tab focus <id>
```

Tip: `ln -s /Applications/Tab.app/Contents/MacOS/Tab /usr/local/bin/tab`.

## How it works

- **Windows on all Spaces:** the Accessibility API only returns windows on the current Space, so each app is scanned once by AX element id (private `_AXUIElementCreateWithRemoteToken`), then AX observers track new, focused and closed windows. Order is most recently used.
- **Focus:** private SkyLight calls bring the exact window forward and switch to its Space.
- **Shortcuts:** a CGEvent tap. macOS shortcuts with the same keys (for example the ⌘Tab app switcher) are turned off in memory while Tab runs, and on again when it quits. If Tab crashes, they stay off until Tab runs again or you log out.
- **Previews:** ScreenCaptureKit. Windows on other Spaces cannot be captured, so Tab keeps the last preview from when you were on that Space.
- **Signing:** a local self-signed identity (`scripts/make-signing-cert.sh`, in `.signing/`, not the login keychain), so macOS keeps the permissions across rebuilds.
- **Debug:** `open -n /Applications/Tab.app --args --dump /tmp/tab-dump` writes the window list and previews.

## Language

English only, by choice. No localization.
