import ApplicationServices
import CapCore
import Foundation

enum DropdownReader {
    nonisolated static func read(processID: pid_t) -> [String] {
        guard AXIsProcessTrusted(), !Task.isCancelled else { return [] }
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .milliseconds(350))
        func remaining() -> Bool { clock.now < deadline && !Task.isCancelled }

        func choices(in menu: AXUIElement, allowRows: Bool = false) -> [String] {
            let visible = children(menu, attribute: kAXVisibleChildrenAttribute)
            let options = visible.isEmpty ? children(menu) : visible
            return options.prefix(Question.maximumDropdownOptions).compactMap { option in
                guard remaining(), let role = value(option, kAXRoleAttribute) as? String,
                      role == (kAXMenuItemRole as String) ||
                      (allowRows && [kAXRowRole as String, kAXCellRole as String].contains(role)),
                      (value(option, kAXEnabledAttribute) as? Bool) != false else { return nil }
                let title = (value(option, kAXTitleAttribute) as? String)
                    ?? (value(option, kAXValueAttribute) as? String)
                    ?? (value(option, kAXDescriptionAttribute) as? String)
                guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
                return title
            }
        }

        if let menu = element(app, kAXShownMenuUIElementAttribute) {
            let options = choices(in: menu)
            if !options.isEmpty { return options }
        }

        var focusedChain: [AXUIElement] = []
        var focus = element(app, kAXFocusedUIElementAttribute)
        while let focused = focus, focusedChain.count < 8, remaining() {
            focusedChain.append(focused)
            focus = element(focused, kAXParentAttribute)
        }
        let window = remaining() ? element(app, kAXFocusedWindowAttribute) : nil
        var queue = focusedChain + [window].compactMap { $0 }
        var seen = Set<AXUIElement>()
        var index = 0

        while index < queue.count && index < 120 && remaining() {
            let item = queue[index]
            index += 1
            guard seen.insert(item).inserted else { continue }
            let role = value(item, kAXRoleAttribute) as? String
            if let shown = element(item, kAXShownMenuUIElementAttribute), shown != item {
                let options = choices(in: shown)
                if !options.isEmpty { return options }
            }
            if role == (kAXMenuRole as String),
               focusedChain.contains(item) || !children(item, attribute: kAXVisibleChildrenAttribute).isEmpty {
                let options = choices(in: item)
                if !options.isEmpty { return options }
            }
            let selectorRoles = [kAXPopUpButtonRole as String, kAXComboBoxRole as String, kAXListRole as String]
            if let role, selectorRoles.contains(role), value(item, kAXExpandedAttribute) as? Bool == true {
                let options = choices(in: item, allowRows: true)
                if !options.isEmpty { return options }
                for child in children(item).prefix(10) where remaining() {
                    let childRole = value(child, kAXRoleAttribute) as? String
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

    nonisolated private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }

    nonisolated private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let result = value(element, attribute), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    nonisolated private static func children(_ element: AXUIElement,
                                             attribute: String = kAXChildrenAttribute) -> [AXUIElement] {
        value(element, attribute) as? [AXUIElement] ?? []
    }
}
