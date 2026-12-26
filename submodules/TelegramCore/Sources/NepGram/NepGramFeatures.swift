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

    /// The previous texts of edited messages are kept (`NepGramEditHistory`). The settings screen no longer has a
    /// toggle for it — the list is opened from a message's context menu — so the flag is left for compatibility.
    public static var editHistory: Bool {
        return bool(forKey: "nepgram.editHistory")
    }

    /// The visibility settings that make the account look idle (last seen, read receipts, typing).
    public static var ghostMode: Bool {
        return bool(forKey: "nepgram.ghostMode")
    }

    // MARK: - Ghost refinements (the "Режим призрака" sub-toggles)

    /// When on, the ghost still shows "online" (an exception the user can grant). Off by default, so the
    /// ghost actually looks offline the moment the mode is enabled.
    public static var ghostShowOnline: Bool {
        return bool(forKey: "nepgram.ghostShowOnline")
    }

    /// When on, the ghost still sends read receipts (the second checkmark). Off by default, so messages the
    /// ghost opens never get marked read to the sender.
    public static var ghostSendRead: Bool {
        return bool(forKey: "nepgram.ghostSendRead")
    }

    /// When on, opening a story while in ghost mode asks first (AyuGram's "Спрашивать просмотр историй").
    public static var ghostAskStories: Bool {
        return bool(forKey: "nepgram.ghostAskStories")
    }

    /// Hide the account's "online" presence (used by the presence manager).
    public static var suppressOnline: Bool {
        return ghostMode && !ghostShowOnline
    }

    /// Do not push read receipts to the server — the sender keeps a single checkmark (used by read-state sync).
    public static var suppressReadReceipts: Bool {
        return ghostMode && !ghostSendRead
    }

    /// A purely cosmetic, client-side Telegram Premium badge (the server still enforces real premium limits).
    public static var localPremium: Bool {
        return bool(forKey: "nepgram.localPremium")
    }

    private static func bool(forKey key: String) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            return false
        }
        return defaults.bool(forKey: key)
    }
}

/// The texts messages had before their latest edit, kept locally: the server only
/// keeps an edit long enough to reconcile an in-flight fetch (`Transaction.recordMessageEdit`), so this is what the
/// message context menu's "Посмотреть список изменений" lists.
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
    /// the message (an edit replayed twice). Always on — the settings screen has no toggle for it any more, the list
    /// is opened from the message's context menu.
    public static func record(messageId: MessageId, previousText: String?, date: Int32) {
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

/// Messages the server asked to delete while anti-delete was on. They stay stored, so without a mark a kept
/// deletion reads as an ordinary message: the bubble looks these up to draw itself half-transparent with a red bin.
public enum NepGramDeletedMarks {
    private static let storageKey = "nepgram.deletedMarks"
    /// Marks fall off once there are too many of them: a mark only matters while its message is still around.
    private static let maxEntries = 1000

    private static let lock = NSLock()
    private static var cache: Set<String>?

    private static func key(_ id: MessageId) -> String {
        return "\(id.peerId.toInt64())-\(id.id)"
    }

    public static func record(_ ids: [MessageId]) {
        guard !ids.isEmpty else {
            return
        }
        lock.lock()
        defer { lock.unlock() }
        let defaults = UserDefaults.standard
        var stored = defaults.stringArray(forKey: storageKey) ?? []
        var set = Set(stored)
        for id in ids {
            set.insert(key(id))
        }
        stored = Array(set)
        if stored.count > maxEntries {
            stored.removeFirst(stored.count - maxEntries)
        }
        defaults.set(stored, forKey: storageKey)
        cache = Set(stored)
    }

    public static func contains(_ id: MessageId) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let cache {
            return cache.contains(key(id))
        }
        let set = Set(UserDefaults.standard.stringArray(forKey: storageKey) ?? [])
        cache = set
        return set.contains(key(id))
    }
}
