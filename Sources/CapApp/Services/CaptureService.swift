import AppKit
import ScreenCaptureKit

enum CaptureMode: String, CaseIterable, Codable, Identifiable {
    case region, pointer, window, display
    var id: String { rawValue }
    static let menuOrder: [Self] = [.pointer, .region]

    var keyEquivalent: String {
        switch self {
        case .pointer: "c"
        case .region: "s"
        case .window: "w"
        case .display: "a"
        }
    }

    var title: String {
        switch self {
        case .region: "Select an Area"
        case .pointer: "Answer Question at Pointer"
        case .window: "Analyze Current Window"
        case .display: "Analyze Full Screen"
        }
    }

}

enum CaptureError: LocalizedError {
    case permission, noDisplay, noWindow, invalidRegion, invalidImage

    var errorDescription: String? {
        switch self {
        case .permission: "Allow Cap in Screen & System Audio Recording in System Settings to capture the screen."
        case .noDisplay: "Cap couldn't find a display to capture."
        case .noWindow: "The window may have closed or been minimized. Restore it and use Capture → Choose a Window."
        case .invalidRegion: "Select a larger region inside one display."
        case .invalidImage: "Cap couldn't read that image."
        }
    }
}

struct ScreenRegion {
    let displayID: CGDirectDisplayID
    let rect: CGRect
    static let minimumSize: CGFloat = 12

    /// AppKit points start at the bottom left. ScreenCaptureKit uses the display's top left.
    static func localPointer(_ point: CGPoint, on screen: CGRect) -> CGPoint {
        CGPoint(x: point.x - screen.minX, y: screen.maxY - point.y)
    }

    static func aroundPointer(_ point: CGPoint, on screen: CGRect) -> CGRect {
        let width = min(screen.width, 960)
        let height = min(screen.height, 640)
        let local = localPointer(point, on: screen)
        return CGRect(x: min(max(0, local.x - width / 2), screen.width - width),
                      y: min(max(0, local.y - height / 2), screen.height - height),
                      width: width, height: height)
    }

    static func coordinates(for rect: CGRect, on display: CGRect, pointer: CGPoint? = nil) throws
        -> (bounds: CGRect, anchor: CGPoint) {
        // Never silently expand or shift the selection after a display change.
        let local = CGRect(origin: .zero, size: display.size)
        let anchor = pointer ?? CGPoint(x: rect.midX, y: rect.midY)
        guard local.contains(rect), rect.contains(anchor), rect.width >= minimumSize,
              rect.height >= minimumSize else { throw CaptureError.invalidRegion }
        return (rect.offsetBy(dx: display.minX, dy: display.minY),
                CGPoint(x: display.minX + anchor.x, y: display.minY + anchor.y))
    }

    /// A 5K display fits the same pixel budget as a 3840 × 3840 square.
    static func pixelSize(for size: CGSize, scale: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return .zero }
        let factor = min(max(1, scale), 5120 / max(size.width, size.height),
                         3840 / sqrt(size.width * size.height))
        return CGSize(width: max(1, (size.width * factor).rounded()),
                      height: max(1, (size.height * factor).rounded()))
    }
}

struct CapturedScreen {
    let image: CGImage
    // All geometry uses global Quartz points, shared with Accessibility.
    let bounds: CGRect
    let anchor: CGPoint
    let processID: pid_t?
    let windowFrame: CGRect?
}

@MainActor
struct CaptureService {
    static var authorized: Bool { CGPreflightScreenCaptureAccess() }

    static func requestAccess() {
        if !CGRequestScreenCaptureAccess() {
            openSettings("Privacy_ScreenCapture")
        }
    }

    static func openSettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    struct Target {
        let processID: pid_t?
        let windowID: CGWindowID?
        let pointer: CGPoint
    }

    struct WindowChoice {
        let title: String
        let target: Target
    }

    nonisolated private static func onScreenWindows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                   kCGNullWindowID) as? [[String: Any]] ?? []
    }

    static func windowChoices() -> [WindowChoice] {
        guard authorized else { return [] }
        return choices(in: onScreenWindows(), excluding: ProcessInfo.processInfo.processIdentifier)
    }

    static func choices(in windows: [[String: Any]], excluding ownPID: pid_t) -> [WindowChoice] {
        var occurrences: [String: Int] = [:]
        return windows.compactMap { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let owner = window[kCGWindowOwnerName as String] as? String,
                  let title = window[kCGWindowName as String] as? String,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let (id, _) = windowGeometry(window) else { return nil }
            let name = title.replacingOccurrences(of: "\n", with: " ")
            let label = name.count > 70 ? String(name.prefix(69)) + "…" : name
            let base = "\(owner) — \(label)"
            occurrences[base, default: 0] += 1
            let count = occurrences[base, default: 0]
            return WindowChoice(title: count == 1 ? base : "\(base) (\(count))",
                                target: Target(processID: pid, windowID: id, pointer: .zero))
        }
    }

    static func target(for mode: CaptureMode, lastOtherPID: pid_t?) -> Target {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let pid = front == ownPID ? lastOtherPID : front
        let pointer = NSEvent.mouseLocation
        var windowID: CGWindowID?
        if mode == .window, let pid {
            windowID = firstWindow(in: onScreenWindows(), processID: pid)
        }
        return Target(processID: pid, windowID: windowID, pointer: pointer)
    }

    nonisolated private static func windowGeometry(_ window: [String: Any]) -> (CGWindowID, CGRect)? {
        guard window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              frame.width >= 80, frame.height >= 60,
              let id = window[kCGWindowNumber as String] as? CGWindowID else { return nil }
        return (id, frame)
    }

    static func firstWindow(in windows: [[String: Any]], processID: pid_t) -> CGWindowID? {
        var toolbar: (id: CGWindowID, frame: CGRect)?
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == processID,
                  let (id, frame) = windowGeometry(window) else { continue }
            // Full-screen browsers can expose their toolbar as a separate layer-zero window.
            // Only prefer the next window if it shares the toolbar's horizontal span and top edge.
            if let toolbar {
                let aligned = abs(frame.minX - toolbar.frame.minX) <= 2 &&
                    abs(frame.width - toolbar.frame.width) <= 2 &&
                    abs(frame.minY - toolbar.frame.minY) <= toolbar.frame.height &&
                    frame.height >= toolbar.frame.height * 2
                return aligned ? id : toolbar.id
            }
            if frame.height <= 160 && frame.width >= 8 * frame.height {
                toolbar = (id, frame)
                continue
            }
            return id
        }
        return toolbar?.id
    }

    struct ContextWindow: Equatable {
        let id: CGWindowID
        let processID: pid_t
        let frame: CGRect
    }

    // WindowServer lists windows front to back. Don't read through an overlay,
    // even if it belongs to Cap or to the app that owns the underlying window.
    nonisolated static func contextWindow(in windows: [[String: Any]], at anchor: CGPoint,
                                          excluding ownPID: pid_t) -> ContextWindow? {
        for window in windows {
            let alpha = (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            guard alpha > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(anchor) else { continue }
            guard alpha == 1, let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid > 0, pid != ownPID,
                  let (id, _) = windowGeometry(window) else { return nil }
            return ContextWindow(id: id, processID: pid, frame: frame)
        }
        return nil
    }

    nonisolated private static func contextWindow(at anchor: CGPoint) async -> ContextWindow? {
        contextWindow(in: onScreenWindows(), at: anchor, excluding: ProcessInfo.processInfo.processIdentifier)
    }

    func capture(_ mode: CaptureMode, region: ScreenRegion? = nil, target: Target,
                 includeContext: Bool = false) async throws -> CapturedScreen {
        try Task.checkCancellation()
        guard Self.authorized else { throw CaptureError.permission }
        guard mode != .region || region != nil else { throw CaptureError.invalidRegion }
        if mode == .window, target.windowID == nil || target.processID == nil { throw CaptureError.noWindow }
        let cursor = target.pointer
        let pointerScreen = mode == .display || mode == .pointer
            ? NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } : nil
        let displayID = mode == .region ? region?.displayID : pointerScreen?.displayID
        guard mode == .window || displayID != nil else { throw CaptureError.noDisplay }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()

        let filter: SCContentFilter
        let bounds: CGRect
        let anchor: CGPoint
        let configuration = SCStreamConfiguration()
        if mode == .window {
            // Never substitute another tab window or app if the original disappeared.
            guard let id = target.windowID, let pid = target.processID,
                  let window = content.windows.first(where: {
                      $0.windowID == id && $0.isOnScreen && $0.owningApplication?.processID == pid
                  }) else { throw CaptureError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: window)
            bounds = CGRect(origin: window.frame.origin, size: filter.contentRect.size)
            anchor = CGPoint(x: bounds.midX, y: bounds.midY)
            configuration.ignoreShadowsSingleWindow = true
        } else {
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw CaptureError.noDisplay
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let excluded = content.applications.filter { $0.processID == ownPID }
            filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
            let source: CGRect
            var pointer: CGPoint?
            if mode == .pointer {
                guard let pointerScreen else { throw CaptureError.noDisplay }
                source = ScreenRegion.aroundPointer(cursor, on: pointerScreen.frame)
                pointer = ScreenRegion.localPointer(cursor, on: pointerScreen.frame)
            } else if mode == .display {
                source = CGRect(origin: .zero, size: filter.contentRect.size)
            } else {
                guard let region else { throw CaptureError.invalidRegion }
                source = region.rect
            }
            let frame = CGRect(origin: display.frame.origin, size: filter.contentRect.size)
            (bounds, anchor) = try ScreenRegion.coordinates(for: source, on: frame, pointer: pointer)
            if mode != .display { configuration.sourceRect = source }
        }

        let pixels = ScreenRegion.pixelSize(for: bounds.size, scale: CGFloat(filter.pointPixelScale))
        guard pixels != .zero else { throw CaptureError.invalidImage }
        configuration.captureResolution = .best
        configuration.width = Int(pixels.width)
        configuration.height = Int(pixels.height)
        configuration.showsCursor = mode == .pointer
        configuration.capturesAudio = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        try Task.checkCancellation()

        // Reconcile z-order with the pre-capture snapshot only when requested.
        var context: ContextWindow?
        if includeContext, let candidate = await Self.contextWindow(at: anchor),
           mode != .window || candidate.id == target.windowID,
           content.windows.contains(where: {
               $0.windowID == candidate.id && $0.isOnScreen && $0.frame == candidate.frame &&
                   $0.owningApplication?.processID == candidate.processID
           }) {
            context = candidate
        }
        try Task.checkCancellation()
        return CapturedScreen(image: image, bounds: bounds, anchor: anchor,
                              processID: context?.processID, windowFrame: context?.frame)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
