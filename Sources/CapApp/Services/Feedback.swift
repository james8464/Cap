import AppKit
import ApplicationServices
import AudioToolbox
import CapHID
import Foundation
import OSLog
import UserNotifications

@MainActor
final class AnswerFeedback {
    enum PulseResult {
        case verified
        case unavailable
        case interrupted
    }

    let clipboard = ClipboardHistory(board: NSPasteboard.general)
    private var pulseTask: Task<Void, Never>?
    private var connection: UInt32 = 0
    private var previousCapsLock = false
    private var pulseID = UUID()
    private var typingMonitors: [Any] = []
    private var onPulseEnd: ((PulseResult) -> Void)?
    private let restoreKey = "capsLock.restoreState"
    private static let logger = Logger(subsystem: "app.localcap.Cap", category: "feedback")

    init() {
        guard let state = UserDefaults.standard.object(forKey: restoreKey) as? Bool else { return }
        let keyboard = cap_open_keyboard()
        if Self.restore(keyboard, to: state) { UserDefaults.standard.removeObject(forKey: restoreKey) }
        cap_close_keyboard(keyboard)
    }

    func playSound() {
        AudioServicesPlayAlertSoundWithCompletion(kSystemSoundID_UserPreferredAlert) {
            Self.logger.info("The system alert sound completed.")
        }
    }

    func notify(title: String, message: String) {
        let center = UNUserNotificationCenter.current()
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = String(message.prefix(180))
            do {
                try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
                Self.logger.info("macOS accepted an answer notification.")
            } catch {
                Self.logger.error("macOS rejected an answer notification.")
            }
        }
    }

    func checkPulseHardware() -> Bool {
        let keyboard = cap_open_keyboard()
        defer { cap_close_keyboard(keyboard) }
        var state = false
        return cap_read_caps_lock(keyboard, &state)
    }

    func pulse(_ counts: [Int], onMilliseconds: Int, offMilliseconds: Int,
               completion: @escaping (PulseResult) -> Void) {
        guard !counts.isEmpty else { return }
        stopPulse()
        connection = cap_open_keyboard()
        guard cap_read_caps_lock(connection, &previousCapsLock) else {
            cap_close_keyboard(connection)
            connection = 0
            completion(.unavailable)
            return
        }

        let id = UUID()
        pulseID = id
        onPulseEnd = completion
        UserDefaults.standard.set(previousCapsLock, forKey: restoreKey)
        stopWhenTyping()
        pulseTask = Task { [weak self] in
            guard let self else { return }
            var result = PulseResult.verified
            defer { if self.pulseID == id { self.finishPulse(result) } }
            do {
                for (index, count) in counts.enumerated() {
                    if index > 0 { try await Task.sleep(for: .milliseconds(500)) }
                    for _ in 0..<count {
                        guard try await self.transition(to: !self.previousCapsLock, duration: .milliseconds(onMilliseconds)),
                              try await self.transition(to: self.previousCapsLock, duration: .milliseconds(offMilliseconds)) else {
                            result = .unavailable
                            return
                        }
                    }
                }
            } catch {
                result = .interrupted
            }
        }
    }

    func stopPulse() {
        pulseTask?.cancel()
        pulseID = UUID()
        finishPulse(.interrupted)
    }

    private func stopWhenTyping() {
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.stopPulse()
            return event
        }
        if let local { typingMonitors.append(local) }
        if AXIsProcessTrusted(), let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] _ in
            Task { @MainActor in self?.stopPulse() }
        }) {
            typingMonitors.append(global)
        }
    }

    private func transition(to state: Bool, duration: Duration) async throws -> Bool {
        try Task.checkCancellation()
        guard cap_write_caps_lock(connection, state) else { return false }
        let confirmed = try await Self.waitForState(state) {
            var current = false
            return cap_read_caps_lock(self.connection, &current) ? current : nil
        }
        guard confirmed else { return false }
        // Start the visible dwell after confirmation, even if the main loop was delayed.
        try await Task.sleep(for: duration)
        return true
    }

    static func waitForState(_ state: Bool, timeout: Duration = .milliseconds(400),
                             read: () -> Bool?) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            try Task.checkCancellation()
            // Always sample after waking, including when scheduling took us past the deadline.
            if read() == state { return true }
            guard clock.now < deadline else { return false }
            try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(10))))
        }
    }

    // Cancellation and quit need to restore the state before releasing the connection.
    // Retry reads only. Replaying a pulse train could change the apparent answer.
    private static func restore(_ keyboard: UInt32, to state: Bool) -> Bool {
        guard cap_write_caps_lock(keyboard, state) else { return false }
        var current = !state
        for attempt in 0...12 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.01) }
            if cap_read_caps_lock(keyboard, &current), current == state { return true }
        }
        return false
    }

    private func finishPulse(_ result: PulseResult) {
        typingMonitors.forEach(NSEvent.removeMonitor)
        typingMonitors.removeAll()
        pulseTask = nil
        var outcome = result
        if connection != 0 {
            var current = !previousCapsLock
            let alreadyRestored = cap_read_caps_lock(connection, &current) && current == previousCapsLock
            // On interruption an in-flight write may still be pending despite an old read.
            if (result == .verified && alreadyRestored) || Self.restore(connection, to: previousCapsLock) {
                UserDefaults.standard.removeObject(forKey: restoreKey)
            } else {
                outcome = .unavailable
            }
            cap_close_keyboard(connection)
        }
        connection = 0
        let completion = onPulseEnd
        onPulseEnd = nil
        completion?(outcome)
    }
}


@MainActor
protocol ClipboardBoard {
    var changeCount: Int { get }
    var pasteboardItems: [NSPasteboardItem]? { get }
    func clearContents() -> Int
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool
}

extension NSPasteboard: ClipboardBoard {}

@MainActor
final class ClipboardHistory {
    private let board: any ClipboardBoard
    private var previousClipboard: [NSPasteboardItem] = []
    private var changeCount: Int?

    init(board: any ClipboardBoard) {
        self.board = board
    }

    var canRestoreClipboard: Bool {
        guard let changeCount else { return false }
        return board.changeCount == changeCount
    }

    @discardableResult
    func copy(_ text: String) -> Bool {
        let originalCount = board.changeCount
        if !canRestoreClipboard {
            previousClipboard = (board.pasteboardItems ?? []).compactMap { source in
                let duplicate = NSPasteboardItem()
                for type in source.types {
                    if let data = source.data(forType: type) { duplicate.setData(data, forType: type) }
                }
                return duplicate.types.isEmpty ? nil : duplicate
            }
        }
        guard originalCount == board.changeCount else { return false }
        let cleared = board.clearContents()
        guard board.setString(text, forType: .string) else {
            if board.changeCount == cleared && !previousClipboard.isEmpty {
                _ = board.writeObjects(previousClipboard)
            }
            changeCount = nil
            return false
        }
        changeCount = board.changeCount
        return true
    }

    func restoreClipboard() {
        guard canRestoreClipboard else { return }
        _ = board.clearContents()
        if !previousClipboard.isEmpty { _ = board.writeObjects(previousClipboard) }
        previousClipboard.removeAll()
        changeCount = nil
    }

}
