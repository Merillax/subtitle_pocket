import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import SubtitleCore

@MainActor final class Model: ObservableObject {
    @Published private(set) var library = Library()
    @Published var session = ""
    @Published private(set) var running = false
    @Published private(set) var hasRegion = false
    @Published private(set) var status = "Выбери область субтитров."
    @Published private(set) var warning = ""
    @Published private(set) var storageError = ""
    @Published private(set) var hotkeyWarning = ""
    @Published private(set) var current = ""
    private var region: Region?
    private var picker: RegionPicker?
    private var task: Task<Void, Never>?
    private var token = UUID()
    private var detector = CueDetector()
    private var hotkeys: Hotkeys?
    private var live: [Cue] = []
    private let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SubtitlePocket/library.json")
    private var canWrite = true
    init() {
        do { library = try LibraryStore.load(from: url) }
        catch { canWrite = false; storageError = "Не удалось прочитать словарь. Исходный файл не изменяется: \(error.localizedDescription)" }
    }
    func installHotkeys() {
        guard hotkeys == nil else { return }
        let keys = Hotkeys { [weak self] key in
            Task { @MainActor in
                guard let self else { return }
                switch key { case 1: self.saveRecent(0); case 2: self.saveRecent(1); case 3: self.toggle(); default: break }
            }
        }
        hotkeys = keys
        let errors = keys.install()
        if !errors.isEmpty { hotkeyWarning = "Некоторые горячие клавиши недоступны: " + errors.joined(separator: ", ") }
    }
    func selectRegion() {
        guard picker == nil else { return }
        stop(); warning = ""
        let picker = RegionPicker(); self.picker = picker
        status = "Выдели область на экране."
        picker.begin { [weak self] result in
            guard let self else { return }
            self.picker = nil
            if let result { self.region = result; self.hasRegion = true; self.live = []; self.current = ""; self.start() }
            else { self.status = "Выбор отменён." }
        }
    }
    func toggle() { if running { stop() } else { start() } }
    func stop() {
        token = UUID(); task?.cancel(); task = nil; running = false
        status = "Захват на паузе."
    }
    func start() {
        guard !running, picker == nil else { return }
        guard let region else { selectRegion(); return }
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
            if !CGPreflightScreenCaptureAccess() {
                warning = "Разреши запись экрана в системных настройках. Затем перезапусти приложение."
                status = "Нет доступа к экрану."; return
            }
        }
        detector.reset(); running = true; warning = ""; status = "Подключение к экрану…"
        let id = UUID(); token = id
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
                let source = try await CaptureSource(region: region)
                guard self.token == id, !Task.isCancelled else { return }
                self.status = "Захват активен"
                while !Task.isCancelled, self.token == id {
                    let text = try await source.read()
                    guard self.token == id, !Task.isCancelled else { return }
                    self.current = CueDetector.clean(text)
                    if let cue = self.detector.ingest(text, session: self.session) {
                        self.library.append(cue); self.live.append(cue)
                        if self.live.count > 2 { self.live.removeFirst() }
                        self.persist()
                    }
                    try await Task.sleep(nanoseconds: 350_000_000)
                }
            } catch {
                guard self.token == id, !Task.isCancelled else { return }
                self.running = false; self.status = "Захват остановлен"; self.warning = error.localizedDescription
            }
        }
    }
    func saveRecent(_ offset: Int) {
        guard live.count > offset else { status = "Пока нет нужной реплики."; return }
        save(live[live.count - 1 - offset])
    }
    func save(_ cue: Cue) {
        if library.save(cue) { persist(); status = "★ Сохранено: \(cue.text)" }
        else { status = "Реплика уже сохранена." }
    }
    func update(_ card: Card) {
        guard let i = library.cards.firstIndex(where: { $0.id == card.id }) else { return }
        library.cards[i] = card; persist()
    }
    func delete(_ id: UUID) { library.cards.removeAll { $0.id == id }; persist() }
    func clearHistory() { library.history.removeAll(); live = []; detector.reset(); current = ""; persist() }
    private func persist() {
        guard canWrite else { return }
        do { try LibraryStore.save(library, to: url); storageError = "" }
        catch { storageError = "Не удалось записать словарь: \(error.localizedDescription)" }
    }
    func export(anki: Bool) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = anki ? "SubtitlePocket.tsv" : "SubtitlePocket.txt"
        panel.allowedContentTypes = anki ? [UTType(filenameExtension: "tsv") ?? .plainText] : [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try (anki ? Exporter.anki(library.cards) : Exporter.text(library.cards)).write(to: url, atomically: true, encoding: .utf8); status = "Экспорт завершён." }
        catch { warning = error.localizedDescription }
    }
    func copyHistory() {
        let board = NSPasteboard.general; board.clearContents(); board.setString(library.history.map(\.text).joined(separator: "\n"), forType: .string)
        status = "История скопирована."
    }
}

@main @MainActor struct SubtitlePocketApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        WindowGroup("SubtitlePocket") { MainView(model: model).frame(minWidth: 720, minHeight: 510).onAppear { model.installHotkeys() } }
        .defaultSize(width: 920, height: 660)
        MenuBarExtra("SubtitlePocket", systemImage: "captions.bubble") {
            Text(model.running ? "Захват активен" : "Захват выключен")
            Button("Выбрать область…") { model.selectRegion() }
            Button(model.running ? "Пауза" : "Начать захват") { model.toggle() }
            Divider()
            Button("Сохранить последнюю реплику (⌃⌥S)") { model.saveRecent(0) }
            Button("Сохранить предыдущую (⌃⌥D)") { model.saveRecent(1) }
            Divider()
            Button("Завершить приложение") { NSApplication.shared.terminate(nil) }
        }
    }
}

@MainActor struct MainView: View {
    @ObservedObject var model: Model
    @State private var tab = 0
    @State private var query = ""
    @State private var selected: UUID?
    @State private var clearConfirm = false
    private var cues: [Cue] { model.library.history.reversed().filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) || $0.session.localizedCaseInsensitiveContains(query) } }
    private var cards: [Card] { model.library.cards.filter { query.isEmpty || [$0.expression, $0.translation, $0.cue.text, $0.notes].contains(where: { $0.localizedCaseInsensitiveContains(query) }) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "captions.bubble.fill").font(.system(size: 30)).foregroundStyle(.teal)
                VStack(alignment: .leading) {
                    Text("SubtitlePocket").font(.title2.bold())
                    Text("Смотри. Сохраняй. Разбирай позже.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(model.running ? Color.green : Color.secondary).frame(width: 9, height: 9)
                Text(model.running ? "Захват активен" : "На паузе").font(.subheadline)
            }
            HStack {
                Button { model.selectRegion() } label: { Label("Выбрать область", systemImage: "viewfinder") }
                Button { model.toggle() } label: { Label(model.running ? "Пауза" : "Начать", systemImage: model.running ? "pause.fill" : "play.fill") }.buttonStyle(.borderedProminent).tint(.teal)
                TextField("Фильм / сериал (необязательно)", text: $model.session).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("ТЕКУЩАЯ РЕПЛИКА").font(.caption.bold()).foregroundStyle(.secondary)
                Text(model.current.isEmpty ? "Здесь появятся субтитры" : model.current).font(.title3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button { model.saveRecent(0) } label: { Label("Последняя  ⌃⌥S", systemImage: "bookmark") }
                    Button("Предыдущая  ⌃⌥D") { model.saveRecent(1) }
                    Spacer(); Text("Пауза  ⌃⌥P").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(14).background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            Picker("", selection: $tab) {
                Text("История (\(model.library.history.count))").tag(0)
                Text("Словарь (\(model.library.cards.count))").tag(1)
            }.pickerStyle(.segmented).onChange(of: tab) { _, _ in query = ""; selected = nil }
            HStack {
                TextField("Поиск…", text: $query).textFieldStyle(.roundedBorder)
                if tab == 0 {
                    Button("Копировать историю") { model.copyHistory() }
                    Button("Очистить") { clearConfirm = true }
                } else {
                    Button("TXT") { model.export(anki: false) }.disabled(model.library.cards.isEmpty)
                    Button("Anki TSV") { model.export(anki: true) }.disabled(model.library.cards.isEmpty)
                }
            }
            if tab == 0 {
                if cues.isEmpty { ContentUnavailableView("Нет реплик", systemImage: "captions.bubble", description: Text("Выдели область английских субтитров и включи захват.")) }
                else {
                    List(cues) { cue in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(cue.text).textSelection(.enabled)
                                Text(cue.time.formatted(date: .omitted, time: .standard) + (cue.session.isEmpty ? "" : " · \(cue.session)")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { model.save(cue) } label: { Image(systemName: model.library.cards.contains(where: { $0.id == cue.id }) ? "bookmark.fill" : "bookmark") }.buttonStyle(.borderless).help("Сохранить эту реплику")
                        }.padding(.vertical, 4)
                    }.listStyle(.inset)
                }
            } else {
                HSplitView {
                    List(selection: $selected) {
                        ForEach(cards) { card in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(card.expression.isEmpty ? card.cue.text : card.expression).fontWeight(.medium)
                                if !card.translation.isEmpty { Text(card.translation).font(.caption).foregroundStyle(.secondary) }
                            }.padding(.vertical, 4).tag(card.id)
                        }
                    }.frame(minWidth: 220)
                    if let card = model.library.cards.first(where: { $0.id == selected }) {
                        CardEditor(model: model, card: card).id(card.id).frame(minWidth: 300)
                    } else { ContentUnavailableView("Выбери реплику", systemImage: "bookmark", description: Text("Здесь можно уточнить выражение, перевод и заметки.")).frame(minWidth: 300) }
                }
            }
            if !model.warning.isEmpty { Text(model.warning).foregroundStyle(.orange).font(.caption).textSelection(.enabled) }
            if !model.hotkeyWarning.isEmpty { Text(model.hotkeyWarning).foregroundStyle(.orange).font(.caption) }
            if !model.storageError.isEmpty { Text(model.storageError).foregroundStyle(.red).font(.caption).textSelection(.enabled) }
            Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }.padding(18).confirmationDialog("Очистить всю историю? Словарь останется.", isPresented: $clearConfirm, titleVisibility: .visible) {
            Button("Очистить историю", role: .destructive) { model.clearHistory() }
        }
    }
}

@MainActor struct CardEditor: View {
    @ObservedObject var model: Model
    @State var card: Card
    @State private var deleteConfirm = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("ОРИГИНАЛЬНАЯ РЕПЛИКА").font(.caption.bold()).foregroundStyle(.secondary)
                Text(card.cue.text).font(.title3).textSelection(.enabled)
                Text("Выражение для изучения").font(.subheadline.bold())
                TextField("Слово или фраза", text: $card.expression).textFieldStyle(.roundedBorder)
                Text("Перевод").font(.subheadline.bold())
                TextField("Перевод на русский", text: $card.translation).textFieldStyle(.roundedBorder)
                Text("Заметки").font(.subheadline.bold())
                TextEditor(text: $card.notes).font(.body).frame(minHeight: 75).border(Color.secondary.opacity(0.25))
                HStack {
                    Button("Сохранить изменения") { model.update(card) }.buttonStyle(.borderedProminent).tint(.teal)
                    Spacer()
                    Button(role: .destructive) { deleteConfirm = true } label: { Image(systemName: "trash") }
                }
            }.padding(12)
        }.confirmationDialog("Удалить из словаря?", isPresented: $deleteConfirm, titleVisibility: .visible) { Button("Удалить", role: .destructive) { model.delete(card.id) } }
    }
}
