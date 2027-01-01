import AppKit
import ApplicationServices
import CapCore
import CryptoKit
import Observation
import OSLog

@MainActor
@Observable
final class WorkspaceModel {
    enum Phase: Equatable {
        case idle, selecting, capturing, reading, reviewing, analyzing, done, failed

        var title: String {
            switch self {
            case .idle: "Ready"
            case .selecting: "Select a region"
            case .capturing: "Capturing"
            case .reading: "Reading image"
            case .reviewing: "Review capture"
            case .analyzing: "Analyzing"
            case .done: "Answer ready"
            case .failed: "Action needed"
            }
        }

        var busy: Bool { [.selecting, .capturing, .reading, .analyzing].contains(self) }
    }

    let preferences: Preferences
    var question = ""
    var readingStats: ReadingStats?
    @ObservationIgnored private let readings = ReadingCache()
    @ObservationIgnored private var pressure: DispatchSourceMemoryPressure?

    func discardCaches() {
        readings.clear()
        lastModelAnswer = nil
    }
    var hint = ""
    var recognizedText = ""
    var currentImage: CGImage?
    var reviewText = ""
    var reviewLayout: TextLayout?
    var reviewIncludesImage = false
    var reviewHint = ""
    var reviewIncludesContext = true
    var reviewIncludesChoices = true
    private(set) var captureDraft: CaptureDraft?
    var answer: Answer?
    var history: [HistoryEntry]
    private(set) var analysisStarted = Date()
    var phase: Phase = .idle {
        didSet { if phase == .analyzing && oldValue != .analyzing { analysisStarted = Date() } }
    }
    var error: String?
    var needsCapturePermission = false
    var feedbackNotice: String?
    private(set) var pulseStatus: String?
    private(set) var canRetrySignal = false
    var pulseTestStatus: String?
    private(set) var dropdownTestState: DropdownTestState = .idle
    var models: [LocalModel] = []
    var connectionError: String?
    var connecting = false
    var screenAuthorized = CaptureService.authorized
    private(set) var accessibilityAuthorized = AXIsProcessTrusted()
    private(set) var shortcutStatus: String?
    @ObservationIgnored private var shortcutsPaused = false
    @ObservationIgnored private var recoveryObservers: [NSObjectProtocol] = []
    var shortcutConflicts: [CaptureMode] = []
    private var copiedAnswer: Answer?
    var hasCopied: Bool {
        canRestoreClipboard && answer == copiedAnswer
    }
    var canRestoreClipboard: Bool {
        copiedAnswer != nil && feedback.clipboard.canRestoreClipboard
    }
    var isSampleAnswer = false
    var onReveal: (() -> Void)?
    var onReview: (() -> Void)?
    var onShowAnswer: ((Answer) -> Void)?
    var onPracticeShortcut: (() -> Bool)?
    private(set) var lastAnswer: Answer?
    private(set) var lastAnswerShortcutAvailable = false

    @ObservationIgnored private let endpointClient = EndpointClient()
    @ObservationIgnored private let ollama = Ollama()
    @ObservationIgnored private let captureService = CaptureService()
    @ObservationIgnored private let picker = RegionPicker()
    @ObservationIgnored private let hotKeys = HotKeys()
    @ObservationIgnored private let feedback = AnswerFeedback()
    @ObservationIgnored private let historyStore: HistoryStore
    @ObservationIgnored private let logger = Logger(subsystem: "app.localcap.Cap", category: "workflow")
    @ObservationIgnored private var currentJob: Task<Void, Never>?
    @ObservationIgnored private var dropdownTest: Task<Void, Never>?
    @ObservationIgnored private var jobID: UUID?
    @ObservationIgnored private var cancelJob: (() -> Void)?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var lastOtherPID: pid_t?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastModelAnswer: (key: AnswerKey, answer: Answer)?

    init(preferences: Preferences? = nil, historyStore: HistoryStore = HistoryStore()) {
        self.historyStore = historyStore
        self.preferences = preferences ?? Preferences()
        history = historyStore.load()
        lastAnswer = history.first?.answer
    }

    var selectedModel: LocalModel? {
        localModel(deep: preferences.deep)
    }

    private func localModel(deep: Bool) -> LocalModel? {
        preferences.model.isEmpty ? LocalModel.recommended(in: models, deep: deep)
            : models.first(where: { $0.name == preferences.model })
    }

    var selectedEndpoint: EndpointProfile? {
        preferences.endpoints.first { $0.id.uuidString == preferences.endpointID }
    }

    var providerLabel: String {
        if let selectedEndpoint { return selectedEndpoint.name }
        return selectedModel?.name ?? "Local Ollama"
    }

    func saveEndpoint(_ profile: EndpointProfile, newKey: String) throws {
        _ = try profile.validatedURL()
        let previous = preferences.endpoints.first { $0.id == profile.id }
        if profile.auth != .none {
            if !newKey.isEmpty {
                try EndpointKeys.write(newKey, for: profile)
            } else if try EndpointKeys.read(for: profile) == nil {
                throw EndpointError.missingKey
            }
        }
        if let previous, !EndpointKeys.sameScope(previous, profile) {
            do {
                try EndpointKeys.remove(for: previous)
            } catch {
                if profile.auth != .none, !newKey.isEmpty { try? EndpointKeys.remove(for: profile) }
                throw error
            }
        }
        if let index = preferences.endpoints.firstIndex(where: { $0.id == profile.id }) {
            preferences.endpoints[index] = profile
        } else {
            preferences.endpoints.append(profile)
        }
        preferences.endpointID = profile.id.uuidString
        lastModelAnswer = nil
    }

    func deleteEndpoint(_ profile: EndpointProfile) throws {
        try EndpointKeys.remove(for: profile)
        preferences.endpoints.removeAll { $0.id == profile.id }
        if preferences.endpointID == profile.id.uuidString { preferences.endpointID = "" }
        lastModelAnswer = nil
    }

    var menuIcon: String {
        if phase.busy { return "ellipsis.bubble" }
        if phase == .failed || phase == .reviewing { return "exclamationmark.bubble" }
        if phase == .done, answer?.requiresReview == true { return "exclamationmark.bubble" }
        return "text.bubble"
    }

    var menuBarPreview: String? {
        guard preferences.menuBarAnswer, phase == .done, let answer,
              !answer.requiresReview else { return nil }
        if let text = answer.menuBarText, let line = text.split(whereSeparator: \.isNewline).first, !line.isEmpty {
            return line.count > 28 ? String(line.prefix(27)) + "…" : String(line)
        }
        return answerPreview(limit: 28)
    }

    func answerPreview(limit: Int, for previous: Answer? = nil) -> String? {
        guard let answer = previous ?? answer else { return nil }
        let value = answer.choices.isEmpty || answer.unresolvedChoice
            ? (answer.summary.isEmpty ? answer.explanation : answer.summary)
            : answer.choices.joined(separator: ", ")
        guard let line = value.split(whereSeparator: \.isNewline).first else { return nil }
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : String(line)
    }

    func start() async {
        guard !started else { return }
        started = true
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.discardCaches() }
        }
        pressure = source
        source.resume()
        rememberFrontmostApplication()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let process = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = process.processIdentifier
            Task { @MainActor in
                guard pid != ProcessInfo.processInfo.processIdentifier else { return }
                self?.lastOtherPID = pid
            }
        }
        registerShortcuts()
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.didTerminateApplicationNotification] {
            recoveryObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.shortcutsPaused else { return }
                    if name == NSWorkspace.didWakeNotification || !self.shortcutConflicts.isEmpty ||
                        !self.lastAnswerShortcutAvailable {
                        self.registerShortcuts()
                    }
                }
            })
        }
        await reconnect()
    }

    func shortcut(for mode: CaptureMode) -> CaptureShortcut {
        preferences.shortcuts[mode] ?? .standard(for: mode)
    }

    func pauseShortcuts() {
        shortcutsPaused = true
        hotKeys.stop()
    }

    @discardableResult
    func registerShortcuts(overrides: [CaptureMode: CaptureShortcut]? = nil) -> [CaptureMode] {
        shortcutsPaused = false
        let conflicted = hotKeys.register(overrides: overrides ?? preferences.shortcuts, capture: { [weak self] mode in
            guard let self else { return }
            logger.info("Global capture shortcut received for \(mode.rawValue, privacy: .public).")
            shortcutStatus = phase.busy ? "Shortcut received while busy · " + phase.title :
                "Last shortcut received · " + shortcut(for: mode).description
            capture(mode)
        }, showLast: { [weak self] in self?.showLastAnswer() })
        lastAnswerShortcutAvailable = hotKeys.lastAnswerRegistered
        shortcutConflicts = conflicted
        return conflicted
    }

    func editShortcut(_ mode: CaptureMode, to selection: CaptureShortcut?) -> Bool {
        let replacement = selection ?? .standard(for: mode)
        guard replacement.code != CaptureShortcut.lastAnswer.code ||
                replacement.modifiers != CaptureShortcut.lastAnswer.modifiers else { return false }
        guard !CaptureMode.allCases.contains(where: {
            $0 != mode && shortcut(for: $0).code == replacement.code && shortcut(for: $0).modifiers == replacement.modifiers
        }) else { return false }

        var proposed = preferences.shortcuts
        proposed[mode] = selection == .standard(for: mode) ? nil : selection
        let conflicts = registerShortcuts(overrides: proposed)
        if conflicts.contains(mode) {
            registerShortcuts()
            return false
        }
        preferences.shortcuts = proposed
        return true
    }

    func reconnect() async {
        guard !connecting else { return }
        connecting = true
        lastModelAnswer = nil
        defer { connecting = false }
        do {
            let available = try await ollama.models()
            try Task.checkCancellation()
            models = available
            connectionError = models.isEmpty ? InferenceError.noLocalModels.localizedDescription : nil
        } catch is CancellationError { return } catch {
            models = []
            connectionError = error.localizedDescription
        }
    }

    func refreshPermission() {
        screenAuthorized = CaptureService.authorized
        let accessibility = AXIsProcessTrusted()
        if accessibilityAuthorized && !accessibility { stopDropdownTest() }
        accessibilityAuthorized = accessibility
    }

    func capture(_ mode: CaptureMode, window: CaptureService.WindowChoice? = nil, revealFailure: Bool = true, replacing previous: CaptureDraft? = nil,
                 onCancellation: (() -> Void)? = nil, onCaptureFinished: (() -> Void)? = nil) {
        guard phase != .reviewing || previous != nil else { onReview?(); return }
        if mode == .pointer, onPracticeShortcut?() == true { return }
        guard !phase.busy else { return }
        let target = window?.target ?? CaptureService.target(for: mode, lastOtherPID: lastOtherPID)
        refreshPermission()
        guard screenAuthorized else {
            if previous != nil {
                feedbackNotice = CaptureError.permission.localizedDescription
                onReview?()
                return
            }
            clearWorkspace()
            feedback.stopPulse()
            fail(CaptureError.permission)
            if revealFailure { onReveal?() }
            return
        }
        let instructions = previous == nil ? hint : reviewHint
        submit(initial: mode == .region ? .selecting : .capturing, reveal: true, revealFailure: revealFailure,
               source: .screen, replacing: previous, forceReview: window != nil, onCancellation: onCancellation) { [self] endpoint in
            var region: ScreenRegion?
            if mode == .region {
                guard let selected = await picker.choose() else { throw CancellationError() }
                region = selected
            }
            defer {
                if !Task.isCancelled { onCaptureFinished?() }
            }
            phase = .capturing
            let dropdownPID = mode == .pointer && preferences.dropdowns && accessibilityAuthorized ? target.processID : nil
            async let dropdownChoices = Self.readDropdownOptions(processID: dropdownPID)
            let readContext = preferences.screenContext && accessibilityAuthorized
            let capture = try await captureService.capture(mode, region: region, target: target, includeContext: readContext)
            let choices = await dropdownChoices
            if dropdownPID != nil {
                logger.info("Dropdown capture found \(choices.count, privacy: .public) enabled options.")
            }
            return try await prepare(image: capture.image, endpoint: endpoint, choices: choices, pointer: mode == .pointer,
                                     hint: instructions, screen: capture, readContext: readContext, deep: previous?.deep)
        }
    }

    func useImage(_ url: URL) {
        guard phase != .reviewing else { onReview?(); return }
        submit(initial: .reading, reveal: true, source: .file) { [self] endpoint in
            let image = try await Self.background { try ImageReader.load(url) }
            return try await self.prepare(image: image, endpoint: endpoint)
        }
    }

    func showSampleAnswer(reveal: Bool = false) {
        guard !phase.busy, phase != .reviewing else { return }
        clearWorkspace()
        recognizedText = "Which is the largest ocean on Earth?"
        let sample = Answer(summary: "Pacific Ocean",
                            explanation: "The Pacific Ocean covers about a third of Earth’s surface.",
                            choices: ["B"], model: "Cap Practice", confidence: 1, kind: .multipleChoice)
        answer = sample
        isSampleAnswer = true
        phase = .done
        presentPulses(sample)
        if reveal { onShowAnswer?(sample) }
    }

    func testAnswerSound() {
        feedback.playSound()
    }

    func testAnswerNotification() {
        feedback.notify(title: "Cap test notification", message: "Notifications are working for Cap.")
    }

    func testEndpoint(_ profile: EndpointProfile, newKey: String) async throws -> EndpointVerification {
        let key = profile.auth == .none ? nil : (newKey.isEmpty ? try EndpointKeys.read(for: profile) : newKey)
        return try await endpointClient.verify(profile: profile, key: key)
    }

    func testDropdownReader(in target: NSRunningApplication? = nil) {
        refreshPermission()
        guard accessibilityAuthorized else {
            dropdownTestState = .failed("Allow Accessibility access in System Settings.")
            return
        }
        dropdownTest?.cancel()
        let delay = 8.0
        dropdownTestState = .waiting(Date().addingTimeInterval(delay), target?.localizedName)
        dropdownTest = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self,
                  let app = target ?? NSWorkspace.shared.frontmostApplication,
                  !app.isTerminated, app.activationPolicy == .regular,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                self?.dropdownTestState = .failed("Open the app and choose it from the test menu.")
                return
            }
            let options = await Self.readDropdownOptions(processID: app.processIdentifier)
            guard !Task.isCancelled else { return }
            self.dropdownTestState = .finished(app.localizedName ?? "the frontmost app", options: options)
            self.logger.info("Accessibility dropdown test found \(options.count, privacy: .public) enabled options.")
        }
    }

    func stopDropdownTest() {
        dropdownTest?.cancel()
        dropdownTest = nil
        dropdownTestState = .idle
    }

    func checkPulseHardware() {
        pulseTestStatus = feedback.checkPulseHardware() ? "Caps Lock light is available." : "This keyboard has no light Cap can blink."
    }

    func testPulses() {
        feedback.stopPulse()
        pulseTestStatus = "Blinking twice…"
        playPulses([2]) { [weak self] result in
            self?.pulseTestStatus = switch result {
            case .verified: "Two blinks verified. The previous Caps Lock state was restored."
            case .unavailable: "The Caps Lock light could not be controlled."
            case .interrupted: "The blink test stopped."
            }
        }
    }

    private func playPulses(_ counts: [Int], completion: @escaping (AnswerFeedback.PulseResult) -> Void) {
        feedback.pulse(counts, onMilliseconds: Int(preferences.pulseOn),
                       offMilliseconds: Int(preferences.pulseOff), completion: completion)
    }

    func retrySignal() {
        guard canRetrySignal, let answer, phase == .done, !answer.requiresReview else { return }
        presentPulses(answer)
    }

    private func presentPulses(_ answer: Answer) {
        guard preferences.pulses else { return }
        let counts = answer.capsLockPulses
        guard !counts.isEmpty else {
            pulseStatus = "No Caps Lock signal. Check the answer labels."
            return
        }
        canRetrySignal = false
        pulseStatus = "Signaling with Caps Lock…"
        playPulses(counts) { [weak self] result in
            guard let self, self.answer == answer else { return }
            self.canRetrySignal = result != .verified
            self.pulseStatus = switch result {
            case .verified:
                "Caps Lock pulses verified · " + counts.map(String.init).joined(separator: ", ")
            case .interrupted:
                "Caps Lock signal interrupted."
            case .unavailable:
                "Couldn’t verify the Caps Lock signal."
            }
        }
    }

    func returnToQuestion(clear: Bool = false) {
        guard !phase.busy, phase != .reviewing else { return }
        clearWorkspace()
        if clear {
            question = ""
            hint = ""
        }
        phase = .idle
    }

    func openDraft(_ text: String) -> Bool {
        guard !phase.busy, phase != .reviewing, question.isEmpty, text.count <= 32_000,
              !text.allSatisfy(\.isWhitespace) else { return false }
        returnToQuestion(clear: true)
        question = text
        return true
    }

    func ask() {
        let text = question
        let hint = hint
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        submit(initial: .analyzing, reveal: false) { _ in
            PreparedQuestion(input: Question(text: text, hint: hint), mayBeClipped: false)
        }
    }

    func cancel() {
        discardCaches()
        if phase == .reviewing {
            clearWorkspace()
            phase = .idle
            return
        }
        let resumeReview = phase == .analyzing && captureDraft != nil
        let restore = cancelJob
        cancelJob = nil
        let wasBusy = phase.busy
        jobID = nil
        currentJob?.cancel()
        currentJob = nil
        picker.finish(nil)
        feedback.stopPulse()
        if wasBusy {
            phase = .idle
            error = nil
            if resumeReview { editCapture() }
            else if let restore { restore() }
            if phase == .idle { clearWorkspace() }
        }
    }

    func finish() {
        pressure?.cancel()
        discardCaches()
        stopDropdownTest()
        cancel()
        hotKeys.stop()
        for observer in recoveryObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        recoveryObservers.removeAll()
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    func show(_ item: HistoryEntry) {
        guard !phase.busy else { return }
        clearWorkspace()
        recognizedText = item.source
        answer = item.answer
        phase = .done
    }

    func showLastAnswer() {
        if let lastAnswer { onShowAnswer?(lastAnswer) }
    }

    func deleteHistoryEntry(_ entry: HistoryEntry) {
        history.removeAll { $0.id == entry.id }
        historyStore.save(history)
    }

    func clearHistory() {
        discardCaches()
        history.removeAll()
        historyStore.save(history)
    }

    func copyAnswer() {
        guard let answer else { return }
        copy(answer)
    }

    func copyLastAnswer() {
        if let lastAnswer { copy(lastAnswer) }
    }

    func didCopy(_ answer: Answer) -> Bool {
        canRestoreClipboard && answer == copiedAnswer
    }

    func copy(_ answer: Answer) {
        guard !answer.clipboardText.isEmpty else { return }
        copiedAnswer = feedback.clipboard.copy(answer.clipboardText) ? answer : nil
    }

    func restoreClipboard() {
        feedback.clipboard.restoreClipboard()
        copiedAnswer = nil
    }

    func editCapture() {
        guard let draft = captureDraft, !phase.busy else { return }
        lastModelAnswer = nil
        error = nil
        beginReview(draft)
    }

    private func beginReview(_ draft: CaptureDraft) {
        captureDraft = draft
        reviewText = draft.input.text
        reviewLayout = draft.input.layout
        reviewHint = draft.input.hint
        reviewIncludesImage = draft.sendsImage && draft.includeImage
        reviewIncludesContext = !draft.input.screenContext.isEmpty
        reviewIncludesChoices = !draft.input.choices.isEmpty
        phase = .reviewing
        onReview?()
    }

    func reselectCapture() {
        guard phase == .reviewing, let draft = captureDraft, draft.source == .screen else { return }
        let image = currentImage
        let text = reviewText
        let layout = reviewLayout
        let includeImage = reviewIncludesImage
        let instructions = reviewHint
        let includeContext = reviewIncludesContext
        let includeChoices = reviewIncludesChoices
        let notice = feedbackNotice
        let previousStats = readingStats
        var replacement = draft
        replacement.includeImage = includeImage
        capture(.region, replacing: replacement, onCancellation: { [weak self] in
            guard let self else { return }
            captureDraft = draft
            currentImage = image
            reviewText = text
            reviewLayout = layout
            reviewIncludesImage = includeImage
            reviewHint = instructions
            reviewIncludesContext = includeContext
            reviewIncludesChoices = includeChoices
            recognizedText = draft.input.text
            feedbackNotice = notice
            readingStats = previousStats
            phase = .reviewing
            onReview?()
        })
    }

    func cropCapture(to fractions: CGRect) {
        guard phase == .reviewing, let draft = captureDraft, let image = currentImage else { return }
        let pixels = CGRect(x: fractions.minX * CGFloat(image.width), y: fractions.minY * CGFloat(image.height),
                            width: fractions.width * CGFloat(image.width), height: fractions.height * CGFloat(image.height))
        guard let cropped = image.cropping(to: pixels.integral), cropped.width >= 12, cropped.height >= 12 else { return }
        let notice = feedbackNotice
        feedbackNotice = nil
        phase = .reading
        runJob(revealFailure: false, onCancellation: { [weak self] in
            self?.currentImage = image
            self?.feedbackNotice = notice
            self?.phase = .reviewing
        }) { [self] id in
            // Cropping changes the evidence boundary. Drop all context from the original screen.
            let prepared = try await prepare(image: cropped, endpoint: draft.endpoint, hint: reviewHint, deep: draft.deep)
            try Task.checkCancellation()
            guard jobID == id else { return }
            let input = prepared.input
            recognizedText = input.text
            beginReview(CaptureDraft(input: input, endpoint: draft.endpoint, deep: draft.deep, source: draft.source,
                                     mayBeClipped: false, includeImage: reviewIncludesImage))
        }
    }

    var reviewedQuestion: Question? {
        guard let draft = captureDraft else { return nil }
        return draft.reviewed(text: reviewText, hint: reviewHint, image: reviewIncludesImage,
                              choices: reviewIncludesChoices, context: reviewIncludesContext, layout: reviewLayout)
    }

    var reviewHasQuestion: Bool {
        guard let draft = captureDraft else { return false }
        return (reviewIncludesImage && draft.sendsImage) ||
            (reviewIncludesContext && !draft.input.screenContext.isEmpty) || !reviewText.allSatisfy(\.isWhitespace)
    }

    func answerReviewedCapture() {
        guard phase == .reviewing, let draft = captureDraft, let input = reviewedQuestion,
              draft.hasQuestion(input) else { return }
        let source = Question(text: input.text, image: draft.input.image, choices: input.choices, hint: input.hint,
                              pointerContext: input.pointerContext, screenContext: input.screenContext, layout: input.layout)
        captureDraft = CaptureDraft(input: source, endpoint: draft.endpoint, deep: draft.deep, source: draft.source,
                                    mayBeClipped: false, includeImage: reviewIncludesImage,
                                    plainContext: reviewIncludesContext ? draft.plainContext : nil)
        phase = .analyzing
        error = nil
        answer = nil
        runJob(revealFailure: false) { [self] id in
            try await analyze(input, endpoint: draft.endpoint, deep: draft.deep, id: id)
        }
    }

    private func submit(initial: Phase, reveal: Bool, revealFailure: Bool = true, source: CaptureSource? = nil,
                        replacing previous: CaptureDraft? = nil, forceReview: Bool = false,
                        onCancellation: (() -> Void)? = nil,
                        operation: @escaping @MainActor (EndpointProfile?) async throws -> PreparedQuestion) {
        guard !phase.busy, phase != .reviewing || previous != nil else { return }
        clearWorkspace()
        feedback.stopPulse()
        phase = initial
        let deep = previous?.deep ?? preferences.deep
        let endpoint = previous == nil ? selectedEndpoint : previous?.endpoint
        runJob(revealFailure: reveal && revealFailure, onCancellation: onCancellation) { [self] id in
            let prepared = try await operation(endpoint)
            try Task.checkCancellation()
            guard jobID == id else { return }
            let input = prepared.input
            recognizedText = input.text
            if let source {
                let draft = CaptureDraft(input: input, endpoint: endpoint, deep: deep, source: source,
                                         mayBeClipped: prepared.mayBeClipped, includeImage: previous?.includeImage ?? true,
                                         plainContext: prepared.plainContext)
                if forceReview || prepared.needsTextReview || previous != nil || draft.requiresReview || preferences.reviewCaptures {
                    // This is a new capture, so the job still owns the transition to review.
                    beginReview(draft)
                    return
                }
                captureDraft = draft
            }
            phase = .analyzing
            if reveal { onReveal?() }
            try await analyze(input, endpoint: endpoint, deep: deep, id: id)
        }
    }

    private func runJob(revealFailure: Bool, onCancellation: (() -> Void)? = nil,
                        operation: @escaping @MainActor (UUID) async throws -> Void) {
        let id = UUID()
        jobID = id
        cancelJob = onCancellation
        currentJob = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.jobID == id {
                    self.currentJob = nil
                    self.jobID = nil
                    self.cancelJob = nil
                }
            }
            do {
                try Task.checkCancellation()
                try await operation(id)
            } catch is CancellationError {
                if self.jobID == id {
                    self.phase = .idle
                    onCancellation?()
                }
            } catch {
                guard self.jobID == id else { return }
                if self.phase != .analyzing {
                    onCancellation?()
                    if self.phase == .reviewing {
                        self.feedbackNotice = error.localizedDescription
                        return
                    }
                }
                self.fail(error)
                if revealFailure { self.onReveal?() }
            }
        }
    }

    private func analyze(_ input: Question, endpoint: EndpointProfile?, deep: Bool, id: UUID) async throws {
        recognizedText = input.text
        let result: Answer
        if deep, let exact = try await Self.background({ try Answer.exactCount(for: input) }) {
            result = exact
        } else {
            result = try await modelAnswer(input, endpoint: endpoint, deep: deep)
        }
        try Task.checkCancellation()
        guard jobID == id else { return }
        answer = result
        lastAnswer = result
        phase = .done
        logger.info("An answer completed.")
        handleAnswer(result, input: input)
    }

    private func modelForQuestion(deep: Bool, input: Question) async throws -> LocalModel {
        func choose() -> LocalModel? {
            guard preferences.model.isEmpty else { return localModel(deep: deep) }
            return LocalModel.recommended(in: models, deep: deep, question: input)
        }
        if let selectedModel = choose() { return selectedModel }
        let available = try await ollama.models()
        try Task.checkCancellation()
        models = available
        guard !models.isEmpty else { throw InferenceError.noLocalModels }
        guard let selectedModel = choose() else { throw InferenceError.modelUnavailable }
        connectionError = nil
        return selectedModel
    }

    private func modelAnswer(_ input: Question, endpoint: EndpointProfile?, deep: Bool) async throws -> Answer {
        if let endpoint {
            let key = endpoint.auth == .none ? nil : try EndpointKeys.read(for: endpoint)
            return try await endpointClient.answer(input, profile: endpoint, key: key, deep: deep)
        }
        let model = try await modelForQuestion(deep: deep, input: input)
        var digest: SHA256Digest?
        if let image = input.image {
            digest = await Self.background { SHA256.hash(data: image) }
            try Task.checkCancellation()
        }
        let key = AnswerKey(text: input.text, image: digest, screenContext: input.screenContext,
                            choices: input.choices, hint: input.hint, pointer: input.pointerContext,
                            model: model.name, deep: deep, layout: input.layout)
        if let cached = lastModelAnswer, cached.key == key { return cached.answer }
        let result: Answer
        do {
            result = try await ollama.answer(input, model: model, deep: deep)
        } catch InferenceError.modelUnavailable {
            try Task.checkCancellation()
            models.removeAll { $0.name == model.name }
            lastModelAnswer = nil
            throw InferenceError.modelUnavailable
        }
        try Task.checkCancellation()
        if !result.requiresReview { lastModelAnswer = (key, result) }
        return result
    }

    private func prepare(image: CGImage, endpoint: EndpointProfile?, choices: [String] = [],
                         pointer: Bool = false, hint: String? = nil, screen: CapturedScreen? = nil,
                         readContext: Bool = false, deep: Bool? = nil) async throws -> PreparedQuestion {
        try Task.checkCancellation()
        let start = ContinuousClock.now
        var hit = false, weak = 0, retries = 0
        async let context = Self.readScreenContext(readContext ? screen : nil)
        let recognizeTables = deep ?? preferences.deep
        phase = .reading
        currentImage = image
        let ocr = preferences.ocr
        let includeImage = preferences.imageContext && endpoint?.acceptsImages != false
        let imageSize = preferences.imageSize
        let quality = preferences.imageQuality.jpeg
        // At maximum quality a diagram cannot increase either setting. Start encoding
        // immediately so it can finish before a potential second Vision pass.
        let fixedQuality = !ProcessInfo.processInfo.isLowPowerModeEnabled && imageSize == 2400 && quality == ScreenshotQuality.high.jpeg
        async let originalJPEG: Data? = includeImage && fixedQuality ? Self.background {
            try ImageReader.encode(image, longestEdge: imageSize, quality: quality)
        } : nil
        let hint = hint ?? self.hint
        let lines: [ScreenLine]
        var mayBeClipped = false
        var needsTextReview = false
        if ocr {
            do {
                let key = await Self.background { ReadingCache.fingerprint(image) }
                try Task.checkCancellation()
                let recognition: ImageReader.Recognition
                if let key, let cached = readings.lookup(key) {
                    recognition = cached
                    hit = true
                } else {
                    recognition = try await ImageReader.recognizeLayout(image)
                    try Task.checkCancellation()
                    if let key { readings.save(recognition, key: key) }
                }
                weak = recognition.weak
                retries = hit ? 0 : recognition.retries
                try Task.checkCancellation()
                lines = recognition.lines
                if recognition.uncertainRows && choices.isEmpty {
                    needsTextReview = true
                    feedbackNotice = "An answer row may be missing. Check the image and correct the text before answering."
                } else if weak > 0 {
                    needsTextReview = true
                    feedbackNotice = "Some text is uncertain. Compare it with the image before answering."
                } else if recognition.usedFastRecognition {
                    needsTextReview = true
                    feedbackNotice = "Cap used quick text recognition. Check the text against the image before answering."
                }
                mayBeClipped = pointer && choices.isEmpty && (recognition.nearEdge || lines.isEmpty)
            }
            catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                feedbackNotice = includeImage
                    ? "Text recognition was unavailable. Cap will use the image."
                    : "Text recognition was unavailable. Check the source or enter the question."
                lines = []
                mayBeClipped = pointer && choices.isEmpty
            }
        } else {
            lines = []
        }

        let size = CGSize(width: image.width, height: image.height)
        let bounds = screen?.bounds ?? CGRect(origin: .zero, size: size)
        let anchor = pointer ? screen?.anchor : nil
        let adaptive = includeImage && !fixedQuality
        let grid = (recognizeTables || adaptive) && ScreenEvidence.suggestsTable(lines)
        async let tables = recognizeTables && grid ? DocumentReader.tables(in: image) : []
        async let adaptiveJPEG: Data? = adaptive ? Self.background {
            let detail = grid || ImageReader.hasDiagramTerms(lines)
            return try ImageReader.encode(image, longestEdge: detail ? max(imageSize, 2400) : imageSize,
                                          quality: detail ? max(quality, ScreenshotQuality.high.jpeg) : quality)
        } : nil
        let (items, nativeTables) = try await (context, tables)
        try Task.checkCancellation()
        let evidence = await Self.background {
            ScreenEvidence(lines: lines, tables: nativeTables, imageSize: size, items: items, bounds: bounds, pointer: anchor)
        }
        let (fixedImage, adaptiveImage) = try await (originalJPEG, adaptiveJPEG)
        let input = Question(text: evidence.text, image: fixedImage ?? adaptiveImage, choices: choices, hint: hint, pointerContext: pointer,
                                       screenContext: evidence.appDetails, layout: evidence.layout)
        try Task.checkCancellation()
        let elapsed = start.duration(to: .now).components
        readingStats = ReadingStats(milliseconds: Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000),
                                    lines: lines.count, weak: weak, retries: retries, cached: hit, bytes: input.image?.count ?? 0)
        return PreparedQuestion(input: input, mayBeClipped: mayBeClipped, needsTextReview: needsTextReview,
                                plainContext: evidence.plainAppDetails)
    }

    private nonisolated static func readScreenContext(_ capture: CapturedScreen?) async -> [ScreenContextReader.Item] {
        guard let capture, let pid = capture.processID, let window = capture.windowFrame else { return [] }
        return await background {
            ScreenContextReader.items(processID: pid, windowFrame: window, bounds: capture.bounds, anchor: capture.anchor)
        }
    }

    private nonisolated static func readDropdownOptions(processID: pid_t?) async -> [String] {
        guard let processID, !Task.isCancelled else { return [] }
        return await background { DropdownReader.read(processID: processID) }
    }

    private nonisolated static func background<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async rethrows -> T {
        let work = Task.detached(priority: .userInitiated) {
            try autoreleasepool(invoking: operation)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private func clearWorkspace() {
        recognizedText = ""
        captureDraft = nil
        reviewText = ""
        reviewLayout = nil
        reviewIncludesImage = false
        reviewHint = ""
        reviewIncludesContext = false
        reviewIncludesChoices = false
        isSampleAnswer = false
        currentImage = nil
        answer = nil
        error = nil
        needsCapturePermission = false
        feedbackNotice = nil
        pulseStatus = nil
        canRetrySignal = false
    }

    private func fail(_ error: Error) {
        logger.info("A capture or analysis request failed.")
        self.error = error.localizedDescription
        if preferences.notifications { feedback.notify(title: "Cap couldn’t complete the request", message: error.localizedDescription) }
        needsCapturePermission = (error as? CaptureError) == .permission
        phase = .failed
    }

    private func handleAnswer(_ result: Answer, input: Question) {
        if preferences.history {
            history = [HistoryEntry(source: input.text.isEmpty ? "Image question" : input.text, answer: result)] + history
            history = Array(history.prefix(50))
            historyStore.save(history)
        }
        if result.requiresReview {
            feedbackNotice = "Review the answer before copying it."
            return
        }
        if preferences.autoCopy, let text = result.automaticClipboardText {
            copiedAnswer = feedback.clipboard.copy(text) ? result : nil
        }
        if preferences.sound { feedback.playSound() }
        if preferences.notifications {
            feedback.notify(title: "Cap answer ready", message: result.summary.isEmpty ? result.explanation : result.summary)
        }
        presentPulses(result)
    }

    private func rememberFrontmostApplication() {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let pid, pid != ProcessInfo.processInfo.processIdentifier { lastOtherPID = pid }
    }
}

enum CaptureSource: Equatable {
    case screen, file
}

enum DropdownTestState {
    case idle
    case waiting(Date, String?)
    case finished(String, options: [String])
    case failed(String)
}

struct CaptureDraft {
    let input: Question
    let endpoint: EndpointProfile?
    let deep: Bool
    let source: CaptureSource
    let mayBeClipped: Bool
    var includeImage = true
    var plainContext: String? = nil

    var requiresRemoteApproval: Bool {
        guard let endpoint else { return false }
        return (try? endpoint.requiresCaptureReview()) ?? true
    }

    var requiresReview: Bool { mayBeClipped || requiresRemoteApproval || !hasQuestion(input) }
    var sendsImage: Bool { input.image != nil && endpoint?.acceptsImages != false }

    func contextForReview(text: String, layout: TextLayout?) -> String {
        layout != nil && text == input.text ? input.screenContext : plainContext ?? input.screenContext
    }

    func reviewed(text: String, hint: String, image: Bool, choices: Bool, context: Bool,
                  layout: TextLayout? = nil) -> Question {
        // An edit may reorder or remove any line. Invalidate every positional hint, even if the
        // line count happens to match. Do not add the original OCR back to the outgoing question.
        Question(text: text, image: image && sendsImage ? input.image : nil, choices: choices ? input.choices : [],
                 hint: hint, pointerContext: input.pointerContext,
                 screenContext: context ? contextForReview(text: text, layout: layout) : "",
                 layout: text == input.text ? layout : nil)
    }

    func hasQuestion(_ question: Question) -> Bool {
        !question.text.isEmpty || !question.screenContext.isEmpty || (sendsImage && question.image != nil)
    }
}

private struct PreparedQuestion {
    let input: Question
    let mayBeClipped: Bool
    var needsTextReview = false
    var plainContext: String? = nil
}

private struct AnswerKey: Equatable {
    let text: String
    let image: SHA256Digest?
    let screenContext: String
    let choices: [String]
    let hint: String
    let pointer: Bool
    let model: String
    let deep: Bool
    let layout: TextLayout?
}
