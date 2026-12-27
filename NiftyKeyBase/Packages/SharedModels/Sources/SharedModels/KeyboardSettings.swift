import Foundation

public struct KeyboardSettings: Sendable {
    public var hapticFeedbackEnabled: Bool
    public var soundFeedbackEnabled: Bool
    public var autocorrectEnabled: Bool
    public var predictionsEnabled: Bool
    public var swipeTypingEnabled: Bool
    public var numberRowEnabled: Bool
    public var doubleSpacePeriodEnabled: Bool
    public var autoCapsEnabled: Bool
    public var longPressDelayAlphanumeric: Double
    public var longPressDelayPunctuation: Double
    public var customBackgroundColorRed: Double?
    public var customBackgroundColorGreen: Double?
    public var customBackgroundColorBlue: Double?

    public init(
        hapticFeedbackEnabled: Bool = true,
        soundFeedbackEnabled: Bool = false,
        autocorrectEnabled: Bool = false,
        predictionsEnabled: Bool = true,
        swipeTypingEnabled: Bool = false,
        numberRowEnabled: Bool = false,
        doubleSpacePeriodEnabled: Bool = true,
        autoCapsEnabled: Bool = true,
        longPressDelayAlphanumeric: Double = 0.10,
        longPressDelayPunctuation: Double = 0.10,
        customBackgroundColorRed: Double? = nil,
        customBackgroundColorGreen: Double? = nil,
        customBackgroundColorBlue: Double? = nil
    ) {
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.soundFeedbackEnabled = soundFeedbackEnabled
        self.autocorrectEnabled = autocorrectEnabled
        self.predictionsEnabled = predictionsEnabled
        self.swipeTypingEnabled = swipeTypingEnabled
        self.numberRowEnabled = numberRowEnabled
        self.doubleSpacePeriodEnabled = doubleSpacePeriodEnabled
        self.autoCapsEnabled = autoCapsEnabled
        self.longPressDelayAlphanumeric = longPressDelayAlphanumeric
        self.longPressDelayPunctuation = longPressDelayPunctuation
        self.customBackgroundColorRed = customBackgroundColorRed
        self.customBackgroundColorGreen = customBackgroundColorGreen
        self.customBackgroundColorBlue = customBackgroundColorBlue
    }

    public static func load() -> KeyboardSettings {
        let defaults = UserDefaults.standard
        return KeyboardSettings(
            hapticFeedbackEnabled: defaults.object(forKey: "hapticFeedback") as? Bool ?? true,
            soundFeedbackEnabled: defaults.object(forKey: "soundFeedback") as? Bool ?? false,
            autocorrectEnabled: defaults.object(forKey: "autocorrect") as? Bool ?? false,
            predictionsEnabled: defaults.object(forKey: "predictions") as? Bool ?? true,
            swipeTypingEnabled: defaults.object(forKey: "swipeTyping") as? Bool ?? false,
            numberRowEnabled: defaults.object(forKey: "numberRow") as? Bool ?? false,
            doubleSpacePeriodEnabled: defaults.object(forKey: "doubleSpacePeriod") as? Bool ?? true,
            autoCapsEnabled: defaults.object(forKey: "autoCaps") as? Bool ?? true,
            longPressDelayAlphanumeric: defaults.object(forKey: "longPressDelayAlphanumeric") as? Double ?? 0.10,
            longPressDelayPunctuation: defaults.object(forKey: "longPressDelayPunctuation") as? Double ?? 0.10,
            customBackgroundColorRed: defaults.object(forKey: "customBackgroundColorRed") as? Double,
            customBackgroundColorGreen: defaults.object(forKey: "customBackgroundColorGreen") as? Double,
            customBackgroundColorBlue: defaults.object(forKey: "customBackgroundColorBlue") as? Double
        )
    }

    public func save() {
        let defaults = UserDefaults.standard
        defaults.set(hapticFeedbackEnabled, forKey: "hapticFeedback")
        defaults.set(soundFeedbackEnabled, forKey: "soundFeedback")
        defaults.set(autocorrectEnabled, forKey: "autocorrect")
        defaults.set(predictionsEnabled, forKey: "predictions")
        defaults.set(swipeTypingEnabled, forKey: "swipeTyping")
        defaults.set(numberRowEnabled, forKey: "numberRow")
        defaults.set(doubleSpacePeriodEnabled, forKey: "doubleSpacePeriod")
        defaults.set(autoCapsEnabled, forKey: "autoCaps")
        defaults.set(longPressDelayAlphanumeric, forKey: "longPressDelayAlphanumeric")
        defaults.set(longPressDelayPunctuation, forKey: "longPressDelayPunctuation")
        if let red = customBackgroundColorRed,
           let green = customBackgroundColorGreen,
           let blue = customBackgroundColorBlue {
            defaults.set(red, forKey: "customBackgroundColorRed")
            defaults.set(green, forKey: "customBackgroundColorGreen")
            defaults.set(blue, forKey: "customBackgroundColorBlue")
        } else {
            defaults.removeObject(forKey: "customBackgroundColorRed")
            defaults.removeObject(forKey: "customBackgroundColorGreen")
            defaults.removeObject(forKey: "customBackgroundColorBlue")
        }
    }
}
