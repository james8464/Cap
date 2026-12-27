import CapCore
import Foundation
import OSLog

struct HistoryEntry: Codable, Identifiable {
    let id: UUID
    let created: Date
    let source: String
    let answer: Answer

    init(source: String, answer: Answer) {
        id = UUID()
        created = .now
        self.source = String(source.prefix(260))
        self.answer = answer
    }

    func matches(_ query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let fields = [source, answer.summary, answer.explanation, answer.model]
        return terms.allSatisfy { term in fields.contains { $0.localizedStandardContains(String(term)) } }
    }
}

struct HistoryStore {
    private let file: URL
    private let logger = Logger(subsystem: "app.localcap.Cap", category: "history")

    init(file: URL = URL.applicationSupportDirectory.appending(path: "Cap/history.json")) {
        self.file = file
    }

    func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    func save(_ history: [HistoryEntry]) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: file, options: .atomic)
        } catch {
            logger.error("Could not save answer history.")
        }
    }
}
