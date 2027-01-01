import Foundation

/// Text-free provenance for OCR. Line numbers start at 1 and skip blank lines.
/// Frames are normalized to the captured image, never to the user's desktop.
public struct TextLayout: Sendable, Equatable {
    public struct Region: Sendable, Equatable {
        public let lines: ClosedRange<Int>
        public let frame: CGRect
        public let isTable: Bool

        public init(lines: ClosedRange<Int>, frame: CGRect, isTable: Bool) {
            self.lines = lines
            self.frame = frame
            self.isTable = isTable
        }

        public var position: String {
            let horizontal = frame.midX < 0.35 ? "left" : frame.midX > 0.65 ? "right" : "center"
            let vertical = frame.midY < 0.35 ? "top" : frame.midY > 0.65 ? "bottom" : "middle"
            return vertical == "middle" && horizontal == "center" ? "center" : vertical + " " + horizontal
        }

        public var label: String {
            let range = lines.count == 1 ? "Line \(lines.lowerBound)" : "Lines \(lines.lowerBound)–\(lines.upperBound)"
            return isTable ? "Table · " + range : range
        }
    }

    public let regions: [Region]
    public let focusLine: Int?
    private let frames: [CGRect]

    public init(regions: [Region], frames: [CGRect] = [], focusLine: Int? = nil) {
        self.frames = frames
        self.regions = regions
        self.focusLine = focusLine.flatMap { line in regions.contains { $0.lines.contains(line) } ? line : nil }
    }

    public func focusing(on line: Int?) -> Self {
        Self(regions: regions, frames: frames, focusLine: line)
    }

    public func frame(of line: Int) -> CGRect? {
        guard line > 0, line <= frames.count else { return nil }
        return frames[line - 1]
    }

    public func hitTest(_ point: CGPoint, in size: CGSize) -> Int? {
        guard size.width > 0, size.height > 0 else { return nil }
        let location = CGPoint(x: point.x / size.width, y: point.y / size.height)
        return frames.firstIndex { $0.contains(location) }.map { $0 + 1 }
    }

    // Send coarse locations, not pixel rectangles. Bound overhead on long documents.
    func evidence(text: String, hasAppDetails: Bool, spatial: Bool = false) -> String? {
        guard !regions.isEmpty, regions.count > 1 || spatial || regions[0].isTable || focusLine != nil || hasAppDetails else { return nil }
        let lines = text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        guard regions.last?.lines.upperBound == lines.count else { return nil }
        var instruction = "Screen layout estimate. L numbers identify OCR lines, never answer choices."
        if let focusLine {
            instruction += " Answer the question at L\(focusLine), using its associated options and context. A focus mark does not indicate a correct answer."
        }
        if regions.contains(where: \.isTable) {
            instruction += " Tables use tabs between cells. Keep empty cells in their columns."
        }
        if hasAppDetails {
            instruction += " App line references are spatial hints. Nearby text may be unrelated."
        }
        if spatial && frames.count == lines.count {
            // Only send normalized positions with the matching image and text.
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            var labels = ""
            for (index, frame) in frames.prefix(48).enumerated() where !frame.isEmpty && unit.contains(frame) {
                labels += " L\(index + 1)=(\(Int((frame.midX * 100).rounded())),\(Int((frame.midY * 100).rounded())))"
            }
            if !labels.isEmpty {
                instruction += "\nLabel centers in image percent (right, down from top left). Check adjacency visually:" + labels
            }
        }
        // Build one buffer. Dense captures previously kept one String per numbered
        // line plus two arrays of references alive while joining the final prompt.
        instruction.reserveCapacity(text.utf8.count + lines.count * 9 + 512)
        func appendSummary() {
            for (index, region) in regions.enumerated() where index < 32 || focusLine.map(region.lines.contains) == true {
                instruction += "\n\(region.label) · \(region.position)"
            }
        }
        func appendLines(_ range: Range<Int>) {
            for index in range {
                instruction += "\nL\(index + 1)│"
                instruction.append(contentsOf: lines[index])
            }
        }
        if let focusLine, let target = regions.first(where: { $0.lines.contains(focusLine) }),
           target.lines.lowerBound > 0, target.lines.upperBound <= lines.count {
            // A small model often answers the first question despite a line-number hint.
            // Put the focused block first without throwing away shared passages or tables.
            let range = (target.lines.lowerBound - 1)..<target.lines.upperBound
            instruction.append("\nTARGET — answer only the question in this region (\(target.position)):")
            appendLines(range)
            if range.count < lines.count {
                instruction.append("\nOther regions for reference only. Ignore their questions.")
                appendSummary()
                appendLines(0..<range.lowerBound)
                appendLines(range.upperBound..<lines.count)
                instruction.append("\nReturn to the target at L\(focusLine): “\(lines[focusLine - 1].prefix(400))”")
            }
        } else {
            appendSummary()
            appendLines(lines.indices)
        }
        return instruction
    }
}
