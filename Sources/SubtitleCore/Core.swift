import Foundation

public struct Cue: Codable, Identifiable, Equatable {
    public var id: UUID
    public var text: String
    public var time: Date
    public var session: String
    public init(text: String, time: Date = Date(), session: String = "") {
        self.id = UUID(); self.text = text; self.time = time; self.session = session
    }
}
public struct Card: Codable, Identifiable, Equatable {
    public var id: UUID { cue.id }
    public var cue: Cue
    public var expression: String
    public var translation: String
    public var notes: String
    public init(cue: Cue, expression: String? = nil, translation: String = "", notes: String = "") {
        self.cue = cue; self.expression = expression ?? cue.text; self.translation = translation; self.notes = notes
    }
}
public struct Library: Codable, Equatable {
    public var history: [Cue] = []
    public var cards: [Card] = []
    public init() {}
    @discardableResult public mutating func save(_ cue: Cue) -> Bool {
        guard !cards.contains(where: { $0.id == cue.id }) else { return false }
        cards.insert(Card(cue: cue), at: 0); return true
    }
    public mutating func append(_ cue: Cue, limit: Int = 3000) {
        history.append(cue)
        if history.count > max(1, limit) { history.removeFirst(history.count - max(1, limit)) }
    }
}
public struct CueDetector {
    private var lastKey = ""
    private var blankCount = 0
    private let blankThreshold: Int
    public init(blankThreshold: Int = 4) { self.blankThreshold = max(1, blankThreshold) }
    public static func clean(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    public mutating func reset() { lastKey = ""; blankCount = 0 }
    public mutating func ingest(_ text: String, time: Date = Date(), session: String = "") -> Cue? {
        let cleaned = Self.clean(text)
        guard !cleaned.isEmpty else {
            blankCount += 1
            if blankCount >= blankThreshold { lastKey = ""; blankCount = 0 }
            return nil
        }
        blankCount = 0
        let key = cleaned.lowercased().replacingOccurrences(of: "’", with: "'")
        guard key != lastKey else { return nil }
        lastKey = key
        return Cue(text: cleaned, time: time, session: session)
    }
}
public enum Exporter {
    private static func field(_ value: String) -> String {
        value.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
    }
    // Two fields: front and back. No header; HTML mode should be off in Anki.
    public static func anki(_ cards: [Card]) -> String {
        cards.map { card in
            let front = card.expression.isEmpty ? card.cue.text : card.expression
            let back = [card.translation, card.cue.text, card.notes].filter { !$0.isEmpty }.joined(separator: " — ")
            return [front, back].map(field).joined(separator: "\t")
        }.joined(separator: "\n")
    }
    public static func text(_ cards: [Card]) -> String {
        cards.map { card in
            [card.expression, card.translation, "Context: \(card.cue.text)", card.notes, card.cue.session.isEmpty ? "" : "Source: \(card.cue.session)"].filter { !$0.isEmpty }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
public enum LibraryStore {
    public static func load(from url: URL) throws -> Library {
        guard FileManager.default.fileExists(atPath: url.path) else { return Library() }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: url))
    }
    public static func save(_ library: Library, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(library).write(to: url, options: .atomic)
    }
}
