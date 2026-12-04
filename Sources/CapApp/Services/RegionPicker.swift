import AppKit

@MainActor
final class RegionPicker {
    private var panels: [NSPanel] = []
    private var continuation: CheckedContinuation<ScreenRegion?, Never>?
    private var escapeMonitor: Any?
    private var selectionID: UUID?

    func choose() async -> ScreenRegion? {
        finish(nil)
        let id = UUID()
        selectionID = id
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                for screen in NSScreen.screens {
                    guard let displayID = screen.displayID else { continue }
                    let panel = PickerPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                            backing: .buffered, defer: false)
                    panel.title = "Select an Area"
                    panel.identifier = NSUserInterfaceItemIdentifier("Cap.RegionSelection")
                    panel.setFrame(screen.frame, display: false)
                    panel.isOpaque = false
                    panel.backgroundColor = .clear
                    panel.hasShadow = false
                    panel.level = .screenSaver
                    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                    let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
                    view.setAccessibilityElement(true)
                    view.setAccessibilityRole(.group)
                    view.setAccessibilityLabel("Drag to select a region. Press Escape to cancel.")
                    view.complete = { [weak self] rect in
                        self?.finish(rect.map { ScreenRegion(displayID: displayID, rect: $0) })
                    }
                    panel.contentView = view
                    panels.append(panel)
                    panel.orderFrontRegardless()
                }
                escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard event.keyCode == 53 else { return event }
                    self?.finish(nil)
                    return nil
                }
                (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first)?.makeKey()
                if Task.isCancelled || panels.isEmpty { finish(nil) }
            }
        } onCancel: {
            Task { @MainActor in
                if self.selectionID == id { self.finish(nil) }
            }
        }
    }

    func finish(_ region: ScreenRegion?) {
        selectionID = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        let current = continuation
        continuation = nil
        current?.resume(returning: region)
    }

    private final class PickerPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class SelectionView: NSView {
        var complete: ((CGRect?) -> Void)?
        private var start: CGPoint?
        private var selection: CGRect = .zero
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil)
            selection = .zero
            needsDisplay = true
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let point = convert(event.locationInWindow, from: nil)
            selection = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                               width: abs(point.x - start.x), height: abs(point.y - start.y)).intersection(bounds)
            needsDisplay = true
        }

        override func mouseUp(with event: NSEvent) {
            mouseDragged(with: event)
            complete?(selection.width >= 12 && selection.height >= 12 ? selection : nil)
        }

        override func cancelOperation(_ sender: Any?) { complete?(nil) }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.28).setFill()
            bounds.fill()
            if selection.isEmpty {
                drawHint()
                return
            }

            NSColor.clear.setFill()
            selection.fill(using: .copy)
            let border = NSBezierPath(rect: selection)
            NSColor.black.withAlphaComponent(0.7).setStroke()
            border.lineWidth = 3
            border.stroke()
            NSColor.white.setStroke()
            border.lineWidth = 1
            border.stroke()
            drawDimensions()
        }

        private func drawHint() {
            let text = NSAttributedString(string: "Drag to select an area  ·  Esc to cancel", attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 15, weight: .medium)
            ])
            let size = text.size()
            let origin = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
            let label = CGRect(origin: origin, size: size).insetBy(dx: -12, dy: -6)
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: label, xRadius: 8, yRadius: 8).fill()
            text.draw(at: origin)
        }

        private func drawDimensions() {
            let text = NSAttributedString(string: "\(Int(selection.width)) × \(Int(selection.height))", attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            ])
            let size = text.size()
            let x = min(max(selection.minX, 8), max(8, bounds.maxX - size.width - 8))
            let above = selection.minY - size.height - 7
            let below = selection.maxY + 7
            let y = above >= 5 ? above : min(below, bounds.maxY - size.height - 5)
            let origin = CGPoint(x: x, y: y)
            let label = CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2)
            NSColor.black.withAlphaComponent(0.60).setFill()
            NSBezierPath(roundedRect: label, xRadius: 4, yRadius: 4).fill()
            text.draw(at: origin)
        }
    }
}
