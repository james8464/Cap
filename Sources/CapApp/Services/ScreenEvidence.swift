import CapCore
import Foundation

/// Capture-relative geometry with a top-left origin. Units are fractions of the image.
struct ScreenLine: Sendable, Equatable {
    let text: String
    let frame: CGRect
}

struct ScreenTable: Sendable, Equatable {
    let rows: [[String]]
    let frame: CGRect
}

extension ScreenLine {
    init(text: String, visionBox: CGRect) {
        self.init(text: text, frame: CGRect(x: visionBox.minX, y: 1 - visionBox.maxY,
                                           width: visionBox.width, height: visionBox.height))
    }
}

/// Joins the evidence once, before review. The original app labels stay independent of OCR.
struct ScreenEvidence: Sendable {
    let text: String
    let layout: TextLayout?
    let appDetails: String
    let plainAppDetails: String

    init(lines: [ScreenLine], tables: [ScreenTable], imageSize: CGSize,
         items: [ScreenContextReader.Item], bounds: CGRect, pointer: CGPoint?) {
        let reading = ReadingLayout.analyze(lines, tables: tables, imageSize: imageSize)
        let context = ScreenFusion.contexts(items: items, bounds: bounds, lines: reading.rows)
        appDetails = context.annotated
        plainAppDetails = context.plain
        text = reading.text
        var next = 1
        let regions = reading.blocks.compactMap { block -> TextLayout.Region? in
            guard !block.rows.isEmpty else { return nil }
            let start = next
            next += block.rows.count
            return TextLayout.Region(lines: start...(next - 1), frame: block.frame, isTable: block.isTable)
        }
        let focus = pointer.flatMap { Self.nearestLine(to: $0, bounds: bounds, rows: reading.rows) }
        layout = regions.isEmpty ? nil : TextLayout(regions: regions, frames: reading.rows.map(\.frame), focusLine: focus)
    }

    /// Distance to actual ink, in points. A clamped pointer capture is rarely centered near a display edge.
    static func nearestLine(to point: CGPoint, bounds: CGRect, rows: [ScreenLine]) -> Int? {
        guard bounds.contains(point), !bounds.isEmpty else { return nil }
        let x = (point.x - bounds.minX) / bounds.width
        let y = (point.y - bounds.minY) / bounds.height
        var nearest: (line: Int, distance: CGFloat)?
        var other = CGFloat.infinity
        for (index, row) in rows.enumerated() {
            let box = row.frame
            guard !box.isEmpty else { continue }
            let dx = max(0, max(box.minX - x, x - box.maxX)) * bounds.width
            let dy = max(0, max(box.minY - y, y - box.maxY)) * bounds.height
            let distance = hypot(dx, dy)
            guard distance <= min(64, max(12, box.height * bounds.height * 2.5)) else { continue }
            if distance < (nearest?.distance ?? .infinity) {
                other = nearest?.distance ?? .infinity
                nearest = (index + 1, distance)
            } else {
                other = min(other, distance)
            }
        }
        guard let nearest, other - nearest.distance > 1 else { return nil }
        return nearest.line
    }

    // Stop at the second numeric token without allocating an array of every word.
    private static func hasNumericColumns(_ text: String) -> Bool {
        var found = false
        var inNumber = false
        for character in text {
            if character.isWhitespace {
                inNumber = false
            } else if !inNumber && character.isNumber {
                if found { return true }
                inNumber = true
                found = true
            }
        }
        return false
    }

    /// Only start the heavier document pass for row-aligned cells or OCR-merged numeric columns.
    static func suggestsTable(_ lines: [ScreenLine]) -> Bool {
        guard (3...1500).contains(lines.count) else { return false }
        var numericRows = 0
        var splitRows = 0
        var first: CGRect?
        var counted = false
        for line in lines.sorted(by: { $0.frame.midY < $1.frame.midY }) {
            let box = line.frame
            if hasNumericColumns(line.text) {
                numericRows += 1
                if numericRows >= 3 { return true }
            }
            guard let origin = first, abs(origin.midY - box.midY) < 0.55 * min(origin.height, box.height) else {
                first = box
                counted = false
                continue
            }
            if !counted && (box.minX > origin.maxX || origin.minX > box.maxX) {
                splitRows += 1
                counted = true
                if splitRows >= 2 { return true }
            }
        }
        return false
    }
}
