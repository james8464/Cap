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
        case .noWindow: "Bring a window from another app to the front, then use the window shortcut."
        case .invalidRegion: "Select a larger region inside one display."
        case .invalidImage: "Cap couldn't read that image."
        }
    }
}

struct ScreenRegion {
    let displayID: CGDirectDisplayID
    let rect: CGRect

    static func aroundPointer(_ point: CGPoint, on screen: CGRect) -> CGRect {
        let width = min(screen.width, 960)
        let height = min(screen.height, 640)
        let x = point.x - screen.minX
        let y = screen.maxY - point.y
        return CGRect(x: min(max(0, x - width / 2), screen.width - width),
                      y: min(max(0, y - height / 2), screen.height - height),
                      width: width, height: height)
    }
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

    func capture(_ mode: CaptureMode, region: ScreenRegion? = nil, preferredPID: pid_t? = nil) async throws -> CGImage {
        guard Self.authorized else { throw CaptureError.permission }
        guard mode != .region || region != nil else { throw CaptureError.invalidRegion }
        let cursor = NSEvent.mouseLocation
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main
        let displayID = region?.displayID ?? pointerScreen?.displayID
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()

        let filter: SCContentFilter
        let bounds: CGRect
        if mode == .window {
            let window = try findWindow(content.windows, preferredPID: preferredPID)
            filter = SCContentFilter(desktopIndependentWindow: window)
            bounds = CGRect(origin: .zero, size: filter.contentRect.size)
        } else {
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw CaptureError.noDisplay
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let excluded = content.applications.filter { $0.processID == ownPID }
            filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
            let displayBounds = CGRect(origin: .zero, size: filter.contentRect.size)
            let sourceRect = region?.rect ?? (mode == .pointer ? pointerScreen.map {
                ScreenRegion.aroundPointer(cursor, on: $0.frame)
            } : nil)
            if let sourceRect {
                bounds = sourceRect.intersection(displayBounds)
                guard !bounds.isNull, bounds.width >= 12, bounds.height >= 12 else { throw CaptureError.invalidRegion }
            } else {
                bounds = displayBounds
            }
        }

        let scale = max(1, CGFloat(filter.pointPixelScale))
        let limit = min(scale, 3840 / max(1, bounds.width, bounds.height))
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int((bounds.width * limit).rounded()))
        configuration.height = max(1, Int((bounds.height * limit).rounded()))
        configuration.showsCursor = mode == .pointer
        configuration.capturesAudio = false
        if mode == .region || mode == .pointer { configuration.sourceRect = bounds }
        if mode == .window { configuration.ignoreShadowsSingleWindow = true }
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    private func findWindow(_ windows: [SCWindow], preferredPID: pid_t?) throws -> SCWindow {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let candidates = windows.filter {
            $0.isOnScreen && $0.windowLayer == 0 && $0.owningApplication?.processID != ownPID &&
                $0.frame.width >= 80 && $0.frame.height >= 60
        }
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                     as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        let indexed = Dictionary(candidates.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = order.compactMap { indexed[$0] }
        if let preferredPID {
            guard let preferred = ordered.first(where: { $0.owningApplication?.processID == preferredPID }) ??
                candidates.first(where: { $0.owningApplication?.processID == preferredPID }) else {
                throw CaptureError.noWindow
            }
            return preferred
        }
        guard let window = ordered.first ?? candidates.first else { throw CaptureError.noWindow }
        return window
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
