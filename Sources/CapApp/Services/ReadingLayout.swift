import Foundation

/// Reassemble text using only geometry relative to the captured image. Columns
/// and tables change reading order, never the set of recognized words.
struct ReadingLayout: Sendable {
    struct Block: Sendable {
        let text: String
        let frame: CGRect
        let isTable: Bool
        let rows: [ScreenLine]

        fileprivate init(_ rows: [ScreenLine], isTable: Bool = false) {
            self.rows = rows
            self.text = rows.map(\.text).joined(separator: "\n")
            self.frame = rows.reduce(.null) { $0.union($1.frame) }
            self.isTable = isTable
        }
    }

    let text: String
    let rows: [ScreenLine]
    let blocks: [Block]
    let tableCount: Int

    private init(_ blocks: [Block]) {
        self.blocks = blocks
        self.text = blocks.map(\.text).joined(separator: "\n\n")
        self.rows = blocks.flatMap(\.rows)
        self.tableCount = blocks.filter(\.isTable).count
    }

    static func analyze(_ lines: [ScreenLine], tables: [ScreenTable] = [], imageSize: CGSize) -> Self {
        let lines = lines.filter { !$0.text.allSatisfy(\.isWhitespace) }
        guard !lines.isEmpty else { return Self([]) }
        // No quadratic work on extremely dense desktops or unpositioned OCR.
        guard lines.count <= 2048, imageSize.width > 0, imageSize.height > 0,
              imageSize.width.isFinite, imageSize.height.isFinite,
              lines.allSatisfy({ !$0.frame.isEmpty && !$0.frame.isInfinite &&
                  $0.frame.midX.isFinite && $0.frame.midY.isFinite }) else {
            return Self([Block(lines)])
        }
        let height = lines.map(\.frame.height).sorted()[lines.count / 2]
        let page = Page(height: height, em: height * imageSize.height / imageSize.width)
        return Self(page.read(lines, tables: tables))
    }

    private struct Page {
        let height: CGFloat
        // One typical line height along x. Width and height use different scales.
        let em: CGFloat
        typealias Row = [ScreenLine]

        func read(_ lines: [ScreenLine], tables: [ScreenTable]) -> [Block] {
            var remaining = lines
            var parts = [Block]()
            for table in tables.prefix(24) {
                let inside = remaining.filter { table.frame.contains($0.center) }
                guard let block = verifiedTable(table, contents: inside) else { continue }
                parts.append(block)
                remaining.removeAll { table.frame.contains($0.center) }
            }
            let rows = baselines(remaining)
            var start = rows.startIndex
            var questions = 0
            while start < rows.endIndex {
                let row = rows[start]
                // Side-by-side questions can have rows of perfectly aligned
                // numeric answers. Keep each list with its prompt.
                if start > 0, row[0].frame.midY - rows[start - 1][0].frame.midY > 3 * height { questions = 0 }
                let answerRow = questions > 1 || (questions == 1 && row[0].choiceMarker)
                if !answerRow, let table = inferredTable(rows[start...]) {
                    parts.append(table)
                    start += table.rows.count
                    questions = 0
                } else {
                    let prompts = row.filter(\.question).count
                    if prompts > 0 || !answerRow { questions = prompts }
                    parts.append(contentsOf: row.map { Block([$0]) })
                    start += 1
                }
            }
            return ordered(parts, depth: 0)
        }

        /// Keep the first baseline as the reference so jitter cannot chain
        /// several lines into a single row. The result is in visual row order.
        func baselines(_ lines: [ScreenLine]) -> [Row] {
            let sorted = lines.sorted { ($0.frame.midY, $0.frame.minX) < ($1.frame.midY, $1.frame.minX) }
            var rows = [Row]()
            var start = 0
            while start < sorted.count {
                let reference = sorted[start].frame
                var end = start + 1
                while end < sorted.count {
                    let next = sorted[end].frame
                    guard next.midY - reference.midY <= 0.48 * max(reference.height, next.height) else { break }
                    end += 1
                }
                rows.append(sorted[start..<end].sorted { $0.frame.minX < $1.frame.minX })
                start = end
            }
            return rows
        }

        /// A second recognizer may split a single OCR line into several cells.
        /// Accept its structure only when all row contents agree in sequence.
        func verifiedTable(_ table: ScreenTable, contents: Row) -> Block? {
            guard (2...256).contains(table.rows.count), let width = table.rows.first?.count,
                  (2...32).contains(width), table.rows.allSatisfy({ $0.count == width }),
                  table.rows.count <= contents.count else { return nil }
            let rows = baselines(contents)
            guard rows.count == table.rows.count else { return nil }
            var output = [ScreenLine]()
            for (cells, row) in zip(table.rows, rows) {
                let values = cells.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                let text = values.joined(separator: "\t")
                // Keep token boundaries so "1, 23" cannot turn into "12, 3".
                let observed = row.flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
                guard !observed.isEmpty, text.split(whereSeparator: \.isWhitespace) == observed
                else { return nil }
                output.append(ScreenLine(text: text, frame: row.bounds))
            }
            return Block(output, isTable: true)
        }

        /// Require repeated aligned tracks. If two tracks could be ordinary
        /// columns of prose, keep them as prose unless values indicate data.
        func inferredTable(_ input: ArraySlice<Row>) -> Block? {
            guard let first = input.first, (2...16).contains(first.count) else { return nil }
            var candidate = [Row]()
            for row in input.prefix(128) {
                guard row.count <= 16, !row.contains(where: { $0.question }),
                      row.count == 1 || !row[0].explicitMarker,
                      row.allSatisfy({ $0.text.utf8.count <= 96 }),
                      zip(row, row.dropFirst()).allSatisfy({ $1.frame.minX - $0.frame.maxX >= 0.8 * em }) else { break }
                if let previous = candidate.last {
                    let gap = row[0].frame.midY - previous[0].frame.midY
                    // A grid with generous cell padding can be over three glyph heights
                    // apart. Require a recurring baseline step before bridging that gap.
                    if gap > 4.5 * height { break }
                    if candidate.count >= 2 {
                        let step = candidate[1][0].frame.midY - first[0].frame.midY
                        if max(gap, step) > 2.7 * height && abs(gap - step) > 0.55 * height { break }
                    }
                }
                candidate.append(row)
            }
            guard candidate.count >= 3,
                  let tracks = candidate.prefix(3).max(by: { $0.count < $1.count }) else { return nil }
            var output = [ScreenLine]()
            var full = 0
            var numeric = 0
            // Only accept interior sparse rows. A partial trailing row could
            // equally well be the next paragraph.
            var lastFull = 0
            for row in candidate {
                guard let values = aligned(row, to: tracks) else { break }
                output.append(ScreenLine(text: values.joined(separator: "\t"), frame: row.bounds))
                if row.count == tracks.count {
                    full += 1
                    lastFull = output.count
                    if values.contains(where: { $0.contains(where: \.isNumber) }) { numeric += 1 }
                }
            }
            guard lastFull >= 3, full >= 2, full * 2 >= lastFull,
                  tracks.count > 2 || numeric >= 2 else { return nil }
            return Block(Array(output.prefix(lastFull)), isTable: true)
        }

        /// Cells may be left, center or right aligned. Refuse assignments
        /// that would overlap another column or move a value to its left.
        func aligned(_ row: Row, to tracks: Row) -> [String]? {
            guard row.count <= tracks.count else { return nil }
            var result = Array(repeating: "", count: tracks.count)
            var next = 0
            for cell in row {
                let box = cell.frame
                let possible = tracks.indices.filter { index in
                    let target = tracks[index].frame
                    return min(abs(box.minX - target.minX), abs(box.midX - target.midX),
                               abs(box.maxX - target.maxX)) <= em
                }
                guard possible.count == 1, let index = possible.first, index >= next else { return nil }
                result[index] = cell.text
                next = index + 1
            }
            return result
        }

        /// Cut down a continuous vertical gutter first. This keeps neighboring
        /// questions together even when their answer rows have matching baselines.
        func ordered(_ parts: [Block], depth: Int) -> [Block] {
            guard parts.count > 1 else { return parts }
            if depth < 8, parts.count >= 4 {
                let across = parts.sorted { $0.frame.minX < $1.frame.minX }
                var right = across[0].frame.maxX
                var widest = em * 1.6
                var split: Int?
                for i in 1..<across.count {
                    let gap = across[i].frame.minX - right
                    if gap > widest, i >= 2, across.count - i >= 2 {
                        split = i
                        widest = gap
                    }
                    right = max(right, across[i].frame.maxX)
                }
                if let split {
                    let left = Array(across[..<split])
                    let right = Array(across[split...])
                    let a = left.reduce(CGRect.null) { $0.union($1.frame) }
                    let b = right.reduce(CGRect.null) { $0.union($1.frame) }
                    if min(a.maxY, b.maxY) > max(a.minY, b.minY),
                       !left.allSatisfy({ $0.rows.first?.choiceMarker == true }) {
                        return ordered(left, depth: depth + 1) + ordered(right, depth: depth + 1)
                    }
                }
            }
            var result = [Block]()
            var run = [Block]()
            var bottom: CGFloat = -.infinity
            func flush() {
                guard !run.isEmpty else { return }
                if depth < 8, run.count < parts.count {
                    result += ordered(run, depth: depth + 1)
                } else {
                    result += paragraphs(baselines(run.flatMap(\.rows)))
                }
                run.removeAll(keepingCapacity: true)
            }
            for part in parts.sorted(by: { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }) {
                if part.isTable || part.frame.minY - bottom > 1.3 * height { flush() }
                if part.isTable { result.append(part) }
                else { run.append(part) }
                bottom = max(bottom, part.frame.maxY)
            }
            flush()
            return result
        }

        func paragraphs(_ rows: [Row]) -> [Block] {
            var result = [Block]()
            var current = [ScreenLine]()
            var hasQuestion = false
            for row in rows {
                let line = row.count == 1 ? row[0] : ScreenLine(text: row.map(\.text).joined(separator: " "), frame: row.bounds)
                let heading = (current.last?.frame.height ?? 0) >= 1.4 * line.frame.height
                if !current.isEmpty && (heading || (line.question && hasQuestion)) {
                    result.append(Block(current))
                    current.removeAll(keepingCapacity: true)
                    hasQuestion = false
                }
                current.append(line)
                hasQuestion = hasQuestion || line.question
            }
            if !current.isEmpty { result.append(Block(current)) }
            return result
        }
    }
}

private extension ScreenLine {
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
    var question: Bool { text.contains("?") || text.contains("？") }
    var choiceMarker: Bool {
        explicitMarker || (text.count == 1 && text.first.map { $0.isLetter || $0.isNumber } == true)
    }
    var explicitMarker: Bool {
        guard let first = text.first else { return false }
        if "•○●◯".contains(first) { return true }
        guard first.isLetter || first.isNumber, let second = text.dropFirst().first else { return false }
        if second == ".", first.isNumber, text.dropFirst(2).first?.isNumber == true { return false }
        return ".):".contains(second)
    }
}

private extension Array where Element == ScreenLine {
    var bounds: CGRect { reduce(.null) { $0.union($1.frame) } }
}
