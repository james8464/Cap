import AppKit
import Carbon

/// Coordinates are local to the display where the drag began, even across screens.
struct RegionSelection {
    private var start: CGPoint
    private var end: CGPoint
    private var cursor: CGPoint

    init(at point: CGPoint) {
        start = point
        end = point
        cursor = point
    }

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    mutating func update(to point: CGPoint, within bounds: CGRect, moving: Bool, square: Bool) {
        guard point != cursor else { return }
        defer { cursor = point }
        if moving, !rect.isEmpty {
            let current = rect
            let dx = min(max(point.x - cursor.x, bounds.minX - current.minX), bounds.maxX - current.maxX)
            let dy = min(max(point.y - cursor.y, bounds.minY - current.minY), bounds.maxY - current.maxY)
            start = CGPoint(x: start.x + dx, y: start.y + dy)
            end = CGPoint(x: end.x + dx, y: end.y + dy)
        } else if square {
            let dx = point.x - start.x
            let dy = point.y - start.y
            let side = min(max(abs(dx), abs(dy)),
                           dx < 0 ? start.x - bounds.minX : bounds.maxX - start.x,
                           dy < 0 ? start.y - bounds.minY : bounds.maxY - start.y)
            end = CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        } else {
            end = CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                          y: min(max(point.y, bounds.minY), bounds.maxY))
        }
    }
}

@MainActor
final class RegionPicker {
    private var panels: [NSPanel] = []
    private var continuation: CheckedContinuation<ScreenRegion?, Never>?
    private var keyMonitor: Any?
    private var screenObserver: NSObjectProtocol?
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
                    view.setAccessibilityLabel("Drag to select an area. Hold Shift for a square or Space to move. Press Escape to cancel.")
                    view.complete = { [weak self] rect in
                        guard self?.selectionID == id else { return }
                        self?.finish(rect.map { ScreenRegion(displayID: displayID, rect: $0) })
                    }
                    panel.contentView = view
                    panels.append(panel)
                    panel.orderFrontRegardless()
                }
                screenObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        if self?.selectionID == id { self?.finish(nil) }
                    }
                }
                keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                    guard let self else { return event }
                    if event.keyCode == kVK_Escape, event.type == .keyDown {
                        finish(nil)
                        return nil
                    }
                    if event.keyCode == kVK_Space,
                       event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                        for panel in panels {
                            (panel.contentView as? SelectionView)?.moving = event.type == .keyDown
                        }
                        return nil
                    }
                    return event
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
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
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
        var moving = false
        private var drag: RegionSelection?
        private var selection: CGRect { drag?.rect ?? .zero }
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            drag = RegionSelection(at: convert(event.locationInWindow, from: nil))
            needsDisplay = true
        }

        override func mouseDragged(with event: NSEvent) {
            let previous = selection
            let point = convert(event.locationInWindow, from: nil)
            drag?.update(to: point, within: bounds, moving: moving, square: event.modifierFlags.contains(.shift))
            if previous.isEmpty || selection.isEmpty {
                needsDisplay = true
            } else {
                // Include the dimensions label without redrawing the entire display on every event.
                setNeedsDisplay(previous.union(selection).insetBy(dx: -128, dy: -36))
            }
        }

        override func mouseUp(with event: NSEvent) {
            mouseDragged(with: event)
            let valid = selection.width >= ScreenRegion.minimumSize && selection.height >= ScreenRegion.minimumSize
            complete?(valid ? selection : nil)
        }

        override func rightMouseDown(with event: NSEvent) { complete?(nil) }
        override func cancelOperation(_ sender: Any?) { complete?(nil) }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.28).setFill()
            dirtyRect.fill()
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
            let hint = bounds.width > 550
                ? "Drag to select  ·  Shift for a square  ·  Space to move  ·  Esc to cancel"
                : "Drag to select  ·  Esc to cancel"
            let text = NSAttributedString(string: hint, attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 13, weight: .medium)
            ])
            let size = text.size()
            let origin = CGPoint(x: (bounds.midX - size.width / 2).rounded(), y: 56)
            let label = CGRect(origin: origin, size: size).insetBy(dx: -16, dy: -9)
            NSColor.black.withAlphaComponent(0.72).setFill()
            NSBezierPath(roundedRect: label, xRadius: label.height / 2, yRadius: label.height / 2).fill()
            text.draw(at: origin)
        }

        private func drawDimensions() {
            let sizeInPixels = ScreenRegion.pixelSize(for: selection.size, scale: window?.backingScaleFactor ?? 1)
            let text = NSAttributedString(string: "\(Int(sizeInPixels.width)) × \(Int(sizeInPixels.height)) px", attributes: [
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
