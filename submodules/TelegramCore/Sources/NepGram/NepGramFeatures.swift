import Foundation
import Postbox

/// NepGram's own feature flags and their local storage, kept in `UserDefaults` under the same keys the NepGram
/// settings screen (`SettingsUI/NepGram/NepGramSettingsController.swift`) writes, so the core reads what the screen
/// toggles without any account-level round-trip.
public enum NepGramFeatures {
    /// The server's deletions are not applied: the messages stay on this device.
    public static var antiDelete: Bool {
        return bool(forKey: "nepgram.antiDelete")
    }

    /// The previous texts of edited messages are kept (`NepGramEditHistory`).
    public static var editHistory: Bool {
        return bool(forKey: "nepgram.editHistory")
    }

    /// The visibility settings that make the account look idle (last seen, read receipts, typing).
    public static var ghostMode: Bool {
        return bool(forKey: "nepgram.ghostMode")
    }

    private static func bool(forKey key: String) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return false
        }
        return defaults.bool(forKey: key)
    }
}

/// The texts messages had before their latest edit, kept locally while `nepgram.editHistory` is on: the server only
/// keeps an edit long enough to reconcile an in-flight fetch (`Transaction.recordMessageEdit`), so this is what the
/// settings screen's history lists.
public enum NepGramEditHistory {
    public struct Entry: Codable, Equatable {
        public var peerId: Int64
        public var messageId: Int32
        /// The moment the edit was applied (the previous message's timestamp is not the edit's).
        public var date: Int32
        public var text: String
    }

    private static let storageKey = "nepgram.editHistory.entries"
    /// Older entries fall off: the list is a glance at recent edits, not an archive.
    private static let maxEntries = 500

    /// The stored entries, newest first.
    public static var entries: [Entry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else {
            return []
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return Array(entries.reversed())
    }

    /// Keeps `previousText` as the pre-edit text of `messageId`, unless it is empty or already the newest entry for
    /// the message (an edit replayed twice).
    public static func record(messageId: MessageId, previousText: String?, date: Int32) {
        guard NepGramFeatures.editHistory else {
            return
        }
        guard let previousText, !previousText.isEmpty else {
            return
        }
        let defaults = UserDefaults.standard
        var entries: [Entry] = []
        if let data = defaults.data(forKey: storageKey) {
            entries = (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
        }
        let entry = Entry(peerId: messageId.peerId.toInt64(), messageId: messageId.id, date: date, text: previousText)
        if let last = entries.last, last.peerId == entry.peerId, last.messageId == entry.messageId, last.text == entry.text {
            return
        }
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
