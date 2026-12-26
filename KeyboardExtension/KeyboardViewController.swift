import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController, UITextViewDelegate {
    private enum LayoutMode { case letters, numbers, symbols }
    private enum ToolMode { case hidden, menu, clipboard, translator, proofreader, emoji }

    private let root = UIStackView()
    private let editorToolbar = UIStackView()
    private let editorToolbarItems = UIStackView()
    private var editorToolbarScrollView: UIScrollView?
    private var editorToolbarToggle: UIButton?
    private var isEditorToolbarExpanded = false
    private let quickActionRow = UIStackView()
    private let toolbar = UIStackView()
    private let letterRows = UIStackView()
    private let bottomRow = UIStackView()
    private let spaceLanguageButton = UIButton(type: .system)
    private let toolPanel = UIStackView()
    private let toolCapsule = UIStackView()
    private var toolCapsuleWidthConstraint: NSLayoutConstraint?
    private var suggestionStack: UIStackView?
    private var emojiToolbarButton: UIButton?
    private var isToolMenuExpanded = false
    private var isSuggestionStripHidden = false
    private var translationHostController: UIHostingController<NOVATranslationTaskHost>?
    private var translationInputEditor: UITextView?
    private var translationPlaceholderLabel: UILabel?
    private var translationDirectionButton: UIButton?
    private var translationSourceLanguage = NOVAKeyboardPreferences.language
    private var translationTargetLanguage = NOVAKeyboardPreferences.language.next
    private var translationBeforeContext = ""
    private var translationAfterContext = ""
    private var translationSelectedContext: String?
    private var translationWasContextText = false
    private var translationInputText = ""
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

    private var backgroundColor = UIColor(white: 0.12, alpha: 1)
    private var keyColor = UIColor(white: 0.38, alpha: 1)
    private var modifierColor = UIColor(white: 0.22, alpha: 1)
    private var accentColor = UIColor(red: 0.28, green: 0.37, blue: 0.98, alpha: 1)
    private let sharedDefaults = UserDefaults(suiteName: NOVAClipboardStore.appGroup) ?? .standard

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = backgroundColor
        applyTheme(sharedDefaults.object(forKey: "deeper.keyboard.theme") as? Int ?? 0, persist: false)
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
        isSuggestionStripHidden = false
        suggestionStack?.isHidden = false
        emojiToolbarButton?.isHidden = false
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
        // Reserve room for the separate quick-action row without compressing keycaps.
        return min(370, max(342, width * 0.88))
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

        buildEditorToolbar()
        buildToolbar()
        buildToolPanel()
        buildLetterRows()
        buildBottomRow()
    }

    private func buildEditorToolbar() {
        editorToolbar.axis = .horizontal
        editorToolbar.alignment = .center
        editorToolbar.distribution = .fill
        editorToolbar.spacing = 8
        editorToolbar.heightAnchor.constraint(equalToConstant: 42).isActive = true
        editorToolbar.backgroundColor = UIColor(white: 0.16, alpha: 1)
        editorToolbar.layer.cornerRadius = 21
        editorToolbar.clipsToBounds = true

        // Collapsed state mirrors the requested Yandex-style interaction:
        // the three-square control is visible; tool buttons appear only after tapping it.
        let toggle = editorToolbarButton(
            title: nil,
            symbol: "square.grid.3x1",
            label: "Показать инструменты"
        ) { [weak self] in
            self?.toggleEditorToolbar()
        }
        toggle.widthAnchor.constraint(equalToConstant: 42).isActive = true
        editorToolbarToggle = toggle
        editorToolbar.addArrangedSubview(toggle)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalTo: editorToolbar.heightAnchor).isActive = true
        scroll.isHidden = true
        editorToolbarScrollView = scroll

        editorToolbarItems.axis = .horizontal
        editorToolbarItems.alignment = .center
        editorToolbarItems.spacing = 13
        editorToolbarItems.translatesAutoresizingMaskIntoConstraints = false

        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: "Aa", symbol: nil, label: "Формат текста") { [weak self] in self?.showFormattingPanel() })
        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: nil, symbol: "checklist", label: "Список") { [weak self] in self?.insertKey("☐ ") })
        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: nil, symbol: "tablecells", label: "Таблица") { [weak self] in self?.insertKey("|  |  |\\n|--|--|\\n|  |  |") })
        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: nil, symbol: "paperclip", label: "Вложения и буфер") { [weak self] in self?.showClipboard() })
        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: nil, symbol: "wand.and.stars", label: "Исправить текст") { [weak self] in self?.proofreadContext() })
        editorToolbarItems.addArrangedSubview(editorToolbarButton(title: nil, symbol: "character.bubble", label: "Перевод") { [weak self] in self?.translateContext() })

        scroll.addSubview(editorToolbarItems)
        NSLayoutConstraint.activate([
            editorToolbarItems.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            editorToolbarItems.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            editorToolbarItems.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            editorToolbarItems.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            editorToolbarItems.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        editorToolbar.addArrangedSubview(scroll)
        root.addArrangedSubview(editorToolbar)
    }

    private func toggleEditorToolbar() {
        isEditorToolbarExpanded.toggle()
        editorToolbarScrollView?.isHidden = !isEditorToolbarExpanded
        editorToolbarToggle?.setImage(
            UIImage(systemName: isEditorToolbarExpanded ? "chevron.up" : "square.grid.3x1"),
            for: .normal
        )
        editorToolbarToggle?.accessibilityLabel = isEditorToolbarExpanded
            ? "Скрыть инструменты"
            : "Показать инструменты"
        UIView.animate(withDuration: 0.18) {
            self.editorToolbar.layoutIfNeeded()
        }
    }

    private func editorToolbarButton(title: String?, symbol: String?, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        if let title {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 19, weight: .regular)
        }
        if let symbol { button.setImage(UIImage(systemName: symbol), for: .normal) }
        button.tintColor = .white
        button.setTitleColor(.white, for: .normal)
        button.accessibilityLabel = label
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
        button.heightAnchor.constraint(equalToConstant: 38).isActive = true
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func showFormattingPanel() {
        guard let selected = textDocumentProxy.selectedText, !selected.isEmpty else {
            showMessage("Выделите фрагмент текста, чтобы изменить регистр.")
            return
        }
        toolMode = .menu
        showPanel(height: 110)
        clearArrangedSubviews(in: toolPanel)
        let title = panelLabel("Формат текста", size: 15, color: .white)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        toolPanel.addArrangedSubview(title)
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(panelButton("ЗАГЛАВНЫЕ", symbol: "textformat.size.larger") { [weak self] in
            self?.textDocumentProxy.insertText(selected.uppercased())
            self?.hidePanel()
        })
        row.addArrangedSubview(panelButton("строчные", symbol: "textformat.size.smaller") { [weak self] in
            self?.textDocumentProxy.insertText(selected.lowercased())
            self?.hidePanel()
        })
        row.addArrangedSubview(panelButton("Как в тексте", symbol: "textformat") { [weak self] in
            self?.textDocumentProxy.insertText(selected.prefix(1).uppercased() + selected.dropFirst().lowercased())
            self?.hidePanel()
        })
        toolPanel.addArrangedSubview(row)
    }

    private func buildQuickActions() {
        quickActionRow.axis = .horizontal
        quickActionRow.alignment = .fill
        quickActionRow.distribution = .fillEqually
        quickActionRow.spacing = 6
        quickActionRow.heightAnchor.constraint(equalToConstant: 38).isActive = true
        quickActionRow.addArrangedSubview(quickActionButton("Исправить", symbol: "wand.and.stars") { [weak self] in
            self?.proofreadContext()
        })
        quickActionRow.addArrangedSubview(quickActionButton("Поздравить", symbol: "party.popper") { [weak self] in
            self?.showCongratulationPanel()
        })
        quickActionRow.addArrangedSubview(quickActionButton("Улучшить", symbol: "text.alignleft") { [weak self] in
            self?.improveCurrentText()
        })
        root.addArrangedSubview(quickActionRow)
    }

    private func quickActionButton(_ title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePadding = 5
        configuration.baseForegroundColor = .white
        configuration.baseBackgroundColor = UIColor(white: 0.25, alpha: 1)
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 7, bottom: 5, trailing: 7)
        button.configuration = configuration
        button.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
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
        toolCapsuleWidthConstraint = toolCapsule.widthAnchor.constraint(equalToConstant: 42)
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
        suggestionStack = suggestions
        toolbar.addArrangedSubview(suggestions)

        let emoji = roundButton(symbol: "face.smiling", action: #selector(openEmojiPanel))
        emoji.widthAnchor.constraint(equalToConstant: 42).isActive = true
        emoji.heightAnchor.constraint(equalToConstant: 42).isActive = true
        emojiToolbarButton = emoji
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
        spaceLanguageButton.setTitleColor(.white, for: .normal)
        spaceLanguageButton.titleLabel?.font = .systemFont(ofSize: 19, weight: .regular)
        spaceLanguageButton.setTitle(language.title, for: .normal)
        spaceLanguageButton.accessibilityLabel = "Пробел"
        spaceLanguageButton.accessibilityHint = "Проведите по пробелу влево или вправо, чтобы сменить язык."
        spaceLanguageButton.contentHorizontalAlignment = .center
        spaceLanguageButton.addAction(UIAction { [weak self] _ in self?.insertKey(" ") }, for: .touchUpInside)
        spaceLanguageButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spaceContent.addArrangedSubview(spaceLanguageButton)

        let mic = UIButton(type: .system)
        mic.setImage(UIImage(systemName: "mic"), for: .normal)
        mic.tintColor = UIColor(white: 0.82, alpha: 1)
        mic.widthAnchor.constraint(equalToConstant: 34).isActive = true
        mic.addAction(UIAction { [weak self] _ in
            self?.showMessage("Голосовой ввод доступен через системную диктовку iOS.")
        }, for: .touchUpInside)
        spaceContent.addArrangedSubview(mic)

        let languageSwipe = UIPanGestureRecognizer(target: self, action: #selector(handleLanguageSwipe(_:)))
        languageSwipe.cancelsTouchesInView = true
        languageSwipe.maximumNumberOfTouches = 1
        spaceContainer.addGestureRecognizer(languageSwipe)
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

    private var isEditingTranslationInput: Bool {
        toolMode == .translator && translationHostController == nil && translationInputEditor != nil
    }

    private func replaceTranslationInput(with insertion: String) {
        guard let editor = translationInputEditor else { return }
        let current = editor.text ?? ""
        let ns = current as NSString
        let range = editor.selectedRange
        guard range.location <= ns.length, range.length <= ns.length - range.location else { return }
        editor.text = ns.replacingCharacters(in: range, with: insertion)
        isSuggestionStripHidden = false
        suggestionStack?.isHidden = false
        emojiToolbarButton?.isHidden = false
        editor.selectedRange = NSRange(location: range.location + (insertion as NSString).length, length: 0)
        translationInputText = editor.text ?? ""
        translationPlaceholderLabel?.isHidden = translationInputText.isEmpty
    }

    private func insertKey(_ text: String) {
        isSuggestionStripHidden = false
        suggestionStack?.isHidden = false
        emojiToolbarButton?.isHidden = false

        // Learn a word only when the user commits it with whitespace or punctuation.
        let contextBefore = isEditingTranslationInput
            ? (translationInputEditor?.text ?? "")
            : (textDocumentProxy.documentContextBeforeInput ?? "")
        if text.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            dictionary.learn(currentWordPrefix(in: contextBefore), language: language)
        }

        if isEditingTranslationInput {
            replaceTranslationInput(with: text)
        } else {
            textDocumentProxy.insertText(text)
        }
        if sharedDefaults.bool(forKey: "deeper.keyboard.haptics") {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if isUppercase && text.rangeOfCharacter(from: .letters) != nil {
            isUppercase = false
            rebuildKeys()
        }
        refreshSuggestions()
    }

    private func deleteBackward() {
        isSuggestionStripHidden = false
        suggestionStack?.isHidden = false
        emojiToolbarButton?.isHidden = false
        if isEditingTranslationInput, let editor = translationInputEditor {
            let current = editor.text ?? ""
            let ns = current as NSString
            let range = editor.selectedRange
            if range.length > 0, range.location <= ns.length, range.length <= ns.length - range.location {
                editor.text = ns.replacingCharacters(in: range, with: "")
                editor.selectedRange = NSRange(location: range.location, length: 0)
            } else if range.location > 0, range.location <= ns.length {
                let composed = ns.rangeOfComposedCharacterSequence(at: range.location - 1)
                editor.text = ns.replacingCharacters(in: composed, with: "")
                editor.selectedRange = NSRange(location: composed.location, length: 0)
            }
            translationInputText = editor.text ?? ""
            translationPlaceholderLabel?.isHidden = translationInputText.isEmpty
        } else {
            textDocumentProxy.deleteBackward()
        }
        refreshSuggestions()
    }

    private func toggleShift() {
        isUppercase.toggle()
        rebuildKeys()
    }

    @objc private func handleLanguageSwipe(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let translation = recognizer.translation(in: recognizer.view)
        let horizontalVelocity = recognizer.velocity(in: recognizer.view)
        let isHorizontalSwipe = abs(translation.x) >= 38
            && abs(translation.x) > abs(translation.y) * 1.25
        let isQuickHorizontalSwipe = abs(horizontalVelocity.x) >= 280
            && abs(horizontalVelocity.x) > abs(horizontalVelocity.y) * 1.25
        if isHorizontalSwipe || isQuickHorizontalSwipe {
            toggleLanguage()
        }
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
        let enabled = sharedDefaults.object(forKey: "deeper.keyboard.suggestions") as? Bool ?? true
        guard enabled else {
            for button in suggestionButtons {
                button.setTitle("", for: .normal)
                button.isEnabled = false
            }
            return
        }
        let before = isEditingTranslationInput
            ? (translationInputEditor?.text ?? "")
            : (textDocumentProxy.documentContextBeforeInput ?? "")
        let prefix = currentWordPrefix(in: before)
        let values: [String]
        if prefix.isEmpty {
            values = dictionary.topSuggestions(for: language)
        } else {
            values = dictionary.suggestions(for: prefix, language: language)
        }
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
        dictionary.learn(suggestion, language: language)
        let before = isEditingTranslationInput
            ? (translationInputEditor?.text ?? "")
            : (textDocumentProxy.documentContextBeforeInput ?? "")
        let prefix = currentWordPrefix(in: before)
        if isEditingTranslationInput, let editor = translationInputEditor {
            let ns = editor.text as NSString? ?? ("" as NSString)
            let start = max(0, ns.length - (prefix as NSString).length)
            editor.selectedRange = NSRange(location: start, length: (prefix as NSString).length)
            replaceTranslationInput(with: suggestion + (prefix.isEmpty ? " " : ""))
        } else if prefix.isEmpty {
            textDocumentProxy.insertText(suggestion + " ")
        } else {
            for _ in prefix { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(suggestion)
        }
        refreshSuggestions()
    }

    @objc private func openMenu() {
        if isToolMenuExpanded {
            hidePanel()
            return
        }
        isToolMenuExpanded = true
        rebuildToolCapsule()
        showToolsMenu()
    }

    /// The four-square button stays compact; eight tools open in a separate 2x4 panel.
    private func rebuildToolCapsule() {
        clearArrangedSubviews(in: toolCapsule)
        toolCapsuleWidthConstraint?.constant = 42
        toolCapsule.backgroundColor = UIColor(white: 0.23, alpha: 1)
        toolCapsule.layer.cornerRadius = 21
        toolCapsule.spacing = 0
        toolCapsule.distribution = .fillEqually

        let close = toolbarIcon("xmark") { [weak self] in
            guard let self else { return }
            self.isSuggestionStripHidden = true
            self.suggestionStack?.isHidden = true
            self.emojiToolbarButton?.isHidden = true
            self.view.setNeedsLayout()
        }
        close.accessibilityLabel = "Скрыть подсказки"
        toolCapsule.addArrangedSubview(close)
        suggestionStack?.isHidden = isSuggestionStripHidden
        emojiToolbarButton?.isHidden = isSuggestionStripHidden
        view.setNeedsLayout()
    }

    private func collapseToolMenu() {
        hidePanel()
    }

    private func toolTileButton(_ title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePlacement = .top
        configuration.imagePadding = 4
        configuration.baseForegroundColor = .white
        configuration.baseBackgroundColor = UIColor(white: 0.25, alpha: 1)
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 4, bottom: 7, trailing: 4)
        button.configuration = configuration
        button.titleLabel?.font = .systemFont(ofSize: 11, weight: .medium)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func showToolsMenu() {
        toolMode = .menu
        showPanel(height: 178)
        moveToolPanel(before: toolbar)
        toolbar.isHidden = true
        letterRows.isHidden = true
        bottomRow.isHidden = true
        setKeyboardHeight(258)
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Инструменты", size: 15, color: .white)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 28).isActive = true
        toolPanel.addArrangedSubview(header)

        let rows: [[(String, String, () -> Void)]] = [
            [
                ("Помощник", "sparkles", { [weak self] in self?.showMessage("Сетевой помощник не входит в офлайн-сборку Deeper.") }),
                ("Редактор", "wand.and.stars", { [weak self] in self?.collapseToolMenu(); self?.proofreadContext() }),
                ("Перевод", "character.bubble", { [weak self] in self?.collapseToolMenu(); self?.translateContext() }),
                ("Голос", "mic", { [weak self] in self?.showMessage("Сторонние клавиатуры iOS не получают доступ к микрофону. Для диктовки используйте системную кнопку iOS.") })
            ],
            [
                ("Буфер", "doc.on.clipboard", { [weak self] in self?.collapseToolMenu(); self?.showClipboard() }),
                ("Эмодзи", "face.smiling", { [weak self] in self?.collapseToolMenu(); self?.openEmojiPanel() }),
                ("Темы", "paintbrush", { [weak self] in self?.collapseToolMenu(); self?.showThemesPanel() }),
                ("Параметры", "slider.horizontal.3", { [weak self] in self?.collapseToolMenu(); self?.showInputOptionsPanel() })
            ]
        ]

        for items in rows {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .fill
            row.distribution = .fillEqually
            row.spacing = 6
            for (name, symbol, action) in items {
                row.addArrangedSubview(toolTileButton(name, symbol: symbol, action: action))
            }
            row.heightAnchor.constraint(equalToConstant: 64).isActive = true
            toolPanel.addArrangedSubview(row)
        }
    }

    private func showThemesPanel() {
        toolMode = .menu
        showPanel(height: 112)
        clearArrangedSubviews(in: toolPanel)
        let title = panelLabel("Темы клавиатуры", size: 15, color: .white)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        toolPanel.addArrangedSubview(title)
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6
        row.heightAnchor.constraint(equalToConstant: 52).isActive = true
        row.addArrangedSubview(panelButton("Графит", symbol: "moon.fill") { [weak self] in self?.applyTheme(0); self?.hidePanel() })
        row.addArrangedSubview(panelButton("Сланец", symbol: "circle.lefthalf.filled") { [weak self] in self?.applyTheme(1); self?.hidePanel() })
        row.addArrangedSubview(panelButton("Ночной", symbol: "moon.stars.fill") { [weak self] in self?.applyTheme(2); self?.hidePanel() })
        toolPanel.addArrangedSubview(row)
    }

    private func applyTheme(_ index: Int, persist: Bool = true) {
        switch index {
        case 1:
            backgroundColor = UIColor(red: 0.075, green: 0.09, blue: 0.12, alpha: 1)
            keyColor = UIColor(red: 0.29, green: 0.34, blue: 0.40, alpha: 1)
            modifierColor = UIColor(red: 0.17, green: 0.21, blue: 0.27, alpha: 1)
            accentColor = UIColor(red: 0.20, green: 0.55, blue: 0.82, alpha: 1)
        case 2:
            backgroundColor = .black
            keyColor = UIColor(white: 0.30, alpha: 1)
            modifierColor = UIColor(white: 0.17, alpha: 1)
            accentColor = UIColor(red: 0.38, green: 0.34, blue: 0.96, alpha: 1)
        default:
            backgroundColor = UIColor(white: 0.12, alpha: 1)
            keyColor = UIColor(white: 0.38, alpha: 1)
            modifierColor = UIColor(white: 0.22, alpha: 1)
            accentColor = UIColor(red: 0.28, green: 0.37, blue: 0.98, alpha: 1)
        }
        view.backgroundColor = backgroundColor
        if persist { sharedDefaults.set(index, forKey: "deeper.keyboard.theme") }
        rebuildKeys()
    }

    private func showInputOptionsPanel() {
        toolMode = .menu
        showPanel(height: 136)
        clearArrangedSubviews(in: toolPanel)
        let title = panelLabel("Параметры ввода", size: 15, color: .white)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        toolPanel.addArrangedSubview(title)

        func optionRow(_ name: String, key: String, fallback: Bool) -> UIView {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .center
            row.addArrangedSubview(panelLabel(name, size: 13, color: .white))
            row.addArrangedSubview(UIView())
            let toggle = UISwitch()
            toggle.isOn = sharedDefaults.object(forKey: key) as? Bool ?? fallback
            toggle.addAction(UIAction { [weak self] _ in
                self?.sharedDefaults.set(toggle.isOn, forKey: key)
                self?.refreshSuggestions()
            }, for: .valueChanged)
            row.addArrangedSubview(toggle)
            return row
        }

        toolPanel.addArrangedSubview(optionRow("Словарные подсказки", key: "deeper.keyboard.suggestions", fallback: true))
        toolPanel.addArrangedSubview(optionRow("Тактильный отклик", key: "deeper.keyboard.haptics", fallback: false))
        toolPanel.addArrangedSubview(panelButton("Готово", symbol: "checkmark") { [weak self] in self?.hidePanel() })
    }

    private func showCongratulationPanel() {
        toolMode = .menu
        showPanel(height: 168)
        clearArrangedSubviews(in: toolPanel)
        let title = panelLabel("Поздравить", size: 16, color: .white)
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        toolPanel.addArrangedSubview(title)
        toolPanel.addArrangedSubview(panelLabel("Готовые офлайн-шаблоны поздравлений.", size: 11, color: .lightGray))
        let templates = [
            ("С днём рождения", "С днём рождения! Желаю здоровья, счастья, вдохновения и исполнения самых заветных желаний!"),
            ("С праздником", "Поздравляю с праздником! Пусть каждый день приносит радость, тепло и хорошие новости!"),
            ("С успехом", "Поздравляю с успехом! Ты проделал большую работу — пусть впереди будет ещё больше достижений!")
        ]
        for (name, text) in templates {
            toolPanel.addArrangedSubview(panelButton(name, symbol: "party.popper") { [weak self] in
                self?.textDocumentProxy.insertText(text)
                self?.hidePanel()
                self?.refreshSuggestions()
            })
        }
    }

    private func showProofreaderIntro() {
        toolMode = .proofreader
        showPanel(height: 172)
        clearArrangedSubviews(in: toolPanel)
        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Исправить", size: 18, color: .white)
        title.font = .systemFont(ofSize: 18, weight: .bold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 34).isActive = true
        toolPanel.addArrangedSubview(header)
        toolPanel.addArrangedSubview(panelLabel("Напишите текст и нажмите «Исправить». Deeper проверит орфографию, пунктуацию и грамматику без интернета.", size: 12, color: .lightGray))
        let example = UIView()
        example.backgroundColor = UIColor(white: 0.20, alpha: 1)
        example.layer.cornerRadius = 12
        let label = panelLabel("Кто сказал, что это невозможно?", size: 14, color: .white)
        label.translatesAutoresizingMaskIntoConstraints = false
        example.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: example.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: example.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: example.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: example.bottomAnchor, constant: -10)
        ])
        example.heightAnchor.constraint(equalToConstant: 42).isActive = true
        toolPanel.addArrangedSubview(example)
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
                    self?.insertKey(emoji)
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
        showPanel(height: 178)
        moveToolPanel(before: toolbar)
        toolbar.isHidden = true
        letterRows.isHidden = true
        setKeyboardHeight(366)
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 6

        let title = panelLabel("Буфер обмена", size: 15, color: .white)
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("Выделенное", symbol: "text.cursor") { [weak self] in
            self?.saveSelectedText()
        })
        header.addArrangedSubview(panelButton("Из буфера", symbol: "plus") { [weak self] in
            self?.captureSystemClipboard()
        })
        toolPanel.addArrangedSubview(header)

        let items = clipboardStore.items()
        if items.isEmpty {
            let emptyCard = UIView()
            emptyCard.backgroundColor = UIColor(white: 0.20, alpha: 1)
            emptyCard.layer.cornerRadius = 14
            let content = UIStackView()
            content.axis = .vertical
            content.alignment = .center
            content.spacing = 5
            content.translatesAutoresizingMaskIntoConstraints = false

            let icon = UIImageView(image: UIImage(systemName: "doc.on.clipboard"))
            icon.tintColor = UIColor(white: 0.68, alpha: 1)
            icon.contentMode = .scaleAspectFit
            icon.widthAnchor.constraint(equalToConstant: 25).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 25).isActive = true
            content.addArrangedSubview(icon)

            let emptyTitle = panelLabel("Здесь пока пусто", size: 14, color: .white)
            emptyTitle.font = .systemFont(ofSize: 14, weight: .semibold)
            content.addArrangedSubview(emptyTitle)

            let detail = panelLabel("Сохраните выделенный текст или добавьте текущий фрагмент из буфера iOS.", size: 11, color: .lightGray)
            detail.numberOfLines = 2
            detail.textAlignment = .center
            content.addArrangedSubview(detail)

            emptyCard.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 12),
                content.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -12),
                content.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 8),
                content.bottomAnchor.constraint(equalTo: emptyCard.bottomAnchor, constant: -8)
            ])
            emptyCard.heightAnchor.constraint(equalToConstant: 100).isActive = true
            toolPanel.addArrangedSubview(emptyCard)
        } else {
            let scroll = UIScrollView()
            scroll.heightAnchor.constraint(equalToConstant: 104).isActive = true
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 5
            list.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(list)
            NSLayoutConstraint.activate([
                list.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                list.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
            ])

            for item in items.prefix(5) {
                let row = UIStackView()
                row.axis = .horizontal
                row.alignment = .center
                row.spacing = 5

                let insert = panelButton(String(item.text.prefix(54)), symbol: item.isPinned ? "pin.fill" : "doc.on.clipboard") { [weak self] in
                    self?.textDocumentProxy.insertText(item.text)
                    self?.hidePanel()
                    self?.refreshSuggestions()
                }
                insert.contentHorizontalAlignment = .leading
                insert.titleLabel?.lineBreakMode = .byTruncatingTail
                row.addArrangedSubview(insert)

                let pin = panelButton("", symbol: item.isPinned ? "pin.slash" : "pin") { [weak self] in
                    self?.clipboardStore.togglePin(id: item.id)
                    self?.showClipboard()
                }
                pin.widthAnchor.constraint(equalToConstant: 36).isActive = true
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

        let footer = panelLabel("iOS не передаёт сторонним клавиатурам общую историю копирований. Здесь доступны только сохранённые фрагменты.", size: 10, color: .lightGray)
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
        let initialText = hasSelection ? (selected ?? "") : before + after

        translationBeforeContext = before
        translationAfterContext = after
        translationSelectedContext = hasSelection ? selected : nil
        translationWasContextText = !initialText.isEmpty
        translationInputText = initialText
        translationSourceLanguage = language
        translationTargetLanguage = language.next

        showPanel(height: 184)
        moveToolPanel(before: toolbar)
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Перевод", size: 17, color: .white)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 38).isActive = true
        toolPanel.addArrangedSubview(header)

        let direction = panelButton(
            "\(translationSourceLanguage.title)  →  \(translationTargetLanguage.title)",
            symbol: "arrow.left.arrow.right"
        ) { [weak self] in
            self?.swapTranslationDirection()
        }
        direction.heightAnchor.constraint(equalToConstant: 28).isActive = true
        direction.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        translationDirectionButton = direction
        toolPanel.addArrangedSubview(direction)

        let inputCard = UIView()
        inputCard.backgroundColor = UIColor(white: 0.21, alpha: 1)
        inputCard.layer.cornerRadius = 13
        inputCard.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let editor = UITextView()
        editor.backgroundColor = .clear
        editor.textColor = .white
        editor.font = .systemFont(ofSize: 16)
        editor.textContainerInset = UIEdgeInsets(top: 9, left: 8, bottom: 8, right: 8)
        editor.isScrollEnabled = true
        editor.isEditable = false
        editor.isSelectable = true
        editor.delegate = self
        editor.text = initialText
        editor.selectedRange = NSRange(location: (initialText as NSString).length, length: 0)
        editor.accessibilityLabel = "Текст для перевода"
        editor.translatesAutoresizingMaskIntoConstraints = false
        inputCard.addSubview(editor)

        let placeholder = UILabel()
        placeholder.text = "Введите текст для перевода"
        placeholder.textColor = UIColor(white: 0.66, alpha: 1)
        placeholder.font = .systemFont(ofSize: 16)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isHidden = !initialText.isEmpty
        placeholder.isUserInteractionEnabled = false
        inputCard.addSubview(placeholder)

        NSLayoutConstraint.activate([
            editor.leadingAnchor.constraint(equalTo: inputCard.leadingAnchor, constant: 4),
            editor.trailingAnchor.constraint(equalTo: inputCard.trailingAnchor, constant: -4),
            editor.topAnchor.constraint(equalTo: inputCard.topAnchor, constant: 2),
            editor.bottomAnchor.constraint(equalTo: inputCard.bottomAnchor, constant: -2),
            placeholder.leadingAnchor.constraint(equalTo: inputCard.leadingAnchor, constant: 14),
            placeholder.topAnchor.constraint(equalTo: inputCard.topAnchor, constant: 14)
        ])
        translationInputEditor = editor
        translationPlaceholderLabel = placeholder
        toolPanel.addArrangedSubview(inputCard)

        let controls = UIStackView()
        controls.axis = .horizontal
        controls.spacing = 7
        controls.distribution = .fillEqually
        controls.heightAnchor.constraint(equalToConstant: 36).isActive = true
        controls.addArrangedSubview(panelButton("Перевести", symbol: "arrow.left.arrow.right") { [weak self] in
            self?.startTranslation()
        })
        controls.addArrangedSubview(panelButton("Закрыть", symbol: "xmark") { [weak self] in
            self?.hidePanel()
        })
        toolPanel.addArrangedSubview(controls)
    }

    private func swapTranslationDirection() {
        let previousSource = translationSourceLanguage
        translationSourceLanguage = translationTargetLanguage
        translationTargetLanguage = previousSource
        translationDirectionButton?.setTitle(
            "\(translationSourceLanguage.title)  →  \(translationTargetLanguage.title)",
            for: .normal
        )
    }

    private func startTranslation() {
        let text = (translationInputEditor?.text ?? translationInputText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            showMessage("Введите текст или выделите фрагмент для перевода.")
            return
        }
        translationInputText = text

        if let selected = translationSelectedContext {
            translationWasContextText = selected == text && textDocumentProxy.selectedText == selected
        } else {
            let current = currentContext()
            translationWasContextText = translationBeforeContext + translationAfterContext == text
                && current.before == translationBeforeContext
                && current.after == translationAfterContext
        }

        guard #available(iOS 18.0, *) else {
            showMessage("Для офлайн-перевода требуется iOS 18 или новее.")
            return
        }

        // The text has been captured above; key presses must return to the host field
        // once the translator's editable input card is replaced by the loading state.
        translationInputEditor = nil
        translationPlaceholderLabel = nil
        clearArrangedSubviews(in: toolPanel)
        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Перевод", size: 17, color: .white)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 38).isActive = true
        toolPanel.addArrangedSubview(header)
        toolPanel.addArrangedSubview(panelLabel(
            "\(translationSourceLanguage.title) → \(translationTargetLanguage.title)",
            size: 13,
            color: .lightGray
        ))
        toolPanel.addArrangedSubview(panelLabel("Перевод выполняется на устройстве…", size: 12, color: .white))

        installTranslationHost(
            text: text,
            source: translationSourceLanguage,
            target: translationTargetLanguage
        )
    }

    func textViewDidChange(_ textView: UITextView) {
        guard textView === translationInputEditor else { return }
        translationPlaceholderLabel?.isHidden = !textView.text.isEmpty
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
        showPanel(height: 176)
        moveToolPanel(before: toolbar)
        clearArrangedSubviews(in: toolPanel)

        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        let title = panelLabel("Перевод готов", size: 17, color: .white)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(panelButton("", symbol: "xmark") { [weak self] in self?.hidePanel() })
        header.heightAnchor.constraint(equalToConstant: 38).isActive = true
        toolPanel.addArrangedSubview(header)

        toolPanel.addArrangedSubview(panelLabel(
            "\(translationSourceLanguage.title) → \(translationTargetLanguage.title)",
            size: 12,
            color: .lightGray
        ))

        let resultCard = UITextView()
        resultCard.backgroundColor = UIColor(white: 0.21, alpha: 1)
        resultCard.layer.cornerRadius = 13
        resultCard.textColor = .white
        resultCard.font = .systemFont(ofSize: 17)
        resultCard.textContainerInset = UIEdgeInsets(top: 10, left: 9, bottom: 10, right: 9)
        resultCard.isEditable = false
        resultCard.isScrollEnabled = true
        resultCard.text = translated
        resultCard.heightAnchor.constraint(equalToConstant: 88).isActive = true
        toolPanel.addArrangedSubview(resultCard)

        let controls = UIStackView()
        controls.axis = .horizontal
        controls.spacing = 7
        controls.distribution = .fillEqually
        controls.heightAnchor.constraint(equalToConstant: 42).isActive = true
        controls.addArrangedSubview(panelButton("Вставить", symbol: "checkmark") { [weak self] in
            self?.insertTranslationIntoContext()
        })
        controls.addArrangedSubview(panelButton("Копировать", symbol: "doc.on.doc") { [weak self] in
            guard let self else { return }
            UIPasteboard.general.string = translated
            self.showMessage("Перевод скопирован.")
        })
        toolPanel.addArrangedSubview(controls)
    }

    private func insertTranslationIntoContext() {
        guard let translatedText, !translatedText.isEmpty else { return }

        if translationWasContextText {
            if let selected = translationSelectedContext {
                guard textDocumentProxy.selectedText == selected else {
                    showMessage("Выделение изменилось. Скопируйте перевод или запустите перевод ещё раз.")
                    return
                }
                textDocumentProxy.insertText(translatedText)
            } else {
                let current = currentContext()
                guard current.before == translationBeforeContext,
                      current.after == translationAfterContext else {
                    showMessage("Текст изменился. Скопируйте перевод или запустите перевод ещё раз.")
                    return
                }
                if !translationAfterContext.isEmpty {
                    textDocumentProxy.adjustTextPosition(byCharacterOffset: translationAfterContext.count)
                }
                for _ in translationBeforeContext + translationAfterContext {
                    textDocumentProxy.deleteBackward()
                }
                textDocumentProxy.insertText(translatedText)
            }
        } else {
            textDocumentProxy.insertText(translatedText)
        }

        hidePanel()
        refreshSuggestions()
    }

    private func improveCurrentText() {
        let (before, after) = currentContext()
        let selected = textDocumentProxy.selectedText
        let hasSelection = selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let text = hasSelection ? (selected ?? "") : before + after
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showProofreaderIntro()
            return
        }
        guard text.count <= 3_000 else {
            showMessage("Для проверки выберите фрагмент до 3 000 символов.")
            return
        }
        proofreadInputText = text
        beforeContextForResult = before
        afterContextForResult = after
        selectedTextForResult = hasSelection ? selected : nil
        proofreadDocumentIdentifier = textDocumentProxy.documentIdentifier
        proofreadAttempt = 1
        proofreadContext(thorough: true)
    }

    private func proofreadContext(thorough: Bool = false) {
        if !thorough {
            let (before, after) = currentContext()
            let selected = textDocumentProxy.selectedText
            let hasSelection = selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            let text = hasSelection ? (selected ?? "") : before + after
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                showProofreaderIntro()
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
        editorToolbar.isHidden = false
        quickActionRow.isHidden = true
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
        editorToolbar.isHidden = false
        quickActionRow.isHidden = true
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
        editorToolbar.isHidden = false
        moveToolPanel(after: toolbar)
        removeTranslationHost()
        translationInputEditor = nil
        translationPlaceholderLabel = nil
        toolMode = .hidden
        isToolMenuExpanded = false
        rebuildToolCapsule()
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

    private func moveToolPanel(before target: UIView) {
        root.removeArrangedSubview(toolPanel)
        let index = root.arrangedSubviews.firstIndex(where: { $0 === target }) ?? root.arrangedSubviews.count
        root.insertArrangedSubview(toolPanel, at: index)
    }

    private func moveToolPanel(after target: UIView) {
        root.removeArrangedSubview(toolPanel)
        let index = root.arrangedSubviews.firstIndex(where: { $0 === target }) ?? (root.arrangedSubviews.count - 1)
        root.insertArrangedSubview(toolPanel, at: min(index + 1, root.arrangedSubviews.count))
    }

    private func setKeyboardHeight(_ height: CGFloat) {
        keyboardHeightConstraint?.constant = height
        preferredContentSize = CGSize(width: view.bounds.width, height: height)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func showPanel(height: CGFloat) {
        quickActionRow.isHidden = true
        toolPanel.isHidden = false
        let targetHeight = baseKeyboardHeight - 38 + height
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
        isToolMenuExpanded = false
        moveToolPanel(after: toolbar)
        editorToolbar.isHidden = false
        quickActionRow.isHidden = false
        rebuildToolCapsule()
        toolPanel.isHidden = true
        clearArrangedSubviews(in: toolPanel)
        toolbar.isHidden = false
        letterRows.isHidden = false
        bottomRow.isHidden = false
        keyboardHeightConstraint?.constant = baseKeyboardHeight
        preferredContentSize = CGSize(width: view.bounds.width, height: baseKeyboardHeight)
        translatedText = nil
        translationInputEditor = nil
        translationPlaceholderLabel = nil
        translationDirectionButton = nil
        translationInputText = ""
        translationSelectedContext = nil
        translationWasContextText = false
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
