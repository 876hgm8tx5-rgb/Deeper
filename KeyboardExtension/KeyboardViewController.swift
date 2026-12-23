import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController {
    private enum LayoutMode { case letters, numbers, symbols }
    private enum ToolMode { case hidden, menu, clipboard, translator, proofreader, emoji }

    private let root = UIStackView()
    private let toolbar = UIStackView()
    private let letterRows = UIStackView()
    private let bottomRow = UIStackView()
    private let spaceLanguageButton = UIButton(type: .system)
    private let toolPanel = UIStackView()
    private let toolCapsule = UIStackView()
    private var toolCapsuleWidthConstraint: NSLayoutConstraint?
    private var isToolMenuExpanded = false
    private var translationHostController: UIHostingController<NOVATranslationTaskHost>?
    private let suggestionButtons = (0..<3).map { _ in UIButton(type: .system) }
    private let clipboardStore = NOVAClipboardStore()
    private let dictionary = NOVADictionaryService()
    private let offlineProofreader = NOVAOfflineProofreader()

    private var language: NOVALanguage = NOVAKeyboardPreferences.language
    private var layoutMode: LayoutMode = .letters
    private var toolMode: ToolMode = .hidden
    private var isUppercase = false
    private var translatedText: String?
    private var proofreadResult: NOVAProofreadingResult?
    private var beforeContextForResult = ""
    private var afterContextForResult = ""
    private var selectedTextForResult: String?
    private var proofreadDocumentIdentifier: UUID?
    private var proofreadInputText = ""
    private var proofreadAttempt = 0
    private var proofreadTask: Task<Void, Never>?
    private var proofreadRequestID: UUID?
    private var proofreadEditor: UITextView?
    private var keyboardHeightConstraint: NSLayoutConstraint?
    private var baseKeyboardHeight: CGFloat = 250

    private let backgroundColor = UIColor(white: 0.12, alpha: 1)
    private let keyColor = UIColor(white: 0.38, alpha: 1)
    private let modifierColor = UIColor(white: 0.22, alpha: 1)
    private let accentColor = UIColor(red: 0.28, green: 0.37, blue: 0.98, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = backgroundColor
        view.layer.cornerRadius = 28
        view.layer.masksToBounds = true
        buildRoot()
        dictionary.loadLexicon(from: self)
        refreshSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        baseKeyboardHeight = calculatedKeyboardHeight
        preferredContentSize = CGSize(width: view.bounds.width, height: baseKeyboardHeight)
        keyboardHeightConstraint?.constant = baseKeyboardHeight
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshSuggestions()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // The extension is a memory-limited process. Drop ONNX sessions and
        // tokenizer immediately; the next manual proofread lazily reloads them.
        Task { await NOVACompactGECModel.shared.unload() }
    }

    private var calculatedKeyboardHeight: CGFloat {
        let width = view.bounds.width > 0 ? view.bounds.width : 390
        return min(280, max(248, width * 0.64))
    }

    private func buildRoot() {
        root.axis = .vertical
        root.alignment = .fill
        root.distribution = .fill
        root.spacing = 5
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 3),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2)
        ])

        baseKeyboardHeight = calculatedKeyboardHeight
        keyboardHeightConstraint = view.heightAnchor.constraint(equalToConstant: baseKeyboardHeight)
        keyboardHeightConstraint?.priority = UILayoutPriority(999)
        keyboardHeightConstraint?.isActive = true

        buildToolbar()
        buildToolPanel()
        buildLetterRows()
        buildBottomRow()
    }

    private func buildToolbar() {
        toolbar.axis = .horizontal
        toolbar.alignment = .center
        toolbar.distribution = .fill
        toolbar.spacing = 5
        toolbar.heightAnchor.constraint(equalToConstant: 42).isActive = true

        toolCapsule.axis = .horizontal
        toolCapsule.alignment = .center
        toolCapsule.distribution = .fillEqually
        toolCapsule.spacing = 0
        toolCapsule.backgroundColor = UIColor(white: 0.23, alpha: 1)
        toolCapsule.layer.cornerRadius = 21
        toolCapsule.clipsToBounds = true
        toolCapsule.heightAnchor.constraint(equalToConstant: 42).isActive = true
        toolCapsuleWidthConstraint = toolCapsule.widthAnchor.constraint(equalToConstant: 48)
        toolCapsuleWidthConstraint?.isActive = true
        rebuildToolCapsule()
        toolbar.addArrangedSubview(toolCapsule)

        let suggestions = UIStackView()
        suggestions.axis = .horizontal
        suggestions.alignment = .fill
        suggestions.distribution = .fillEqually
        suggestions.spacing = 1
        for button in suggestionButtons {
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: .regular)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.titleLabel?.textAlignment = .center
            button.addTarget(self, action: #selector(selectSuggestion(_:)), for: .touchUpInside)
            button.setContentHuggingPriority(.defaultLow, for: .horizontal)
            suggestions.addArrangedSubview(button)
        }
        toolbar.addArrangedSubview(suggestions)

        let emoji = roundButton(symbol: "face.smiling", action: #selector(openEmojiPanel))
        emoji.widthAnchor.constraint(equalToConstant: 42).isActive = true
        emoji.heightAnchor.constraint(equalToConstant: 42).isActive = true
        toolbar.addArrangedSubview(emoji)
        root.addArrangedSubview(toolbar)
    }

    private func toolbarIcon(_ symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = .white
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func buildToolPanel() {
        toolPanel.axis = .vertical
        toolPanel.alignment = .fill
        toolPanel.distribution = .fill
        toolPanel.spacing = 6
        toolPanel.isHidden = true
        root.addArrangedSubview(toolPanel)
    }

    private func buildLetterRows() {
        letterRows.axis = .vertical
        letterRows.spacing = 7
        letterRows.distribution = .fillEqually
        root.addArrangedSubview(letterRows)
        rebuildKeys()
    }

    private func rebuildKeys() {
        letterRows.arrangedSubviews.forEach {
            letterRows.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let rows: [[String]]
        switch layoutMode {
        case .letters:
            rows = language == .russian
                ? [["й","ц","у","к","е","н","г","ш","щ","з","х"],
                   ["ф","ы","в","а","п","р","о","л","д","ж","э"],
                   ["я","ч","с","м","и","т","ь","б","ю"]]
                : [["q","w","e","r","t","y","u","i","o","p"],
                   ["a","s","d","f","g","h","j","k","l"],
                   ["z","x","c","v","b","n","m"]]
        case .numbers:
            rows = [["1","2","3","4","5","6","7","8","9","0"],
                    ["@","#","$","%","&","-","+","(",")","/"],
                    ["*","\"","'",":",";","!","?",",","."]]
        case .symbols:
            rows = [["[","]","{","}","#","%","^","*","+","="],
                    ["_","\\","|","~","<",">","€","£","¥","•"],
                    [".",",","?","!","'","\"",";",":","—"]]
        }

        for (index, row) in rows.enumerated() {
            let stack = UIStackView()
            stack.axis = .horizontal
            stack.alignment = .fill
            stack.distribution = .fillEqually
            stack.spacing = 5
            if index == 2 && layoutMode == .letters {
                stack.addArrangedSubview(keyButton("⇧", color: modifierColor) { [weak self] in self?.toggleShift() })
            }
            for key in row {
                let shown = isUppercase && layoutMode == .letters ? key.uppercased() : key
                stack.addArrangedSubview(keyButton(shown) { [weak self] in self?.insertKey(shown) })
            }
            if index == 2 && layoutMode == .letters {
                stack.addArrangedSubview(keyButton("⌫", color: modifierColor) { [weak self] in self?.deleteBackward() })
            } else if index == 2 && layoutMode != .letters {
                stack.addArrangedSubview(keyButton("⌫", color: modifierColor) { [weak self] in self?.deleteBackward() })
            }
            stack.heightAnchor.constraint(equalToConstant: 42).isActive = true
            letterRows.addArrangedSubview(stack)
        }
    }

    private func buildBottomRow() {
        bottomRow.axis = .horizontal
        bottomRow.alignment = .fill
        bottomRow.distribution = .fill
        bottomRow.spacing = 5
        bottomRow.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let numbers = keyButton(layoutModeTitle, color: modifierColor) { [weak self] in
            guard let self else { return }
            switch self.layoutMode {
            case .letters: self.layoutMode = .numbers
            case .numbers: self.layoutMode = .symbols
            case .symbols: self.layoutMode = .letters
            }
            self.isUppercase = false
            self.rebuildKeys()
            self.updateBottomRowLanguageLabel()
        }
        numbers.widthAnchor.constraint(equalToConstant: 36).isActive = true
        bottomRow.addArrangedSubview(numbers)

        if needsInputModeSwitchKey {
            let globe = symbolKeyButton("globe", color: modifierColor) {}
            globe.widthAnchor.constraint(equalToConstant: 34).isActive = true
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            bottomRow.addArrangedSubview(globe)
        }

        let comma = keyButton(",") { [weak self] in self?.insertKey(",") }
        comma.widthAnchor.constraint(equalToConstant: 34).isActive = true
        bottomRow.addArrangedSubview(comma)

        let spaceContainer = UIView()
        spaceContainer.backgroundColor = keyColor
        spaceContainer.layer.cornerRadius = 12
        spaceContainer.layer.shadowColor = UIColor.black.cgColor
        spaceContainer.layer.shadowOpacity = 0.35
        spaceContainer.layer.shadowRadius = 1
        spaceContainer.layer.shadowOffset = CGSize(width: 0, height: 2)
        spaceContainer.translatesAutoresizingMaskIntoConstraints = false
        let spaceContent = UIStackView()
        spaceContent.axis = .horizontal
        spaceContent.alignment = .fill
        spaceContent.spacing = 0
        spaceContent.translatesAutoresizingMaskIntoConstraints = false
        spaceContainer.addSubview(spaceContent)
        NSLayoutConstraint.activate([
            spaceContent.leadingAnchor.constraint(equalTo: spaceContainer.leadingAnchor, constant: 8),
            spaceContent.trailingAnchor.constraint(equalTo: spaceContainer.trailingAnchor, constant: -8),
            spaceContent.topAnchor.constraint(equalTo: spaceContainer.topAnchor, constant: 2),
            spaceContent.bottomAnchor.constraint(equalTo: spaceContainer.bottomAnchor, constant: -2)
        ])
        let languagePrevious = UIButton(type: .system)
        languagePrevious.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        languagePrevious.tintColor = UIColor(white: 0.82, alpha: 1)
        languagePrevious.widthAnchor.constraint(equalToConstant: 25).isActive = true
        languagePrevious.addAction(UIAction { [weak self] _ in self?.toggleLanguage() }, for: .touchUpInside)
        spaceContent.addArrangedSubview(languagePrevious)

        spaceLanguageButton.setTitleColor(.white, for: .normal)
        spaceLanguageButton.titleLabel?.font = .systemFont(ofSize: 19, weight: .regular)
        spaceLanguageButton.setTitle(language.title, for: .normal)
        spaceLanguageButton.addAction(UIAction { [weak self] _ in self?.insertKey(" ") }, for: .touchUpInside)
        spaceLanguageButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spaceContent.addArrangedSubview(spaceLanguageButton)

        let languageNext = UIButton(type: .system)
        languageNext.setImage(UIImage(systemName: "chevron.right"), for: .normal)
        languageNext.tintColor = UIColor(white: 0.82, alpha: 1)
        languageNext.widthAnchor.constraint(equalToConstant: 25).isActive = true
        languageNext.addAction(UIAction { [weak self] _ in self?.toggleLanguage() }, for: .touchUpInside)
        spaceContent.addArrangedSubview(languageNext)

        let mic = UIButton(type: .system)
        mic.setImage(UIImage(systemName: "mic"), for: .normal)
        mic.tintColor = UIColor(white: 0.82, alpha: 1)
        mic.widthAnchor.constraint(equalToConstant: 34).isActive = true
        mic.addAction(UIAction { [weak self] _ in
            self?.showMessage("Голосовой ввод можно включить через системную диктовку iOS. Все текстовые инструменты NOVA работают отдельно и локально.")
        }, for: .touchUpInside)
        spaceContent.addArrangedSubview(mic)
        spaceContainer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spaceContainer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bottomRow.addArrangedSubview(spaceContainer)

        let period = keyButton(".") { [weak self] in self?.insertKey(".") }
        period.widthAnchor.constraint(equalToConstant: 34).isActive = true
        bottomRow.addArrangedSubview(period)

        let enter = keyButton("↵", color: accentColor) { [weak self] in self?.insertKey("\n") }
        enter.widthAnchor.constraint(equalToConstant: 50).isActive = true
        bottomRow.addArrangedSubview(enter)

        root.addArrangedSubview(bottomRow)
    }

    private var layoutModeTitle: String {
        switch layoutMode {
        case .letters: return "123"
        case .numbers: return "#+="
        case .symbols: return "ABC"
        }
    }

    private func updateBottomRowLanguageLabel() {
        spaceLanguageButton.setTitle(language.title, for: .normal)
        if let numbers = bottomRow.arrangedSubviews.first as? UIButton {
            numbers.setTitle(layoutModeTitle, for: .normal)
        }
    }

    private func keyButton(_ title: String, color: UIColor? = nil, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: title.count > 2 ? 15 : 25, weight: .regular)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.65
        button.backgroundColor = color ?? keyColor
        button.layer.cornerRadius = 10
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.35
        button.layer.shadowRadius = 1
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func symbolKeyButton(_ symbol: String, color: UIColor, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = .white
        button.backgroundColor = color
        button.layer.cornerRadius = 10
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.35
        button.layer.shadowRadius = 1
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func roundButton(symbol: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor(white: 0.20, alpha: 1)
        button.layer.cornerRadius = 28
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func insertKey(_ text: String) {
        textDocumentProxy.insertText(text)
        if isUppercase && text.rangeOfCharacter(from: .letters) != nil {
            isUppercase = false
            rebuildKeys()
        }
        refreshSuggestions()
    }

    private func deleteBackward() {
        textDocumentProxy.deleteBackward()
        refreshSuggestions()
    }

    private func toggleShift() {
        isUppercase.toggle()
        rebuildKeys()
    }

    private func toggleLanguage() {
        language = language.next
        NOVAKeyboardPreferences.setLanguage(language)
        isUppercase = false
        layoutMode = .letters
        rebuildKeys()
        updateBottomRowLanguageLabel()
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let prefix = currentWordPrefix(in: before)
        let values = dictionary.suggestions(for: prefix, language: language)
        for index in suggestionButtons.indices {
            let value = index < values.count ? values[index] : ""
            suggestionButtons[index].setTitle(value, for: .normal)
            suggestionButtons[index].isEnabled = !value.isEmpty
            suggestionButtons[index].alpha = value.isEmpty ? 0.25 : 1
        }
    }

    private func currentWordPrefix(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "[\\p{L}]+$", options: []) else { return "" }
        let ns = text as NSString
        let range = regex.rangeOfFirstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        guard range.location != NSNotFound else { return "" }
        return ns.substring(with: range)
    }

    @objc private func selectSuggestion(_ sender: UIButton) {
        guard let suggestion = sender.title(for: .normal), !suggestion.isEmpty else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let prefix = currentWordPrefix(in: before)
        guard !prefix.isEmpty else { return }
        for _ in prefix { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(suggestion)
        refreshSuggestions()
    }

    @objc private func openMenu() {
        isToolMenuExpanded.toggle()
        rebuildToolCapsule()
    }

    /// Expands the icon capsule in the toolbar itself, as in the supplied
    /// Yandex Keyboard reference. It does not create an extra row or change
    /// the keyboard's height.
    private func rebuildToolCapsule() {
        clearArrangedSubviews(in: toolCapsule)
        if isToolMenuExpanded {
            toolCapsuleWidthConstraint?.constant = 168
            let clipboard = toolbarIcon("doc.on.clipboard") { [weak self] in
                guard let self else { return }
                self.isToolMenuExpanded = false
                self.rebuildToolCapsule()
                self.showClipboard()
            }
            clipboard.accessibilityLabel = "Буфер обмена"
            toolCapsule.addArrangedSubview(clipboard)
            let wand = toolbarIcon("wand.and.stars") { [weak self] in
                guard let self else { return }
                self.isToolMenuExpanded = false
                self.rebuildToolCapsule()
                self.proofreadContext()
            }
            wand.accessibilityLabel = "Исправить грамматику и орфографию офлайн"
            toolCapsule.addArrangedSubview(wand)
            let translator = toolbarIcon("character.bubble") { [weak self] in
                guard let self else { return }
                self.isToolMenuExpanded = false
                self.rebuildToolCapsule()
                self.translateContext()
            }
            translator.accessibilityLabel = "Перевод"
            toolCapsule.addArrangedSubview(translator)
            let collapse = toolbarIcon("square.grid.2x2") { [weak self] in
                guard let self else { return }
                self.isToolMenuExpanded = false
                self.rebuildToolCapsule()
            }
            collapse.accessibilityLabel = "Свернуть инструменты"
            toolCapsule.addArrangedSubview(collapse)
        } else {
            toolCapsuleWidthConstraint?.constant = 48
            let expand = toolbarIcon("square.grid.2x2") { [weak self] in self?.openMenu() }
            expand.accessibilityLabel = "Инструменты"
            toolCapsule.addArrangedSubview(expand)
        }
        view.setNeedsLayout()
    }

    @objc private func openEmojiPanel() {
        toolMode = .emoji
        showPanel(height: 94)
        clearArrangedSubviews(in: toolPanel)
        let emojiRows = ["😀 😂 😊 🥰 😍 🤔 😭 😎 😁 🥳", "❤️ 👍 🙌 ✨ 🔥 🎉 💯 🌹 🤝 🙏"]
        for line in emojiRows {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 2
            for emoji in line.split(separator: " ").map(String.init) {
                let button = keyButton(emoji, color: modifierColor) { [weak self] in
                    self?.textDocumentProxy.insertText(emoji)
                    self?.hidePanel()
                }
                row.addArrangedSubview(button)
            }
            row.heightAnchor.constraint(equalToConstant: 38).isActive = true
            toolPanel.addArrangedSubview(row)
        }
    }

    private func showClipboard() {
        toolMode = .clipboard
        showPanel(height: 176)
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 5
        let title = panelLabel("Clipboard", size: 13, color: .white)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("Выделенное", symbol: "text.cursor") { [weak self] in self?.saveSelectedText() })
        header.addArrangedSubview(panelButton("Буфер", symbol: "plus") { [weak self] in self?.captureSystemClipboard() })
        toolPanel.addArrangedSubview(header)

        let items = clipboardStore.items()
        if items.isEmpty {
            toolPanel.addArrangedSubview(panelLabel("История пока пуста. Сохраните фрагмент в приложении или захватите текущий буфер.", size: 12, color: .lightGray))
        } else {
            let scroll = UIScrollView()
            scroll.heightAnchor.constraint(equalToConstant: 92).isActive = true
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 4
            list.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(list)
            NSLayoutConstraint.activate([
                list.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                list.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
            ])
            for item in items.prefix(4) {
                let row = UIStackView()
                row.axis = .horizontal
                row.spacing = 4
                let insert = panelButton(String(item.text.prefix(42)), symbol: item.isPinned ? "pin.fill" : "doc.on.clipboard") { [weak self] in
                    self?.textDocumentProxy.insertText(item.text)
                    self?.hidePanel()
                    self?.refreshSuggestions()
                }
                row.addArrangedSubview(insert)
                let pin = panelButton(item.isPinned ? "Открепить" : "Закрепить", symbol: "pin") { [weak self] in
                    self?.clipboardStore.togglePin(id: item.id)
                    self?.showClipboard()
                }
                pin.widthAnchor.constraint(equalToConstant: 76).isActive = true
                row.addArrangedSubview(pin)
                let remove = panelButton("", symbol: "trash") { [weak self] in
                    self?.clipboardStore.delete(id: item.id)
                    self?.showClipboard()
                }
                remove.widthAnchor.constraint(equalToConstant: 36).isActive = true
                row.addArrangedSubview(remove)
                list.addArrangedSubview(row)
            }
            toolPanel.addArrangedSubview(scroll)
        }

        let footer = panelLabel("iOS не предоставляет сторонним клавиатурам скрытую историю всех копирований. Здесь хранятся фрагменты, сохранённые пользователем.", size: 10, color: .lightGray)
        footer.numberOfLines = 2
        toolPanel.addArrangedSubview(footer)
    }

    private func saveSelectedText() {
        guard let selected = textDocumentProxy.selectedText,
              !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showMessage("Сначала выделите текст в поле ввода, затем снова откройте Clipboard.")
            return
        }
        _ = clipboardStore.add(selected)
        showClipboard()
    }

    private func captureSystemClipboard() {
        // This read is deliberately performed only in direct response to a tap.
        // iOS may show a system paste-permission prompt.
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            showMessage("В системном буфере нет текстового фрагмента.")
            return
        }
        _ = clipboardStore.add(text)
        showClipboard()
    }

    private func translateContext() {
        toolMode = .translator
        let (before, after) = currentContext()
        let selected = textDocumentProxy.selectedText
        let hasSelection = selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let text = hasSelection ? (selected ?? "") : before + after
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showMessage("Нет текста для перевода. Сначала напишите текст или выделите фрагмент.")
            return
        }
        beforeContextForResult = before
        afterContextForResult = after
        selectedTextForResult = hasSelection ? selected : nil
        showPanel(height: 150)
        clearArrangedSubviews(in: toolPanel)
        toolPanel.addArrangedSubview(panelLabel("Перевод \(language.title) → \(language.next.title)…", size: 13, color: .white))
        toolPanel.addArrangedSubview(panelLabel("Перевод выполняется на устройстве через системную модель Apple.", size: 11, color: .lightGray))

        guard #available(iOS 18.0, *) else {
            showMessage("Для офлайн-перевода требуется iOS 18 или новее.")
            return
        }
        installTranslationHost(text: text, source: language, target: language.next)
    }

    @available(iOS 18.0, *)
    private func installTranslationHost(text: String, source: NOVALanguage, target: NOVALanguage) {
        removeTranslationHost()
        let host = UIHostingController(rootView: NOVATranslationTaskHost(
            text: text,
            sourceIdentifier: source.translationIdentifier,
            targetIdentifier: target.translationIdentifier
        ) { [weak self] translated, errorMessage in
            guard let self else { return }
            self.removeTranslationHost()
            if let translated, !translated.isEmpty {
                self.translatedText = translated
                self.showTranslationResult(translated)
            } else {
                self.showMessage("Не удалось перевести офлайн. Проверьте, что языковая пара заранее подготовлена в приложении NOVA.\n\(errorMessage ?? "Неизвестная ошибка")")
            }
        })
        host.view.backgroundColor = .clear
        host.view.alpha = 0.01
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.widthAnchor.constraint(equalToConstant: 1),
            host.view.heightAnchor.constraint(equalToConstant: 1),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor)
        ])
        host.didMove(toParent: self)
        translationHostController = host
    }

    private func removeTranslationHost() {
        guard let host = translationHostController else { return }
        translationHostController = nil
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
    }

    private func showTranslationResult(_ translated: String) {
        toolMode = .translator
        showPanel(height: 170)
        clearArrangedSubviews(in: toolPanel)
        toolPanel.addArrangedSubview(panelLabel("Перевод готов", size: 14, color: .white))
        let result = panelLabel(translated, size: 13, color: .white)
        result.numberOfLines = 3
        toolPanel.addArrangedSubview(result)
        let controls = UIStackView()
        controls.axis = .horizontal
        controls.spacing = 6
        controls.distribution = .fillEqually
        controls.heightAnchor.constraint(equalToConstant: 42).isActive = true
        controls.addArrangedSubview(panelButton("Вставить перевод", symbol: "checkmark") { [weak self] in
            guard let self, let translated = self.translatedText else { return }
            self.applyReplacement(translated, before: self.beforeContextForResult, after: self.afterContextForResult)
        })
        controls.addArrangedSubview(panelButton("Закрыть", symbol: "xmark") { [weak self] in self?.hidePanel() })
        toolPanel.addArrangedSubview(controls)
    }

    private func proofreadContext(thorough: Bool = false) {
        if !thorough {
            let (before, after) = currentContext()
            let selected = textDocumentProxy.selectedText
            let hasSelection = selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            let text = hasSelection ? (selected ?? "") : before + after
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                showMessage("Нет текста для проверки. Сначала напишите текст или выделите фрагмент.")
                return
            }
            guard text.count <= 3_000 else {
                showMessage("Для проверки выберите фрагмент до 3 000 символов. iOS предоставляет клавиатуре только ограниченный контекст вокруг курсора.")
                return
            }
            proofreadInputText = text
            beforeContextForResult = before
            afterContextForResult = after
            selectedTextForResult = hasSelection ? selected : nil
            proofreadDocumentIdentifier = textDocumentProxy.documentIdentifier
            proofreadAttempt = 0
        }

        guard !proofreadInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showMessage("Нет текста для проверки.")
            return
        }

        proofreadTask?.cancel()
        let requestID = UUID()
        proofreadRequestID = requestID
        toolMode = .proofreader
        showProofreadingLoading()
        let input = proofreadInputText
        let selectedLanguage = language
        let runThorough = thorough || proofreadAttempt > 0

        // The proofreading flow remains entirely inside the keyboard extension.
        // A request identifier prevents a late result from reopening the editor
        // after the user has closed it or started a newer operation.
        proofreadTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self,
                  self.proofreadRequestID == requestID,
                  !Task.isCancelled else { return }
            let result = await self.offlineProofreader.proofread(
                input,
                language: selectedLanguage,
                thorough: runThorough
            )
            guard self.proofreadRequestID == requestID,
                  !Task.isCancelled else { return }
            self.proofreadTask = nil
            self.proofreadResult = result
            self.showProofreadingResult(result)
        }
    }

    private func showProofreadingLoading() {
        toolbar.isHidden = true
        letterRows.isHidden = true
        bottomRow.isHidden = true
        toolPanel.isHidden = false
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Исправить", size: 22, color: .white)
        title.font = .systemFont(ofSize: 22, weight: .bold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("Закрыть", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 46).isActive = true
        toolPanel.addArrangedSubview(header)
        toolPanel.addArrangedSubview(panelLabel("Проверка русского и английского текста без интернета…", size: 14, color: .lightGray))
        keyboardHeightConstraint?.constant = 390
        preferredContentSize = CGSize(width: view.bounds.width, height: 390)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func showProofreadingResult(_ result: NOVAProofreadingResult) {
        toolMode = .proofreader
        toolbar.isHidden = true
        letterRows.isHidden = true
        bottomRow.isHidden = true
        toolPanel.isHidden = false
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Исправить", size: 22, color: .white)
        title.font = .systemFont(ofSize: 22, weight: .bold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 46).isActive = true
        toolPanel.addArrangedSubview(header)

        let editor = UITextView()
        editor.backgroundColor = UIColor(white: 0.21, alpha: 1)
        editor.layer.cornerRadius = 18
        editor.clipsToBounds = true
        editor.isEditable = false
        editor.isSelectable = true
        editor.isScrollEnabled = true
        editor.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        editor.font = .systemFont(ofSize: 20)
        editor.attributedText = result.highlightedText
        editor.accessibilityLabel = "Предложенный исправленный текст"
        editor.heightAnchor.constraint(equalToConstant: 142).isActive = true
        proofreadEditor = editor
        toolPanel.addArrangedSubview(editor)

        if result.hasChanges {
            toolPanel.addArrangedSubview(panelLabel("Выделены фрагменты, которые NOVA предлагает изменить.", size: 12, color: .lightGray))
        } else {
            toolPanel.addArrangedSubview(panelLabel("Возможных исправлений не найдено.", size: 13, color: .white))
        }

        let controls = UIStackView()
        controls.axis = .horizontal
        controls.distribution = .fillEqually
        controls.spacing = 8
        controls.heightAnchor.constraint(equalToConstant: 46).isActive = true
        controls.addArrangedSubview(panelButton("Ещё", symbol: "arrow.clockwise") { [weak self] in
            guard let self else { return }
            self.proofreadAttempt += 1
            self.proofreadContext(thorough: true)
        })
        if result.hasChanges {
            controls.addArrangedSubview(panelButton("Применить", symbol: "checkmark") { [weak self] in
                guard let self, let result = self.proofreadResult else { return }
                self.applyReplacement(result.corrected, before: self.beforeContextForResult, after: self.afterContextForResult)
            })
        } else {
            controls.addArrangedSubview(panelButton("Закрыть", symbol: "xmark") { [weak self] in self?.hidePanel() })
        }
        toolPanel.addArrangedSubview(controls)

        let footerRow = UIStackView()
        footerRow.axis = .horizontal
        footerRow.alignment = .center
        footerRow.spacing = 8
        let footer = panelLabel(result.engineLabel, size: 10, color: .lightGray)
        footer.numberOfLines = 2
        footerRow.addArrangedSubview(footer)
        let feedback = UIStackView()
        feedback.axis = .horizontal
        feedback.spacing = 5
        let positive = feedbackButton("hand.thumbsup") { [weak self] in
            self?.recordProofreadingFeedback(positive: true)
        }
        let negative = feedbackButton("hand.thumbsdown") { [weak self] in
            self?.recordProofreadingFeedback(positive: false)
        }
        feedback.addArrangedSubview(positive)
        feedback.addArrangedSubview(negative)
        footerRow.addArrangedSubview(feedback)
        toolPanel.addArrangedSubview(footerRow)

        keyboardHeightConstraint?.constant = 420
        preferredContentSize = CGSize(width: view.bounds.width, height: 420)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func feedbackButton(_ symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = UIColor(white: 0.68, alpha: 1)
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func recordProofreadingFeedback(positive: Bool) {
        let defaults = UserDefaults(suiteName: NOVAClipboardStore.appGroup) ?? .standard
        let key = positive ? "nova.proofreading.feedback.positive" : "nova.proofreading.feedback.negative"
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
        showMessage("Оценка сохранена на устройстве. Текст никуда не отправлялся.")
    }

    private func applyReplacement(_ replacement: String, before: String, after: String) {
        if let expectedDocument = proofreadDocumentIdentifier,
           textDocumentProxy.documentIdentifier != expectedDocument {
            showMessage("Открыто другое поле ввода. Запустите проверку ещё раз.")
            return
        }
        if let selected = selectedTextForResult {
            guard textDocumentProxy.selectedText == selected else {
                showMessage("Выделение изменилось после проверки. Запустите действие ещё раз.")
                return
            }
            // Preserve spaces/newlines around the selected phrase; only replace its core.
            let leading = String(selected.prefix(while: { $0.isWhitespace }))
            let trailing = String(selected.reversed().prefix(while: { $0.isWhitespace }).reversed())
            let alreadyHasLeading = replacement.first?.isWhitespace == true
            let alreadyHasTrailing = replacement.last?.isWhitespace == true
            textDocumentProxy.insertText(
                (alreadyHasLeading ? "" : leading) + replacement + (alreadyHasTrailing ? "" : trailing)
            )
        } else {
            let current = currentContext()
            guard current.before == before, current.after == after else {
                showMessage("Текст изменился после проверки. Запустите действие ещё раз.")
                return
            }
            // Move to the end of the captured context, delete the entire captured
            // range (including text to the right of the cursor), then insert the
            // corrected text once. This avoids duplicating the after-cursor segment.
            if !after.isEmpty {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: after.count)
            }
            for _ in before + after {
                textDocumentProxy.deleteBackward()
            }
            textDocumentProxy.insertText(replacement)
        }
        hidePanel()
        refreshSuggestions()
    }

    private func currentContext() -> (before: String, after: String) {
        (textDocumentProxy.documentContextBeforeInput ?? "", textDocumentProxy.documentContextAfterInput ?? "")
    }

    private func showMessage(_ text: String) {
        toolbar.isHidden = false
        letterRows.isHidden = false
        bottomRow.isHidden = false
        showPanel(height: 128)
        clearArrangedSubviews(in: toolPanel)
        let label = panelLabel(text, size: 12, color: .white)
        label.numberOfLines = 4
        toolPanel.addArrangedSubview(label)
        toolPanel.addArrangedSubview(panelButton("Закрыть", symbol: "xmark") { [weak self] in self?.hidePanel() })
    }

    private func showPanel(height: CGFloat) {
        toolPanel.isHidden = false
        let targetHeight = baseKeyboardHeight + height
        keyboardHeightConstraint?.constant = targetHeight
        preferredContentSize = CGSize(width: view.bounds.width, height: targetHeight)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func hidePanel() {
        proofreadTask?.cancel()
        proofreadTask = nil
        proofreadRequestID = nil
        removeTranslationHost()
        toolMode = .hidden
        toolPanel.isHidden = true
        clearArrangedSubviews(in: toolPanel)
        toolbar.isHidden = false
        letterRows.isHidden = false
        bottomRow.isHidden = false
        keyboardHeightConstraint?.constant = baseKeyboardHeight
        preferredContentSize = CGSize(width: view.bounds.width, height: baseKeyboardHeight)
        translatedText = nil
        proofreadResult = nil
        proofreadInputText = ""
        proofreadAttempt = 0
        proofreadEditor = nil
        selectedTextForResult = nil
        proofreadDocumentIdentifier = nil
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func panelButton(_ title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = .white
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.backgroundColor = UIColor(white: 0.25, alpha: 1)
        button.layer.cornerRadius = 9
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func panelLabel(_ text: String, size: CGFloat, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = color
        label.font = .systemFont(ofSize: size)
        label.numberOfLines = 1
        return label
    }

    private func clearArrangedSubviews(in stack: UIStackView) {
        for arrangedView in stack.arrangedSubviews {
            stack.removeArrangedSubview(arrangedView)
            arrangedView.removeFromSuperview()
        }
    }

    private func openSettings() {
        guard let url = URL(string: "deeperkeyboard://settings") else { return }
        extensionContext?.open(url, completionHandler: nil)
    }
}
