import Foundation
import Vision

/// Optional, on-device table detection. Keep the original OCR available on failure.
enum DocumentReader {
    nonisolated static func tables(in image: CGImage, timeout: Duration = .seconds(4)) async throws -> [ScreenTable] {
        try Task.checkCancellation()
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return try await boundedRead(timeout: timeout) {
                try await Detector.shared.read(image)
            }
        }
        #endif
        return []
    }

    // Structured task groups wait for every child at scope exit. A slow Vision
    // request must not delay fallback even if the framework ignores cancellation.
    static func boundedRead(timeout: Duration,
                            operation: @escaping @Sendable () async throws -> [ScreenTable]) async throws -> [ScreenTable] {
        try Task.checkCancellation()
        let (stream, output) = AsyncStream<[ScreenTable]>.makeStream()
        let worker = Task {
            defer { output.finish() }
            if let tables = try? await operation() { output.yield(tables) }
        }
        let deadline = Task {
            try await Task.sleep(for: timeout)
            output.finish()
        }
        defer {
            worker.cancel()
            deadline.cancel()
        }
        var iterator = stream.makeAsyncIterator()
        let result = await iterator.next()
        try Task.checkCancellation()
        return result ?? []
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private actor Detector {
        static let shared = Detector()
        private var busy = false

        func read(_ image: CGImage) async throws -> [ScreenTable] {
            try Task.checkCancellation()
            // Another capture may already have fallen back while Vision drains.
            guard !busy else { return [] }
            busy = true
            defer { busy = false }
            var request = RecognizeDocumentsRequest()
            request.barcodeDetectionOptions.enabled = false
            let observations = try await request.perform(on: image)
            var tables = [ScreenTable]()
            for observation in observations {
                for table in observation.document.tables {
                    try Task.checkCancellation()
                    if let grid = Self.extract(table) { tables.append(grid) }
                    if tables.count >= 8 { return tables }
                }
            }
            return tables
        }

        private static func extract(_ table: DocumentObservation.Container.Table) -> ScreenTable? {
            let box = table.boundingRegion.boundingBox.verticallyFlipped().cgRect
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !box.isEmpty else { return nil }
            let rows = table.rows
            let width = table.columns.count
            guard (2...200).contains(rows.count), (2...64).contains(width), rows.count * width <= 4096 else {
                return nil
            }
            var grid = Array(repeating: Array(repeating: "", count: width), count: rows.count)
            for row in rows {
                for cell in row {
                    // A merged cell belongs only at its top-left position.
                    let r = cell.rowRange.lowerBound
                    let c = cell.columnRange.lowerBound
                    guard grid.indices.contains(r), (0..<width).contains(c) else { return nil }
                    let text = cell.content.text.transcript
                    grid[r][c] = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                }
            }
            return ScreenTable(rows: grid, frame: box)
        }
    }
    #endif
}
