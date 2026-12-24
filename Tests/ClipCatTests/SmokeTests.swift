// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

func registerSmokeTests() {
    test("ClipCatInfo.version") { t in
        t.equal(ClipCatInfo.version, "1.1.0")
        t.equal(ClipCatInfo.bundleIdentifier, "app.clipcat")
    }
}
