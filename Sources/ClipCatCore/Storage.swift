// SPDX-License-Identifier: MIT
import Foundation
import SQLite3
import CryptoKit

public enum StorageError: Error, LocalizedError {
    case openFailed(String)
    case sql(String)
    case encode(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let m): return "Database open failed: \(m)"
        case .sql(let m): return "SQL error: \(m)"
        case .encode(let m): return "Encode error: \(m)"
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class SQLiteConnection {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()

    init(path: String) throws {
        var h: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &h, flags, nil) != SQLITE_OK {
            let msg = h.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            if let h { sqlite3_close(h) }
            throw StorageError.openFailed(msg)
        }
        handle = h
        sqlite3_busy_timeout(h, 3000)
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    func exec(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw StorageError.sql("connection closed") }
        var errmsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &errmsg) != SQLITE_OK {
            let msg = errmsg.map { String(cString: $0) } ?? "unknown"
            if let errmsg { sqlite3_free(errmsg) }
            throw StorageError.sql(msg)
        }
    }

    /// Runs a block inside a single transaction while holding the connection lock.
    func transaction(_ body: () throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE TRANSACTION")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw StorageError.sql("connection closed") }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) != SQLITE_OK {
            throw StorageError.sql(String(cString: sqlite3_errmsg(handle)))
        }
        return SQLiteStatement(stmt: stmt!, connection: self)
    }

    var lastInsertRowID: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return handle.map { sqlite3_last_insert_rowid($0) } ?? 0
    }

    var lastErrorMessage: String {
        lock.lock()
        defer { lock.unlock() }
        return handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
    }

    var changes: Int32 {
        lock.lock()
        defer { lock.unlock() }
        return handle.map { sqlite3_changes($0) } ?? 0
    }
}

final class SQLiteStatement {
    let stmt: OpaquePointer
    unowned let connection: SQLiteConnection

    init(stmt: OpaquePointer, connection: SQLiteConnection) {
        self.stmt = stmt
        self.connection = connection
    }

    deinit {
        sqlite3_finalize(stmt)
    }

    func bind(_ index: Int32, _ value: Any?) {
        switch value {
        case nil:
            sqlite3_bind_null(stmt, index)
        case let v as String:
            sqlite3_bind_text(stmt, index, v, -1, sqliteTransient)
        case let v as Int:
            sqlite3_bind_int64(stmt, index, Int64(v))
        case let v as Int64:
            sqlite3_bind_int64(stmt, index, v)
        case let v as Double:
            sqlite3_bind_double(stmt, index, v)
        case let v as Bool:
            sqlite3_bind_int64(stmt, index, v ? 1 : 0)
        case let v as Data:
            v.withUnsafeBytes { buf in
                _ = sqlite3_bind_blob(stmt, index, buf.baseAddress, Int32(v.count), sqliteTransient)
            }
        default:
            sqlite3_bind_text(stmt, index, String(describing: value!), -1, sqliteTransient)
        }
    }

    func bindAll(_ values: [Any?]) {
        for (i, v) in values.enumerated() {
            bind(Int32(i + 1), v)
        }
    }

    /// Returns true when a row is available.
    @discardableResult
    func step() -> Bool {
        sqlite3_step(stmt) == SQLITE_ROW
    }

    /// Executes a statement that returns no rows and throws on SQLite errors.
    func execute() throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw StorageError.sql(connection.lastErrorMessage)
        }
    }

    func columnText(_ index: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }

    func columnInt(_ index: Int32) -> Int64 {
        sqlite3_column_int64(stmt, index)
    }

    func columnDouble(_ index: Int32) -> Double {
        sqlite3_column_double(stmt, index)
    }

    func columnBlob(_ index: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(stmt, index) else { return nil }
        let len = Int(sqlite3_column_bytes(stmt, index))
        guard len > 0 else { return Data() }
        return Data(bytes: bytes, count: len)
    }
}

/// SQLite-backed storage for history, snippets, notes, stacks and stats.
/// Callers in ClipCat use a single Storage instance from the main thread; methods are not
/// intended for concurrent mutation from multiple threads without external serialization.
public final class Storage {
    public let directory: URL
    public let blobsDirectory: URL
    private let db: SQLiteConnection

    public init(directory: URL) throws {
        self.directory = directory
        self.blobsDirectory = directory.appendingPathComponent("blobs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: blobsDirectory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: blobsDirectory.path)
        let dbPath = directory.appendingPathComponent("store.sqlite").path
        self.db = try SQLiteConnection(path: dbPath)
        try migrate()
        secureDatabaseFiles()
        try ensureFavoritesFolder()
    }

    /// Opens storage, quarantining a corrupt database so the app can keep working
    /// with persistent storage instead of silently falling back to temporary data.
    public static func open(directory: URL) throws -> (storage: Storage, quarantined: URL?) {
        do {
            return (try Storage(directory: directory), nil)
        } catch {
            let fm = FileManager.default
            let dbURL = directory.appendingPathComponent("store.sqlite")
            let lower = String(describing: error).lowercased()
            let looksCorrupt = lower.contains("not a database")
                || lower.contains("malformed")
                || lower.contains("database disk image")
            guard looksCorrupt, fm.fileExists(atPath: dbURL.path),
                  fm.isWritableFile(atPath: directory.path) else {
                throw error
            }
            let stamp = Int(Date().timeIntervalSince1970)
            var quarantine = directory.appendingPathComponent("store.sqlite.corrupt-\(stamp)")
            var suffix = 1
            while fm.fileExists(atPath: quarantine.path) {
                quarantine = directory.appendingPathComponent("store.sqlite.corrupt-\(stamp)-\(suffix)")
                suffix += 1
            }
            do {
                try fm.moveItem(at: dbURL, to: quarantine)
            } catch {
                throw error
            }
            var movedSidecars: [(from: URL, to: URL)] = []
            for side in ["-wal", "-shm"] {
                let url = directory.appendingPathComponent("store.sqlite\(side)")
                guard fm.fileExists(atPath: url.path) else { continue }
                let destination = URL(fileURLWithPath: quarantine.path + side)
                if (try? fm.moveItem(at: url, to: destination)) != nil {
                    movedSidecars.append((url, destination))
                }
            }
            do {
                return (try Storage(directory: directory), quarantine)
            } catch {
                // Restore the original files if creating a fresh store still fails.
                for name in ["store.sqlite", "store.sqlite-wal", "store.sqlite-shm"] {
                    try? fm.removeItem(at: directory.appendingPathComponent(name))
                }
                try? fm.moveItem(at: quarantine, to: dbURL)
                for sidecar in movedSidecars {
                    try? fm.moveItem(at: sidecar.to, to: sidecar.from)
                }
                throw error
            }
        }
    }

    private func secureDatabaseFiles() {
        let fm = FileManager.default
        for name in ["store.sqlite", "store.sqlite-wal", "store.sqlite-shm"] {
            let url = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }

    private static var temporaryDirectories: [URL] = []

    /// Temporary storage suitable for tests. Directories are removed by `cleanupTemporary()`.
    public static func temporary() throws -> Storage {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipCat-\(UUID().uuidString)", isDirectory: true)
        do {
            let storage = try Storage(directory: dir)
            temporaryDirectories.append(dir)
            return storage
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    /// Removes temporary stores created by `temporary()` during this test run.
    public static func cleanupTemporary() {
        for dir in temporaryDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        temporaryDirectories.removeAll()
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ClipCat", isDirectory: true)
    }

    private func migrate() throws {
        try db.exec("PRAGMA journal_mode=WAL;")
        try db.exec("""
        CREATE TABLE IF NOT EXISTS items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            text TEXT,
            original_text TEXT,
            rtf BLOB,
            html BLOB,
            image_path TEXT,
            file_urls TEXT,
            color_hex TEXT,
            source_app_bundle TEXT,
            source_app_name TEXT,
            source_url TEXT,
            created_at REAL NOT NULL,
            last_copied_at REAL NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            is_masked INTEGER NOT NULL DEFAULT 0,
            ocr_text TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_items_last_copied ON items(last_copied_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_kind ON items(kind);

        CREATE TABLE IF NOT EXISTS folders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0,
            shortcut TEXT,
            kind TEXT NOT NULL DEFAULT 'custom'
        );

        CREATE TABLE IF NOT EXISTS snippets (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            folder_id INTEGER NOT NULL,
            name TEXT,
            text TEXT NOT NULL,
            kind TEXT NOT NULL DEFAULT 'plainText',
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_snippets_folder ON snippets(folder_id, sort_order);

        CREATE TABLE IF NOT EXISTS notes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL DEFAULT '',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS stacks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            after_action TEXT NOT NULL DEFAULT 'none',
            is_saved INTEGER NOT NULL DEFAULT 0,
            entries_json TEXT NOT NULL DEFAULT '[]'
        );

        CREATE TABLE IF NOT EXISTS custom_transforms (
            id TEXT PRIMARY KEY,
            payload TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS stats (
            key TEXT PRIMARY KEY,
            value INTEGER NOT NULL DEFAULT 0
        );
        """)
        // Migration for databases created before original_text existed.
        var hasOriginalText = false
        let columns = try db.prepare("PRAGMA table_info(items)")
        while columns.step() {
            if columns.columnText(1) == "original_text" { hasOriginalText = true }
        }
        if !hasOriginalText {
            try db.exec("ALTER TABLE items ADD COLUMN original_text TEXT;")
        }
        // One-time ordering update: snippets display newest first. This intentionally
        // replaces pre-existing order with creation-time order; later drag order is preserved.
        let versionStmt = try db.prepare("PRAGMA user_version")
        let schemaVersion = versionStmt.step() ? Int(versionStmt.columnInt(0)) : 0
        if schemaVersion < 1 {
            try db.transaction {
                let folderStmt = try db.prepare("SELECT DISTINCT folder_id FROM snippets")
                var folderIDs: [Int64] = []
                while folderStmt.step() { folderIDs.append(folderStmt.columnInt(0)) }
                for folderID in folderIDs {
                    let select = try db.prepare("SELECT id FROM snippets WHERE folder_id=? ORDER BY created_at DESC, id DESC")
                    select.bind(1, folderID)
                    var ids: [Int64] = []
                    while select.step() { ids.append(select.columnInt(0)) }
                    for (index, id) in ids.enumerated() {
                        let update = try db.prepare("UPDATE snippets SET sort_order=? WHERE id=?")
                        update.bindAll([ids.count - 1 - index, id])
                        try update.execute()
                    }
                }
                try db.exec("PRAGMA user_version = 1;")
            }
        }
    }

    // MARK: - Items

    private static let itemColumns = "id, kind, text, original_text, rtf, html, image_path, file_urls, color_hex, source_app_bundle, source_app_name, source_url, created_at, last_copied_at, is_pinned, is_masked, ocr_text"

    private func readItem(_ s: SQLiteStatement) -> ClipItem {
        let kind = ContentKind(rawValue: s.columnText(1) ?? "plainText") ?? .plainText
        var fileURLs: [String]?
        if let json = s.columnText(7), let data = json.data(using: .utf8) {
            fileURLs = try? JSONDecoder().decode([String].self, from: data)
        }
        return ClipItem(
            id: s.columnInt(0),
            kind: kind,
            text: s.columnText(2),
            originalText: s.columnText(3),
            rtf: s.columnBlob(4),
            html: s.columnBlob(5),
            imagePath: s.columnText(6),
            fileURLs: fileURLs,
            colorHex: s.columnText(8),
            sourceAppBundle: s.columnText(9),
            sourceAppName: s.columnText(10),
            sourceURL: s.columnText(11),
            createdAt: Date(timeIntervalSince1970: s.columnDouble(12)),
            lastCopiedAt: Date(timeIntervalSince1970: s.columnDouble(13)),
            isPinned: s.columnInt(14) != 0,
            isMasked: s.columnInt(15) != 0,
            ocrText: s.columnText(16)
        )
    }

    private func encodeURLs(_ urls: [String]?) -> String? {
        guard let urls, !urls.isEmpty else { return nil }
        guard let data = try? JSONEncoder().encode(urls) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func insertItem(_ item: ClipItem) throws -> ClipItem {
        let stmt = try db.prepare("INSERT INTO items (kind, text, original_text, rtf, html, image_path, file_urls, color_hex, source_app_bundle, source_app_name, source_url, created_at, last_copied_at, is_pinned, is_masked, ocr_text) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)")
        stmt.bindAll([
            item.kind.rawValue, item.text, item.originalText, item.rtf, item.html, item.imagePath, encodeURLs(item.fileURLs),
            item.colorHex, item.sourceAppBundle, item.sourceAppName, item.sourceURL,
            item.createdAt.timeIntervalSince1970, item.lastCopiedAt.timeIntervalSince1970,
            item.isPinned ? 1 : 0, item.isMasked ? 1 : 0, item.ocrText,
        ])
        try stmt.execute()
        var copy = item
        copy.id = db.lastInsertRowID
        return copy
    }

    /// Inserts several items atomically in one transaction (used by "Split to History").
    @discardableResult
    public func insertItems(_ items: [ClipItem]) throws -> [ClipItem] {
        guard !items.isEmpty else { return [] }
        var inserted: [ClipItem] = []
        inserted.reserveCapacity(items.count)
        try db.transaction {
            let sql = "INSERT INTO items (kind, text, original_text, rtf, html, image_path, file_urls, color_hex, source_app_bundle, source_app_name, source_url, created_at, last_copied_at, is_pinned, is_masked, ocr_text) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)"
            for item in items {
                let stmt = try db.prepare(sql)
                stmt.bindAll([
                    item.kind.rawValue, item.text, item.originalText, item.rtf, item.html, item.imagePath, encodeURLs(item.fileURLs),
                    item.colorHex, item.sourceAppBundle, item.sourceAppName, item.sourceURL,
                    item.createdAt.timeIntervalSince1970, item.lastCopiedAt.timeIntervalSince1970,
                    item.isPinned ? 1 : 0, item.isMasked ? 1 : 0, item.ocrText,
                ])
                try stmt.execute()
                var copy = item
                copy.id = db.lastInsertRowID
                inserted.append(copy)
            }
        }
        return inserted
    }

    public func updateItem(_ item: ClipItem) throws {
        let stmt = try db.prepare("UPDATE items SET kind=?, text=?, original_text=?, rtf=?, html=?, image_path=?, file_urls=?, color_hex=?, source_app_bundle=?, source_app_name=?, source_url=?, created_at=?, last_copied_at=?, is_pinned=?, is_masked=?, ocr_text=? WHERE id=?")
        stmt.bindAll([
            item.kind.rawValue, item.text, item.originalText, item.rtf, item.html, item.imagePath, encodeURLs(item.fileURLs),
            item.colorHex, item.sourceAppBundle, item.sourceAppName, item.sourceURL,
            item.createdAt.timeIntervalSince1970, item.lastCopiedAt.timeIntervalSince1970,
            item.isPinned ? 1 : 0, item.isMasked ? 1 : 0, item.ocrText, item.id,
        ])
        try stmt.execute()
    }

    public func item(id: Int64) throws -> ClipItem? {
        let stmt = try db.prepare("SELECT \(Storage.itemColumns) FROM items WHERE id=?")
        stmt.bind(1, id)
        return stmt.step() ? readItem(stmt) : nil
    }

    /// True when any history item or saved Stack entry still points at the blob.
    private func isImagePathReferenced(_ path: String) throws -> Bool {
        let itemStmt = try db.prepare("SELECT COUNT(*) FROM items WHERE image_path=?")
        itemStmt.bind(1, path)
        if itemStmt.step(), itemStmt.columnInt(0) > 0 { return true }

        let stackStmt = try db.prepare("SELECT entries_json FROM stacks WHERE instr(entries_json, ?) > 0")
        stackStmt.bind(1, path)
        let decoder = JSONDecoder()
        while stackStmt.step() {
            guard let json = stackStmt.columnText(0), let data = json.data(using: .utf8),
                  let entries = try? decoder.decode([ClipItem].self, from: data) else {
                // Keep the blob when a referenced Stack payload cannot be decoded.
                return true
            }
            if entries.contains(where: { $0.imagePath == path }) { return true }
        }
        return false
    }

    private func removeImageIfUnreferenced(_ path: String) {
        do {
            if try isImagePathReferenced(path) { return }
            try? FileManager.default.removeItem(at: blobsDirectory.appendingPathComponent(path))
        } catch {
            // Keep the blob when the reference check fails rather than deleting data still in use.
        }
    }

    /// Copies a content-addressed image blob to a unique path for a Stack entry so deleting
    /// history (or retention) can never remove an image a live or saved Stack still displays.
    public func makeIndependentImageCopy(forStack path: String) -> String? {
        let fm = FileManager.default
        let source = blobsDirectory.appendingPathComponent(path)
        guard fm.fileExists(atPath: source.path) else { return nil }
        let ext = (path as NSString).pathExtension
        let base = (path as NSString).deletingPathExtension
        let name = "\(base)-stack-\(UUID().uuidString.prefix(12)).\(ext.isEmpty ? "img" : ext)"
        let dest = blobsDirectory.appendingPathComponent(name)
        do {
            try fm.copyItem(at: source, to: dest)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
            return name
        } catch {
            return nil
        }
    }

    /// Deletes a blob only when neither history nor any saved Stack references it.
    public func discardImageIfUnreferenced(_ path: String) {
        removeImageIfUnreferenced(path)
    }

    public func deleteItem(id: Int64) throws {
        let existing = try item(id: id)
        let stmt = try db.prepare("DELETE FROM items WHERE id=?")
        stmt.bind(1, id)
        try stmt.execute()
        if let imagePath = existing?.imagePath {
            removeImageIfUnreferenced(imagePath)
        }
    }

    public func items(limit: Int? = nil) throws -> [ClipItem] {
        var sql = "SELECT \(Storage.itemColumns) FROM items ORDER BY last_copied_at DESC, id DESC"
        if let limit { sql += " LIMIT \(max(0, limit))" }
        let stmt = try db.prepare(sql)
        var result: [ClipItem] = []
        while stmt.step() { result.append(readItem(stmt)) }
        return result
    }

    /// Newest item that has a textual representation (used by plain-text paste).
    public func latestTextItem() throws -> ClipItem? {
        let stmt = try db.prepare("SELECT \(Storage.itemColumns) FROM items WHERE text IS NOT NULL OR original_text IS NOT NULL ORDER BY last_copied_at DESC, id DESC")
        while stmt.step() {
            let item = readItem(stmt)
            if item.kind.isTextual, item.text != nil || item.originalText != nil { return item }
        }
        return nil
    }

    public func setPinned(id: Int64, pinned: Bool) throws {
        let stmt = try db.prepare("UPDATE items SET is_pinned=? WHERE id=?")
        stmt.bindAll([pinned ? 1 : 0, id])
        try stmt.execute()
    }

    public func itemCount() throws -> Int {
        let stmt = try db.prepare("SELECT COUNT(*) FROM items")
        return stmt.step() ? Int(stmt.columnInt(0)) : 0
    }

    public func clearHistory(includingPinned: Bool) throws {
        if includingPinned {
            let stmt = try db.prepare("SELECT image_path FROM items WHERE image_path IS NOT NULL")
            var paths = Set<String>()
            while stmt.step() { if let p = stmt.columnText(0) { paths.insert(p) } }
            try db.exec("DELETE FROM items")
            for p in paths { removeImageIfUnreferenced(p) }
        } else {
            let stmt = try db.prepare("SELECT image_path FROM items WHERE is_pinned=0 AND image_path IS NOT NULL")
            var paths = Set<String>()
            while stmt.step() { if let p = stmt.columnText(0) { paths.insert(p) } }
            try db.exec("DELETE FROM items WHERE is_pinned=0")
            for p in paths { removeImageIfUnreferenced(p) }
        }
    }

    /// Removes items beyond the configured total limit, age or disk limits.
    public func applyRetention(_ settings: SettingsStore) throws {
        let totalLimit = settings.int(.totalLimit)
        if totalLimit > 0 {
            // Pinned items count toward the total limit but are never deleted.
            let pinnedStmt = try db.prepare("SELECT COUNT(*) FROM items WHERE is_pinned!=0")
            let pinnedCount = pinnedStmt.step() ? Int(pinnedStmt.columnInt(0)) : 0
            let keepUnpinned = max(0, totalLimit - pinnedCount)
            let stmt = try db.prepare("""
                SELECT id FROM items WHERE is_pinned=0 AND id NOT IN (
                    SELECT id FROM items WHERE is_pinned=0 ORDER BY last_copied_at DESC, id DESC LIMIT ?
                )
            """)
            stmt.bind(1, keepUnpinned)
            var ids: [Int64] = []
            while stmt.step() { ids.append(stmt.columnInt(0)) }
            for id in ids { try deleteItem(id: id) }
        }
        let maxAgeDays = settings.int(.maxAgeDays)
        if maxAgeDays > 0 {
            let cutoff = Date().timeIntervalSince1970 - Double(maxAgeDays) * 86400
            let stmt = try db.prepare("SELECT id FROM items WHERE is_pinned=0 AND last_copied_at < ?")
            stmt.bind(1, cutoff)
            var ids: [Int64] = []
            while stmt.step() { ids.append(stmt.columnInt(0)) }
            for id in ids { try deleteItem(id: id) }
        }
        let maxStorageMB = settings.int(.maxStorageMB)
        if maxStorageMB > 0 {
            let mb = min(maxStorageMB, 1_000_000)
            let limitBytes = Int64(mb) * 1024 * 1024
            var usage = try diskUsageBytes()
            if usage > limitBytes {
                // Deleting database rows does not shrink SQLite/WAL files; only evict unpinned
                // image entries so the disk limit can actually be reached without wiping text history.
                let stmt = try db.prepare("SELECT id, image_path FROM items WHERE is_pinned=0 AND image_path IS NOT NULL ORDER BY last_copied_at ASC, id ASC")
                var candidates: [(Int64, String)] = []
                while stmt.step() {
                    if let path = stmt.columnText(1) { candidates.append((stmt.columnInt(0), path)) }
                }
                for (id, path) in candidates {
                    if usage <= limitBytes { break }
                    let url = blobsDirectory.appendingPathComponent(path)
                    let before = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    try deleteItem(id: id)
                    let after = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    usage -= Int64(max(0, before - after))
                }
            }
        }
    }

    public func diskUsageBytes() throws -> Int64 {
        var total: Int64 = 0
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: blobsDirectory, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let url as URL in enumerator {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                total += Int64(size)
            }
        }
        for name in ["store.sqlite", "store.sqlite-wal", "store.sqlite-shm"] {
            let url = directory.appendingPathComponent(name)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: - Images

    public func saveImage(data: Data) throws -> String {
        let digest = SHA256.hash(data: data)
        let name = digest.map { String(format: "%02x", $0) }.joined() + ".img"
        let url = blobsDirectory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try data.write(to: url)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        return name
    }

    public func imageURL(for path: String) -> URL {
        blobsDirectory.appendingPathComponent(path)
    }

    // MARK: - Record copy

    private func findDuplicate(kind: ContentKind, text: String?, imagePath: String?, fileURLs: [String]?) throws -> ClipItem? {
        if let imagePath {
            let stmt = try db.prepare("SELECT \(Storage.itemColumns) FROM items WHERE kind=? AND image_path=? LIMIT 1")
            stmt.bindAll([kind.rawValue, imagePath])
            return stmt.step() ? readItem(stmt) : nil
        }
        if let urls = fileURLs, !urls.isEmpty, let json = encodeURLs(urls) {
            let stmt = try db.prepare("SELECT \(Storage.itemColumns) FROM items WHERE kind=? AND file_urls=? LIMIT 1")
            stmt.bindAll([kind.rawValue, json])
            return stmt.step() ? readItem(stmt) : nil
        }
        if let text {
            let stmt = try db.prepare("SELECT \(Storage.itemColumns) FROM items WHERE kind=? AND text=? LIMIT 1")
            stmt.bindAll([kind.rawValue, text])
            return stmt.step() ? readItem(stmt) : nil
        }
        return nil
    }

    /// Classifies and stores a copy. Optionally merges duplicates by moving them to the top.
    @discardableResult
    public func recordCopy(_ payload: ClipboardPayload, dedupe: Bool = true, originalText: String? = nil, masked: Bool = false) throws -> ClipItem? {
        let kind = ContentClassifier.classify(payload)
        let now = Date()
        var imagePath: String?
        if let data = payload.imageData {
            imagePath = try saveImage(data: data)
        }
        let text = payload.text
        let fileURLs = payload.fileURLs

        if dedupe, let existing = try findDuplicate(kind: kind, text: text, imagePath: imagePath, fileURLs: fileURLs) {
            var updated = existing
            updated.lastCopiedAt = now
            updated.sourceAppBundle = payload.sourceAppBundle ?? updated.sourceAppBundle
            updated.sourceAppName = payload.sourceAppName ?? updated.sourceAppName
            if let url = payload.sourceURL { updated.sourceURL = url }
            if updated.rtf == nil { updated.rtf = payload.rtf }
            if updated.html == nil { updated.html = payload.html }
            if let originalText { updated.originalText = originalText }
            if masked || payload.isConcealed { updated.isMasked = true }
            do {
                try updateItem(updated)
            } catch {
                if let imagePath { removeImageIfUnreferenced(imagePath) }
                throw error
            }
            return updated
        }

        let item = ClipItem(
            kind: kind,
            text: text,
            originalText: originalText,
            rtf: payload.rtf,
            html: payload.html,
            imagePath: imagePath,
            fileURLs: fileURLs,
            colorHex: payload.colorHex,
            sourceAppBundle: payload.sourceAppBundle,
            sourceAppName: payload.sourceAppName,
            sourceURL: payload.sourceURL,
            createdAt: now,
            lastCopiedAt: now,
            isPinned: false,
            // Password-kind entries are masked by the "Mask passwords" setting at display time;
            // isMasked is reserved for content that must stay masked (sensitive apps / concealed).
            isMasked: masked || payload.isConcealed,
            ocrText: nil
        )
        do {
            return try insertItem(item)
        } catch {
            if let imagePath { removeImageIfUnreferenced(imagePath) }
            throw error
        }
    }

    // MARK: - Folders

    private func ensureFavoritesFolder() throws {
        let stmt = try db.prepare("SELECT id FROM folders WHERE kind='favorites' LIMIT 1")
        if stmt.step() { return }
        let insert = try db.prepare("INSERT INTO folders (name, sort_order, kind) VALUES ('Favorites', 0, 'favorites')")
        try insert.execute()
    }

    public func favoritesFolderID() throws -> Int64 {
        let stmt = try db.prepare("SELECT id FROM folders WHERE kind='favorites' LIMIT 1")
        if stmt.step() { return stmt.columnInt(0) }
        try ensureFavoritesFolder()
        return try favoritesFolderID()
    }

    public func folders() throws -> [Folder] {
        let stmt = try db.prepare("SELECT id, name, sort_order, shortcut, kind FROM folders ORDER BY sort_order ASC, id ASC")
        var result: [Folder] = []
        while stmt.step() {
            result.append(Folder(
                id: stmt.columnInt(0),
                name: stmt.columnText(1) ?? "",
                sortOrder: Int(stmt.columnInt(2)),
                shortcut: stmt.columnText(3),
                kind: stmt.columnText(4) ?? "custom"
            ))
        }
        return result
    }

    @discardableResult
    public func createFolder(name: String) throws -> Folder {
        let maxOrder = try folders().map(\.sortOrder).max() ?? 0
        let stmt = try db.prepare("INSERT INTO folders (name, sort_order, kind) VALUES (?, ?, 'custom')")
        stmt.bindAll([name, maxOrder + 1])
        try stmt.execute()
        return Folder(id: db.lastInsertRowID, name: name, sortOrder: maxOrder + 1, kind: "custom")
    }

    public func renameFolder(id: Int64, name: String) throws {
        let stmt = try db.prepare("UPDATE folders SET name=? WHERE id=?")
        stmt.bindAll([name, id])
        try stmt.execute()
    }

    public func setFolderShortcut(id: Int64, shortcut: String?) throws {
        let stmt = try db.prepare("UPDATE folders SET shortcut=? WHERE id=?")
        stmt.bindAll([shortcut, id])
        try stmt.execute()
    }

    public func deleteFolder(id: Int64) throws {
        let kindStmt = try db.prepare("SELECT kind FROM folders WHERE id=?")
        kindStmt.bind(1, id)
        if kindStmt.step(), kindStmt.columnText(0) == "favorites" {
            throw StorageError.sql("cannot delete the built-in favorites folder")
        }
        try db.transaction {
            let del = try db.prepare("DELETE FROM snippets WHERE folder_id=?")
            del.bind(1, id)
            try del.execute()
            let stmt = try db.prepare("DELETE FROM folders WHERE id=? AND kind!='favorites'")
            stmt.bind(1, id)
            try stmt.execute()
        }
    }

    public func reorderFolders(ids: [Int64]) throws {
        try db.transaction {
            for (index, id) in ids.enumerated() {
                let stmt = try db.prepare("UPDATE folders SET sort_order=? WHERE id=?")
                stmt.bindAll([index, id])
                try stmt.execute()
            }
        }
    }

    // MARK: - Snippets

    public func snippets(folderID: Int64) throws -> [Snippet] {
        let stmt = try db.prepare("SELECT id, folder_id, name, text, kind, sort_order, created_at, updated_at FROM snippets WHERE folder_id=? ORDER BY sort_order DESC, id DESC")
        stmt.bind(1, folderID)
        var result: [Snippet] = []
        while stmt.step() {
            result.append(Snippet(
                id: stmt.columnInt(0),
                folderID: stmt.columnInt(1),
                name: stmt.columnText(2),
                text: stmt.columnText(3) ?? "",
                kind: ContentKind(rawValue: stmt.columnText(4) ?? "plainText") ?? .plainText,
                sortOrder: Int(stmt.columnInt(5)),
                createdAt: Date(timeIntervalSince1970: stmt.columnDouble(6)),
                updatedAt: Date(timeIntervalSince1970: stmt.columnDouble(7))
            ))
        }
        return result
    }

    public func allSnippets() throws -> [Snippet] {
        let stmt = try db.prepare("SELECT id, folder_id, name, text, kind, sort_order, created_at, updated_at FROM snippets ORDER BY folder_id ASC, sort_order DESC, id DESC")
        var result: [Snippet] = []
        while stmt.step() {
            result.append(Snippet(
                id: stmt.columnInt(0),
                folderID: stmt.columnInt(1),
                name: stmt.columnText(2),
                text: stmt.columnText(3) ?? "",
                kind: ContentKind(rawValue: stmt.columnText(4) ?? "plainText") ?? .plainText,
                sortOrder: Int(stmt.columnInt(5)),
                createdAt: Date(timeIntervalSince1970: stmt.columnDouble(6)),
                updatedAt: Date(timeIntervalSince1970: stmt.columnDouble(7))
            ))
        }
        return result
    }

    @discardableResult
    public func addSnippet(folderID: Int64, name: String? = nil, text: String, kind: ContentKind? = nil) throws -> Snippet {
        let now = Date()
        let order = (try snippets(folderID: folderID).map(\.sortOrder).max() ?? -1) + 1
        let resolvedKind = kind ?? ContentClassifier.classifyText(text)
        let stmt = try db.prepare("INSERT INTO snippets (folder_id, name, text, kind, sort_order, created_at, updated_at) VALUES (?,?,?,?,?,?,?)")
        stmt.bindAll([folderID, name, text, resolvedKind.rawValue, order, now.timeIntervalSince1970, now.timeIntervalSince1970])
        try stmt.execute()
        return Snippet(id: db.lastInsertRowID, folderID: folderID, name: name, text: text, kind: resolvedKind, sortOrder: order, createdAt: now, updatedAt: now)
    }

    public func updateSnippet(_ snippet: Snippet) throws {
        let stmt = try db.prepare("UPDATE snippets SET folder_id=?, name=?, text=?, kind=?, sort_order=?, updated_at=? WHERE id=?")
        stmt.bindAll([
            snippet.folderID, snippet.name, snippet.text, snippet.kind.rawValue,
            snippet.sortOrder, Date().timeIntervalSince1970, snippet.id,
        ])
        try stmt.execute()
    }

    public func deleteSnippet(id: Int64) throws {
        let stmt = try db.prepare("DELETE FROM snippets WHERE id=?")
        stmt.bind(1, id)
        try stmt.execute()
    }

    public func reorderSnippets(ids: [Int64]) throws {
        try db.transaction {
            for (index, id) in ids.enumerated() {
                let stmt = try db.prepare("UPDATE snippets SET sort_order=? WHERE id=?")
                stmt.bindAll([ids.count - 1 - index, id])
                try stmt.execute()
            }
        }
    }

    public func snippetCount(folderID: Int64) throws -> Int {
        let stmt = try db.prepare("SELECT COUNT(*) FROM snippets WHERE folder_id=?")
        stmt.bind(1, folderID)
        return stmt.step() ? Int(stmt.columnInt(0)) : 0
    }

    // MARK: - Notes

    private func readNote(_ s: SQLiteStatement) -> Note {
        Note(
            id: s.columnInt(0),
            title: s.columnText(1) ?? "",
            content: s.columnText(2) ?? "",
            createdAt: Date(timeIntervalSince1970: s.columnDouble(3)),
            updatedAt: Date(timeIntervalSince1970: s.columnDouble(4)),
            isPinned: s.columnInt(5) != 0,
            sortOrder: Int(s.columnInt(6))
        )
    }

    public func notes(orderByRecent: Bool = false) throws -> [Note] {
        let order = orderByRecent ? "updated_at DESC" : "sort_order ASC, id ASC"
        let stmt = try db.prepare("SELECT id, title, content, created_at, updated_at, is_pinned, sort_order FROM notes ORDER BY \(order)")
        var result: [Note] = []
        while stmt.step() { result.append(readNote(stmt)) }
        return result
    }

    public func note(id: Int64) throws -> Note? {
        let stmt = try db.prepare("SELECT id, title, content, created_at, updated_at, is_pinned, sort_order FROM notes WHERE id=?")
        stmt.bind(1, id)
        return stmt.step() ? readNote(stmt) : nil
    }

    @discardableResult
    public func addNote(title: String = "", content: String = "") throws -> Note {
        let now = Date()
        let order = (try notes().map(\.sortOrder).max() ?? -1) + 1
        let stmt = try db.prepare("INSERT INTO notes (title, content, created_at, updated_at, is_pinned, sort_order) VALUES (?,?,?,?,0,?)")
        stmt.bindAll([title, content, now.timeIntervalSince1970, now.timeIntervalSince1970, order])
        try stmt.execute()
        return Note(id: db.lastInsertRowID, title: title, content: content, createdAt: now, updatedAt: now, isPinned: false, sortOrder: order)
    }

    public func updateNote(_ note: Note) throws {
        let stmt = try db.prepare("UPDATE notes SET title=?, content=?, updated_at=?, is_pinned=?, sort_order=? WHERE id=?")
        stmt.bindAll([
            note.title, note.content, Date().timeIntervalSince1970,
            note.isPinned ? 1 : 0, note.sortOrder, note.id,
        ])
        try stmt.execute()
    }

    public func deleteNote(id: Int64) throws {
        let stmt = try db.prepare("DELETE FROM notes WHERE id=?")
        stmt.bind(1, id)
        try stmt.execute()
    }

    // MARK: - Stacks

    private func readStack(_ s: SQLiteStatement) -> StackRecord {
        var entries: [ClipItem] = []
        if let json = s.columnText(6), let data = json.data(using: .utf8) {
            entries = (try? JSONDecoder().decode([ClipItem].self, from: data)) ?? []
        }
        return StackRecord(
            id: s.columnInt(0),
            name: s.columnText(1),
            createdAt: Date(timeIntervalSince1970: s.columnDouble(2)),
            updatedAt: Date(timeIntervalSince1970: s.columnDouble(3)),
            afterAction: AfterAction.from(storageValue: s.columnText(4) ?? "none"),
            isSaved: s.columnInt(5) != 0,
            entries: entries
        )
    }

    public func stacks() throws -> [StackRecord] {
        let stmt = try db.prepare("SELECT id, name, created_at, updated_at, after_action, is_saved, entries_json FROM stacks ORDER BY updated_at DESC")
        var result: [StackRecord] = []
        while stmt.step() { result.append(readStack(stmt)) }
        return result
    }

    public func stack(id: Int64) throws -> StackRecord? {
        let stmt = try db.prepare("SELECT id, name, created_at, updated_at, after_action, is_saved, entries_json FROM stacks WHERE id=?")
        stmt.bind(1, id)
        return stmt.step() ? readStack(stmt) : nil
    }

    @discardableResult
    public func createStack(name: String? = nil, isSaved: Bool = false, entries: [ClipItem] = [], afterAction: AfterAction = .none) throws -> StackRecord {
        let now = Date()
        let json = String(data: (try JSONEncoder().encode(entries)), encoding: .utf8) ?? "[]"
        let stmt = try db.prepare("INSERT INTO stacks (name, created_at, updated_at, after_action, is_saved, entries_json) VALUES (?,?,?,?,?,?)")
        stmt.bindAll([name, now.timeIntervalSince1970, now.timeIntervalSince1970, afterAction.storageValue, isSaved ? 1 : 0, json])
        try stmt.execute()
        var rec = StackRecord(id: db.lastInsertRowID, name: name, createdAt: now, updatedAt: now, afterAction: afterAction, isSaved: isSaved, entries: entries)
        rec.id = db.lastInsertRowID
        return rec
    }

    public func updateStack(_ stack: StackRecord) throws {
        let oldPaths = Set(((try? self.stack(id: stack.id))?.entries ?? []).compactMap(\.imagePath))
        let json = String(data: (try JSONEncoder().encode(stack.entries)), encoding: .utf8) ?? "[]"
        let stmt = try db.prepare("UPDATE stacks SET name=?, updated_at=?, after_action=?, is_saved=?, entries_json=? WHERE id=?")
        stmt.bindAll([
            stack.name, Date().timeIntervalSince1970, stack.afterAction.storageValue,
            stack.isSaved ? 1 : 0, json, stack.id,
        ])
        try stmt.execute()
        let newPaths = Set(stack.entries.compactMap(\.imagePath))
        for path in oldPaths.subtracting(newPaths) {
            removeImageIfUnreferenced(path)
        }
    }

    public func deleteStack(id: Int64) throws {
        let oldPaths = Set(((try? self.stack(id: id))?.entries ?? []).compactMap(\.imagePath))
        let stmt = try db.prepare("DELETE FROM stacks WHERE id=?")
        stmt.bind(1, id)
        try stmt.execute()
        for path in oldPaths {
            removeImageIfUnreferenced(path)
        }
    }

    // MARK: - Custom transforms

    public func customTransforms() throws -> [CustomTransform] {
        let stmt = try db.prepare("SELECT payload FROM custom_transforms ORDER BY sort_order ASC")
        var result: [CustomTransform] = []
        let decoder = JSONDecoder()
        while stmt.step() {
            if let text = stmt.columnText(0), let data = text.data(using: .utf8),
               let t = try? decoder.decode(CustomTransform.self, from: data) {
                result.append(t)
            }
        }
        return result
    }

    public func saveCustomTransform(_ transform: CustomTransform) throws {
        let data = try JSONEncoder().encode(transform)
        guard let json = String(data: data, encoding: .utf8) else { throw StorageError.encode("custom transform") }
        let order = try customTransforms().count
        let stmt = try db.prepare("INSERT INTO custom_transforms (id, payload, sort_order) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload")
        stmt.bindAll([transform.id, json, order])
        try stmt.execute()
    }

    public func deleteCustomTransform(id: String) throws {
        let stmt = try db.prepare("DELETE FROM custom_transforms WHERE id=?")
        stmt.bind(1, id)
        try stmt.execute()
    }

    // MARK: - Stats

    public func incrementStat(_ key: String, by delta: Int = 1) throws {
        let stmt = try db.prepare("INSERT INTO stats (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = value + excluded.value")
        stmt.bindAll([key, delta])
        try stmt.execute()
    }

    public func stat(_ key: String) throws -> Int {
        let stmt = try db.prepare("SELECT value FROM stats WHERE key=?")
        stmt.bind(1, key)
        return stmt.step() ? Int(stmt.columnInt(0)) : 0
    }

    public func allStats() throws -> [String: Int] {
        let stmt = try db.prepare("SELECT key, value FROM stats")
        var result: [String: Int] = [:]
        while stmt.step() {
            if let key = stmt.columnText(0) { result[key] = Int(stmt.columnInt(1)) }
        }
        return result
    }
}
