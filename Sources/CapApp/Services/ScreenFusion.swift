import ApplicationServices
import Foundation

/// Associates visible app controls with numbered text lines without copying OCR into app details.
enum ScreenFusion {
    private struct Label {
        let number: Int
        let frame: CGRect
        let text: String
    }

    static func context(items: [ScreenContextReader.Item], bounds: CGRect, lines: [ScreenLine]) -> String {
        contexts(items: items, bounds: bounds, lines: lines).annotated
    }

    /// Keep the original separately. A real app label can itself end with “(near line 2)”.
    static func contexts(items: [ScreenContextReader.Item], bounds: CGRect,
                         lines: [ScreenLine]) -> (plain: String, annotated: String) {
        guard !items.isEmpty, !bounds.isEmpty, !bounds.isInfinite else { return ("", "") }
        guard !lines.isEmpty, lines.count <= 512 else {
            let plain = ScreenContextReader.summary(items, in: bounds)
            return (plain, plain)
        }

        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        var number = 0
        let labels = lines.compactMap { line -> Label? in
            guard !line.text.allSatisfy(\.isWhitespace) else { return nil }
            number += 1
            let box = line.frame
            guard !box.isEmpty, unit.contains(box), line.text.utf8.count <= 1024 else { return nil }
            let frame = CGRect(x: bounds.minX + box.minX * bounds.width, y: bounds.minY + box.minY * bounds.height,
                               width: box.width * bounds.width, height: box.height * bounds.height)
            return Label(number: number, frame: frame, text: normalized(line.text))
        }
        return ScreenContextReader.summaries(items, in: bounds) { item in
            reference(for: item, labels: labels)
        }
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private static func reference(for item: ScreenContextReader.Item, labels: [Label]) -> String {
        let frame = item.frame
        let name = normalized(item.label)
        let isControl = item.role == kAXButtonRole || item.role == kAXRadioButtonRole ||
            item.role == kAXCheckBoxRole || item.role == kAXPopUpButtonRole || item.role == "AXLink"
        var matched: Int?
        var neighbor: Int?
        var ambiguous = false
        for label in labels {
            let box = label.frame
            let overlap = frame.intersection(box)
            if label.text == name, overlap.width >= box.width * 0.6, overlap.height >= box.height * 0.6 {
                // Equal strings alone cannot disambiguate repeated buttons or adjacent columns.
                guard matched == nil else { return "" }
                matched = label.number
            }
            guard isControl, frame.height <= box.height * 3, box.height <= frame.height * 2,
                  abs(box.midY - frame.midY) <= min(frame.height, box.height) * 0.5 else { continue }
            // A separately drawn caption may start just beyond the control. Never use the
            // nearest line from an arbitrary distance, or resolve a tie by OCR reading order.
            let gap = max(frame.minX - box.maxX, box.minX - frame.maxX)
            guard gap <= min(12, box.height) else { continue }
            if neighbor != nil { ambiguous = true }
            neighbor = label.number
        }
        if let matched { return " (matches line \(matched))" }
        if let neighbor, !ambiguous { return " (near line \(neighbor))" }
        return ""
    }
}
