# Contributing to SmartPaste

Thanks for your interest in making SmartPaste better! SmartPaste is a small, dependency-free, local-first macOS clipboard manager. Bug reports, fixes, documentation improvements, translations and feature ideas are all welcome.

## Ground rules

- **Original work only.** Do not copy code, assets, icons, or localized text from other applications. Write original code and original UI strings.
- **License headers.** Every source file starts with `// SPDX-License-Identifier: MIT`.
- **No third-party dependencies.** Use only system frameworks (AppKit, CoreGraphics, SQLite3, Vision, ScreenCaptureKit, Translation, CryptoKit, …). This keeps the app tiny, auditable and privacy-friendly.
- **Keep it small and simple.** Prefer plain AppKit and small focused types; avoid heavy abstractions and background work that increases idle CPU or memory.
- **Privacy is non-negotiable.** Do not add network calls, analytics, crash reporting SDKs or hidden data collection.
- **macOS 14+.** Only Command Line Tools are required to build — no Xcode project.

## Development setup

```bash
xcode-select --install        # if needed
swift build                   # debug build
swift run ClipCatTests        # run the test suite (84 tests)
./scripts/build-app.sh        # release build → dist/SmartPaste.app
open dist/SmartPaste.app
```

- Tests use a small self-contained assertion runner (`Tests/ClipCatTests`) because Command Line Tools does not include XCTest. Register new test groups in `Tests/ClipCatTests/main.swift`.
- The app is ad-hoc signed by default. For stable Accessibility (TCC) permissions across local rebuilds, sign with a local certificate:

  ```bash
  SIGN_IDENTITY="Your Local Certificate Name" ./scripts/build-app.sh
  ```

- Never commit certificates, personal paths, build artifacts or test data.
- On first launch, grant Accessibility permission to SmartPaste. Screen Recording is only needed for screen text capture and capture translation.

## Code layout

- `Sources/ClipCatCore` — pure logic and models, fully unit-testable (no AppKit UI).
- `Sources/ClipCatApp` — AppKit UI and system integration.
- `Sources/ClipCatOCRTool` — on-demand OCR/capture helper.
- `Sources/ClipCatTranslateTool` — on-demand on-device translation helper.
- `Tests/ClipCatTests` — automated tests.
- `scripts/` — reproducible build, icon generation, test isolation and E2E helpers.
- `docs/` — feature overview, architecture, testing and performance notes.

See [docs/architecture.md](docs/architecture.md) for details. When adding a feature:

1. Update `docs/features.md` or `README.md` if user-visible behavior changes.
2. Add a line to `CHANGELOG.md` under an unreleased section.
3. Add tests in `ClipCatCore` when logic can be isolated.
4. Run `swift build -Xswiftc -warnings-as-errors` and `swift run ClipCatTests` before opening a PR.

## Commits & pull requests

- Keep commits focused; write clear messages (e.g. `feat(preview): add find & replace`, `fix(popup): ...`).
- Describe how you verified a change (tests run, manual verification steps).
- Update documentation when behavior or settings change.
- Do not commit `.build/`, `dist/`, `Resources/AppIcon.icns`, personal preferences or temporary files.

## Reporting bugs

Please include:

- macOS version and chip (Apple Silicon / Intel)
- SmartPaste version
- Steps to reproduce
- Expected vs. actual behavior
- Whether Accessibility / Screen Recording permission was granted
- Screenshots or logs if helpful

Please do **not** paste clipboard contents that contain sensitive or personal data.

## Security

If you find a privacy or security issue, please avoid posting sensitive reproduction data publicly; describe the issue clearly and privately if GitHub's private vulnerability reporting is available, or open a minimal issue without sensitive payloads.
