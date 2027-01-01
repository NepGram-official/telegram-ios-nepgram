import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import AccountContext

/// NepGram's emoji chooser for the snow effect: a grid of common emoji plus a text field for any emoji
/// the system keyboard offers. Pushed from the snow section; hands the picked emoji back and pops itself.
public final class NepGramEmojiPickerController: ViewController, UITextFieldDelegate {
    private let context: AccountContext
    private let presentationDataValue: PresentationData
    private let currentEmoji: String
    private let selected: (String) -> Void

    private let emojis: [String] = [
        "❄️", "☃️", "⛄", "🧊", "🌨️", "🌬️", "⛅", "🌙", "⭐", "🌟", "✨", "☄️", "🪐", "💫",
        "🔥", "❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "💕", "💞", "💓", "💗", "💖",
        "🎉", "🎊", "🎈", "🎁", "🎄", "🎅", "🦌", "🧣", "🧤", "☕", "🍫", "🍪", "🍰", "🧁",
        "🍦", "🕊️", "🦢", "🐬", "🐟", "🍀", "🌹", "🌻", "🦋", "🐝", "🌈", "☀️", "🌈", "🌙"
    ]

    private var buttons: [UIButton] = []
    private let textField = UITextField()

    public init(context: AccountContext, presentationData: PresentationData, current: String, selected: @escaping (String) -> Void) {
        self.context = context
        self.presentationDataValue = presentationData
        self.currentEmoji = current
        self.selected = selected

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: presentationData.theme, presentationStrings: presentationData.strings))
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        let theme = self.presentationDataValue.theme
        self.view.backgroundColor = theme.list.plainBackgroundColor

        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = true
        self.view.addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8.0
        scrollView.addSubview(stack)

        let columns = 7
        var rowStack: UIStackView?
        for (index, emoji) in self.emojis.enumerated() {
            if index % columns == 0 {
                let row = UIStackView()
                row.axis = .horizontal
                row.distribution = .fillEqually
                row.spacing = 4.0
                stack.addArrangedSubview(row)
                rowStack = row
            }
            let button = UIButton(type: .custom)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 30.0)
            button.setTitle(emoji, for: .normal)
            button.tag = index
            button.addTarget(self, action: #selector(self.emojiTapped(_:)), for: .touchUpInside)
            if emoji == self.currentEmoji {
                button.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.15)
                button.layer.cornerRadius = 8.0
            }
            self.buttons.append(button)
            rowStack?.addArrangedSubview(button)
        }

        self.textField.placeholder = "Или введите своё эмодзи"
        self.textField.font = UIFont.systemFont(ofSize: 17.0)
        self.textField.textAlignment = .center
        self.textField.backgroundColor = theme.list.plainBackgroundColor
        self.textField.layer.cornerRadius = 10.0
        self.textField.layer.borderWidth = 1.0 / UIScreen.main.scale
        self.textField.layer.borderColor = theme.list.itemPlainSeparatorColor.cgColor
        self.textField.returnKeyType = .done
        self.textField.delegate = self
        self.textField.text = self.currentEmoji
        stack.addArrangedSubview(self.textField)
        self.textField.heightAnchor.constraint(equalToConstant: 44.0).isActive = true

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: self.view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 12.0),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 12.0),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -12.0),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24.0),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -24.0)
        ])
    }

    @objc private func emojiTapped(_ sender: UIButton) {
        guard sender.tag < self.emojis.count else {
            return
        }
        self.choose(self.emojis[sender.tag])
    }

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard let text = textField.text, let first = text.first else {
            return true
        }
        self.choose(String(first))
        return true
    }

    private func choose(_ emoji: String) {
        self.selected(emoji)
        self.navigationController?.popViewController(animated: true)
    }
}
