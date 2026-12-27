import UIKit
import SwiftUI
import SharedModels
import KeyboardCore
import ThemeEngine

final class KeyboardInputView: UIInputView {
    override var safeAreaInsets: UIEdgeInsets {
        return .zero
    }
    
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        superview?.backgroundColor = backgroundColor
    }
}

final class KeyboardViewController: UIInputViewController, TextDocumentProxyProvider {
    
    var documentProxy: UITextDocumentProxy {
        textDocumentProxy
    }

    private var hostingController: UIHostingController<KeyboardRootView>?
    private var keyboardState: KeyboardState!
    private var inputCoordinator: InputCoordinator!
    private var hapticEngine: HapticEngine!
    private var backspaceTimer: BackspaceTimer!
    private var spacebarGesture: SpacebarCursorGesture!
    private var soundEngine: SoundEngine!

    private var heightConstraint: NSLayoutConstraint?
    private var backgroundView: UIView?
    private var lastShiftTapTime: Date?

    private let dictionaryService = NOVADictionaryService()
    private let clipboardStore = NOVAClipboardStore()
    private let offlineProofreader = NOVAOfflineProofreader()
    private var proofreadTask: Task<Void, Never>?
    private var translationHostController: UIHostingController<NOVATranslationTaskHost>?
    private var replacementSnapshotBefore = ""
    private var replacementSnapshotAfter = ""
    private var replacementSelectedText: String?
    private var currentToolReplacement: String?

    override func loadView() {
        let customInputView = KeyboardInputView(frame: .zero, inputViewStyle: .keyboard)
        customInputView.backgroundColor = loadBackgroundUIColor()
        customInputView.allowsSelfSizing = true
        self.inputView = customInputView
    }
    
    private func loadBackgroundUIColor() -> UIColor {
        let settings = KeyboardSettings.load()
        if let r = settings.customBackgroundColorRed,
           let g = settings.customBackgroundColorGreen,
           let b = settings.customBackgroundColorBlue {
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        }
        let isDark = traitCollection.userInterfaceStyle == .dark
        return isDark 
            ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
            : UIColor(red: 0.8196078431, green: 0.8274509804, blue: 0.8509803922, alpha: 1.0)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupEngines()
        applyCustomColorIfSet()
        
        let bgColor = loadBackgroundUIColor()
        view.backgroundColor = bgColor
        inputView?.backgroundColor = bgColor
        inputView?.superview?.backgroundColor = bgColor
        
        setupUI()
        setupHeightConstraint()
    }
    
    private func applyCustomColorIfSet() {
        let settings = KeyboardSettings.load()
        if let r = settings.customBackgroundColorRed,
           let g = settings.customBackgroundColorGreen,
           let b = settings.customBackgroundColorBlue {
            ThemeProvider.shared.setCustomBackgroundColor(red: r, green: g, blue: b)
        } else {
            ThemeProvider.shared.setCustomBackgroundColor(nil)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateColorScheme()
        updateAutoCapitalization()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateAutoCapitalization()
        updatePredictions()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateColorScheme()
    }

    // MARK: - Setup

    private func setupEngines() {
        let settings = KeyboardSettings.load()
        let savedLanguage = NOVAKeyboardPreferences.language
        let initialLanguage: KeyboardLanguage = savedLanguage == .russian ? .russian : .english
        primaryLanguage = savedLanguage.keyboardPrimaryLanguageIdentifier
        keyboardState = KeyboardState(settings: settings, language: initialLanguage)
        dictionaryService.loadLexicon(from: self)
        inputCoordinator = InputCoordinator(proxyProvider: self, settings: settings)
        hapticEngine = HapticEngine()
        hapticEngine.isEnabled = settings.hapticFeedbackEnabled
        soundEngine = SoundEngine()
        soundEngine.isEnabled = settings.soundFeedbackEnabled
        backspaceTimer = BackspaceTimer()
        spacebarGesture = SpacebarCursorGesture()

        backspaceTimer.onDeleteCharacter = { [weak self] in
            self?.inputCoordinator.deleteBackward()
            self?.hapticEngine.deleteTap()
        }
        backspaceTimer.onDeleteWord = { [weak self] in
            self?.inputCoordinator.deleteWord()
            self?.hapticEngine.deleteTap()
        }

        spacebarGesture.onCursorMove = { [weak self] offset in
            self?.inputCoordinator.moveCursor(offset: offset)
            self?.hapticEngine.selectionChanged()
        }
    }

    private func setupUI() {
        setupBackgroundView()
        
        var rootView = KeyboardRootView(
            state: keyboardState,
            onKeyTap: { [weak self] key in self?.handleKeyTap(key) },
            onKeyLongPress: { [weak self] key in self?.handleKeyLongPress(key) },
            onKeyRelease: { [weak self] key in self?.handleKeyRelease(key) },
            onSuggestionTap: { [weak self] suggestion in self?.handleSuggestion(suggestion) },
            onSpacebarDragBegan: { [weak self] point in self?.spacebarGesture.began(at: point) },
            onSpacebarDragMoved: { [weak self] point in self?.spacebarGesture.moved(to: point) },
            onSpacebarDragEnded: { [weak self] in self?.spacebarGesture.ended() },
            onNextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            onLanguageToggle: { [weak self] in self?.toggleLanguage() },
            onProofread: { [weak self] in self?.proofreadContext() },
            onClipboard: { [weak self] in self?.showClipboard() },
            onTranslate: { [weak self] in self?.translateContext() },
            onCaptureClipboard: { [weak self] in self?.captureSystemClipboard() },
            onApplyCorrection: { [weak self] in self?.applyCurrentReplacement() },
            onDismissToolPanel: { [weak self] in self?.dismissToolPanel() },
            onClipboardSelect: { [weak self] value in self?.insertClipboardItem(value) }
        )
        rootView.onEmojiTap = { [weak self] emoji in
            self?.inputCoordinator.insertCharacter(emoji)
            self?.hapticEngine.keyTap()
        }
        rootView.onAlternateChar = { [weak self] char in
            self?.inputCoordinator.insertCharacter(char)
            self?.hapticEngine.keyTap()
            self?.keyboardState.autoLowercase()
            self?.updatePredictions()
        }

        let hostingVC = UIHostingController(rootView: rootView)
        hostingVC.view.translatesAutoresizingMaskIntoConstraints = false
        hostingVC.view.backgroundColor = .clear
        if #available(iOS 16.0, *) {
            hostingVC.sizingOptions = .intrinsicContentSize
        }
        if #available(iOS 16.4, *) {
            hostingVC.safeAreaRegions = []
        }

        addChild(hostingVC)
        view.addSubview(hostingVC.view)
        hostingVC.didMove(toParent: self)

        NSLayoutConstraint.activate([
            hostingVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingVC.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        self.hostingController = hostingVC
    }

    private func setupBackgroundView() {
        let bgView = UIView()
        bgView.translatesAutoresizingMaskIntoConstraints = false
        bgView.backgroundColor = loadBackgroundUIColor()
        view.addSubview(bgView)
        
        // Pin to inputView edges, ignoring safe area
        if let inputView = self.inputView {
            NSLayoutConstraint.activate([
                bgView.leadingAnchor.constraint(equalTo: inputView.leadingAnchor),
                bgView.trailingAnchor.constraint(equalTo: inputView.trailingAnchor),
                bgView.topAnchor.constraint(equalTo: inputView.topAnchor),
                bgView.bottomAnchor.constraint(equalTo: inputView.bottomAnchor)
            ])
        } else {
            NSLayoutConstraint.activate([
                bgView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                bgView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bgView.topAnchor.constraint(equalTo: view.topAnchor),
                bgView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }
        
        self.backgroundView = bgView
    }

    // MARK: - Input Handling

    private func handleKeyTap(_ key: KeyDefinition) {
        switch key.type {
        case .character, .number, .special:
            let char = keyboardState.shiftState.isUppercased
                ? key.primary.uppercased()
                : key.primary
            inputCoordinator.insertCharacter(char)
            hapticEngine.keyTap()
            soundEngine.keyClick()
            keyboardState.autoLowercase()
            updatePredictions()

        case .space:
            learnCommittedWord()
            let inserted = inputCoordinator.insertSpace()
            hapticEngine.keyTap()
            updateAutoCapitalization()
            soundEngine.keyClick()
            if inserted {
                updateAutoCapitalization()
            }
            updatePredictions()

        case .backspace:
            inputCoordinator.deleteBackward()
            hapticEngine.deleteTap()
            soundEngine.deleteClick()
            backspaceTimer.start()
            updatePredictions()

        case .returnKey:
            inputCoordinator.insertReturn()
            hapticEngine.keyTap()
            soundEngine.keyClick()
            updateAutoCapitalization()

        case .shift:
            let now = Date()
            if let lastTap = lastShiftTapTime,
               now.timeIntervalSince(lastTap) < 0.3 {
                keyboardState.enableCapsLock()
                lastShiftTapTime = nil
            } else {
                keyboardState.toggleShift()
                lastShiftTapTime = now
            }
            hapticEngine.modifierTap()
            soundEngine.modifierClick()

        case .numeric:
            if keyboardState.mode == .letters {
                keyboardState.switchToNumbers()
            } else {
                keyboardState.switchToLetters()
            }
            hapticEngine.modifierTap()

        case .symbols:
            if keyboardState.mode == .symbols {
                keyboardState.switchToNumbers()
            } else {
                keyboardState.switchToSymbols()
            }
            hapticEngine.modifierTap()

        case .emoji:
            keyboardState.switchToEmoji()
            hapticEngine.modifierTap()

        case .globe:
            advanceToNextInputMode()

        case .period:
            inputCoordinator.insertCharacter(".")
            hapticEngine.keyTap()
            keyboardState.autoLowercase()
            updateAutoCapitalization()
            updatePredictions()

        case .comma:
            inputCoordinator.insertCharacter(",")
            hapticEngine.keyTap()
            updatePredictions()
        }
    }

    private func handleKeyLongPress(_ key: KeyDefinition) {
        switch key.type {
        case .period:
            hapticEngine.modifierTap()
        case .backspace:
            // Already handled by timer in tap
            break
        default:
            break
        }
    }

    private func handleKeyRelease(_ key: KeyDefinition) {
        switch key.type {
        case .backspace:
            backspaceTimer.stop()
        case .period:
            break
        default:
            break
        }
    }

    private func handleSuggestion(_ suggestion: String) {
        guard let context = inputCoordinator.contextBeforeInput else { return }
        let words = context.components(separatedBy: .whitespacesAndNewlines)
        guard let currentWord = words.last, !currentWord.isEmpty else { return }
        for _ in currentWord { inputCoordinator.deleteBackward() }
        inputCoordinator.insertCharacter(suggestion + " ")
        dictionaryService.learn(suggestion, language: currentNOVALanguage)
        hapticEngine.keyTap()
        keyboardState.suggestions = []
        updateAutoCapitalization()
        updatePredictions()
    }

    // MARK: - Updates

    private func updateAutoCapitalization() {
        let shouldCap = inputCoordinator.shouldAutoCapitalize()
        keyboardState.setAutoCapitalize(shouldCap)
    }

    private var currentNOVALanguage: NOVALanguage {
        keyboardState.language == .russian ? .russian : .english
    }

    private func updatePredictions() {
        guard keyboardState.settings.predictionsEnabled else {
            keyboardState.suggestions = []
            return
        }
        guard let context = inputCoordinator.contextBeforeInput else {
            keyboardState.suggestions = []
            return
        }
        let prefix = context.components(separatedBy: .whitespacesAndNewlines).last ?? ""
        keyboardState.suggestions = dictionaryService.suggestions(
            for: prefix,
            language: currentNOVALanguage,
            maximum: 3
        )
    }

    private func learnCommittedWord() {
        guard let context = inputCoordinator.contextBeforeInput else { return }
        let word = context.components(separatedBy: .whitespacesAndNewlines).last ?? ""
        dictionaryService.learn(word, language: currentNOVALanguage)
    }

    private func toggleLanguage() {
        keyboardState.toggleLanguage()
        primaryLanguage = currentNOVALanguage.keyboardPrimaryLanguageIdentifier
        NOVAKeyboardPreferences.setLanguage(currentNOVALanguage)
        updatePredictions()
        updateAutoCapitalization()
    }

    private func dismissToolPanel() {
        proofreadTask?.cancel()
        proofreadTask = nil
        translationHostController?.willMove(toParent: nil)
        translationHostController?.view.removeFromSuperview()
        translationHostController?.removeFromParent()
        translationHostController = nil
        keyboardState.isToolPanelVisible = false
        keyboardState.toolTitle = ""
        keyboardState.toolMessage = ""
        keyboardState.toolCorrection = nil
        keyboardState.clipboardItems = []
        keyboardState.toolIsBusy = false
        currentToolReplacement = nil
        updateHeight()
        view.setNeedsLayout()
    }

    private func showClipboard() {
        keyboardState.toolTitle = "Буфер обмена"
        keyboardState.toolMessage = hasFullAccess
            ? "Общая история хранится локально на устройстве. Можно выбрать любой сохранённый фрагмент."
            : "Для записи в общую историю и чтения системного буфера включи «Разрешить полный доступ». Сохранённые ранее фрагменты остаются доступны для чтения."
        keyboardState.toolCorrection = nil
        keyboardState.toolIsBusy = false
        keyboardState.clipboardItems = clipboardStore.items().map(\.text)
        keyboardState.isToolPanelVisible = true
        heightConstraint?.constant = keyboardState.showNumberRow ? 430 : 390
        view.setNeedsLayout()
    }

    private func captureSystemClipboard() {
        // The system pasteboard is available to a custom keyboard only after
        // the user explicitly grants Full Access in iOS Settings.
        guard hasFullAccess else {
            keyboardState.toolTitle = "Буфер обмена"
            keyboardState.toolMessage = "Для чтения системного буфера включи «Разрешить полный доступ» для Deeper в Настройки → Основные → Клавиатура. Текст остаётся на устройстве; сетевой отправки нет."
            keyboardState.toolCorrection = nil
            keyboardState.toolIsBusy = false
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 430 : 390
            view.setNeedsLayout()
            return
        }
        guard let value = UIPasteboard.general.string, !value.isEmpty else {
            keyboardState.toolTitle = "Буфер обмена"
            keyboardState.toolMessage = "В системном буфере нет текста."
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 430 : 390
            return
        }
        _ = clipboardStore.add(value)
        showClipboard()
    }

    private func insertClipboardItem(_ value: String) {
        textDocumentProxy.insertText(value)
        dismissToolPanel()
        updatePredictions()
    }

    private func proofreadContext() {
        let selected = textDocumentProxy.selectedText
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let input = selected ?? (before + after)
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            keyboardState.toolTitle = "Исправить текст"
            keyboardState.toolMessage = "Сначала введи текст, который нужно проверить."
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
            return
        }
        guard input.count <= 3_000 else {
            keyboardState.toolTitle = "Исправить текст"
            keyboardState.toolMessage = "Для безопасной замены выбери фрагмент не длиннее 3000 символов."
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
            return
        }

        replacementSnapshotBefore = before
        replacementSnapshotAfter = after
        replacementSelectedText = selected
        currentToolReplacement = nil
        keyboardState.toolTitle = "Deeper · проверка"
        keyboardState.toolMessage = "Проверяю орфографию, грамматику и пунктуацию локально…"
        keyboardState.toolCorrection = nil
        keyboardState.toolIsBusy = true
        keyboardState.isToolPanelVisible = true
        heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
        view.setNeedsLayout()

        proofreadTask?.cancel()
        proofreadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.offlineProofreader.proofread(input, language: self.currentNOVALanguage)
            guard !Task.isCancelled else { return }
            self.currentToolReplacement = result.hasChanges ? result.corrected : nil
            self.keyboardState.toolTitle = "Deeper · исправление"
            self.keyboardState.toolMessage = result.hasChanges
                ? result.engineLabel
                : "Возможных исправлений не найдено. Проверка выполнена локально."
            self.keyboardState.toolCorrection = self.currentToolReplacement
            self.keyboardState.toolIsBusy = false
            self.view.setNeedsLayout()
        }
    }

    private func applyCurrentReplacement() {
        guard let replacement = currentToolReplacement else { return }
        if let selected = replacementSelectedText {
            guard textDocumentProxy.selectedText == selected else {
                keyboardState.toolMessage = "Выделение изменилось. Запусти проверку ещё раз."
                return
            }
            textDocumentProxy.insertText(replacement)
        } else {
            let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
            let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""
            guard currentBefore == replacementSnapshotBefore,
                  currentAfter == replacementSnapshotAfter else {
                keyboardState.toolMessage = "Текст изменился после проверки. Запусти проверку ещё раз."
                return
            }
            if !currentAfter.isEmpty {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: currentAfter.count)
            }
            for _ in replacementSnapshotBefore + replacementSnapshotAfter {
                textDocumentProxy.deleteBackward()
            }
            textDocumentProxy.insertText(replacement)
        }
        dismissToolPanel()
        updatePredictions()
    }

    private func translateContext() {
        let selected = textDocumentProxy.selectedText
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let input = selected ?? (before + after)
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            keyboardState.toolTitle = "Перевод"
            keyboardState.toolMessage = "Сначала введи текст для перевода."
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
            return
        }
        guard input.count <= 2_000 else {
            keyboardState.toolTitle = "Перевод"
            keyboardState.toolMessage = "Для безопасной замены выбери фрагмент не длиннее 2000 символов."
            keyboardState.isToolPanelVisible = true
            heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
            return
        }
        replacementSnapshotBefore = before
        replacementSnapshotAfter = after
        replacementSelectedText = selected
        currentToolReplacement = nil
        keyboardState.toolTitle = "Перевод"
        keyboardState.toolMessage = "Используется системная on-device модель Apple. Заранее загрузи языки RU и EN."
        keyboardState.toolCorrection = nil
        keyboardState.toolIsBusy = true
        keyboardState.isToolPanelVisible = true
        heightConstraint?.constant = keyboardState.showNumberRow ? 450 : 410
        view.setNeedsLayout()
        installTranslationHost(text: input)
    }

    private func installTranslationHost(text: String) {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            let source = currentNOVALanguage
            let target = source.next
            let host = UIHostingController(
                rootView: NOVATranslationTaskHost(
                    text: text,
                    sourceIdentifier: source.translationIdentifier,
                    targetIdentifier: target.translationIdentifier
                ) { [weak self] translated, error in
                    guard let self else { return }
                    self.keyboardState.toolIsBusy = false
                    if let translated {
                        self.currentToolReplacement = translated
                        self.keyboardState.toolTitle = "Перевод · " + target.title
                        self.keyboardState.toolMessage = "Переведено локально на устройстве."
                        self.keyboardState.toolCorrection = translated
                    } else {
                        self.keyboardState.toolMessage = error ?? "Системная модель перевода недоступна. Проверь загрузку языков RU и EN."
                    }
                    self.view.setNeedsLayout()
                }
            )
            host.view.translatesAutoresizingMaskIntoConstraints = false
            host.view.alpha = 0.01
            host.view.isUserInteractionEnabled = false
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
        } else {
            keyboardState.toolIsBusy = false
            keyboardState.toolMessage = "Для офлайн-перевода требуется iOS 18 или новее."
        }
        #else
        keyboardState.toolIsBusy = false
        keyboardState.toolMessage = "Apple Translation недоступен в этой сборке."
        #endif
    }


    private func updateColorScheme() {
        applyCustomColorIfSet()
        
        let isDark = traitCollection.userInterfaceStyle == .dark
        ThemeProvider.shared.applyTheme(for: isDark ? .dark : .light)
        
        // Update UIKit background to match theme
        let theme = ThemeProvider.shared.currentTheme
        let bgColor = UIColor(theme.backgroundColor)
        view.backgroundColor = bgColor
        inputView?.backgroundColor = bgColor
        inputView?.superview?.backgroundColor = bgColor
        backgroundView?.backgroundColor = bgColor
    }

    // MARK: - Height

    private func setupHeightConstraint() {
        guard let inputView = self.inputView else { return }
        let height: CGFloat = keyboardState.showNumberRow ? 350 : 300
        heightConstraint = inputView.heightAnchor.constraint(equalToConstant: height)
        heightConstraint?.priority = .defaultHigh
        heightConstraint?.isActive = true
    }

    private func updateHeight() {
        let height: CGFloat = keyboardState.showNumberRow ? 350 : 300
        heightConstraint?.constant = height
    }
}
