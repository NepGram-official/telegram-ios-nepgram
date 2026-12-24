import Foundation
import UIKit
import Display
import SwiftSignalKit
import Postbox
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
    case hideOnline = "nepgram.hideOnline"
    case antiDelete = "nepgram.antiDelete"
    case badges = "nepgram.badges"
    case roundIcon = "nepgram.roundIcon"
    case snow = "nepgram.snow"

    public var title: String {
        switch self {
        case .ghostMode:
            return "Режим призрака"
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
        }
    }

    /// The row's icon, generated from the NepGram round logo (`TelegramUI/Images.xcassets/NepGram/…`).
    public var iconName: String? {
        switch self {
        case .ghostMode:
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

    init(update: @escaping (NepGramToggle, Bool) -> Void) {
        self.update = update
    }
}

private enum NepGramSettingsSection: Int32 {
    case main
}

private enum NepGramSettingsControllerEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case toggle(PresentationTheme, NepGramToggle, Bool, Int32)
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
        case let .link(_, title, value, _):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "\(title): \(value)", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                UIPasteboard.general.string = value
            })
        case let .historyEntry(_, date, text, _):
            return ItemListTextItem(presentationData: presentationData, text: .plain("\(date)\n\(text)"), sectionId: self.section, style: .blocks)
        case let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section, style: .blocks)
        }
    }
}

private func nepGramSettingsEntries(presentationData: PresentationData, settings: [NepGramToggle: Bool]) -> [NepGramSettingsControllerEntry] {
    var entries: [NepGramSettingsControllerEntry] = []

    entries.append(.header(presentationData.theme, "NepGram"))
    for (index, toggle) in NepGramToggle.allCases.enumerated() {
        entries.append(.toggle(presentationData.theme, toggle, settings[toggle] ?? toggle.defaultValue, Int32(index)))
    }
    entries.append(.header(presentationData.theme, "Ссылки"))
    entries.append(.link(presentationData.theme, "Канал", "t.me/NepTun_Apps", 0))
    entries.append(.link(presentationData.theme, "Телефон", "+1003796975508", 1))
    entries.append(.link(presentationData.theme, "ID", "+1003796975508", 2))
    entries.append(.link(presentationData.theme, "Дата-центр", "DC2, Amsterdam, NL", 3))
    entries.append(.footer(presentationData.theme, "Режим призрака прячет время последнего появления (значит «в сети») и не даёт отправлять индикатор набора. Антиудаление не даёт собеседникам удалять отправленные вам сообщения, а история правок сохраняет прежние тексты сообщений — нажмите на сообщение и выберите «Посмотреть список изменений»."))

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

    let arguments = NepGramSettingsControllerArguments(update: { toggle, value in
        NepGramToggle.write(toggle, value)
        var updatedSettings = currentSettings
        updatedSettings[toggle] = value
        currentSettings = updatedSettings
        settingsPromise.set(updatedSettings)
        if toggle == .ghostMode || toggle == .hideOnline {
            applyNepGramPresencePrivacy(context: context)
        }
        if toggle == .snow {
            NepGramSnowOverlay.shared.sync()
        }
    })

    let signal = combineLatest(context.sharedContext.presentationData, settingsPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("NepGram Настройка"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: nepGramSettingsEntries(presentationData: presentationData, settings: settings), style: .blocks, animateChanges: false)

        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}

// История правок вынесена из настроек: открывается долгим нажатием на сообщение → «Посмотреть список изменений».

/// Список прежних текстов одного сообщения (или всех, если `messageId` не задан).
public func nepGramEditHistoryController(context: AccountContext, peerId: PeerId? = nil, messageId: Int32? = nil) -> ViewController {
    let arguments = NepGramSettingsControllerArguments(update: { _, _ in })

    let signal = context.sharedContext.presentationData
    |> deliverOnMainQueue
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Список изменений"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))

        var entries: [NepGramSettingsControllerEntry] = []
        entries.append(.header(presentationData.theme, "Список изменений"))
        let stored = NepGramEditHistory.entries.filter { entry in
            if let peerId, entry.peerId != peerId.toInt64() {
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
        for (index, entry) in stored.enumerated() {
            let date = stringForMediumDate(timestamp: entry.date, strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, withTime: true)
            entries.append(.historyEntry(presentationData.theme, date, entry.text, Int32(index)))
        }

        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)

        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
