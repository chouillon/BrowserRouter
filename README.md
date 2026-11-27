# Browser Picker

A Velja-style Mac menu-bar app that opens links and files in different apps depending on **which app you clicked them in** — e.g. links from Teams open in Edge, everything else in Safari.

## Features
- **Console** (menu-bar icon → *Open Console…*, or double-click the app): lists installed apps; pick where each app's links open.
- **File-type rules** per app or for all apps, e.g. `pdf → Preview` from Outlook:
  - **Links to files** (URL ends in `.pdf`, `.docx`, …): opened in a browser, or downloaded to `~/Downloads` and opened in the chosen app.
  - **Local files** an app opens: Browser Picker routes them once it handles that type (*All Apps → Local files → Take Over*). Files with no rule go back to the original app.
- **Default browser** for everything with no rule.
- **Link log** at `~/Library/Logs/BrowserPicker.log` (also shown under *All Apps → Recent activity*).

Rules are saved to `~/Library/Application Support/BrowserPicker/rules.json`.

## Build & install
Requires the Xcode command line tools (`xcode-select --install`).

```
./build.sh          # or double-click build.command in Finder
```
Installs to `~/Applications/Browser Picker.app` and launches it. The first time, choose **Set as Default Browser…** from the menu-bar icon.

## Notes
- Microsoft Teams: set *Settings → Files and links → Link handling* to **Default browser**, or Teams opens links in Edge itself and Browser Picker never sees them.
- Links clicked inside a browser aren't routed (same as Velja).
- Sign-in-protected file links (SharePoint/OneDrive) can't be downloaded; they fall back to the browser.

## Project layout
| File | Purpose |
|---|---|
| `Sources/main.swift` | App delegate, menu bar, receives links/files |
| `Sources/Router.swift` | Decides where each link/file goes |
| `Sources/Config.swift` | Rules model + JSON storage |
| `Sources/AppCatalog.swift` | Installed apps, browsers, icons |
| `Sources/ConsoleView.swift` | SwiftUI console |
| `Sources/Support.swift` | Logging, source-app detection, opening, file-type takeover |
