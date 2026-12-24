// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

/// Minimal test harness so the suite runs with Command Line Tools only (no XCTest).
final class TestContext {
    var failures: [String] = []
    var assertions = 0

    func expect(_ condition: Bool, _ message: String = "", file: String = #filePath, line: Int = #line) {
        assertions += 1
        if !condition {
            failures.append("\(shortPath(file)):\(line) — \(message)")
        }
    }

    func equal<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #filePath, line: Int = #line) {
        expect(actual == expected, "\(message) (expected \(expected), got \(actual))", file: file, line: line)
    }

    func notEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #filePath, line: Int = #line) {
        expect(actual != expected, "\(message) (should differ from \(expected))", file: file, line: line)
    }

    func contains(_ haystack: String, _ needle: String, _ message: String = "", file: String = #filePath, line: Int = #line) {
        expect(haystack.contains(needle), "\(message) — “\(needle)” not found", file: file, line: line)
    }

    func notContains(_ haystack: String, _ needle: String, _ message: String = "", file: String = #filePath, line: Int = #line) {
        expect(!haystack.contains(needle), "\(message) — “\(needle)” should not be present", file: file, line: line)
    }

    private func shortPath(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }
}

final class TestRegistry {
    private var cases: [(String, (TestContext) -> Void)] = []

    func test(_ name: String, _ body: @escaping (TestContext) -> Void) {
        cases.append((name, body))
    }

    func runAll() -> Int32 {
        var passed = 0
        var failed = 0
        for (name, body) in cases {
            let ctx = TestContext()
            body(ctx)
            if ctx.failures.isEmpty {
                passed += 1
                print("  ✓ \(name) (\(ctx.assertions) assertions)")
            } else {
                failed += 1
                print("  ✗ \(name)")
                for failure in ctx.failures {
                    print("      \(failure)")
                }
            }
        }
        print("\nTests: \(passed) passed, \(failed) failed, \(passed + failed) total")
        return failed == 0 ? 0 : 1
    }
}

let registry = TestRegistry()

func test(_ name: String, _ body: @escaping (TestContext) -> Void) {
    registry.test(name, body)
}

private var testDefaultsSuites: [String] = []
private var testDefaultsCounter = 0

/// Creates an isolated defaults suite. Fixed per-run names keep cfprefsd from accumulating
/// timestamped plist files; the domain is cleared before each use and at exit.
func makeTestDefaults() -> UserDefaults {
    let suite = "clipcat.test.run\(testDefaultsCounter)"
    testDefaultsCounter += 1
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    if !testDefaultsSuites.contains(suite) { testDefaultsSuites.append(suite) }
    return defaults
}

func cleanupTestDefaults() {
    let fm = FileManager.default
    let prefs = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
    for suite in testDefaultsSuites {
        let defaults = UserDefaults(suiteName: suite)
        defaults?.removePersistentDomain(forName: suite)
        defaults?.synchronize()
        try? fm.removeItem(at: prefs.appendingPathComponent("\(suite).plist"))
    }
    testDefaultsSuites.removeAll()
}
