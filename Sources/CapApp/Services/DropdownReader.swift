import ApplicationServices
import CapCore
import Foundation

enum DropdownReader {
    private static let optionAttributes = [
        kAXRoleAttribute, kAXEnabledAttribute, kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute
    ]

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
            return options.prefix(Question.maximumDropdownOptions).compactMap { option in
                guard remaining() else { return nil }
                let attributes = values(option, names: optionAttributes)
                func attribute(_ name: String) -> Any? {
                    if let attributes { return attributes[name] }
                    return remaining() ? value(option, name) : nil
                }
                guard let role = attribute(kAXRoleAttribute) as? String,
                      role == (kAXMenuItemRole as String) ||
                      (allowRows && [kAXRowRole as String, kAXCellRole as String].contains(role)),
                      (attribute(kAXEnabledAttribute) as? Bool) != false else { return nil }
                let title = (attribute(kAXTitleAttribute) as? String)
                    ?? (attribute(kAXValueAttribute) as? String)
                    ?? (attribute(kAXDescriptionAttribute) as? String)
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
            if role == (kAXMenuRole as String) {
                let visible = children(item, attribute: kAXVisibleChildrenAttribute)
                if focusedChain.contains(item) || !visible.isEmpty {
                    let options = choices(in: item, visibleChildren: visible)
                    if !options.isEmpty { return options }
                }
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

    nonisolated private static func values(_ element: AXUIElement, names: [String]) -> [String: Any]? {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &result) == .success,
              let attributes = result as? [Any], attributes.count == names.count else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(names, attributes))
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
