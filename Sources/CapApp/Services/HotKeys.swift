import Carbon

@MainActor
final class HotKeys {
    private var handler: EventHandlerRef?
    private var keys: [EventHotKeyRef] = []
    private var callback: ((CaptureMode) -> Void)?
    private var showLast: (() -> Void)?
    private(set) var lastAnswerRegistered = false
    private static let modes = CaptureMode.allCases
    private static let signature: OSType = 0x4341504B

    func register(overrides: [CaptureMode: CaptureShortcut], capture: @escaping (CaptureMode) -> Void,
                  showLast: @escaping () -> Void) -> [CaptureMode] {
        stop()
        callback = capture
        self.showLast = showLast
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr else { return status }
            let owner = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            let id = key.id
            let signature = key.signature
            // The application event target runs on the main event loop. Resolve the
            // foreground window before another queued activation can change it.
            MainActor.assumeIsolated { owner.fire(id, signature: signature) }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return Self.modes }

        var conflicts: [CaptureMode] = []
        for (index, mode) in Self.modes.enumerated() {
            let shortcut = overrides[mode] ?? .standard(for: mode)
            if !register(shortcut, id: index) { conflicts.append(mode) }
        }
        lastAnswerRegistered = register(.lastAnswer, id: Self.modes.count)
        return conflicts
    }

    private func register(_ shortcut: CaptureShortcut, id: Int) -> Bool {
        var reference: EventHotKeyRef?
        let hotkey = EventHotKeyID(signature: Self.signature, id: UInt32(id))
        let status = RegisterEventHotKey(shortcut.code, shortcut.modifiers, hotkey,
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }
        keys.append(reference)
        return true
    }

    private func fire(_ id: UInt32, signature: OSType) {
        guard signature == Self.signature else { return }
        if Int(id) == Self.modes.count { showLast?() }
        else if Self.modes.indices.contains(Int(id)) { callback?(Self.modes[Int(id)]) }
    }

    func stop() {
        for key in keys { UnregisterEventHotKey(key) }
        keys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        callback = nil
        showLast = nil
        lastAnswerRegistered = false
    }
}
