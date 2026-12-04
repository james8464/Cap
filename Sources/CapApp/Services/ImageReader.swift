import AppKit
import CoreML
import ImageIO
import UniformTypeIdentifiers
import Vision

struct ImageReader {
    struct Recognition: Sendable {
        let text: String
        let nearEdge: Bool
    }

    nonisolated static func load(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3840
              ] as CFDictionary) else { throw CaptureError.invalidImage }
        return image
    }

    nonisolated static func recognize(_ image: CGImage) async throws -> String {
        try await recognizeLayout(image).text
    }

    nonisolated static func recognizeLayout(_ image: CGImage) async throws -> Recognition {
        let work = RecognitionWork()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                work.start(image, continuation: continuation)
            }
        } onCancel: {
            work.cancel(CancellationError())
        }
    }

    nonisolated static func encode(_ image: CGImage, longestEdge: Int, quality: Double) throws -> Data {
        guard let source = resize(image, longestEdge: longestEdge) else { throw CaptureError.invalidImage }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CaptureError.invalidImage
        }
        CGImageDestinationAddImage(destination, source, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.invalidImage }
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
    private static let queue = DispatchQueue(label: "app.localcap.vision", qos: .userInitiated)
    private let lock = NSLock()
    private let request = VNRecognizeTextRequest()
    private var continuation: CheckedContinuation<ImageReader.Recognition, Error>?
    private var result: Result<ImageReader.Recognition, Error>?
    private var running = false

    func start(_ image: CGImage, continuation: CheckedContinuation<ImageReader.Recognition, Error>) {
        let early: Result<ImageReader.Recognition, Error>? = lock.withLock {
            if let result { return result }
            self.continuation = continuation
            return nil
        }
        if let early {
            continuation.resume(with: early)
            return
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.cancel(RecognitionError.timeout)
        }
        Self.queue.async {
            let shouldRun = self.lock.withLock {
                guard self.result == nil else { return false }
                self.running = true
                return true
            }
            guard shouldRun else { return }
            do {
                self.request.recognitionLevel = .accurate
                self.request.usesLanguageCorrection = true
                // CPU OCR prevents the Neural Engine compiler holding up the capture workflow.
                for (stage, devices) in try self.request.supportedComputeStageDevices {
                    if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                        self.request.setComputeDevice(cpu, for: stage)
                    }
                }
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([self.request])
                let lines = (self.request.results ?? []).compactMap { observation in
                    observation.topCandidates(1).first.map { ($0.string, observation.boundingBox) }
                }
                let inset = CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.96)
                let recognition = ImageReader.Recognition(
                    text: lines.map { $0.0 }.joined(separator: "\n"),
                    nearEdge: lines.contains { !inset.contains($0.1) }
                )
                _ = self.finish(.success(recognition))
            } catch {
                _ = self.finish(.failure(error))
            }
        }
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
            let waiting = continuation
            continuation = nil
            return (waiting, running)
        }
        waiting?.resume(with: result)
        return shouldCancel
    }
}
