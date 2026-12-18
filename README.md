# AI Usage Tracker

A macOS desktop widget, plus a menu bar app, that shows how much of your **Claude** and **ChatGPT** subscription limits you have left and when each one resets.

| Service | Windows shown | Where the data comes from |
|---|---|---|
| Claude (Pro/Max) | 5-hour session, weekly, plus weekly Opus/Sonnet caps when your plan has them | Claude Code's login (keychain item `Claude Code-credentials`) → `api.anthropic.com/api/oauth/usage` |
| ChatGPT (Plus/Pro) | 5-hour and weekly Codex limits | Codex CLI's login (`~/.codex/auth.json`) → `chatgpt.com/backend-api/wham/usage` |

Both endpoints are the undocumented ones behind Claude Code's `/usage` and Codex's `/status` screens, so they may change without notice. The app only reads the tokens. It never refreshes or rewrites them, so if a login expires, run `claude` or `codex` once to refresh it. ChatGPT's per-model chat message caps aren't published anywhere, so the widget shows the plan's Codex limits.

## Build and install

Needs Xcode (or its Command Line Tools) and an **Apple Development** signing certificate. A free Apple ID works: in Xcode, open Settings → Accounts, add your Apple ID, then Manage Certificates → + → Apple Development. macOS won't load ad-hoc-signed widgets.

```sh
./build.sh install     # builds, signs, copies to /Applications and launches
```

Then right-click the desktop → **Edit Widgets** → search **AI Usage Tracker** → drag the small, medium or large size onto the desktop. Use the gauge icon in the menu bar for details, to refresh now, and to turn on **Open at login** (the widget only updates while the app is running).

Build notes, all handled by `build.sh`:
- The widget is linked with the `_NSExtensionMain` entry point, as Xcode does for app extensions. Without it the widget starts and immediately exits, so it never appears in the gallery.
- The bundle is built in `~/Library/Caches/AIUsageWidget-build`, because iCloud-synced folders add Finder attributes that `codesign` rejects.
- It builds against the SDK matching your macOS version when the Command Line Tools have one.
- It uses the first Apple Development identity in your keychain. Override it with `SIGN_ID="…" ./build.sh install`.

## How it fits together

- `Sources/App`: menu bar app (not sandboxed). Every 5 minutes, and after the Mac wakes, it fetches both services and writes `~/Library/Application Support/AIUsageWidget/usage.json`, then asks WidgetKit to reload.
- `Sources/Widget`: the WidgetKit extension. It's sandboxed and can read only that one folder (see `Resources/Widget.entitlements`).
- `Sources/Shared`: the data model and SwiftUI pieces both targets use.
