# SmartPaste E2E helpers

Run SmartPaste against an isolated data directory and defaults suite:

```bash
export CLIPCAT_DATA_DIR="/tmp/clipcat-e2e/data"   # test-reset.sh default; directory is chmod 700
export CLIPCAT_DEFAULTS_SUITE="app.clipcat.e2e"
./scripts/test-reset.sh
CLIPCAT_DATA_DIR="$CLIPCAT_DATA_DIR" CLIPCAT_DEFAULTS_SUITE="$CLIPCAT_DEFAULTS_SUITE" \
  CLIPCAT_TEST_MODE=1 dist/SmartPaste.app/Contents/MacOS/SmartPaste &

# CLIPCAT_TEST_MODE=1 keeps popup/preview open when focus moves away (for automated checks only).
```

Build the synthetic input helper:

```bash
swiftc -O scripts/e2e/input.swift -o /tmp/clipcat-e2e-input
/tmp/clipcat-e2e-input key 19 cmd,shift        # ⇧⌘2 (screen text capture)
/tmp/clipcat-e2e-input drag 320 300 990 370    # drag selection (global CG coordinates, origin top-left)
/tmp/clipcat-e2e-input windows SmartPaste      # list SmartPaste windows (includes hidden windows)
/tmp/clipcat-e2e-input type "SmartPaste"      # type Unicode text into the focused field
/tmp/clipcat-e2e-input rclick 700 300         # right click
/tmp/clipcat-e2e-input keypid <pid> 6 cmd     # post a key directly to a process (when focus is contended)
/tmp/clipcat-e2e-input typepid <pid> "text"   # post Unicode text directly to a process
/tmp/clipcat-e2e-input clickpid <pid> 700 300 # post a click directly to a process
```

Notes:
- CGEvent coordinates use global display coordinates with origin at the top-left of the main display.
- Make sure other clipboard managers are not running during tests.
- Verify results in `$CLIPCAT_DATA_DIR/store.sqlite`, the defaults suite, and screenshots rather than
  only trusting that an input event was posted.
