// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

func registerStorageEngineTests() {

    // MARK: Storage — items

    test("storage: recordCopy classifies and stores") { t in
        do {
            let storage = try Storage.temporary()
            let payload = ClipboardPayload(
                text: "https://example.com",
                sourceAppBundle: "com.apple.Safari",
                sourceAppName: "Safari",
                sourceURL: "https://example.com"
            )
            let item = try storage.recordCopy(payload)
            t.expect(item != nil)
            t.equal(item?.kind, .link)
            t.equal(item?.text, "https://example.com")
            t.equal(item?.sourceAppName, "Safari")
            t.equal(try storage.itemCount(), 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: dedupe merges duplicates to the top") { t in
        do {
            let storage = try Storage.temporary()
            _ = try storage.recordCopy(ClipboardPayload(text: "one"))
            _ = try storage.recordCopy(ClipboardPayload(text: "two"))
            let again = try storage.recordCopy(ClipboardPayload(text: "one"))
            t.equal(try storage.itemCount(), 2)
            let items = try storage.items()
            t.equal(items.first?.text, "one")
            t.equal(items.first?.id, again?.id)
            t.equal(items.last?.text, "two")
            // Without dedupe a new row is added
            _ = try storage.recordCopy(ClipboardPayload(text: "one"), dedupe: false)
            t.equal(try storage.itemCount(), 3)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: items ordered by last copy time") { t in
        do {
            let storage = try Storage.temporary()
            let now = Date()
            let old = ClipItem(text: "old", createdAt: now.addingTimeInterval(-10), lastCopiedAt: now.addingTimeInterval(-10))
            let new = ClipItem(text: "new", createdAt: now, lastCopiedAt: now)
            _ = try storage.insertItem(old)
            _ = try storage.insertItem(new)
            let items = try storage.items()
            t.equal(items.count, 2)
            t.equal(items.first?.text, "new")
            t.equal(try storage.items(limit: 1).count, 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: pin and clear history") { t in
        do {
            let storage = try Storage.temporary()
            let a = try storage.recordCopy(ClipboardPayload(text: "a"))
            _ = try storage.recordCopy(ClipboardPayload(text: "b"))
            try storage.setPinned(id: a?.id ?? 0, pinned: true)
            try storage.clearHistory(includingPinned: false)
            t.equal(try storage.itemCount(), 1)
            t.equal(try storage.items().first?.text, "a")
            try storage.clearHistory(includingPinned: true)
            t.equal(try storage.itemCount(), 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: retention total limit") { t in
        do {
            let storage = try Storage.temporary()
            let settings = SettingsStore(defaults: makeTestDefaults())
            settings.set(.totalLimit, 2)
            for i in 1...4 {
                _ = try storage.recordCopy(ClipboardPayload(text: "item \(i)"))
            }
            try storage.applyRetention(settings)
            let items = try storage.items()
            t.equal(items.count, 2)
            t.equal(items.first?.text, "item 4")
            t.equal(items.last?.text, "item 3")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: retention total limit counts pinned items without deleting them") { t in
        do {
            let storage = try Storage.temporary()
            let settings = SettingsStore(defaults: makeTestDefaults())
            settings.set(.totalLimit, 3)
            let now = Date()
            let pinnedOld = try storage.insertItem(ClipItem(text: "pinned-old", createdAt: now.addingTimeInterval(-100), lastCopiedAt: now.addingTimeInterval(-100), isPinned: true))
            for i in 1...5 {
                _ = try storage.insertItem(ClipItem(text: "u\(i)", createdAt: now.addingTimeInterval(Double(i)), lastCopiedAt: now.addingTimeInterval(Double(i))))
            }
            try storage.applyRetention(settings)
            let items = try storage.items()
            t.equal(items.count, 3)
            t.expect(items.contains(where: { $0.id == pinnedOld.id }))
            t.equal(items.first?.text, "u5")
            t.equal(items.last?.text, "pinned-old")
            t.equal(items.map(\.text), ["u5", "u4", "pinned-old"])
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: disk limit only evicts image entries") { t in
        do {
            let storage = try Storage.temporary()
            let settings = SettingsStore(defaults: makeTestDefaults())
            settings.set(.maxStorageMB, 1)
            let imageData = Data((0..<2_000_000).map { UInt8(truncatingIfNeeded: $0) })
            let imageItem = try storage.recordCopy(ClipboardPayload(imageData: imageData))
            let textItem = try storage.recordCopy(ClipboardPayload(text: "keep-me"))
            try storage.applyRetention(settings)
            let remaining = try storage.items()
            t.expect(remaining.contains(where: { $0.id == textItem?.id }))
            t.expect(!remaining.contains(where: { $0.id == imageItem?.id }))
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: imageItem?.imagePath ?? "").path))

            // Database rows alone exceeding the limit must not wipe non-image history.
            let other = try Storage.temporary()
            let otherSettings = SettingsStore(defaults: makeTestDefaults())
            otherSettings.set(.maxStorageMB, 1)
            _ = try other.recordCopy(ClipboardPayload(text: String(repeating: "x", count: 2_000_000)))
            try other.applyRetention(otherSettings)
            t.equal(try other.itemCount(), 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: write errors are thrown instead of silently ignored") { t in
        do {
            let storage = try Storage.temporary()
            let item = try storage.recordCopy(ClipboardPayload(text: "immutable"))
            let dbPath = storage.directory.appendingPathComponent("store.sqlite").path
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            proc.arguments = [dbPath, "CREATE TRIGGER block_update BEFORE UPDATE ON items BEGIN SELECT RAISE(ABORT, 'blocked'); END;"]
            try proc.run()
            proc.waitUntilExit()
            t.equal(proc.terminationStatus, 0)
            var threw = false
            do {
                try storage.setPinned(id: item?.id ?? 0, pinned: true)
            } catch {
                threw = true
            }
            t.expect(threw)
            t.equal(try storage.item(id: item?.id ?? 0)?.isPinned, false)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: password items rely on the maskPasswords display toggle") { t in
        do {
            let storage = try Storage.temporary()
            let item = try storage.recordCopy(ClipboardPayload(text: "hunter2-secret", sourceAppBundle: "com.1password.1password"))
            t.equal(item?.kind, .password)
            t.equal(item?.isMasked, false)
            t.equal(item?.isEffectivelyMasked(maskPasswords: true), true)
            t.equal(item?.isEffectivelyMasked(maskPasswords: false), false)
            t.expect(item?.previewLine(maskPasswords: true).allSatisfy { $0 == "•" } ?? false)
            t.equal(item?.previewLine(maskPasswords: false), "hunter2-secret")
            let sensitive = try storage.recordCopy(ClipboardPayload(text: "always-secret", sourceAppBundle: "com.example.app"), masked: true)
            t.equal(sensitive?.isMasked, true)
            t.equal(sensitive?.isEffectivelyMasked(maskPasswords: false), true)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: built-in favorites folder cannot be deleted") { t in
        do {
            let storage = try Storage.temporary()
            let fav = try storage.favoritesFolderID()
            _ = try storage.addSnippet(folderID: fav, text: "keep")
            var threw = false
            do {
                try storage.deleteFolder(id: fav)
            } catch {
                threw = true
            }
            t.expect(threw)
            t.equal(try storage.snippetCount(folderID: fav), 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: retention max age") { t in
        do {
            let storage = try Storage.temporary()
            let settings = SettingsStore(defaults: makeTestDefaults())
            settings.set(.maxAgeDays, 7)
            let oldDate = Date().addingTimeInterval(-10 * 86400)
            _ = try storage.insertItem(ClipItem(text: "old", createdAt: oldDate, lastCopiedAt: oldDate))
            _ = try storage.recordCopy(ClipboardPayload(text: "new"))
            try storage.applyRetention(settings)
            let items = try storage.items()
            t.equal(items.count, 1)
            t.equal(items.first?.text, "new")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: image blob + dedupe") { t in
        do {
            let storage = try Storage.temporary()
            let data = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4])
            let first = try storage.recordCopy(ClipboardPayload(imageData: data))
            let second = try storage.recordCopy(ClipboardPayload(imageData: data))
            t.equal(first?.kind, .image)
            t.equal(try storage.itemCount(), 1)
            t.equal(first?.id, second?.id)
            let path = first?.imagePath ?? ""
            t.expect(!path.isEmpty)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: path).path))
            try storage.deleteItem(id: first?.id ?? 0)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: path).path))
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: disk usage is positive") { t in
        do {
            let storage = try Storage.temporary()
            _ = try storage.recordCopy(ClipboardPayload(text: "hello"))
            t.expect(try storage.diskUsageBytes() > 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    // MARK: Storage — folders / snippets

    test("storage: folders and snippets") { t in
        do {
            let storage = try Storage.temporary()
            let fav = try storage.favoritesFolderID()
            let favSnippet = try storage.addSnippet(folderID: fav, name: "Email", text: "me@example.com")
            t.equal(favSnippet.name, "Email")
            t.equal(try storage.snippets(folderID: fav).count, 1)

            let work = try storage.createFolder(name: "Work")
            t.equal(try storage.folders().count, 2)
            let snippet = try storage.addSnippet(folderID: work.id, text: "https://work.example.com")
            t.equal(snippet.kind, .link)
            t.equal(try storage.snippetCount(folderID: work.id), 1)

            var edited = snippet
            edited.text = "https://work.example.com/x"
            try storage.updateSnippet(edited)
            t.equal(try storage.snippets(folderID: work.id).first?.text, "https://work.example.com/x")

            try storage.renameFolder(id: work.id, name: "Job")
            t.equal(try storage.folders().first(where: { $0.id == work.id })?.name, "Job")

            try storage.deleteFolder(id: work.id)
            t.equal(try storage.snippets(folderID: work.id).count, 0)
            t.equal(try storage.folders().count, 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: reorder folders and snippets") { t in
        do {
            let storage = try Storage.temporary()
            let fav = try storage.favoritesFolderID()
            let f1 = try storage.createFolder(name: "A")
            let f2 = try storage.createFolder(name: "B")
            try storage.reorderFolders(ids: [f2.id, f1.id, fav])
            let folders = try storage.folders()
            t.equal(folders.first?.id, f2.id)
            t.equal(folders.last?.id, fav)

            let s1 = try storage.addSnippet(folderID: fav, text: "one")
            let s2 = try storage.addSnippet(folderID: fav, text: "two")
            t.equal(try storage.snippets(folderID: fav).map(\.id), [s2.id, s1.id], "Newest snippet first")

            try storage.reorderSnippets(ids: [s1.id, s2.id])
            t.equal(try storage.snippets(folderID: fav).map(\.id), [s1.id, s2.id], "Manual order persists")

            let s3 = try storage.addSnippet(folderID: fav, text: "three")
            t.equal(try storage.snippets(folderID: fav).map(\.id), [s3.id, s1.id, s2.id], "New snippet stays on top")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: legacy snippet order migrates newest-first and stays stable") { t in
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCat-legacy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbPath = dir.appendingPathComponent("store.sqlite").path
            let setup = sqliteExec(dbPath, """
            CREATE TABLE snippets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                folder_id INTEGER NOT NULL,
                name TEXT,
                text TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'plainText',
                sort_order INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );
            INSERT INTO snippets (id, folder_id, name, text, kind, sort_order, created_at, updated_at) VALUES
                (1, 10, 'oldest', 'oldest', 'plainText', 0, 100, 100),
                (2, 10, 'tie-a', 'tie-a', 'plainText', 1, 500, 500),
                (3, 10, 'tie-b', 'tie-b', 'plainText', 2, 500, 500),
                (4, 10, 'newest', 'newest', 'plainText', 3, 900, 900),
                (5, 20, 'x-old', 'x-old', 'plainText', 0, 300, 300),
                (6, 20, 'x-new', 'x-new', 'plainText', 1, 400, 400);
            """)
            t.expect(setup.launched && setup.status == 0, "legacy setup failed: \(setup.stderrString)")

            do {
                let storage = try Storage(directory: dir)
                t.equal(try storage.snippets(folderID: 10).map(\.text), ["newest", "tie-b", "tie-a", "oldest"])
                t.equal(try storage.snippets(folderID: 10).map(\.sortOrder), [3, 2, 1, 0])
                t.equal(try storage.snippets(folderID: 20).map(\.text), ["x-new", "x-old"])
                t.equal(try storage.snippets(folderID: 20).map(\.sortOrder), [1, 0])
                t.equal(sqliteExec(dbPath, "PRAGMA user_version;").stdoutString.trimmingCharacters(in: .whitespacesAndNewlines), "1")
                try storage.reorderSnippets(ids: [1, 4, 3, 2])
            }

            do {
                let reopened = try Storage(directory: dir)
                t.equal(try reopened.snippets(folderID: 10).map(\.id), [1, 4, 3, 2], "Manual order survives reopen")
                t.equal(try reopened.snippets(folderID: 20).map(\.id), [6, 5], "Other folder untouched")
                let added = try reopened.addSnippet(folderID: 10, text: "added")
                t.equal(try reopened.snippets(folderID: 10).map(\.id), [added.id, 1, 4, 3, 2], "New snippet stays on top")
                t.equal(try reopened.snippets(folderID: 10).map(\.sortOrder), [4, 3, 2, 1, 0])
                t.equal(try reopened.allSnippets().filter { $0.folderID == 20 }.map(\.id), [6, 5])
            }
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: snippet migration rolls back when update fails") { t in
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCat-legacy-fail-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbPath = dir.appendingPathComponent("store.sqlite").path
            let setup = sqliteExec(dbPath, """
            CREATE TABLE snippets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                folder_id INTEGER NOT NULL,
                name TEXT,
                text TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'plainText',
                sort_order INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );
            INSERT INTO snippets (id, folder_id, text, kind, sort_order, created_at, updated_at) VALUES
                (1, 10, 'oldest', 'plainText', 0, 100, 100),
                (2, 10, 'newest', 'plainText', 1, 200, 200);
            CREATE TRIGGER block_snippet_update BEFORE UPDATE ON snippets BEGIN SELECT RAISE(ABORT, 'blocked'); END;
            """)
            t.expect(setup.launched && setup.status == 0, "legacy setup failed: \(setup.stderrString)")
            var threw = false
            do {
                _ = try Storage(directory: dir)
            } catch {
                threw = true
            }
            t.expect(threw, "migration must fail when snippet updates are blocked")
            t.equal(sqliteExec(dbPath, "PRAGMA user_version;").stdoutString.trimmingCharacters(in: .whitespacesAndNewlines), "0")
            t.equal(sqliteExec(dbPath, "SELECT sort_order FROM snippets ORDER BY id;").stdoutString, "0\n1\n")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    // MARK: Storage — notes

    test("storage: notes CRUD") { t in
        do {
            let storage = try Storage.temporary()
            let n = try storage.addNote(title: "T", content: "# Hello\nworld")
            t.equal(try storage.notes().count, 1)
            var edited = n
            edited.content = "# Hello\nedited"
            try storage.updateNote(edited)
            t.equal(try storage.note(id: n.id)?.content, "# Hello\nedited")
            try storage.deleteNote(id: n.id)
            t.equal(try storage.notes().count, 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    // MARK: Storage — stacks

    test("storage: stacks save and load entries") { t in
        do {
            let storage = try Storage.temporary()
            let entries = [
                ClipItem(kind: .plainText, text: "one"),
                ClipItem(kind: .link, text: "https://example.com"),
            ]
            let stack = try storage.createStack(name: "Form", isSaved: true, entries: entries, afterAction: .tab)
            let loaded = try storage.stack(id: stack.id)
            t.equal(loaded?.entries.count, 2)
            t.equal(loaded?.entries.first?.text, "one")
            t.equal(loaded?.afterAction, .tab)
            t.equal(loaded?.name, "Form")
            t.equal(try storage.stacks().count, 1)
            try storage.deleteStack(id: stack.id)
            t.equal(try storage.stacks().count, 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    // MARK: Storage — custom transforms & stats

    test("storage: custom transforms upsert") { t in
        do {
            let storage = try Storage.temporary()
            var tr = CustomTransform(name: "No digits", steps: [.regex(pattern: "\\d+", template: "", ignoreCase: false)])
            try storage.saveCustomTransform(tr)
            t.equal(try storage.customTransforms().count, 1)
            tr.name = "No digits v2"
            try storage.saveCustomTransform(tr)
            t.equal(try storage.customTransforms().count, 1)
            t.equal(try storage.customTransforms().first?.name, "No digits v2")
            try storage.deleteCustomTransform(id: tr.id)
            t.equal(try storage.customTransforms().count, 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: stats") { t in
        do {
            let storage = try Storage.temporary()
            try storage.incrementStat("pastes")
            try storage.incrementStat("pastes", by: 2)
            t.equal(try storage.stat("pastes"), 3)
            t.equal(try storage.allStats()["pastes"], 3)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    // MARK: TransformEngine

    test("transformEngine: custom regex + builtin steps") { t in
        let tr = CustomTransform(
            name: "No digits, upper",
            steps: [
                .regex(pattern: "\\d+", template: "#", ignoreCase: false),
                .builtin(id: "upper"),
            ]
        )
        t.equal(TransformEngine.apply(tr, to: "abc123def"), "ABC#DEF")

        let ignoreCase = CustomTransform(
            name: "Replace Foo",
            steps: [.regex(pattern: "foo", template: "bar", ignoreCase: true)]
        )
        t.equal(TransformEngine.apply(ignoreCase, to: "FOO foo"), "bar bar")

        let groups = CustomTransform(
            name: "Swap",
            steps: [.regex(pattern: "(\\w+) (\\w+)", template: "$2 $1", ignoreCase: false)]
        )
        t.equal(TransformEngine.apply(groups, to: "hello world"), "world hello")
    }

    test("transformEngine: conditions") { t in
        let ctx = TransformContext(kind: .link, appBundleID: "com.google.Chrome", sourceURL: "https://github.com/x", text: "https://github.com/x?utm=1")
        var c = TransformConditions()
        t.expect(TransformEngine.matches(c, context: ctx))
        t.expect(!c.isEmpty == false)

        c.types = ["link"]
        t.expect(TransformEngine.matches(c, context: ctx))
        c.types = ["json"]
        t.expect(!TransformEngine.matches(c, context: ctx))

        c = TransformConditions(apps: ["com.google.Chrome"])
        t.expect(TransformEngine.matches(c, context: ctx))
        c.apps = ["com.apple.Safari"]
        t.expect(!TransformEngine.matches(c, context: ctx))

        c = TransformConditions(sites: ["github.com"])
        t.expect(TransformEngine.matches(c, context: ctx))
        c.sites = ["notion.so"]
        t.expect(!TransformEngine.matches(c, context: ctx))

        c = TransformConditions(contentMode: "contains", contentValue: "utm=")
        t.expect(TransformEngine.matches(c, context: ctx))
        c.contentValue = "nope"
        t.expect(!TransformEngine.matches(c, context: ctx))

        c = TransformConditions(contentMode: "regex", contentValue: "utm=\\d+")
        t.expect(TransformEngine.matches(c, context: ctx))

        c = TransformConditions(contentMode: "minLines", contentValue: "2")
        t.expect(!TransformEngine.matches(c, context: ctx))
        let multi = TransformContext(kind: .plainText, text: "a\nb\nc")
        t.expect(TransformEngine.matches(c, context: multi))
    }

    test("transformEngine: autoApplyRule") { t in
        let rule = CustomTransform(
            name: "Clean GitHub",
            steps: [.builtin(id: "linkNoParams")],
            conditions: TransformConditions(sites: ["github.com"]),
            isAuto: true
        )
        let manual = CustomTransform(name: "Manual only", steps: [.builtin(id: "upper")], isAuto: false)
        let ctx = TransformContext(kind: .link, sourceURL: "https://github.com/x", text: "https://github.com/x?a=1")
        let hit = TransformEngine.autoApplyRule(in: [manual, rule], context: ctx)
        t.equal(hit?.id, rule.id)
        let miss = TransformContext(kind: .link, sourceURL: "https://example.com/x", text: "https://example.com/x?a=1")
        t.expect(TransformEngine.autoApplyRule(in: [manual, rule], context: miss) == nil)
        // Rules without conditions never auto-apply
        let noCond = CustomTransform(name: "No cond", steps: [.builtin(id: "upper")], isAuto: true)
        t.expect(TransformEngine.autoApplyRule(in: [noCond], context: ctx) == nil)
    }

    test("transformEngine: chips and applyChip") { t in
        let custom = CustomTransform(name: "Shout", steps: [.builtin(id: "upper")], types: ["plainText"])
        let chips = TransformEngine.chips(for: .json, custom: [custom])
        t.expect(chips.contains(where: { $0.id == "jsonPretty" }))
        t.expect(!chips.contains(where: { $0.title == "Shout" }))
        let textChips = TransformEngine.chips(for: .plainText, custom: [custom])
        t.expect(textChips.contains(where: { $0.id == "custom:" + custom.id }))

        t.equal(TransformEngine.applyChip(id: "upper", to: "hi", custom: []), "HI")
        t.equal(TransformEngine.applyChip(id: "custom:" + custom.id, to: "hi", custom: [custom]), "HI")
        t.equal(TransformEngine.applyChip(id: "custom:missing", to: "hi", custom: [custom]), "hi")
    }

    // MARK: StackEngine

    test("stackEngine: queue order and cursor") { t in
        var engine = StackEngine()
        t.expect(engine.isEmpty)
        engine.add(ClipItem(text: "one"))
        engine.add(ClipItem(text: "two"))
        engine.add(ClipItem(text: "three"))
        t.equal(engine.remaining, 3)
        t.equal(engine.peek()?.text, "one")
        t.equal(engine.popNext()?.text, "one")
        t.equal(engine.remaining, 2)
        t.equal(engine.popNext()?.text, "two")
        t.equal(engine.popNext()?.text, "three")
        t.expect(engine.popNext() == nil)
        t.expect(engine.finished)
        engine.reset()
        t.equal(engine.remaining, 3)
    }

    test("stackEngine: remove and move keep cursor consistent") { t in
        var engine = StackEngine(entries: [ClipItem(text: "a"), ClipItem(text: "b"), ClipItem(text: "c")])
        _ = engine.popNext() // cursor = 1 (next is b)
        engine.remove(at: 0)
        t.equal(engine.cursor, 0)
        t.equal(engine.peek()?.text, "b")
        engine.move(from: 0, to: 1)
        t.equal(engine.entries.map(\.text), ["c", "b"])
        t.equal(engine.cursor, 1)
        t.equal(engine.peek()?.text, "b")

        // Moving an already-consumed entry below the cursor keeps the same next item.
        var second = StackEngine(entries: [ClipItem(text: "a"), ClipItem(text: "b"), ClipItem(text: "c")], cursor: 1)
        second.move(from: 0, to: 2)
        t.equal(second.entries.map(\.text), ["b", "c", "a"])
        t.equal(second.cursor, 0)
        t.equal(second.peek()?.text, "b")
        second.move(from: 2, to: 0)
        t.equal(second.entries.map(\.text), ["a", "b", "c"])
        t.equal(second.cursor, 1)
        t.equal(second.peek()?.text, "b")
    }

    // MARK: NotesMarkdown

    test("notesMarkdown: title and checklists") { t in
        t.equal(NotesMarkdown.title(from: "# My Note\nbody"), "My Note")
        t.equal(NotesMarkdown.title(from: "\n\nplain title\nmore"), "plain title")
        t.equal(NotesMarkdown.title(from: ""), "")
        t.equal(NotesMarkdown.toggleChecklistLine(in: "- [ ] task", line: 0), "- [x] task")
        t.equal(NotesMarkdown.toggleChecklistLine(in: "- [x] task", line: 0), "- [ ] task")
        t.equal(NotesMarkdown.toggleChecklistLine(in: "no list", line: 0), "no list")
        t.equal(NotesMarkdown.nonEmptyLineCount("a\n\nb"), 2)
        t.equal(NotesMarkdown.lineCount("a\nb"), 2)
    }

    test("notesMarkdown: toggleWrap") { t in
        let (wrapped, range) = NotesMarkdown.toggleWrap("hello world", range: NSRange(location: 6, length: 5), marker: "**")!
        t.equal(wrapped, "hello **world**")
        t.equal(range.location, 8)
        t.equal(range.length, 5)
        let (unwrapped, _) = NotesMarkdown.toggleWrap(wrapped, range: range, marker: "**")!
        t.equal(unwrapped, "hello world")
        let (already, _) = NotesMarkdown.toggleWrap("**hey**", range: NSRange(location: 0, length: 7), marker: "**")!
        t.equal(already, "hey")
    }

    // MARK: Settings & hotkeys

    test("settings: defaults and round-trip") { t in
        let defaults = makeTestDefaults()
        let settings = SettingsStore(defaults: defaults)
        t.equal(settings.bool(.showMenuIcon), true)
        t.equal(settings.int(.quickAccessSize), 200)
        t.equal(settings.int(.totalLimit), 200)
        t.equal(settings.string(.theme), "system")
        t.equal(settings.string(.hotkeyPopup), "9:2304")
        t.equal(settings.stringArray(.ignoredApps), [])
        t.equal(settings.bool(.confirmClearHistory), true)
        t.equal(settings.bool(.showQuickBar), false)
        t.equal(settings.string(.popupInitialTab), "history")
        t.equal(settings.string(.popupLastTab), "history")
        t.equal(settings.string(.doubleTapModifier), "off")

        settings.set(.showMenuIcon, false)
        t.equal(settings.bool(.showMenuIcon), false)
        settings.set(.quickAccessSize, 500)
        t.equal(settings.int(.quickAccessSize), 500)
        settings.reset(.quickAccessSize)
        t.equal(settings.int(.quickAccessSize), 200)
    }

    test("hotkey spec parse and display") { t in
        let spec = HotkeySpec.parse("9:2304")
        t.equal(spec, HotkeySpec(keyCode: 9, modifiers: 2304))
        t.equal(spec?.displayString, "⌥⌘V")
        t.expect(HotkeySpec.parse("") == nil)
        t.expect(HotkeySpec.parse("bad") == nil)
        t.expect(HotkeySpec.parse("0:0") == nil)
        t.expect(HotkeySpec.parse("9:99999") == nil)
        t.expect(HotkeySpec.parse("999:256") == nil)
        t.equal(HotkeySpec.parse("19:768")?.displayString, "⇧⌘2")
    }

    test("after action cycle") { t in
        t.equal(AfterAction.none.next(), .down)
        t.equal(AfterAction.tab.next(), .enter)
        t.equal(AfterAction.custom("x").next(), .none)
        t.equal(AfterAction.from(storageValue: "custom:,"), .custom(","))
        t.equal(AfterAction.from(storageValue: "tab"), .tab)
        t.equal(AfterAction.from(storageValue: "unknown"), .none)
    }

    test("localization pick and configure") { t in
        let old = Localization.language
        Localization.language = .zhHans
        t.equal(L("Hello", "你好"), "你好")
        Localization.language = .en
        t.equal(L("Hello", "你好"), "Hello")
        Localization.configure("zh-Hans")
        t.equal(L("Hello", "你好"), "你好")
        Localization.configure("zh")
        t.equal(L("Hello", "你好"), "你好")
        Localization.configure("en")
        t.equal(L("Hello", "你好"), "Hello")
        Localization.language = old
    }

    test("settings: capture & translation defaults") { t in
        let defaults = makeTestDefaults()
        let settings = SettingsStore(defaults: defaults)
        t.equal(settings.stringArray(.ocrLanguages), ["zh-Hans", "en-US"])
        t.equal(settings.bool(.ocrFixText), true)
        t.equal(settings.string(.translateSource), "auto")
        t.expect(!settings.string(.translateTarget).isEmpty)
        t.equal(settings.string(.hotkeyCaptureText), "19:768")
        t.equal(settings.string(.hotkeyCaptureTranslate), "18:768")
        t.equal(settings.string(.hotkeyCopyTranslate), "")
        // Every hotkey default must either be empty or parseable.
        let hotkeyKeys: [SettingKey] = [.hotkeyPopup, .hotkeyPastePlain, .hotkeyFavorite, .hotkeyPreview,
            .hotkeyStack, .hotkeyStackAdd, .hotkeyStackPaste, .hotkeyStackKeyModeToggle, .hotkeyStackAfterCycle,
            .hotkeyCaptureText, .hotkeyCaptureTranslate, .hotkeyNewNote, .hotkeyDelete, .hotkeyPin,
            .hotkeyCopyTranslate, .hotkeyOpenSettings, .hotkeyOpenFavorites, .hotkeyOpenNotes,
            .hotkeyToggleQuickBar, .hotkeyToggleIgnore]
        for key in hotkeyKeys {
            let raw = settings.string(key)
            t.expect(raw.isEmpty || HotkeySpec.parse(raw) != nil, "Invalid default hotkey for \(key): \(raw)")
        }
    }

    test("language detector: normalization and dominant language") { t in
        t.equal(LanguageDetector.normalize("zh-Hans"), "zh-Hans")
        t.equal(LanguageDetector.normalize("zh-Hant-TW"), "zh-Hant")
        t.equal(LanguageDetector.normalize("en-US"), "en")
        t.equal(LanguageDetector.normalize("fr-FR"), "fr")
        t.equal(LanguageDetector.detect("Hello world, this is a test sentence."), "en")
        t.equal(LanguageDetector.detect("你好，世界！这是一段中文测试。"), "zh-Hans")
        t.equal(LanguageDetector.detect("這是一段繁體中文測試"), "zh-Hant")
        t.equal(LanguageDetector.detect("こんにちは世界"), "ja")
        t.expect(LanguageDetector.detect("12345") == nil)
        t.expect(LanguageDetector.detect("   ") == nil)
    }

    test("screen geometry: selection, coordinate conversion, clamping") { t in
        let sel = ScreenGeometry.selectionRect(from: CGPoint(x: 20, y: 80), to: CGPoint(x: 5, y: 30))
        t.equal(sel, CGRect(x: 5, y: 30, width: 15, height: 50))

        let mainHeight: CGFloat = 982
        let cgWindow = CGRect(x: -408, y: -1080, width: 1920, height: 1080)
        let cocoa = ScreenGeometry.cocoaRect(fromCG: cgWindow, mainHeight: mainHeight)
        t.equal(cocoa, CGRect(x: -408, y: 982, width: 1920, height: 1080))
        t.equal(ScreenGeometry.cgRect(fromCocoa: cocoa, mainHeight: mainHeight), cgWindow)

        let visible = [CGRect(x: 0, y: 0, width: 1512, height: 949),
                       CGRect(x: -408, y: 982, width: 1920, height: 1050)]
        let clampedLeft = ScreenGeometry.clamp(frame: CGRect(x: -100, y: 400, width: 480, height: 580), to: visible)
        t.equal(clampedLeft, CGRect(x: 0, y: 369, width: 480, height: 580))
        let offscreen = ScreenGeometry.clamp(frame: CGRect(x: 5000, y: 5000, width: 400, height: 300), to: visible)
        t.expect(visible.contains { $0.contains(offscreen) }, "Off-screen frame should be moved onto a visible screen")
        let tooBig = ScreenGeometry.clamp(frame: CGRect(x: 10, y: 10, width: 5000, height: 5000), to: visible)
        t.expect(tooBig.width <= 1920 && tooBig.height <= 1050, "Oversized frame should shrink to a screen")
        let external = ScreenGeometry.clamp(frame: CGRect(x: 100, y: 1500, width: 400, height: 300), to: visible)
        t.equal(external, CGRect(x: 100, y: 1500, width: 400, height: 300))
    }
    test("storage: shared image blob survives deleting one duplicate") { t in
        do {
            let storage = try Storage.temporary()
            let data = Data([0x89, 0x50, 0x4E, 0x47, 9, 8, 7, 6])
            let first = try storage.recordCopy(ClipboardPayload(imageData: data), dedupe: false)
            let second = try storage.recordCopy(ClipboardPayload(imageData: data), dedupe: false)
            t.equal(try storage.itemCount(), 2)
            let path = first?.imagePath ?? ""
            t.equal(second?.imagePath, path)
            try storage.deleteItem(id: first?.id ?? 0)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: path).path),
                     "blob must remain while another item references it")
            try storage.deleteItem(id: second?.id ?? 0)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: path).path),
                     "blob should be removed when no item references it")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: clearHistory keeps blobs referenced by pinned duplicates") { t in
        do {
            let storage = try Storage.temporary()
            let data = Data([0x89, 0x50, 0x4E, 0x47, 4, 3, 2, 1])
            let unpinned = try storage.recordCopy(ClipboardPayload(imageData: data), dedupe: false)
            let path = unpinned?.imagePath ?? ""
            var pinned = unpinned ?? ClipItem()
            pinned.id = 0
            pinned.isPinned = true
            _ = try storage.insertItem(pinned)
            try storage.clearHistory(includingPinned: false)
            t.equal(try storage.itemCount(), 1)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: path).path),
                     "pinned duplicate still needs its image blob")
            try storage.clearHistory(includingPinned: true)
            t.equal(try storage.itemCount(), 0)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: path).path))
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: insertItems is atomic and preserves order metadata") { t in
        do {
            let storage = try Storage.temporary()
            let now = Date()
            let items = (0..<3).map { i in
                ClipItem(kind: .plainText, text: "cell \(i)",
                         createdAt: now.addingTimeInterval(Double(3 - i)),
                         lastCopiedAt: now.addingTimeInterval(Double(3 - i)))
            }
            let inserted = try storage.insertItems(items)
            t.equal(inserted.count, 3)
            t.expect(inserted.allSatisfy { $0.id > 0 })
            t.equal(try storage.itemCount(), 3)
            let list = try storage.items()
            t.equal(list.first?.text, "cell 0")
            t.equal(list.last?.text, "cell 2")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: corrupt database is quarantined and reopened") { t in
        do {
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("ClipCat-corrupt-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: base) }
            try Data("not a sqlite database".utf8).write(to: base.appendingPathComponent("store.sqlite"))
            let opened = try Storage.open(directory: base)
            t.expect(opened.quarantined != nil, "corrupt database should be moved aside")
            if let quarantined = opened.quarantined {
                t.expect(FileManager.default.fileExists(atPath: quarantined.path))
            }
            t.equal(try opened.storage.itemCount(), 0)
            _ = try opened.storage.recordCopy(ClipboardPayload(text: "after recovery"), dedupe: true)
            let dbPath = base.appendingPathComponent("store.sqlite").path
            let perms = (try FileManager.default.attributesOfItem(atPath: dbPath)[.posixPermissions] as? NSNumber)?.intValue
            t.equal(perms, 0o600)
            let reopened = try Storage.open(directory: base)
            t.expect(reopened.quarantined == nil)
            t.equal(try reopened.storage.itemCount(), 1)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: saved Stack keeps image blob after history deletion") { t in
        do {
            let storage = try Storage.temporary()
            let data = Data([0x89, 0x50, 0x4E, 0x47, 7, 6, 5, 4])
            let item = try storage.recordCopy(ClipboardPayload(imageData: data), dedupe: false) ?? ClipItem()
            let path = item.imagePath ?? ""
            _ = try storage.createStack(name: "Saved", isSaved: true, entries: [item], afterAction: .none)
            try storage.deleteItem(id: item.id)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: path).path),
                     "saved Stack entry still needs the blob")
            let stack = try storage.stacks().first
            if let stack { try storage.deleteStack(id: stack.id) }
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: path).path),
                     "blob should be removed once no history or Stack references it")
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: independent Stack image copy survives original deletion") { t in
        do {
            let storage = try Storage.temporary()
            let data = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4])
            let item = try storage.recordCopy(ClipboardPayload(imageData: data), dedupe: false) ?? ClipItem()
            let original = item.imagePath ?? ""
            let copyPath = storage.makeIndependentImageCopy(forStack: original) ?? ""
            t.expect(!copyPath.isEmpty && copyPath != original)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: copyPath).path))
            try storage.deleteItem(id: item.id)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: original).path))
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: copyPath).path))
            var copyItem = item
            copyItem.id = 0
            copyItem.imagePath = copyPath
            let stack = try storage.createStack(name: "Copied", isSaved: true, entries: [copyItem], afterAction: .none)
            try storage.clearHistory(includingPinned: true)
            t.expect(FileManager.default.fileExists(atPath: storage.imageURL(for: copyPath).path))
            try storage.deleteStack(id: stack.id)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: copyPath).path))
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: insertItems rolls back on SQL failure") { t in
        do {
            let storage = try Storage.temporary()
            let dbPath = storage.directory.appendingPathComponent("store.sqlite").path
            let trigger = "CREATE TRIGGER block_fail BEFORE INSERT ON items WHEN NEW.text='FAIL' BEGIN SELECT RAISE(ABORT,'blocked'); END;"
            let setup = ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/sqlite3"),
                                          arguments: [dbPath, trigger], stdin: nil, timeout: 3)
            t.expect(setup.launched && setup.status == 0, "could not create failure trigger: \(setup.stderrString)")
            let now = Date()
            let items = ["good-1", "FAIL", "good-2"].map {
                ClipItem(kind: .plainText, text: $0, createdAt: now, lastCopiedAt: now)
            }
            var threw = false
            do {
                _ = try storage.insertItems(items)
            } catch {
                threw = true
            }
            t.expect(threw, "failing row must abort the transaction")
            t.equal(try storage.itemCount(), 0)
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("storage: large text and image payload round-trip") { t in
        do {
            let storage = try Storage.temporary()
            let bigText = String(repeating: "ClipCat-大文本-1234567890\n", count: 6000)
            let textItem = try storage.recordCopy(ClipboardPayload(text: bigText), dedupe: true)
            t.equal(textItem?.text?.count, bigText.count)
            let reloaded = try storage.item(id: textItem?.id ?? 0)
            t.equal(reloaded?.text, bigText)

            let bigImage = Data(repeating: 0x89, count: 5 * 1024 * 1024)
            let imageItem = try storage.recordCopy(ClipboardPayload(imageData: bigImage), dedupe: true)
            let path = imageItem?.imagePath ?? ""
            t.expect(!path.isEmpty)
            let blobURL = storage.imageURL(for: path)
            let data = try Data(contentsOf: blobURL)
            t.equal(data.count, bigImage.count)
            let blobPerms = (try FileManager.default.attributesOfItem(atPath: blobURL.path)[.posixPermissions] as? NSNumber)?.intValue
            t.equal(blobPerms, 0o600)
            t.equal(try storage.diskUsageBytes() >= Int64(bigImage.count), true)

            try storage.clearHistory(includingPinned: true)
            t.equal(try storage.itemCount(), 0)
            t.expect(!FileManager.default.fileExists(atPath: storage.imageURL(for: path).path))
        } catch {
            t.expect(false, "unexpected error \(error)")
        }
    }

    test("process runner: stdout, stderr, stdin") { t in
        let echo = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/echo"),
                                     arguments: ["hello"], stdin: nil, timeout: 3)
        t.expect(echo.launched && !echo.timedOut)
        t.equal(echo.status, 0)
        t.equal(echo.stdoutString, "hello\n")

        let cat = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/cat"),
                                    arguments: [], stdin: Data("input-data".utf8), timeout: 3)
        t.expect(cat.launched && !cat.timedOut)
        t.equal(cat.status, 0)
        t.equal(cat.stdoutString, "input-data")

        let err = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
                                    arguments: ["-c", "echo oops >&2; exit 7"], stdin: nil, timeout: 3)
        t.equal(err.status, 7)
        t.contains(err.stderrString, "oops")
    }

    test("process runner: concurrent large stdout and stderr do not deadlock") { t in
        let script = "head -c 70000 /dev/zero | tr '\\0' a; head -c 70000 /dev/zero | tr '\\0' b >&2"
        let result = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
                                       arguments: ["-c", script], stdin: nil, timeout: 5)
        t.expect(result.launched && !result.timedOut)
        t.equal(result.status, 0)
        t.equal(result.stdout.count, 70000)
        t.equal(result.stderr.count, 70000)
    }

    test("process runner: timeout terminates helper") { t in
        let start = Date()
        let result = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sleep"),
                                       arguments: ["5"], stdin: nil, timeout: 0.3)
        t.expect(result.launched)
        t.expect(result.timedOut)
        t.expect(Date().timeIntervalSince(start) < 3.0, "timeout should end promptly")
    }

    test("process runner: large stdin to early-exiting helper does not crash") { t in
        let data = Data(repeating: 0x41, count: 200_000)
        let result = ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/true"),
                                       arguments: [], stdin: data, timeout: 3)
        t.expect(result.launched)
        t.expect(!result.timedOut)
    }

    test("process runner: escalates to SIGKILL when helper ignores SIGTERM") { t in
        let start = Date()
        let result = ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
                                       arguments: ["-c", "trap '' TERM; exec /bin/sleep 5"], stdin: nil, timeout: 0.3)
        t.expect(result.launched)
        t.expect(result.timedOut)
        t.expect(Date().timeIntervalSince(start) < 3.5, "SIGKILL escalation should end promptly")
    }

}

private func sqliteExec(_ dbPath: String, _ sql: String) -> ProcessRunResult {
    ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/sqlite3"),
                      arguments: [dbPath, sql], stdin: nil, timeout: 5)
}
