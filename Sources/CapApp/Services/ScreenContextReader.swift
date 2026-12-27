import ApplicationServices
import Foundation

/// A single, bounded read of the window under a capture's anchor. Never observes future changes.
enum ScreenContextReader {
    private static let messageTimeout: Float = 0.1
    private static let geometry = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute]
    private static let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXEnabledAttribute]
    private static let containers: Set<String> = [
        kAXWindowRole, kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole, kAXTabGroupRole,
        kAXRadioGroupRole, kAXTableRole, kAXRowRole, kAXListRole, kAXCellRole, "AXWebArea"
    ]
    private static let controls = [
        kAXStaticTextRole: "Text", kAXHeadingRole: "Heading", kAXButtonRole: "Button",
        kAXRadioButtonRole: "Radio button", kAXCheckBoxRole: "Checkbox", "AXLink": "Link",
        kAXPopUpButtonRole: "Pop-up button", kAXImageRole: "Image"
    ]

    struct Item: Sendable {
        let role: String
        let frame: CGRect
        let label: String
        let checked: Bool?
        let enabled: Bool

        var description: String {
            var kind = controls[role] ?? "Text"
            if let checked { kind += checked ? ", selected" : ", unselected" }
            if !enabled { kind += ", disabled" }
            return "[\(kind)] \(label)"
        }
    }

    static func read(processID: pid_t, windowFrame: CGRect, bounds: CGRect, anchor: CGPoint) -> String {
        summary(items(processID: processID, windowFrame: windowFrame, bounds: bounds, anchor: anchor), in: bounds)
    }

    /// Returns verified, fully visible elements in global screen points (top-left origin).
    static func items(processID: pid_t, windowFrame: CGRect, bounds: CGRect, anchor: CGPoint) -> [Item] {
        guard !Task.isCancelled, bounds.contains(anchor), windowFrame.contains(anchor),
              processID != ProcessInfo.processInfo.processIdentifier, AXIsProcessTrusted() else { return [] }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(600))
        func remaining() -> Bool { !Task.isCancelled && ContinuousClock.now < deadline }

        let system = AXUIElementCreateSystemWide()
        func hit(_ point: CGPoint) -> AXUIElement? {
            var element: AXUIElement?
            guard remaining(), AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
                  let element, belongs(element, to: processID) else { return nil }
            return element
        }
        guard let target = hit(anchor) else { return [] }
        AXUIElementSetMessagingTimeout(target, messageTimeout)
        let window: AXUIElement
        if let owner = AXRead.element(target, kAXWindowAttribute) {
            guard belongs(owner, to: processID) else { return [] }
            window = owner
        } else {
            guard AXRead.value(target, kAXRoleAttribute) as? String == kAXWindowRole else { return [] }
            window = target
        }
        AXUIElementSetMessagingTimeout(window, messageTimeout)
        guard let fields = AXRead.values(window, names: geometry), let frame = rect(fields),
              matches(frame, windowFrame) else { return [] }

        // Visit the pointed group first. Do not follow parents beyond the verified window.
        var queue = [target]
        var pathFields = [window: fields]
        while let node = queue.last, node != window {
            guard remaining(), queue.count < 24, let parent = AXRead.element(node, kAXParentAttribute),
                  belongs(parent, to: processID), !queue.contains(parent) else { return [] }
            AXUIElementSetMessagingTimeout(parent, messageTimeout)
            queue.append(parent)
        }
        // A hit can be a child inside an editable or secure field. Reject that entire path
        // before asking for labels, including when the child itself looks like static text.
        for node in queue.dropLast() {
            guard remaining(), let info = AXRead.values(node, names: geometry),
                  let role = info[kAXRoleAttribute] as? String,
                  isReadable(role, subrole: info[kAXSubroleAttribute] as? String) else { return [] }
            pathFields[node] = info
        }
        var seen = Set<AXUIElement>()
        var items = [Item]()
        var index = 0
        let scope = bounds.intersection(frame)
        while index < queue.count, index < 100, items.count < 40, remaining() {
            let node = queue[index]
            index += 1
            guard seen.insert(node).inserted, belongs(node, to: processID) else { continue }
            AXUIElementSetMessagingTimeout(node, messageTimeout)
            guard let fields = pathFields[node] ?? AXRead.values(node, names: geometry),
                  let role = fields[kAXRoleAttribute] as? String,
                  isReadable(role, subrole: fields[kAXSubroleAttribute] as? String),
                  let box = rect(fields), scope.intersects(box), remaining() else { continue }
            if containers.contains(role) {
                guard node == window || role != kAXWindowRole, queue.count < 150 else { continue }
                queue += children(node, limit: min(36, 150 - queue.count))
            } else {
                // Check visibility before requesting any strings, even for AXVisibleChildren.
                guard scope.contains(box), hit(CGPoint(x: box.midX, y: box.midY)) == node,
                      remaining(), let item = item(role: role, frame: box, fields: AXRead.values(node, names: attributes(for: role)) ?? [:])
                else { continue }
                items.append(item)
            }
        }
        return Task.isCancelled ? [] : items
    }

    static func isReadable(_ role: String, subrole: String?) -> Bool {
        subrole != kAXSecureTextFieldSubrole && (containers.contains(role) || controls[role] != nil)
    }

    static func attributes(for role: String) -> [String] {
        guard controls[role] != nil else { return [] }
        switch role {
        case kAXStaticTextRole, kAXCheckBoxRole, kAXRadioButtonRole: return labels + [kAXValueAttribute]
        default: return labels
        }
    }

    static func item(role: String, frame: CGRect, fields: [String: Any]) -> Item? {
        guard controls[role] != nil else { return nil }
        let keys = role == kAXStaticTextRole ? [kAXValueAttribute, kAXTitleAttribute] : [kAXTitleAttribute, kAXDescriptionAttribute]
        let label = keys.lazy.compactMap { key -> String? in
            guard let value = fields[key] as? String, value.utf8.count <= 1024 else { return nil }
            let line = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.isEmpty ? nil : line
        }.first
        guard let label else { return nil }
        var checked: Bool?
        if role == kAXRadioButtonRole || role == kAXCheckBoxRole,
           let state = fields[kAXValueAttribute] as? Int, state == 0 || state == 1 {
            checked = state == 1
        }
        return Item(role: role, frame: frame, label: label, checked: checked, enabled: fields[kAXEnabledAttribute] as? Bool != false)
    }

    static func summary(_ items: [Item], in bounds: CGRect) -> String {
        summaries(items, in: bounds, annotation: nil).plain
    }

    static func summaries(_ items: [Item], in bounds: CGRect,
                          annotation: ((Item) -> String)?) -> (plain: String, annotated: String) {
        let ordered = items.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        var remaining = 4096
        var visible = [Item]()
        var rows = [String]()
        for item in ordered where !item.frame.isEmpty && bounds.contains(item.frame) {
            let line = item.description
            let bytes = line.utf8.count + (rows.isEmpty ? 0 : 1)
            guard bytes <= remaining else { break }
            remaining -= bytes
            visible.append(item)
            rows.append(line)
        }
        let plain = rows.joined(separator: "\n")
        guard let annotation else { return (plain, plain) }
        // A line reference must never displace another control or its state.
        for index in rows.indices {
            let suffix = annotation(visible[index])
            if !suffix.isEmpty, suffix.utf8.count <= remaining {
                remaining -= suffix.utf8.count
                rows[index] += suffix
            }
        }
        return (plain, rows.joined(separator: "\n"))
    }

    static func matches(_ frame: CGRect, _ expected: CGRect) -> Bool {
        !frame.isEmpty && abs(frame.minX - expected.minX) <= 2 && abs(frame.minY - expected.minY) <= 2 &&
        abs(frame.maxX - expected.maxX) <= 2 && abs(frame.maxY - expected.maxY) <= 2
    }

    private static func belongs(_ node: AXUIElement, to expected: pid_t) -> Bool {
        var pid: pid_t = 0
        return AXUIElementGetPid(node, &pid) == .success && pid == expected
    }

    private static func children(_ node: AXUIElement, limit: Int) -> [AXUIElement] {
        for name in [kAXVisibleChildrenAttribute, kAXChildrenAttribute] {
            var array: CFArray?
            let status = AXUIElementCopyAttributeValues(node, name as CFString, 0, limit, &array)
            if status == .success { return array as? [AXUIElement] ?? [] }
            if status != .attributeUnsupported { return [] }
        }
        return []
    }

    private static func rect(_ fields: [String: Any]) -> CGRect? {
        guard let position = fields[kAXPositionAttribute], let size = fields[kAXSizeAttribute],
              CFGetTypeID(position as CFTypeRef) == AXValueGetTypeID(),
              CFGetTypeID(size as CFTypeRef) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size),
              !rect.isEmpty, !rect.isInfinite else { return nil }
        return rect
    }
}
