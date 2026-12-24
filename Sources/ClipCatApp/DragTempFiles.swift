// SPDX-License-Identifier: MIT
import AppKit
import Foundation

/// Creates short-lived, uniquely named PNG files for dragging images out to Finder / other apps.
enum DragTempFiles {
    private static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("SmartPasteDrag", isDirectory: true)
    }

    /// Returns PNG bytes, converting TIFF/other image data when needed so `.png` is never a lie.
    static func pngData(from data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        if data.count >= pngMagic.count, Array(data.prefix(pngMagic.count)) == pngMagic {
            return data
        }
        if let rep = NSBitmapImageRep(data: data),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        if let image = NSImage(data: data), let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
    }

    static func exportImage(from source: URL) -> URL? {
        guard let raw = try? Data(contentsOf: source), let data = pngData(from: raw) else { return nil }
        let fm = FileManager.default
        let dir = directory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        cleanupOldFiles(in: dir)
        let name = "SmartPaste Image-\(UUID().uuidString.prefix(8)).png"
        let dest = dir.appendingPathComponent(name)
        do {
            try data.write(to: dest, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
            return dest
        } catch {
            return nil
        }
    }

    private static func cleanupOldFiles(in dir: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if date < cutoff { try? fm.removeItem(at: file) }
        }
    }

    /// Removes previous drag exports (called at launch and when the app quits),
    /// including the legacy folder left by builds before the SmartPaste rename.
    static func cleanupAll() {
        let fm = FileManager.default
        try? fm.removeItem(at: directory)
        let legacy = fm.temporaryDirectory.appendingPathComponent("ClipCatDrag", isDirectory: true)
        try? fm.removeItem(at: legacy)
    }
}
