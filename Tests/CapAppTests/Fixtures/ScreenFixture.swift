// An isolated native window for CAP_LIVE_SCREEN_TEST. The test captures only this window.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 300),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Cap Screen Test"
let title = NSTextField(labelWithString: "Which number is the square of three?")
title.font = .systemFont(ofSize: 20, weight: .semibold)
title.frame = NSRect(x: 30, y: 240, width: 445, height: 32)
let option = NSButton(checkboxWithTitle: "Nine", target: nil, action: nil)
option.frame = NSRect(x: 30, y: 190, width: 130, height: 28)
option.state = .on
let password = NSSecureTextField(frame: NSRect(x: 30, y: 88, width: 230, height: 26))
password.stringValue = "secure-fixture"
let editor = NSTextField(frame: NSRect(x: 30, y: 46, width: 230, height: 26))
editor.stringValue = "editable-fixture"
for view in [title, option, password, editor] { window.contentView?.addSubview(view) }
// Keep the fixture below menu bar overlays and away from centered panels. The capture service must
// reject occluded anchors, even when the test owns the underlying window.
if let frame = NSScreen.main?.visibleFrame {
    window.setFrameOrigin(NSPoint(x: frame.minX + 32, y: frame.minY + 32))
}
window.animationBehavior = .none
window.orderFrontRegardless()
let marker = URL(fileURLWithPath: CommandLine.arguments[1])
// Signal readiness after AppKit starts dispatching events and serving Accessibility.
DispatchQueue.main.async {
    do {
        try "\(ProcessInfo.processInfo.processIdentifier) \(window.windowNumber)".write(to: marker, atomically: true, encoding: .utf8)
    } catch {
        app.terminate(nil)
    }
    let deadline = Date.now.addingTimeInterval(120)
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
        if !FileManager.default.fileExists(atPath: marker.path) || Date.now > deadline { app.terminate(nil) }
    }
}
app.run()
