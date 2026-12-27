import Foundation
import Combine
import SharedModels

public enum KeyboardLanguage: String, Sendable {
    case russian
    case english
    public var title: String { self == .russian ? "RU" : "EN" }
}

@MainActor
public final class KeyboardState: ObservableObject {
    @Published public var mode: KeyboardMode = .letters
    @Published public var shiftState: ShiftState = .uppercased
    @Published public var suggestions: [String] = []
    @Published public var showNumberRow: Bool = false
    @Published public var language: KeyboardLanguage
    @Published public var isToolsExpanded = false
    @Published public var isToolPanelVisible = false
    @Published public var toolTitle = ""
    @Published public var toolMessage = ""
    @Published public var toolCorrection: String?
    @Published public var toolIsBusy = false
    @Published public var clipboardItems: [String] = []
    public var settings: KeyboardSettings

    public init(settings: KeyboardSettings, language: KeyboardLanguage = .russian) {
        self.settings = settings
        self.language = language
        self.showNumberRow = settings.numberRowEnabled
    }
    public func toggleShift() {
        switch shiftState {
        case .lowercased: shiftState = .uppercased
        case .uppercased, .capsLocked: shiftState = .lowercased
        }
    }
    public func enableCapsLock() { shiftState = .capsLocked }
    public func autoLowercase() { if shiftState == .uppercased { shiftState = .lowercased } }
    public func setAutoCapitalize(_ shouldCap: Bool) { if shouldCap && shiftState == .lowercased { shiftState = .uppercased } }
    public func switchToLetters() { mode = .letters }
    public func switchToNumbers() { mode = .numbers }
    public func switchToSymbols() { mode = .symbols }
    public func switchToEmoji() { mode = .emoji }
    public func toggleLanguage() {
        language = language == .russian ? .english : .russian
        mode = .letters
        suggestions = []
        shiftState = .uppercased
    }
    public func toggleNumberRow() {
        showNumberRow.toggle()
        settings.numberRowEnabled = showNumberRow
    }
    public var currentLayout: KeyboardLayout {
        switch mode {
        case .letters: return language == .russian ? LayoutProvider.qwertyRussian : LayoutProvider.qwerty
        case .numbers: return LayoutProvider.numbers
        case .symbols: return LayoutProvider.symbols
        case .emoji: return language == .russian ? LayoutProvider.qwertyRussian : LayoutProvider.qwerty
        }
    }
}
