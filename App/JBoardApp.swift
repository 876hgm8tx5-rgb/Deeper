import SwiftUI

@main
struct DeeperApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @State private var sample = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Your words. On your iPhone.", systemImage: "keyboard")
                    Text("Deeper is an offline Russian-English keyboard. Swipe left or right on the spacebar to switch languages. Word completion, typo correction, and learned word pairs stay on this iPhone.")
                }
                Section("Enable Deeper") {
                    Text("1. Open Settings → General → Keyboard → Keyboards → Add New Keyboard.")
                    Text("2. Choose Deeper.")
                    Text("3. Full Access is not requested. Deeper does not use a network connection, analytics, or cloud services.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("4. In any supported text field, hold the globe key and choose Deeper.")
                }
                Section("Try it here") {
                    TextEditor(text: $sample)
                        .frame(minHeight: 120)
                        .accessibilityLabel("Keyboard test area")
                    Text("Tap Shift for one capital; hold Shift for caps lock. Tap 123 for numbers and punctuation. Swipe the spacebar left or right to switch Russian and English. Tap a candidate to accept it; Deeper never silently rewrites your text.")
                        .font(.footnote)
                }
                Section("Keyboard settings & dictionary") {
                    Text("Tap ⚙ on Deeper to toggle suggestions, explicitly save the current word, or clear your saved dictionary.")
                    Text("Settings and saved words stay in the keyboard’s own storage. This host app does not share or edit that storage. Text in the test area is not saved.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Dictionary") {
                    NavigationLink("Dictionary credits & licenses") {
                        ScrollView {
                            Text((Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt")
                                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "Dictionary notices unavailable")
                                .font(.footnote).textSelection(.enabled).padding()
                        }.navigationTitle("Dictionary credits")
                    }
                    Text("The English dictionary contains 82,834 words. A Russian frequency dictionary is bundled separately. Suggestions handle one missing, extra, wrong or swapped letter, including in unfinished words. After a space, local word-pair frequencies and words you type suggest the next word. The keyboard settings let you stop learning or clear learned predictions. Tap to accept and add a trailing space. Or swipe across a word and lift: choose an alternative in the bar if needed. The first backspace undoes the whole swiped word. Swipe typing can be disabled in keyboard settings.")
                    Text("iOS uses its own keyboard for passwords and some phone-number fields. Apps can also disallow custom keyboards.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Deeper")
        }
    }
}
