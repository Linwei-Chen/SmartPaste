// SPDX-License-Identifier: MIT
import Foundation

/// Queue semantics for the Stack: paste entries one after another in order.
public struct StackEngine: Sendable, Equatable {
    public var entries: [ClipItem]
    public var cursor: Int

    public init(entries: [ClipItem] = [], cursor: Int = 0) {
        self.entries = entries
        self.cursor = cursor
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var remaining: Int { max(0, entries.count - cursor) }
    public var nextItem: ClipItem? {
        guard cursor >= 0 && cursor < entries.count else { return nil }
        return entries[cursor]
    }

    public mutating func add(_ item: ClipItem) {
        entries.append(item)
    }

    /// Returns the next item and advances the cursor.
    public mutating func popNext() -> ClipItem? {
        guard let item = nextItem else { return nil }
        cursor += 1
        return item
    }

    /// Returns the next item without consuming it.
    public func peek() -> ClipItem? {
        nextItem
    }

    public mutating func reset() {
        cursor = 0
    }

    public mutating func remove(at index: Int) {
        guard entries.indices.contains(index) else { return }
        entries.remove(at: index)
        if index < cursor { cursor -= 1 }
        if cursor > entries.count { cursor = entries.count }
    }

    public mutating func move(from: Int, to: Int) {
        guard entries.indices.contains(from), entries.indices.contains(to), from != to else { return }
        let item = entries.remove(at: from)
        entries.insert(item, at: to)
        if cursor == from {
            cursor = to
        } else if from < cursor && to >= cursor {
            cursor -= 1
        } else if from > cursor && to <= cursor {
            cursor += 1
        }
    }

    public var finished: Bool {
        cursor >= entries.count
    }
}
