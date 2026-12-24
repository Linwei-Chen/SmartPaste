// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

registerSmokeTests()
registerCoreTests()
registerStorageEngineTests()

print("ClipCatTests")
let status = registry.runAll()
Storage.cleanupTemporary()
cleanupTestDefaults()
exit(status)
