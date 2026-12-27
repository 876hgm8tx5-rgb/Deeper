import SwiftUI
import SharedModels
import KeyboardCore
import ThemeEngine

struct KeyboardRootView: View {
    @ObservedObject var state: KeyboardState
    @ObservedObject var theme = ThemeProvider.shared

    let onKeyTap: (KeyDefinition) -> Void
    let onKeyLongPress: (KeyDefinition) -> Void
    let onKeyRelease: (KeyDefinition) -> Void
    let onSuggestionTap: (String) -> Void
    let onSpacebarDragBegan: (CGPoint) -> Void
    let onSpacebarDragMoved: (CGPoint) -> Void
    let onSpacebarDragEnded: () -> Void
    let onNextKeyboard: () -> Void
    let onLanguageToggle: () -> Void
    let onProofread: () -> Void
    let onClipboard: () -> Void
    let onTranslate: () -> Void
    let onCaptureClipboard: () -> Void
    let onApplyCorrection: () -> Void
    let onDismissToolPanel: () -> Void
    let onClipboardSelect: (String) -> Void
    var onEmojiTap: ((String) -> Void)?
    var onAlternateChar: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 4) {
            toolbar
            if state.isToolPanelVisible { toolPanel }
            if state.mode == .emoji {
                EmojiKeyboardView(
                    theme: theme.currentTheme,
                    onEmojiTap: { emoji in onEmojiTap?(emoji) },
                    onBackToLetters: { state.switchToLetters() }
                )
            } else {
                SuggestionBarView(
                    suggestions: state.suggestions,
                    theme: theme.currentTheme,
                    onTap: onSuggestionTap
                )
                KeyGridView(
                    layout: state.currentLayout,
                    shiftState: state.shiftState,
                    showNumberRow: state.showNumberRow,
                    theme: theme.currentTheme,
                    longPressDelayAlphanumeric: state.settings.longPressDelayAlphanumeric,
                    longPressDelayPunctuation: state.settings.longPressDelayPunctuation,
                    onKeyTap: onKeyTap,
                    onKeyLongPress: onKeyLongPress,
                    onKeyRelease: onKeyRelease,
                    onSpacebarDragBegan: onSpacebarDragBegan,
                    onSpacebarDragMoved: onSpacebarDragMoved,
                    onSpacebarDragEnded: onSpacebarDragEnded,
                    onNextKeyboard: onNextKeyboard,
                    onAlternateChar: onAlternateChar
                )
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { theme.currentTheme.backgroundColor.ignoresSafeArea() }
        .coordinateSpace(name: "keyboard")
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            toolbarButton("square.grid.2x2", label: "Инструменты") {
                state.isToolsExpanded.toggle()
            }
            if state.isToolsExpanded {
                toolbarButton("doc.on.clipboard", label: "Буфер обмена", action: onClipboard)
                toolbarButton("character.bubble", label: "Перевод", action: onTranslate)
                toolbarButton("doc.on.clipboard.fill", label: "Добавить из буфера iOS", action: onCaptureClipboard)
            }
            Spacer(minLength: 0)
            Button(action: onLanguageToggle) {
                Text(state.language.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.currentTheme.textColor)
                    .frame(width: 38, height: 32)
                    .background(theme.currentTheme.keyColor, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Язык \(state.language.title)")
            .accessibilityIdentifier("DeeperLanguageToggle")
            Button(action: onProofread) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 32)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Исправить грамматику и пунктуацию")
            .accessibilityIdentifier("DeeperProofreadButton")
        }
        .frame(height: 36)
    }

    private func toolbarButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.currentTheme.textColor)
                .frame(width: 34, height: 32)
                .background(theme.currentTheme.keyColor, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(label)
    }

    private var toolPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(state.toolTitle).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: onDismissToolPanel) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Закрыть панель")
            }
            if state.toolIsBusy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(state.toolMessage).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } else {
                Text(state.toolMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let correction = state.toolCorrection {
                    Text(correction)
                        .font(.system(size: 13))
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: onApplyCorrection) {
                        Label("Применить", systemImage: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("DeeperApplyCorrection")
                }
                if !state.clipboardItems.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(state.clipboardItems.enumerated()), id: \.offset) { _, item in
                                Button { onClipboardSelect(item) } label: {
                                    Text(item)
                                        .font(.system(size: 11))
                                        .lineLimit(2)
                                        .frame(width: 132, height: 42)
                                        .padding(4)
                                        .background(theme.currentTheme.keyColor, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(theme.currentTheme.keyColor.opacity(0.55), in: RoundedRectangle(cornerRadius: 11))
        .accessibilityIdentifier("DeeperToolPanel")
    }
}
