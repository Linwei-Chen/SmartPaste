// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import Darwin

signal(SIGPIPE, SIG_IGN)
umask(0o077)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
Localization.configure(AppModel.shared.settings.string(.language))
app.setActivationPolicy(.accessory)
app.run()
