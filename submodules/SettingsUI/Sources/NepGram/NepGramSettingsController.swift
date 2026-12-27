import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import ItemListUI
import AccountContext

/// NepGram's own toggles: the key they're stored under, their title and their default (`badges` on, the rest off).
/// Kept in `UserDefaults` so every part of the app (the chat list, the message handling) can read them without an
/// account-level settings round-trip.
public enum NepGramToggle: String, CaseIterable {
    case ghostMode = "nepgram.ghostMode"
    case ghostShowOnline = "nepgram.ghostShowOnline"
    case ghostSendRead = "nepgram.ghostSendRead"
    case ghostAskStories = "nepgram.ghostAskStories"
    case hideOnline = "nepgram.hideOnline"
    case antiDelete = "nepgram.antiDelete"
    case badges = "nepgram.badges"
    case roundIcon = "nepgram.roundIcon"
    case snow = "nepgram.snow"
    case autoBold = "nepgram.autoBold"
    case autoItalic = "nepgram.autoItalic"
    case localPremium = "nepgram.localPremium"

    public var title: String {
        switch self {
        case .ghostMode:
            return "Режим призрака"
        case .ghostShowOnline:
            return "Показывать «В сети»"
        case .ghostSendRead:
            return "Читать сообщения"
        case .ghostAskStories:
            return "Спрашивать просмотр историй"
        case .hideOnline:
            return "Скрыть «в сети»"
        case .antiDelete:
            return "Антиудаление"
        case .badges:
            return "Бейджи на иконке"
        case .roundIcon:
            return "Круглая иконка"
        case .snow:
            return "Снегопад"
        case .autoBold:
            return "Писать жирным"
        case .autoItalic:
            return "Писать курсивом"
        case .localPremium:
            return "Локальный Telegram Premium"
        }
    }

    /// The row's icon, generated from the NepGram round logo (`TelegramUI/Images.xcassets/NepGram/…`).
    public var iconName: String? {
        switch self {
        case .ghostMode:
            return "NepGram/GhostMode"
        case .ghostShowOnline, .ghostSendRead, .ghostAskStories:
            return "NepGram/GhostMode"
        case .hideOnline:
            return "NepGram/HideOnline"
        case .antiDelete:
            return "NepGram/AntiDelete"
        case .badges:
            return "NepGram/Badges"
        case .roundIcon:
            return "NepGram/RoundIcon"
        case .snow:
            return "NepGram/Snow"
        case .autoBold, .autoItalic:
            return "NepGram/RoundIcon"
        case .localPremium:
            return "NepGram/Badges"
        }
    }

    /// What the toggle reads as before it's ever set.
    public var defaultValue: Bool {
        switch self {
        case .badges:
            return true
        default:
            return false
        }
    }

    public static func read(_ toggle: NepGramToggle) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: toggle.rawValue) == nil {
            return toggle.defaultValue
        }
        return defaults.bool(forKey: toggle.rawValue)
    }

    public static func write(_ toggle: NepGramToggle, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: toggle.rawValue)
    }

    /// The whole current state, for the screens that read several toggles at once.
    public static var currentValues: [NepGramToggle: Bool] {
        var values: [NepGramToggle: Bool] = [:]
        for toggle in NepGramToggle.allCases {
            values[toggle] = read(toggle)
        }
        return values
    }
}

private final class NepGramSettingsControllerArguments {
    let update: (NepGramToggle, Bool) -> Void
    let cycleSnowSpeed: () -> Void
    let cycleSnowShape: () -> Void
    let cycleSnowEmoji: () -> Void
    let openUrl: (String) -> Void

    init(update: @escaping (NepGramToggle, Bool) -> Void, cycleSnowSpeed: @escaping () -> Void, cycleSnowShape: @escaping () -> Void, cycleSnowEmoji: @escaping () -> Void, openUrl: @escaping (String) -> Void) {
        self.update = update
        self.cycleSnowSpeed = cycleSnowSpeed
        self.cycleSnowShape = cycleSnowShape
        self.cycleSnowEmoji = cycleSnowEmoji
        self.openUrl = openUrl
    }
}

private enum NepGramSettingsSection: Int32 {
    case main
}

private enum NepGramSettingsControllerEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case toggle(PresentationTheme, NepGramToggle, Bool, Int32)
    case snowControl(PresentationTheme, String, String, Int32, () -> Void)
    case link(PresentationTheme, String, String, Int32)
    case historyEntry(PresentationTheme, String, String, Int32)
    case footer(PresentationTheme, String)

    var section: ItemListSectionId {
        return NepGramSettingsSection.main.rawValue
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .toggle(_, _, _, index):
            return 1 + index
        case let .snowControl(_, _, _, index, _):
            return 300 + index
        case let .link(_, _, _, index):
            return 500 + index
        case let .historyEntry(_, _, _, index):
            return 100 + index
        case .footer:
            return 1000
        }
    }

    static func ==(lhs: NepGramSettingsControllerEntry, rhs: NepGramSettingsControllerEntry) -> Bool {
        switch lhs {
        case let .header(lhsTheme, lhsText):
            if case let .header(rhsTheme, rhsText) = rhs, lhsTheme === rhsTheme, lhsText == rhsText {
                return true
            } else {
                return false
            }
        case let .toggle(lhsTheme, lhsToggle, lhsValue, lhsIndex):
            if case let .toggle(rhsTheme, rhsToggle, rhsValue, rhsIndex) = rhs, lhsTheme === rhsTheme, lhsToggle == rhsToggle, lhsValue == rhsValue, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .snowControl(lhsTheme, lhsTitle, lhsValue, lhsIndex, _):
            if case let .snowControl(rhsTheme, rhsTitle, rhsValue, rhsIndex, _) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsValue == rhsValue, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .link(lhsTheme, lhsTitle, lhsValue, lhsIndex):
            if case let .link(rhsTheme, rhsTitle, rhsValue, rhsIndex) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsValue == rhsValue, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .historyEntry(lhsTheme, lhsDate, lhsText, lhsIndex):
            if case let .historyEntry(rhsTheme, rhsDate, rhsText, rhsIndex) = rhs, lhsTheme === rhsTheme, lhsDate == rhsDate, lhsText == rhsText, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .footer(lhsTheme, lhsText):
            if case let .footer(rhsTheme, rhsText) = rhs, lhsTheme === rhsTheme, lhsText == rhsText {
                return true
            } else {
                return false
            }
        }
    }

    static func <(lhs: NepGramSettingsControllerEntry, rhs: NepGramSettingsControllerEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! NepGramSettingsControllerArguments
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(_, toggle, value, _):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: toggle.iconName.flatMap { UIImage(bundleImageName: $0) }, title: toggle.title, value: value, sectionId: self.section, style: .blocks, updated: { updated in
                arguments.update(toggle, updated)
            })
        case let .snowControl(_, title, value, _, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "\(title): \(value)", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                action()
            })
        case let .link(_, title, value, _):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "\(title): \(value)", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.openUrl(value)
            })
        case let .historyEntry(_, date, text, _):
            return ItemListTextItem(presentationData: presentationData, text: .plain("\(date)\n\(text)"), sectionId: self.section, style: .blocks)
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section, style: .blocks)
        }
    }
}

private func nepGramSettingsEntries(presentationData: PresentationData, settings: [NepGramToggle: Bool], refresh: @escaping () -> Void) -> [NepGramSettingsControllerEntry] {
    var entries: [NepGramSettingsControllerEntry] = []
    var index: Int32 = 0

    // «Режим призрака» — privacy and anti-delete (AyuGram's ghost/spy sections merged).
    entries.append(.header(presentationData.theme, "Режим призрака"))
    for toggle in [NepGramToggle.ghostMode, .ghostShowOnline, .ghostSendRead, .ghostAskStories, .hideOnline, .antiDelete] {
        entries.append(.toggle(presentationData.theme, toggle, settings[toggle] ?? toggle.defaultValue, index))
        index += 1
    }

    // «Настройка чатов» — how outgoing messages are written and what is shown.
    entries.append(.header(presentationData.theme, "Настройка чатов"))
    for toggle in [NepGramToggle.autoBold, .autoItalic, .localPremium] {
        entries.append(.toggle(presentationData.theme, toggle, settings[toggle] ?? toggle.defaultValue, index))
        index += 1
    }

    // «Снегопад» — the effect plus its controls (speed, what falls).
    entries.append(.header(presentationData.theme, "Снегопад"))
    entries.append(.toggle(presentationData.theme, .snow, settings[.snow] ?? NepGramToggle.snow.defaultValue, index))
    index += 1
    entries.append(.snowControl(presentationData.theme, "Скорость", String(format: "%.1f×", NepGramSnowOverlay.speed), index, {
        let speeds: [Double] = [0.5, 1.0, 1.5, 2.0, 3.0]
        let current = NepGramSnowOverlay.speed
        let next = speeds[(speeds.firstIndex(where: { abs($0 - current) < 0.01 }).map { $0 + 1 } ?? 0) % speeds.count]
        UserDefaults.standard.set(next, forKey: "nepgram.snowSpeed")
        NepGramSnowOverlay.shared.reconfigure()
        refresh()
    }))
    index += 1
    let shapeTitle: String
    switch NepGramSnowOverlay.shape {
    case .flake: shapeTitle = "Снежинка"
    case .emoji: shapeTitle = "Эмодзи"
    case .photo: shapeTitle = "Фото"
    }
    entries.append(.snowControl(presentationData.theme, "Что падает", shapeTitle, index, {
        let order: [NepGramSnowOverlay.Shape] = [.flake, .emoji, .photo]
        let current = NepGramSnowOverlay.shape
        let next = order[(order.firstIndex(of: current).map { $0 + 1 } ?? 0) % order.count]
        UserDefaults.standard.set(next.rawValue, forKey: "nepgram.snowShape")
        NepGramSnowOverlay.shared.reconfigure()
        refresh()
    }))
    index += 1
    entries.append(.snowControl(presentationData.theme, "Эмодзи", NepGramSnowOverlay.emoji, index, {
        let emojis = ["❄️", "⭐", "🌙", "❤️", "🔥", "🍀", "🎈", "😊"]
        let current = NepGramSnowOverlay.emoji
        let next = emojis[(emojis.firstIndex(of: current).map { $0 + 1 } ?? 0) % emojis.count]
        UserDefaults.standard.set(next, forKey: "nepgram.snowEmoji")
        NepGramSnowOverlay.shared.reconfigure()
        refresh()
    }))
    index += 1

    // «Оформление» — icon and badges.
    entries.append(.header(presentationData.theme, "Оформление"))
    for toggle in [NepGramToggle.badges, .roundIcon] {
        entries.append(.toggle(presentationData.theme, toggle, settings[toggle] ?? toggle.defaultValue, index))
        index += 1
    }

    // «Ссылки» — tap opens inside Telegram.
    entries.append(.header(presentationData.theme, "Ссылки"))
    entries.append(.link(presentationData.theme, "Канал", "t.me/NepTun_Apps", 0))
    entries.append(.link(presentationData.theme, "Телефон", "+1003796975508", 1))
    entries.append(.link(presentationData.theme, "Дата-центр", "DC2, Amsterdam, NL", 2))

    entries.append(.footer(presentationData.theme, "Режим призрака прячет время последнего появления («в сети») и не даёт отправлять индикатор набора. Антиудаление сохраняет удаляемые сообщения — на них можно ответить с цитатой, а история правок открывается из меню сообщения («Список»)."))

    return entries
}

/// The presence (last seen) privacy the ghost and "hide online" toggles ask for: with either on, nobody sees the
/// account's last seen; with both off, everyone does again (the usual default — a custom list set in Privacy and
/// Security is not restored).
private func applyNepGramPresencePrivacy(context: AccountContext) {
    let hide = NepGramToggle.read(.ghostMode) || NepGramToggle.read(.hideOnline)
    let settings: SelectivePrivacySettings
    if hide {
        settings = .disableEveryone(enableFor: [:], enableForCloseFriends: false, enableForPremium: false, enableForBots: false)
    } else {
        settings = .enableEveryone(disableFor: [:])
    }
    let _ = context.engine.privacy.updateSelectiveAccountPrivacySettings(type: .presence, settings: settings).start()
}

public func nepGramSettingsController(context: AccountContext) -> ViewController {
    var currentSettings = NepGramToggle.currentValues
    let settingsPromise = ValuePromise(currentSettings, ignoreRepeated: true)

    // Re-renders the list after the snow controls rewrite their UserDefaults values (they read straight
    // from NepGramSnowOverlay when building the entries).
    var refreshList: (() -> Void)?
    let requestRefresh: () -> Void = {
        refreshList?()
    }

    let arguments = NepGramSettingsControllerArguments(update: { toggle, value in
        NepGramToggle.write(toggle, value)
        var updatedSettings = currentSettings
        updatedSettings[toggle] = value
        currentSettings = updatedSettings
        settingsPromise.set(updatedSettings)
        if toggle == .ghostMode || toggle == .hideOnline || toggle == .ghostShowOnline || toggle == .ghostSendRead || toggle == .ghostAskStories {
            applyNepGramPresencePrivacy(context: context)
        }
        if toggle == .snow {
            NepGramSnowOverlay.shared.sync()
        }
    }, cycleSnowSpeed: requestRefresh, cycleSnowShape: requestRefresh, cycleSnowEmoji: requestRefresh, openUrl: { value in
        // Phone numbers and the DC string are informational — copied to the clipboard, not opened.
        if value.hasPrefix("+") || value.contains("Amsterdam") {
            UIPasteboard.general.string = value
            return
        }
        var url = value
        if !url.contains("://") {
            url = "https://" + url
        }
        context.sharedContext.applicationBindings.openUrl(url)
    })

    let signal = combineLatest(context.sharedContext.presentationData, settingsPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("NepGram Настройка"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: nepGramSettingsEntries(presentationData: presentationData, settings: settings, refresh: requestRefresh), style: .blocks, animateChanges: false)

        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    refreshList = { [weak controller] in
        currentSettings = NepGramToggle.currentValues
        settingsPromise.set(currentSettings)
        NepGramSnowOverlay.shared.reconfigure()
        _ = controller
    }

    return controller
}

// История правок вынесена из настроек: открывается долгим нажатием на сообщение → «Посмотреть список изменений».

/// Список прежних текстов одного сообщения (или всех, если `messageId` не задан).
public func nepGramEditHistoryController(context: AccountContext, peerId: Int64? = nil, messageId: Int32? = nil) -> ViewController {
    let arguments = NepGramSettingsControllerArguments(update: { _, _ in }, cycleSnowSpeed: {}, cycleSnowShape: {}, cycleSnowEmoji: {}, openUrl: { _ in })

    let signal = context.sharedContext.presentationData
    |> deliverOnMainQueue
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Список"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))

        var entries: [NepGramSettingsControllerEntry] = []
        entries.append(.header(presentationData.theme, "Список"))
        let stored = NepGramEditHistory.entries.filter { entry in
            if let peerId, entry.peerId != peerId {
                return false
            }
            if let messageId, entry.messageId != messageId {
                return false
            }
            return true
        }
        if stored.isEmpty {
            entries.append(.footer(presentationData.theme, "Пока пусто. Отредактируйте сообщение — его прежний текст появится здесь."))
        }
        // `stored` is newest-first: the top card is the latest version, the bottom one is the original.
        for (index, entry) in stored.enumerated() {
            let date = stringForMediumDate(timestamp: entry.date, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, withTime: true)
            let label: String
            if index == 0 {
                label = "Текущая версия · \(date)"
            } else if index == stored.count - 1 {
                label = "Оригинал · \(date)"
            } else {
                label = "Правка · \(date)"
            }
            entries.append(.historyEntry(presentationData.theme, label, entry.text, Int32(index)))
        }

        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)

        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
