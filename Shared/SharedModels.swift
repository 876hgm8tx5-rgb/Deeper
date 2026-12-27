import Foundation

/// Shared language state used by the containing app and the keyboard extension.
enum NOVALanguage: String, CaseIterable, Codable {
    case russian
    case english

    var title: String { self == .russian ? "Русский" : "English" }
    var localeIdentifier: String { self == .russian ? "ru_RU" : "en_US" }
    var translationIdentifier: String { self == .russian ? "ru" : "en" }
    var keyboardPrimaryLanguageIdentifier: String { self == .russian ? "ru-RU" : "en-US" }
    var next: NOVALanguage { self == .russian ? .english : .russian }
}


enum NOVAKeyboardPreferences {
    private static let languageKey = "nova.keyboard.language.v1"

    private static var defaults: UserDefaults {
        UserDefaults.standard
    }

    static var language: NOVALanguage {
        guard let rawValue = defaults.string(forKey: languageKey),
              let value = NOVALanguage(rawValue: rawValue) else { return .russian }
        return value
    }

    static func setLanguage(_ language: NOVALanguage) {
        defaults.set(language.rawValue, forKey: languageKey)
    }
}

struct NOVAClipboardItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var text: String
    var createdAt: Date = Date()
    var isPinned: Bool = false
}

/// App Group-backed history. iOS does not expose a passive, system-wide clipboard
/// history API, so NOVA stores clips only after the user explicitly saves/captures them.
final class NOVAClipboardStore {
    static let appGroup = "group.com.deeperkeyboard.shared"
    private let key = "nova.clipboard.items.v1"
    private let defaults: UserDefaults
    private let maximumItems = 100

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? UserDefaults(suiteName: Self.appGroup) ?? .standard
    }

    func items() -> [NOVAClipboardItem] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([NOVAClipboardItem].self, from: data) else {
            return []
        }
        return decoded.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned && !$1.isPinned }
            return $0.createdAt > $1.createdAt
        }
    }

    @discardableResult
    func add(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        var current = items()
        if current.contains(where: { $0.text == trimmed }) { return true }
        current.insert(NOVAClipboardItem(text: trimmed), at: 0)
        current = Array(current.prefix(maximumItems))
        save(current)
        return true
    }

    func delete(id: UUID) {
        save(items().filter { $0.id != id })
    }

    func togglePin(id: UUID) {
        var current = items()
        guard let index = current.firstIndex(where: { $0.id == id }) else { return }
        current[index].isPinned.toggle()
        save(current)
    }

    func clearUnpinned() {
        save(items().filter(\.isPinned))
    }

    private func save(_ items: [NOVAClipboardItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: key)
    }
}
