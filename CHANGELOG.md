# Changelog

All notable changes to **SmartPaste** are documented here. This project follows [Semantic Versioning](https://semver.org/) and [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### Added

- **Favorites and snippet ordering**: Favorites and custom snippet folders now list the newest items first and support drag-and-drop reordering in the popup; manual order persists across restarts, and existing libraries are reordered once by creation time.

### Fixed

- **Search input selecting the first character**: removed a redundant search-field focus callback that caused the first typed character in the popup to be selected immediately.
- **Filtered snippet sorting**: Hide Move Up / Move Down in the snippet context menu while a search filter is active, avoiding swaps with hidden items.
- **Snippet migration safety**: The one-time snippet ordering migration now updates its schema version in the same transaction as the data rewrite, and folder moves fail safely if the target folder cannot be read.

## [1.1.1-windows] — 2026-12-31

### Added

- Added a portable Windows tray app with local clipboard history, search, transforms, favorites, notes, sequential paste, Windows OCR and support for English and Simplified Chinese. See the [Windows guide](Windows/README.md).

## [1.1.1] — 2026-12-30

### Fixed

- **Unexpected popup opening**: the “double-tap modifier to open popup” gesture is now **off by default**, and mouse clicks, right-clicks and scrolling clear any pending modifier-tap state. Ordinary ⌘-click / ⌘-scroll operations and accidental double-taps of Command no longer open the clipboard popup. The gesture remains available in Settings → Shortcuts → Gestures for users who want it.

## [1.1.0] — 2026-12-24

### Added

- **Shortcut customization expanded**: new bindable global actions for opening Favorites, opening Notes, toggling the Quick Bar and pausing/resuming clipboard capture; customized global shortcuts now replace the old hard-coded popup bindings everywhere instead of leaving stale shortcuts active; Settings → Shortcuts shows recording/clearing instructions.
- **Popup opening page setting**: the popup now always opens on History by default; Settings → Appearance → “Default page when opening” can be set to “Last used page” to remember the last tab (History, Favorites, folders, Notes, Stack) both between popup opens and across app restarts.

## [1.0.0] — 2026-12-24

The first public release of **SmartPaste** — a complete, native, local-first clipboard manager for macOS.

### Highlights

- **Clipboard history with 24 content types**: plain/rich text, Markdown, code, commands, JSON, HTML, CSS, numbers, cards, phones, passwords, images, documents, spreadsheets, links, email, colors, video, music, files, folders, Figma and encoded data.
- **Fast search**: exact, fuzzy, regex and mixed modes with live highlighting and type filters.
- **Rich preview panel**: syntax highlighting, metadata, character/word/line/token counts, 36 built-in transforms, undo/redo, find & replace, image OCR, drag-out, edit-as-note and on-device translation.
- **Custom transforms and auto-apply rules**: compose regex and built-in steps with content, app, URL and pattern conditions; retain original text for plain-text pasting.
- **Favorites, folders, snippets and Markdown notes**: custom folder shortcuts, reusable snippets, checklists, live Markdown styling, autosave, export, floating note windows and side-by-side translation (⌘L).
- **Stack sequential paste**: collect items into a paste queue, paste in order into any app, list/grid views, drag in and out, saved stacks, customizable after-paste actions and tab-separated table splitting.
- **Screen OCR & translation**: ⇧⌘2 capture text from a screen region with Vision OCR; ⇧⌘1 capture and translate; Copy & Translate; image OCR in Preview; Apple on-device Translation on macOS 15+.
- **Quick Bar, onboarding, guide and challenges**: optional hover-expandable floating bar (off by default), first-run onboarding, built-in user guide, What's New window and feature-discovery challenges.
- **Full Settings hub**: 13 sections for shortcuts, appearance, clipboard, notes, snippets, custom transforms, ignore rules, privacy, storage, OCR/translation and more; changes apply immediately.
- **English and 简体中文 UI**, Light/Dark/System themes, compact layouts and text scaling up to 175%.
- **Menu-bar-first design** (`LSUIElement`), full keyboard navigation, hold-to-paste mode, modifier double-tap, customizable global shortcuts and conflict detection.

### Privacy & security

- 100% local storage in SQLite plus content-addressed image blobs, with owner-only permissions (`0700` directories, `0600` files).
- No accounts, no network access, no telemetry, no third-party SDKs and no unnecessary AI features.
- All windows are hidden from screenshots and screen recordings by default.
- Sensitive apps and concealed pasteboard content are permanently masked; password-manager entries follow the “Mask passwords” setting.
- Masked items are blocked from preview, Favorites, folders, notes, drag-out and splitting so plaintext cannot leak.
- Clipboard transforms and selection tools snapshot and safely restore the pasteboard.
- Copied files are stored as path references only — no duplicate copies of your files are created.

### Reliability & polish

- Robust SQLite storage with transactional bulk inserts, retention policies (count, age, disk usage), content-addressed image blobs, corrupt-database quarantine and read-only directory fallback.
- Precise self-copy suppression for note creation, Stack collecting, transforms and Copy & Translate.
- Non-activating popup, preview, Stack and selection panels keep the previous app and system menu bar responsive while receiving keyboard input.
- Mouse-friendly Quick Bar with exact icon centering, edge clamping, hover expansion, drag-to-move, right-click close and temporary hide.
- Accessibility-friendly keyboard flow, IME-safe handling, and clear visual feedback for every action.

### Performance & engineering

- Pure Swift + AppKit, **zero third-party dependencies**.
- App bundle **~2.7 MB**; idle CPU **0.0–0.1%**; physical footprint **~14–16 MB**; cold start median **0.41 s** on the development machine.
- Heavy frameworks (Vision, ScreenCaptureKit, SwiftUI/Translation) run in short-lived helper processes only when needed.
- **84 automated tests**, reproducible build script, GitHub Actions CI, code-drawn app icon, MIT license and comprehensive documentation.

[1.1.1]: https://github.com/Linwei-Chen/SmartPaste/releases/tag/v1.1.1
[1.1.0]: https://github.com/Linwei-Chen/SmartPaste/releases/tag/v1.1.0
[1.0.0]: https://github.com/Linwei-Chen/SmartPaste/releases/tag/v1.0.0
