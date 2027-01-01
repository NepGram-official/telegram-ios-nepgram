import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import TelegramUIPreferences
import ItemListUI
import AccountContext

/// NepGram's own toggles: the key they're stored under, their title and their default (`badges` on, the rest off).
/// Kept in `UserDefaults` so every part of the app (the chat list, the message handling, the composer's send path)
/// can read them without an account-level settings round-trip.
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
    case autoUnderline = "nepgram.autoUnderline"
    case autoStrike = "nepgram.autoStrike"
    case autoMono = "nepgram.autoMono"
    case autoSpoiler = "nepgram.autoSpoiler"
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
            return "Жирный"
        case .autoItalic:
            return "Курсив"
        case .autoUnderline:
            return "Подчёркнутый"
        case .autoStrike:
            return "Зачёркнутый"
        case .autoMono:
            return "Моношрифт"
        case .autoSpoiler:
            return "Спойлер"
        case .localPremium:
            return "Локальный Telegram Premium"
        }
    }

    /// The row's icon, generated from the NepGram round logo (`TelegramUI/Images.xcassets/NepGram/…`).
    public var iconName: String? {
        switch self {
        case .ghostMode, .ghostShowOnline, .ghostSendRead, .ghostAskStories:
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
        case .autoBold, .autoItalic, .autoUnderline, .autoStrike, .autoMono, .autoSpoiler:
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

    /// The formatting switches that can all be on at once (mono excluded — it replaces the font and
    /// therefore greys out the rest while it is on).
    public static let textFormattingToggles: [NepGramToggle] = [.autoBold, .autoItalic, .autoUnderline, .autoStrike, .autoSpoiler]
}

/// Keeps a weak pointer to the hosting list so the section buttons can push their sub-screens without
/// a retain cycle (the arguments live inside the controller's signal).
private final class NepGramPushBox {
    weak var controller: ItemListController?
}

final class NepGramSettingsControllerArguments {
    let update: (NepGramToggle, Bool) -> Void
    let updateBubble: (Bool) -> Void
    let push: (ViewController) -> Void
    let openUrl: (String) -> Void
    let refresh: () -> Void
    /// The hosting list — the presenter for the photo/sticker pickers.
    weak var presenter: UIViewController?

    init(
        update: @escaping (NepGramToggle, Bool) -> Void,
        updateBubble: @escaping (Bool) -> Void,
        push: @escaping (ViewController) -> Void,
        openUrl: @escaping (String) -> Void,
        refresh: @escaping () -> Void
    ) {
        self.update = update
        self.updateBubble = updateBubble
        self.push = push
        self.openUrl = openUrl
        self.refresh = refresh
    }
}

private enum NepGramSettingsSection: Int32 {
    case main
}

private enum NepGramSettingsControllerEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case toggle(PresentationTheme, NepGramToggle, Bool, Bool, Int32)
    case bubbleToggle(PresentationTheme, Bool, Int32)
    case disclosure(PresentationTheme, String, String, Int32, () -> Void)
    case slider(PresentationTheme, String, Double, Double, Double, String, Int32, (Double) -> Void)
    case action(PresentationTheme, String, Int32, () -> Void)
    case valueAction(PresentationTheme, String, String, Int32, () -> Void)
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
        case let .toggle(_, _, _, _, index):
            return 1 + index
        case let .bubbleToggle(_, _, index):
            return 40 + index
        case let .disclosure(_, _, _, index, _):
            return 60 + index
        case let .slider(_, _, _, _, _, _, index, _):
            return 80 + index
        case let .action(_, _, index, _):
            return 140 + index
        case let .valueAction(_, _, _, index, _):
            return 180 + index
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
        case let .toggle(lhsTheme, lhsToggle, lhsValue, lhsEnabled, lhsIndex):
            if case let .toggle(rhsTheme, rhsToggle, rhsValue, rhsEnabled, rhsIndex) = rhs, lhsTheme === rhsTheme, lhsToggle == rhsToggle, lhsValue == rhsValue, lhsEnabled == rhsEnabled, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .bubbleToggle(lhsTheme, lhsValue, lhsIndex):
            if case let .bubbleToggle(rhsTheme, rhsValue, rhsIndex) = rhs, lhsTheme === rhsTheme, lhsValue == rhsValue, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .disclosure(lhsTheme, lhsTitle, lhsLabel, lhsIndex, _):
            if case let .disclosure(rhsTheme, rhsTitle, rhsLabel, rhsIndex, _) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsLabel == rhsLabel, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .slider(lhsTheme, lhsTitle, lhsValue, lhsMin, lhsMax, lhsSuffix, lhsIndex, _):
            if case let .slider(rhsTheme, rhsTitle, rhsValue, rhsMin, rhsMax, rhsSuffix, rhsIndex, _) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsValue == rhsValue, lhsMin == rhsMin, lhsMax == rhsMax, lhsSuffix == rhsSuffix, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .action(lhsTheme, lhsTitle, lhsIndex, _):
            if case let .action(rhsTheme, rhsTitle, rhsIndex, _) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsIndex == rhsIndex {
                return true
            } else {
                return false
            }
        case let .valueAction(lhsTheme, lhsTitle, lhsValue, lhsIndex, _):
            if case let .valueAction(rhsTheme, rhsTitle, rhsValue, rhsIndex, _) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsValue == rhsValue, lhsIndex == rhsIndex {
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
        case let .toggle(_, toggle, value, enabled, _):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: toggle.iconName.flatMap { UIImage(bundleImageName: $0) }, title: toggle.title, value: value, enabled: enabled, sectionId: self.section, style: .blocks, updated: { updated in
                arguments.update(toggle, updated)
            })
        case let .bubbleToggle(_, value, _):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: UIImage(bundleImageName: "NepGram/RoundIcon"), title: "Круглые сообщения", value: value, sectionId: self.section, style: .blocks, updated: { updated in
                arguments.updateBubble(updated)
            })
        case let .disclosure(_, title, label, _, action):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                action()
            })
        case let .slider(_, title, value, minimumValue, maximumValue, suffix, _, updated):
            return NepGramSliderItem(presentationData: presentationData, title: title, value: value, minimumValue: minimumValue, maximumValue: maximumValue, valueSuffix: suffix, sectionId: self.section, updated: { updatedValue in
                updated(updatedValue)
            })
        case let .action(_, title, _, action):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                action()
            })
        case let .valueAction(_, title, value, _, action):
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

// MARK: - Section controller factory

/// Builds one ItemList screen (the root and each section sub-screen) with the shared NepGram
/// arguments: toggle writes, sub-screen pushes, URL opening and list refreshes.
private func nepGramListController(context: AccountContext, title: String, makeEntries: @escaping (PresentationData, NepGramSettingsControllerArguments) -> [NepGramSettingsControllerEntry]) -> ViewController {
    var currentSettings = NepGramToggle.currentValues
    // No `ignoreRepeated`: the section screens refresh their entries (bubble corners, picked snow
    // shapes) by re-setting the same dictionary, which has to re-run `makeEntries`.
    let settingsPromise = ValuePromise(currentSettings)

    var refreshList: (() -> Void)?
    let requestRefresh: () -> Void = {
        refreshList?()
    }

    let box = NepGramPushBox()
    let arguments = NepGramSettingsControllerArguments(update: { toggle, value in
        NepGramToggle.write(toggle, value)
        currentSettings[toggle] = value
        settingsPromise.set(currentSettings)
        if toggle == .ghostMode || toggle == .hideOnline || toggle == .ghostShowOnline || toggle == .ghostSendRead || toggle == .ghostAskStories {
            applyNepGramPresencePrivacy(context: context)
        }
        if toggle == .snow {
            NepGramSnowOverlay.shared.sync()
        }
        requestRefresh()
    }, updateBubble: { value in
        let radius: Int32 = value ? 26 : 16
        let auxiliary: Int32 = value ? 26 : 8
        let _ = updatePresentationThemeSettingsInteractively(accountManager: context.sharedContext.accountManager, { current in
            var current = current
            current.chatBubbleSettings = PresentationChatBubbleSettings(mainRadius: radius, auxiliaryRadius: auxiliary, mergeBubbleCorners: true, bubbleMode: current.chatBubbleSettings.bubbleMode, bubblelessTheme: current.chatBubbleSettings.bubblelessTheme, bubblelessAutomaticTheme: current.chatBubbleSettings.bubblelessAutomaticTheme, serifMessageFont: current.chatBubbleSettings.serifMessageFont)
            return current
        })
        requestRefresh()
    }, push: { controller in
        (box.controller?.navigationController as? NavigationController)?.pushViewController(controller, animated: true)
    }, openUrl: { value in
        var url = value
        if !url.contains("://") {
            url = "https://" + url
        }
        context.sharedContext.applicationBindings.openUrl(url)
    }, refresh: requestRefresh)

    let signal = combineLatest(context.sharedContext.presentationData, settingsPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: makeEntries(presentationData, arguments), style: .blocks, animateChanges: false)

        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    box.controller = controller
    arguments.presenter = controller
    refreshList = { [weak controller] in
        currentSettings = NepGramToggle.currentValues
        settingsPromise.set(currentSettings)
        NepGramSnowOverlay.shared.reconfigure()
        _ = controller
    }

    return controller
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

/// The round-bubble flag, read straight from the presentation data the list already carries (the same
/// corners the Appearance bubbles screen writes into the stored theme settings).
private func nepGramReadBubbleSettings(presentationData: PresentationData) -> PresentationChatBubbleSettings {
    let corners = presentationData.chatBubbleCorners
    return PresentationChatBubbleSettings(mainRadius: Int32(corners.mainRadius), auxiliaryRadius: Int32(corners.auxiliaryRadius), mergeBubbleCorners: corners.mergeBubbleCorners, bubbleMode: corners.bubbleMode, serifMessageFont: corners.serifMessageText)
}

// MARK: - Root screen: section buttons

public func nepGramSettingsController(context: AccountContext) -> ViewController {
    return nepGramListController(context: context, title: "NepGram Настройка") { presentationData, arguments in
        var entries: [NepGramSettingsControllerEntry] = []
        var index: Int32 = 0

        entries.append(.header(presentationData.theme, "Разделы"))
        entries.append(.disclosure(presentationData.theme, "Призрак", "", index, {
            arguments.push(nepGramGhostSettingsController(context: context))
        }))
        index += 1
        entries.append(.disclosure(presentationData.theme, "Чат", "", index, {
            arguments.push(nepGramChatSettingsController(context: context))
        }))
        index += 1
        entries.append(.disclosure(presentationData.theme, "Снегопад", "", index, {
            arguments.push(nepGramSnowSettingsController(context: context))
        }))
        index += 1
        entries.append(.disclosure(presentationData.theme, "Оформление", "", index, {
            arguments.push(nepGramAppearanceSettingsController(context: context))
        }))
        index += 1

        entries.append(.header(presentationData.theme, "Ссылки"))
        entries.append(.link(presentationData.theme, "Канал", "@NepTun_All", 0))

        entries.append(.footer(presentationData.theme, "Разделы открывают отдельные экраны настроек. Режим призрака прячет время последнего появления и не даёт отправлять индикатор набора, антиудаление сохраняет удаляемые сообщения."))

        return entries
    }
}

// MARK: - Section: ghost

private func nepGramGhostSettingsController(context: AccountContext) -> ViewController {
    return nepGramListController(context: context, title: "Призрак") { presentationData, arguments in
        var entries: [NepGramSettingsControllerEntry] = []
        var index: Int32 = 0

        let toggles: [NepGramToggle] = [.ghostMode, .ghostShowOnline, .ghostSendRead, .ghostAskStories, .hideOnline, .antiDelete]
        for toggle in toggles {
            entries.append(.toggle(presentationData.theme, toggle, NepGramToggle.read(toggle), true, index))
            index += 1
        }

        entries.append(.footer(presentationData.theme, "Режим призрака прячет время последнего появления («в сети») и не даёт отправлять индикатор набора. «Читать сообщения» — отправлять отметки прочтения; выключено, пока включён призрак. Антиудаление сохраняет удаляемые сообщения — на них можно ответить с цитатой, а история правок открывается из меню сообщения («Список»)."))

        return entries
    }
}

// MARK: - Section: chat

private func nepGramChatSettingsController(context: AccountContext) -> ViewController {
    return nepGramListController(context: context, title: "Чат") { presentationData, arguments in
        var entries: [NepGramSettingsControllerEntry] = []
        var index: Int32 = 0

        let bubbleSettings = nepGramReadBubbleSettings(presentationData: presentationData)
        let monoOn = NepGramToggle.read(.autoMono)

        entries.append(.header(presentationData.theme, "Оформление текста"))
        // While mono is on it replaces the font, so every other text style greys out until it is
        // switched off — exactly the "incompatible switches are grey" behaviour asked for.
        for toggle in NepGramToggle.textFormattingToggles {
            let incompatibleWithMono = toggle != .autoSpoiler && monoOn
            entries.append(.toggle(presentationData.theme, toggle, NepGramToggle.read(toggle), !incompatibleWithMono, index))
            index += 1
        }
        entries.append(.toggle(presentationData.theme, .autoMono, monoOn, true, index))
        index += 1

        entries.append(.header(presentationData.theme, "Вид чата"))
        entries.append(.bubbleToggle(presentationData.theme, bubbleSettings.mainRadius >= 26, index))
        index += 1
        entries.append(.action(presentationData.theme, "Размер текста", index, {
            // The theme settings live in the account manager's shared data (a signal), so the screen
            // opens as soon as the first value arrives.
            let _ = (context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.presentationThemeSettings])
            |> take(1)
            |> deliverOnMainQueue).start(next: { view in
                let themeSettings = view.entries[ApplicationSpecificSharedDataKeys.presentationThemeSettings]?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
                arguments.push(TextSizeSelectionController(context: context, presentationThemeSettings: themeSettings))
            })
        }))
        index += 1
        entries.append(.toggle(presentationData.theme, .localPremium, NepGramToggle.read(.localPremium), true, index))
        index += 1

        entries.append(.footer(presentationData.theme, "Стили применяются ко всем исходящим сообщениям: можно включить несколько сразу, моношрифт заменяет остальные, пока включён сам. Размер текста открывает общий экран настройки."))

        return entries
    }
}

// MARK: - Section: snow

private func nepGramSnowSettingsController(context: AccountContext) -> ViewController {
    return nepGramListController(context: context, title: "Снегопад") { presentationData, arguments in
        var entries: [NepGramSettingsControllerEntry] = []
        var index: Int32 = 0

        entries.append(.toggle(presentationData.theme, .snow, NepGramToggle.read(.snow), true, index))
        index += 1

        entries.append(.header(presentationData.theme, "Движение"))
        entries.append(.slider(presentationData.theme, "Скорость", NepGramSnowOverlay.speed, 0.3, 3.0, "×", index, { value in
            UserDefaults.standard.set(value, forKey: "nepgram.snowSpeed")
            NepGramSnowOverlay.shared.reconfigure()
        }))
        index += 1
        entries.append(.slider(presentationData.theme, "Вращение", NepGramSnowOverlay.rotation, 0.0, 3.0, "", index, { value in
            UserDefaults.standard.set(value, forKey: "nepgram.snowRotation")
            NepGramSnowOverlay.shared.reconfigure()
        }))
        index += 1

        entries.append(.header(presentationData.theme, "Что падает"))
        let shapeTitle: String
        switch NepGramSnowOverlay.shape {
        case .flake: shapeTitle = "Снежинка"
        case .emoji: shapeTitle = "Эмодзи"
        case .photo: shapeTitle = "Фото"
        }
        entries.append(.valueAction(presentationData.theme, "Сейчас падает", shapeTitle, index, {
            UserDefaults.standard.set(NepGramSnowOverlay.Shape.flake.rawValue, forKey: "nepgram.snowShape")
            NepGramSnowOverlay.shared.reconfigure()
            arguments.refresh()
        }))
        index += 1
        entries.append(.action(presentationData.theme, "Своя фотография…", index, {
            guard let presenter = arguments.presenter else { return }
            NepGramSnowPickers.pickPhoto(from: presenter) { _ in
                UserDefaults.standard.set(NepGramSnowOverlay.Shape.photo.rawValue, forKey: "nepgram.snowShape")
                NepGramSnowOverlay.shared.reconfigure()
                arguments.refresh()
            }
        }))
        index += 1
        entries.append(.action(presentationData.theme, "Стикер или гифка…", index, {
            guard let presenter = arguments.presenter as? ViewController else { return }
            NepGramSnowPickers.pickSticker(context: context, from: presenter) { _ in
                UserDefaults.standard.set(NepGramSnowOverlay.Shape.photo.rawValue, forKey: "nepgram.snowShape")
                NepGramSnowOverlay.shared.reconfigure()
                arguments.refresh()
            }
        }))
        index += 1
        entries.append(.valueAction(presentationData.theme, "Эмодзи", NepGramSnowOverlay.emoji, index, {
            arguments.push(NepGramEmojiPickerController(context: context, presentationData: presentationData, current: NepGramSnowOverlay.emoji, selected: { emoji in
                UserDefaults.standard.set(emoji, forKey: "nepgram.snowEmoji")
                UserDefaults.standard.set(NepGramSnowOverlay.Shape.emoji.rawValue, forKey: "nepgram.snowShape")
                NepGramSnowOverlay.shared.reconfigure()
                arguments.refresh()
            }))
        }))
        index += 1

        entries.append(.footer(presentationData.theme, "Фото, стикер или гифка падают вместо снежинки; для гифок берётся первый кадр. Скорость и вращение применяются сразу."))

        return entries
    }
}

// MARK: - Section: appearance

private func nepGramAppearanceSettingsController(context: AccountContext) -> ViewController {
    return nepGramListController(context: context, title: "Оформление") { presentationData, arguments in
        var entries: [NepGramSettingsControllerEntry] = []
        var index: Int32 = 0

        for toggle in [NepGramToggle.badges, .roundIcon] {
            entries.append(.toggle(presentationData.theme, toggle, NepGramToggle.read(toggle), true, index))
            index += 1
        }

        entries.append(.footer(presentationData.theme, "Бейджи и круглая иконка применяются к иконке приложения на экране «Домой»."))

        return entries
    }
}

// История правок вынесена из настроек: открывается долгим нажатием на сообщение → «Посмотреть список изменений».

/// Список прежних текстов одного сообщения (или всех, если `messageId` не задан).
public func nepGramEditHistoryController(context: AccountContext, peerId: Int64? = nil, messageId: Int32? = nil) -> ViewController {
    let arguments = NepGramSettingsControllerArguments(update: { _, _ in }, updateBubble: { _ in }, push: { _ in }, openUrl: { _ in }, refresh: {})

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
