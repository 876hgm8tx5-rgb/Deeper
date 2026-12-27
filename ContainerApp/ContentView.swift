import SwiftUI
import UIKit
import Translation

struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            KeyboardSetupView()
                .tabItem { Label("Клавиатура", systemImage: "keyboard") }
                .tag(0)
            ClipboardManagerView()
                .tabItem { Label("Clipboard", systemImage: "clipboard") }
                .tag(1)
            TranslationSetupView()
                .tabItem { Label("Перевод", systemImage: "character.book.closed") }
                .tag(2)
        }
        .tint(Color(red: 0.28, green: 0.37, blue: 0.98))
    }
}

private struct KeyboardSetupView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Подключение") {
                    Text("1. Откройте Настройки iPhone → Основные → Клавиатура → Клавиатуры → Добавить новую клавиатуру.")
                    Text("2. Выберите Deeper.")
                    Text("3. Включите «Разрешить полный доступ» для Deeper — он нужен для системного буфера обмена и общей локальной истории между приложением и клавиатурой.")
                    Text("4. В любом поле ввода удерживайте кнопку глобуса и выберите Deeper.")
                }
                Section("Ввод") {
                    Label("Русский и английский языки", systemImage: "character.book.closed")
                    Label("Словарные подсказки — по нажатию", systemImage: "textformat")
                    Label("Автозамена и T9 отключены", systemImage: "hand.raised")
                    Label("Проверка текста запускается вручную", systemImage: "wand.and.stars")
                }
                Section("Офлайн-проверка") {
                    Text("Кнопка с волшебной палочкой открывает редактор прямо внутри клавиатуры. Проверка не открывает приложение Deeper и не отправляет текст в интернет.")
                    Text("В клавиатурное расширение включены две локальные модели: SAGE ONNX для русского текста и Loke ONNX для английского. Токенизаторы, словарные подсказки и правила Deeper также работают локально. Модели не загружаются при обычном вводе и не отправляют текст в интернет.")
                    Text("Нажмите кнопку с четырьмя квадратиками: верхняя панель расширится на месте, сама клавиатура останется видимой. Затем нажмите волшебную палочку. Deeper покажет исправленный текст с подсветкой изменений; «Ещё» запускает дополнительную локальную проверку, а «Применить» заменяет текст в исходном поле.")
                    Text("Модель работает только по ручному запросу, не исправляет текст молча и не запускается на каждый символ. Сложные смысловые и стилистические ошибки могут остаться незамеченными; результат нужно проверить перед применением.")
                }
                Section("Приватность") {
                    Text("Полный доступ нужен только для чтения системного буфера обмена и локальной общей папки приложения. Deeper не содержит отправки текста на сервер: словари, исправление и история остаются на устройстве.")
                }
                Section("Ограничения iOS") {
                    Text("iOS может отключать сторонние клавиатуры в полях паролей и некоторых защищённых полях. Приложения также могут запрещать сторонние клавиатуры.")
                    Text("Клавиатура получает только текстовый контекст, который предоставляет активное приложение, а не гарантированно весь документ.")
                }
            }
            .navigationTitle("Deeper")
        }
    }
}

private struct ClipboardManagerView: View {
    @State private var text = ""
    @State private var items: [NOVAClipboardItem] = []
    private let store = NOVAClipboardStore()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $text)
                    .frame(minHeight: 100, maxHeight: 160)
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Добавить фрагмент в Clipboard…")
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 16)
                                .allowsHitTesting(false)
                        }
                    }
                HStack {
                    Button("Сохранить фрагмент") {
                        _ = store.add(text)
                        text = ""
                        reload()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Вставить из системы") {
                        if let value = UIPasteboard.general.string {
                            text = value
                            _ = store.add(value)
                            reload()
                        }
                    }
                    .buttonStyle(.bordered)
                }
                List {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.text).lineLimit(4)
                            HStack {
                                Text(item.createdAt.formatted(date: .numeric, time: .shortened))
                                    .font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Button(item.isPinned ? "Открепить" : "Закрепить") { store.togglePin(id: item.id); reload() }
                                    .font(.caption)
                                Button(role: .destructive) { store.delete(id: item.id); reload() } label: {
                                    Image(systemName: "trash")
                                }
                                .font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.plain)
            }
            .padding()
            .navigationTitle("Clipboard")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Очистить") { store.clearUnpinned(); reload() }
                }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() { items = store.items() }
}

private struct TranslationSetupView: View {
    @State private var configuration = TranslationSession.Configuration(
        source: Locale.Language(identifier: "ru"),
        target: Locale.Language(identifier: "en")
    )
    @State private var shouldPrepare = false
    @State private var status = "Загрузите языковые модели Apple для работы переводчика офлайн."

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Deeper использует встроенный Translation Framework Apple. Перевод выполняется на устройстве; отдельный сервер и API-ключ не нужны.")
                Text("Модели языков нужно предварительно установить. Это выполняется один раз, после загрузки перевод может работать без подключения к интернету.")
                    .foregroundStyle(.secondary)
                Button("Подготовить русский → английский") {
                    prepare(source: "ru", target: "en")
                }
                .buttonStyle(.borderedProminent)
                Button("Подготовить английский → русский") {
                    prepare(source: "en", target: "ru")
                }
                .buttonStyle(.bordered)
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle("Офлайн-перевод")
            .translationTask(configuration) { session in
                guard shouldPrepare else { return }
                do {
                    try await session.prepareTranslation()
                    status = "Подготовка языковой пары завершена."
                } catch {
                    status = "Не удалось подготовить языковую пару: \(error.localizedDescription)"
                }
                shouldPrepare = false
            }
        }
    }

    private func prepare(source: String, target: String) {
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: source),
            target: Locale.Language(identifier: target)
        )
        configuration.invalidate()
        shouldPrepare = true
        status = "Запрашивается загрузка языковых моделей…"
    }
}
