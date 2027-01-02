<p align="center">
  <img src="docs/icon.png" width="112" alt="SmartPaste app icon">
</p>

<h1 align="center">SmartPaste</h1>

<p align="center"><strong>A tiny, blazing-fast, completely local clipboard manager for macOS.</strong></p>

<p align="center">
  <a href="https://github.com/Linwei-Chen/SmartPaste/releases/latest"><img src="https://img.shields.io/github/v/release/Linwei-Chen/SmartPaste?color=blue" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.10%2B-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/dependencies-0-brightgreen" alt="Zero dependencies">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license">
</p>

[简体中文](README.zh-CN.md) · [Windows version](Windows/README.md) · [Features](docs/features.md) · [Architecture](docs/architecture.md) · [Performance](docs/performance.md) · [Changelog](CHANGELOG.md)

---

## What is SmartPaste?

**SmartPaste is a native macOS clipboard history and productivity tool built for people who live in their clipboard.** It lives quietly in your menu bar, remembers what you copy, lets you find anything in milliseconds, and turns raw clipboard text into exactly what you need — without accounts, subscriptions, telemetry, network access, or bloat.

Everything is written in **pure Swift + AppKit with zero third-party dependencies**. The entire app is only **~2.7 MB**, uses **~0% CPU when idle**, and keeps its real memory footprint around **14–16 MB**. It is fast because there is very little to load, and private because there is nowhere for your data to go except your own Mac.

## Highlights

- **Instant clipboard history** — remembers up to 200 items by default (configurable by count, age and disk usage), with deduplication, pinning, source-app metadata and **24 content types**.
- **Search that keeps up with you** — Exact, Fuzzy, Regex and Mixed search with live highlighting and quick type filters.
- **Opens where you expect** — the popup starts on History by default, or choose “Last used page” in Settings to resume the exact tab you left off (folders, Notes and Stack included, even after a restart).
- **A preview panel that does real work** — syntax highlighting, character/word/line/token counts, **36 built-in transforms**, custom regex transforms, auto-apply rules, undo/redo, find & replace, image OCR, drag-out, edit-as-note and on-device translation.
- **Favorites, folders, snippets & Markdown notes** — newest favorites appear first, drag snippets to reorder them in the popup, and organize the things you reuse every day with custom folder shortcuts, checklists, live Markdown styling, autosave and export.
- **Stack: sequential paste, perfected** — collect many items and paste them one by one into any app, with list/grid views, drag & drop, saved stacks, after-paste actions and tab-separated table splitting.
- **On-device OCR & translation** — select a region with ⇧⌘2 to capture text, or use ⇧⌘1 to capture and translate; Copy & Translate, preview translation and side-by-side note translation (⌘L) are built in using Apple's on-device frameworks.
- **Quick Bar, onboarding, guide & challenges** — an optional hover-expandable floating bar (off by default), a friendly first-run guide, an in-app manual and small challenges that help you discover shortcuts.
- **Privacy by design** — 100% local storage, no network code, no telemetry, no accounts. Windows are hidden from screen recording by default, sensitive apps and password-manager entries are masked, and protected actions block masked content from leaking into snippets, notes, drags or splits.
- **Bilingual, native, accessible** — English and 简体中文 UI, full keyboard navigation, Light/Dark/System themes, compact layouts and text scaling up to 175%.

## Feature tour

### 1. Capture everything you copy

SmartPaste classifies clipboard content into 24 kinds:

`plain text` · `rich text` · `Markdown` · `code` · `command` · `JSON` · `HTML` · `CSS` · `number` · `card` · `phone` · `password` · `image` · `document` · `spreadsheet` · `link` · `email` · `color` · `video` · `music` · `file` · `folder` · `Figma` · `encoded`

Images are stored as content-addressed PNG blobs; copied files are stored as **path references only** — SmartPaste does not duplicate your files on disk.

### 2. Find and paste instantly

Press **⌥⌘V** to open the popup next to your cursor. Type to search, move with ↑↓, paste with Enter, paste as plain text with ⇧Enter, favorite with ⌥⌘C, preview with Space or Shift, and pin the popup with ⌥⌘P.

Search modes cover exact matching, fuzzy matching, regular expressions and a mixed mode for everyday use. Filter pills narrow the list to text, images, links, email, colors, code, files, numbers or passwords.

### 3. Preview, transform and act

Open the preview panel to inspect an item and turn it into something useful:

- **36 built-in transforms** — case conversion, whitespace cleanup, list cleanup, link cleanup, JSON formatting, color conversion, encoding/decoding, HTML→Markdown, fix line breaks and more.
- **Custom transforms & rules** — chain regex and built-in steps, apply conditions (content kind, source app, source URL, regex, minimum lines), trigger automatically on copy while retaining the original text for plain-text pasting.
- **Everyday actions** — copy, paste, open link, reveal in Finder, run in Terminal, compose email, drag out, save to Favorites, edit as a note or send to Stack.
- **Image tools** — OCR text from images, paste recognized text with ⇧Enter, or turn it into a note.
- **Translation** — translate the current item on-device (macOS 15+), with undo support.

### 4. Notes, favorites and snippets

Favorites and custom folders keep reusable snippets one shortcut away. Items are shown newest first, and you can drag rows in the popup to reorder them (clear the search field first); drag order is saved across restarts. Notes are full Markdown documents with live styling, checklists, list continuation, find & replace, export, floating windows and side-by-side translation.

### 5. Stack sequential paste

Stack is a paste queue: copy several things, then paste them in order into any app. Use list or grid view, drag items in and out, save stacks for later, split tab-separated text into cells, and attach an after-paste action (next field, tab, enter, comma, custom text and more).

### 6. Screen text capture & translation

- **⇧⌘2 — Capture Text**: select any region on any display, run on-device Vision OCR, and get clean text in your clipboard and history. Press Space to snap to a window, Esc to cancel.
- **⇧⌘1 — Capture & Translate**: capture a region, recognize text and translate it on-device.
- **Copy & Translate**, **Preview Translate** and **Notes ⌘L** cover text translation everywhere you work. Translation runs in a short-lived helper process so it costs zero memory at idle.

### 7. Quick Bar and a complete Settings hub

Enable the optional **Quick Bar** in Settings → Appearance and a small floating pill appears at the top of your screen. Hover to expand quick actions (History, Favorites, Notes, New Note, Capture, Capture & Translate); drag to move it; right-click to hide for an hour, close it, or open Settings.

The Settings hub has 13 dedicated sections covering general behavior, appearance, shortcuts, clipboard, notes, snippets, transforms, rules, privacy, storage, capture & translation, about and more. Every setting applies immediately. In **Settings → Appearance → Default page when opening**, choose whether the popup always starts on History or remembers the last page you used.

## Privacy & security

- **Local only** — history lives in a local SQLite database plus content-addressed image blobs under your user Library, protected with owner-only permissions (`0700` directories, `0600` files). No network calls, no analytics, no accounts.
- **Hidden from screen capture** — all SmartPaste windows are excluded from screenshots and screen recordings by default. You can turn this off in Privacy settings if you want to capture the UI.
- **Sensitive content masking** — content from configured sensitive apps and pasteboard items marked concealed are permanently masked. Password-manager entries are masked according to the “Mask passwords” setting.
- **Masked content stays protected** — masked items cannot be previewed, added to Favorites/folders, edited into notes, dragged out or split into plaintext.
- **Clipboard safety** — transforms and selection tools snapshot and restore the pasteboard only when it has not changed underneath them.
- **No unnecessary AI** — SmartPaste focuses on deterministic, local, transparent tools. OCR and translation use Apple's on-device frameworks, not remote services.

## Install

**Windows 10/11** users can download the portable [SmartPaste for Windows build](https://github.com/Linwei-Chen/SmartPaste/releases/tag/v1.1.1-windows) (unzip and run `SmartPaste.exe`, no installation required), or see the [Windows guide](Windows/README.md) to build from source. Its default shortcut is **Ctrl+Alt+V**.

### Download the app

1. Open [Releases](https://github.com/Linwei-Chen/SmartPaste/releases/latest) and download `SmartPaste-1.1.1-macOS.zip`.
2. Unzip it and move `SmartPaste.app` to `/Applications`.
3. On first launch, if macOS warns that the app is from an unidentified developer (the open-source build is not notarized), right-click `SmartPaste.app` → **Open**, or run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/SmartPaste.app
   ```

4. Grant **Accessibility** permission when prompted — it is required for global shortcuts and pasting into other apps. Grant **Screen Recording** only if you want screen text capture and capture translation (⇧⌘2 / ⇧⌘1).

### Requirements

- macOS 14.0 or later (Apple Silicon or Intel)
- Translation features require macOS 15 or later with Apple Translation language packs installed
- No external dependencies

## Default shortcuts

| Action | Shortcut |
| --- | --- |
| Open clipboard history | ⌥⌘V (hold-to-paste optional) |
| Paste as plain text | ⇧⌘V |
| Save to Favorites | ⌥⌘C |
| Toggle preview | ⌥⌘Space |
| Open/close Stack | ⌥⌘S |
| Add to Stack | ⌃⌘S |
| Paste from Stack | ⌃⌘V |
| Capture text from screen | ⇧⌘2 |
| Capture & Translate | ⇧⌘1 |
| New note | ⌥⌘X |
| Delete selected item | ⌘⌫ |
| Pin popup | ⌥⌘P |

Inside the popup: type to search · ↑↓ move · Enter paste · ⇧Enter plain-text paste · 1–9 / ⌘1–9 paste nth item · Shift (with list focus) or right-click preview · Space preview · ⌘F search · ⌘⌫ delete · ⌥⌘C favorite · ⌥⌘P pin · ⌥⌘Space preview · ⌘, settings · Esc / X close · Tab / ⇧Tab jump 8 rows · ⌘←/→ switch tabs · ⇧←/→ change filter.

Optionally, a double-tap modifier gesture (off by default) can also open the popup in **Settings → Shortcuts → Gestures**.

All global actions are configurable in **Settings → Shortcuts** — click a shortcut button, then press the new combination (Esc cancels, Delete clears). Changes take effect immediately and replace the old binding everywhere. Extra bindable actions include **Open Favorites**, **Open Notes**, **Toggle Quick Bar** and **Pause / resume capture**. Folder shortcuts are set by right-clicking a folder tab; custom transform shortcuts are configured under Transforms & Rules.

## Build from source

Requirements: macOS 14+ and Command Line Tools (`xcode-select --install`). Xcode is not required.

```bash
git clone https://github.com/Linwei-Chen/SmartPaste.git
cd SmartPaste
./scripts/build-app.sh          # release build → dist/SmartPaste.app
open dist/SmartPaste.app
```

For stable permissions across local rebuilds, sign with your own local code-signing certificate:

```bash
SIGN_IDENTITY="Your Certificate Name" ./scripts/build-app.sh
```

Run the test suite:

```bash
swift build
swift run ClipCatTests          # 86 automated tests
```

See [docs/architecture.md](docs/architecture.md), [docs/testing.md](docs/testing.md) and [docs/performance.md](docs/performance.md) for technical details.

## Project structure

- `Sources/ClipCatCore` — pure logic and models: classification, SQLite storage, search, transforms, stack engine, Markdown, settings and localization (fully unit-testable, no AppKit).
- `Sources/ClipCatApp` — AppKit menu-bar app: clipboard monitor, global hotkeys, popup, preview, Stack, notes, Quick Bar, Settings hub, OCR/translation orchestration.
- `Sources/ClipCatOCRTool` — on-demand helper for ScreenCaptureKit capture and Vision OCR.
- `Sources/ClipCatTranslateTool` — on-demand helper for Apple Translation (macOS 15+).
- `Tests/ClipCatTests` — self-contained test runner (no XCTest required).
- `scripts/` — reproducible build, icon generation, test isolation and E2E input helpers.
- `docs/` — feature overview, architecture, testing guide and measured performance.

## Design principles

1. **Small is a feature.** Every megabyte and every background wake-up costs battery, launch time and attention.
2. **Local means local.** No accounts, cloud sync, telemetry or remote API keys — your clipboard never leaves your Mac.
3. **Keyboard first, mouse friendly.** Every core action is available without leaving the keyboard, with clear visual feedback for everything else.
4. **Deterministic over magical.** Transformations are visible, reversible and predictable.
5. **Open by default.** MIT licensed, readable Swift, reproducible build, zero third-party dependencies.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports, feature ideas, translations, documentation improvements and pull requests are all appreciated.

## License

[MIT](LICENSE) © 2026 SmartPaste contributors.

---

<p align="center"><sub>Made with care for macOS. If SmartPaste makes your day a little faster, consider giving the project a star ⭐</sub></p>
