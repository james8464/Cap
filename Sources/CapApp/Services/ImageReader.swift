import AppKit
import CoreML
import ImageIO
import UniformTypeIdentifiers
import Vision

struct ImageReader {
    struct Recognition: Sendable {
        let lines: [ScreenLine]
        var text: String { lines.map(\.text).joined(separator: "\n") }
        let nearEdge: Bool
        let uncertainRows: Bool
        let usedFastRecognition: Bool
        var weak = 0
        var retries = 0
    }

    // Vision may skip a single-digit radio option. Infer only the rectangle to
    // re-read, never the number. Coordinates are normalized from the lower left.
    typealias Line = (String, CGRect)

    static func numericOption(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespaces)
        if let marker = value.first, "○●◯•".contains(marker) {
            value = value.dropFirst().trimmingCharacters(in: .whitespaces)
        }
        return Int(value) == nil ? nil : value
    }

    static func missingRow(in lines: [Line]) -> (index: Int, region: CGRect)? {
        guard let prompt = lines.lastIndex(where: {
            $0.0.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
        }) else { return nil }
        let rows = lines.dropFirst(prompt + 1).prefix(9).prefix { numericOption($0.0) != nil }
        guard (3...8).contains(rows.count), let first = rows.first?.1 else { return nil }
        let height = first.height
        guard height > 0, rows.allSatisfy({ abs($0.1.minX - first.minX) < 2 * height }) else { return nil }
        // A compressed pair shouldn't make every other gap look like a missing option.
        // The lower median still detects a double gap when only three rows are visible.
        let gaps = zip(rows, rows.dropFirst()).map { $0.0.1.midY - $0.1.1.midY }.sorted()
        let step = gaps[(gaps.count - 1) / 2]
        guard gaps[0] > 1.4 * height else { return nil }
        var previous = lines[prompt].1.midY
        for index in rows.indices {
            let box = rows[index].1
            let ratio = (previous - box.midY) / step
            if (1.65...2.35).contains(ratio) {
                let center = (previous + box.midY) / 2
                let region = CGRect(x: first.minX - height, y: center - 0.4 * step,
                                    width: max(first.width + height * 2, height * 8), height: step * 0.8)
                return (index, region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
            }
            previous = box.midY
        }
        return nil
    }

    nonisolated static func load(_ url: URL) throws -> CGImage {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3840
              ] as CFDictionary) else { throw CaptureError.invalidImage }
        try Task.checkCancellation()
        return image
    }

    nonisolated static func recognize(_ image: CGImage) async throws -> String {
        try await recognizeLayout(image).text
    }

    nonisolated static func recognizeLayout(_ image: CGImage, accurateTimeout: TimeInterval = 45) async throws -> Recognition {
        try await firstReading(delay: .seconds(min(30, max(0, accurateTimeout)))) {
            try await recognize(image, level: .accurate, timeout: accurateTimeout)
        } quick: {
            try await recognize(image, level: .fast, timeout: 15)
        }
    }

    // Reserve the last 15 seconds of the 45-second budget for a backup.
    // A quick result can lose punctuation or merge words. Keep it only as a
    // fallback while the accurate request is still running.
    static func firstReading(delay: Duration,
                             accurate: @escaping @Sendable () async throws -> Recognition,
                             quick: @escaping @Sendable () async throws -> Recognition) async throws -> Recognition {
        try Task.checkCancellation()
        return try await withThrowingTaskGroup(of: Recognition?.self) { group in
            group.addTask { try await accurate() }
            group.addTask {
                try await Task.sleep(for: delay)
                return nil
            }
            defer { group.cancelAll() }
            var startedBackup = false
            var backup: Recognition?
            var failure: Error = RecognitionError.timeout
            while let result = await group.nextResult() {
                try Task.checkCancellation()
                switch result {
                case .success(.some(let reading)):
                    if !reading.usedFastRecognition {
                        if reading.lines.isEmpty, let backup, !backup.lines.isEmpty { return backup }
                        return reading
                    }
                    backup = reading
                case .success(nil):
                    startedBackup = true
                    group.addTask { try await quick() }
                case .failure(let error):
                    // Skip the remaining delay when accurate OCR fails early.
                    if !startedBackup {
                        group.cancelAll()
                        return try await quick()
                    }
                    failure = error
                }
            }
            if let backup { return backup }
            throw failure
        }
    }

    private static func recognize(_ image: CGImage, level: VNRequestTextRecognitionLevel,
                                  timeout: TimeInterval) async throws -> Recognition {
        try Task.checkCancellation()
        guard timeout > 0 else { throw RecognitionError.timeout }
        let work = RecognitionWork()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                work.start(image, level: level, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            work.cancel(CancellationError())
        }
    }

    private static let diagramTerms = try! NSRegularExpression(
        pattern: #"\b(graph|chart|diagram|figure|axis|geometry|table)\b"#, options: .caseInsensitive)

    static func hasDiagramTerms(_ lines: [ScreenLine]) -> Bool {
        lines.contains { line in
            diagramTerms.firstMatch(in: line.text, range: NSRange(location: 0, length: line.text.utf16.count)) != nil
        }
    }

    nonisolated static func encode(_ image: CGImage, longestEdge: Int, quality: Double) throws -> Data {
        try Task.checkCancellation()
        guard longestEdge > 0, (0...1).contains(quality),
              let source = resize(image, longestEdge: longestEdge) else { throw CaptureError.invalidImage }
        try Task.checkCancellation()
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CaptureError.invalidImage
        }
        CGImageDestinationAddImage(destination, source, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.invalidImage }
        try Task.checkCancellation()
        return data as Data
    }

    nonisolated private static func resize(_ image: CGImage, longestEdge: Int) -> CGImage? {
        let scale = min(1, Double(longestEdge) / Double(max(image.width, image.height)))
        guard scale < 1 else { return image }
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

private enum RecognitionError: LocalizedError {
    case timeout
    var errorDescription: String? { "Text recognition timed out." }
}

private final class RecognitionWork: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "app.localcap.vision", qos: .userInitiated,
                                             autoreleaseFrequency: .workItem)
    private static let fallbackQueue = DispatchQueue(label: "app.localcap.vision.fast", qos: .userInitiated,
                                                     autoreleaseFrequency: .workItem)
    private let lock = NSLock()
    private let request = VNRecognizeTextRequest()
    private var continuation: CheckedContinuation<ImageReader.Recognition, Error>?
    private var result: Result<ImageReader.Recognition, Error>?
    private var pendingImage: CGImage?
    private var performing = false

    func start(_ image: CGImage, level: VNRequestTextRecognitionLevel, timeout: TimeInterval,
               continuation: CheckedContinuation<ImageReader.Recognition, Error>) {
        let early: Result<ImageReader.Recognition, Error>? = lock.withLock {
            if let result { return result }
            pendingImage = image
            self.continuation = continuation
            return nil
        }
        if let early {
            continuation.resume(with: early)
            return
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.cancel(RecognitionError.timeout)
        }
        // Keep the screenshot out of the queued closure so cancellation releases it immediately.
        let queue = level == .accurate ? Self.queue : Self.fallbackQueue
        queue.async {
            let image = self.lock.withLock {
                defer { self.pendingImage = nil }
                return self.pendingImage
            }
            guard let image else { return }
            _ = self.finish(Result { try self.recognize(image, level: level) })
        }
    }

    private func recognize(_ image: CGImage, level: VNRequestTextRecognitionLevel) throws -> ImageReader.Recognition {
        request.recognitionLevel = level
        request.usesLanguageCorrection = true
        // Prefer CPU OCR to reduce contention with local inference.
        for (stage, devices) in try request.supportedComputeStageDevices {
            if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try perform(handler)
        let economical = ProcessInfo.processInfo.isLowPowerModeEnabled
        var lines: [ImageReader.Line] = []
        var weak = 0
        var retries = 0
        for observation in request.results ?? [] {
            guard let first = observation.topCandidates(1).first else { continue }
            var best = first
            if first.confidence < 0.65, level == .accurate, retries < 4 {
                retries += 1
                if let alternate = try refine(image, box: observation.boundingBox, economical: economical),
                   alternate.confidence >= max(0.8, first.confidence + 0.15),
                   alternate.string.count >= first.string.count,
                   alternate.string.count <= first.string.count + max(2, first.string.count / 3),
                   first.string.filter(\.isNumber) == alternate.string.filter(\.isNumber) {
                    best = alternate
                }
            }
            if best.confidence < 0.65 { weak += 1 }
            lines.append((best.string, observation.boundingBox))
        }
        request.regionOfInterest = CGRect(x: 0, y: 0, width: 1, height: 1)
        request.minimumTextHeight = 1.0 / 32
        var uncertain = false
        if let gap = ImageReader.missingRow(in: lines) {
            uncertain = true
            request.regionOfInterest = gap.region
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.005
            if (try? perform(handler)) != nil,
               let observations = request.results, observations.count == 1,
               let candidate = observations[0].topCandidates(1).first, candidate.confidence >= 0.7,
               let value = ImageReader.numericOption(candidate.string) {
                let neighbor = lines[gap.index].1
                let box = neighbor.offsetBy(dx: 0, dy: gap.region.midY - neighbor.midY)
                lines.insert((value, box), at: gap.index)
                uncertain = ImageReader.missingRow(in: lines) != nil
            }
        }
        let inset = CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.96)
        return ImageReader.Recognition(
            lines: lines.map { ScreenLine(text: $0.0, visionBox: $0.1) },
            nearEdge: lines.contains { !inset.contains($0.1) },
            uncertainRows: uncertain,
            usedFastRecognition: level == .fast, weak: weak, retries: retries
        )
    }

    private func refine(_ image: CGImage, box: CGRect, economical: Bool) throws -> VNRecognizedText? {
        let rect = VNImageRectForNormalizedRect(box, image.width, image.height)
        let area = CGRect(x: rect.minX, y: CGFloat(image.height) - rect.maxY,
                          width: rect.width, height: rect.height).insetBy(dx: -4, dy: -3).integral
        guard area.height <= 128, area.width <= 2048, let crop = image.cropping(to: area) else { return nil }
        return try autoreleasepool {
            guard let bitmap = CGContext(data: nil, width: crop.width * 2, height: crop.height * 2,
                                         bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            bitmap.interpolationQuality = .high
            bitmap.draw(crop, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
            guard let enlarged = bitmap.makeImage() else { return nil }
            request.usesLanguageCorrection = false
            request.preferBackgroundProcessing = economical
            request.minimumTextHeight = 0.01
            do { try perform(VNImageRequestHandler(cgImage: enlarged, options: [:])) }
            catch is CancellationError { throw CancellationError() }
            catch { return nil }
            guard let observations = request.results, observations.count == 1 else { return nil }
            return observations[0].topCandidates(1).first
        }
    }

    private func perform(_ handler: VNImageRequestHandler) throws {
        try lock.withLock {
            guard result == nil else { throw CancellationError() }
            performing = true
        }
        let outcome = Result { try handler.perform([request]) }
        try lock.withLock {
            performing = false
            guard result == nil else { throw CancellationError() }
        }
        try outcome.get()
    }

    func cancel(_ error: Error) {
        if finish(.failure(error)) {
            DispatchQueue.global(qos: .userInitiated).async { self.request.cancel() }
        }
    }

    private func finish(_ result: Result<ImageReader.Recognition, Error>) -> Bool {
        let (waiting, shouldCancel) = lock.withLock { () -> (CheckedContinuation<ImageReader.Recognition, Error>?, Bool) in
            guard self.result == nil else { return (nil, false) }
            self.result = result
            pendingImage = nil
            let waiting = continuation
            continuation = nil
            return (waiting, performing)
        }
        waiting?.resume(with: result)
        return shouldCancel
    }
}
