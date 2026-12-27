import ApplicationServices
import CapCore
import Foundation

enum DropdownReader {
    private static let optionAttributes = [
        kAXRoleAttribute, kAXEnabledAttribute, kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute
    ]

    // A missing enabled row would shift every signal after it. Accept the whole
    // menu or none of it, counting only choices the user can actually select.
    static func labels<Row>(in rows: [Row], allowRows: Bool, remaining: () -> Bool,
                            attributes: (Row) -> [String: Any]?) -> [String] {
        var labels = [String]()
        for row in rows {
            guard remaining(), let fields = attributes(row),
                  let role = fields[kAXRoleAttribute] as? String else { return [] }
            guard role == kAXMenuItemRole ||
                    (allowRows && (role == kAXRowRole || role == kAXCellRole)),
                  fields[kAXEnabledAttribute] as? Bool != false else { continue }
            let title = [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
                .lazy.compactMap { (fields[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            guard let title, labels.count < Question.maximumDropdownOptions else { return [] }
            labels.append(title)
        }
        return remaining() ? labels : []
    }

    nonisolated static func read(processID: pid_t) -> [String] {
        guard AXIsProcessTrusted(), !Task.isCancelled else { return [] }
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .milliseconds(350))
        func remaining() -> Bool { clock.now < deadline && !Task.isCancelled }

        func choices(in menu: AXUIElement, visibleChildren: [AXUIElement]? = nil, allowRows: Bool = false) -> [String] {
            let visible = visibleChildren ?? children(menu, attribute: kAXVisibleChildrenAttribute)
            let options = visible.isEmpty ? children(menu) : visible
            return labels(in: options, allowRows: allowRows, remaining: remaining) { option in
                if let fields = AXRead.values(option, names: optionAttributes) { return fields }
                var fields = [String: Any]()
                for name in optionAttributes {
                    guard remaining() else { return nil }
                    fields[name] = AXRead.value(option, name)
                }
                return fields
            }
        }

        if let menu = AXRead.element(app, kAXShownMenuUIElementAttribute) {
            let options = choices(in: menu)
            if !options.isEmpty { return options }
        }

        var focusedChain: [AXUIElement] = []
        var focus = AXRead.element(app, kAXFocusedUIElementAttribute)
        while let focused = focus, focusedChain.count < 8, remaining() {
            focusedChain.append(focused)
            focus = AXRead.element(focused, kAXParentAttribute)
        }
        let window = remaining() ? AXRead.element(app, kAXFocusedWindowAttribute) : nil
        var queue = focusedChain + [window].compactMap { $0 }
        var seen = Set<AXUIElement>()
        var index = 0

        while index < queue.count && index < 120 && remaining() {
            let item = queue[index]
            index += 1
            guard seen.insert(item).inserted else { continue }
            let role = AXRead.value(item, kAXRoleAttribute) as? String
            if let shown = AXRead.element(item, kAXShownMenuUIElementAttribute), shown != item {
                let options = choices(in: shown)
                if !options.isEmpty { return options }
            }
            if role == (kAXMenuRole as String) {
                let visible = children(item, attribute: kAXVisibleChildrenAttribute)
                if focusedChain.contains(item) || !visible.isEmpty {
                    let options = choices(in: item, visibleChildren: visible)
                    if !options.isEmpty { return options }
                }
            }
            let selectorRoles = [kAXPopUpButtonRole as String, kAXComboBoxRole as String, kAXListRole as String]
            if let role, selectorRoles.contains(role), AXRead.value(item, kAXExpandedAttribute) as? Bool == true {
                let options = choices(in: item, allowRows: true)
                if !options.isEmpty { return options }
                for child in children(item).prefix(10) where remaining() {
                    let childRole = AXRead.value(child, kAXRoleAttribute) as? String
                    if childRole == (kAXMenuRole as String) || childRole == (kAXListRole as String) {
                        let options = choices(in: child, allowRows: true)
                        if !options.isEmpty { return options }
                    }
                }
            }
            // Traverse the focused window only. Application menu bars and unrelated windows
            // can expose menu items that did not come from the user's open dropdown.
            if role != (kAXApplicationRole as String), queue.count < 150 {
                queue.append(contentsOf: children(item).prefix(25))
            }
        }
        return []
    }

    nonisolated private static func children(_ element: AXUIElement,
                                             attribute: String = kAXChildrenAttribute) -> [AXUIElement] {
        AXRead.value(element, attribute) as? [AXUIElement] ?? []
    }
}
