import AppKit
import CryptoKit

struct ReadingStats {
    let milliseconds: Int
    let lines: Int
    let weak: Int
    let retries: Int
    let cached: Bool
    let bytes: Int

    var summary: String {
        "\(milliseconds) ms · \(lines) lines · \(weak) uncertain · \(retries) rescanned · \(bytes.formatted(.byteCount(style: .file)))" + (cached ? " · Reused OCR" : "")
    }
}

@MainActor
final class ReadingCache {
    private var entry: (SHA256Digest, ImageReader.Recognition)?
    private var expiry: Task<Void, Never>?

    func clear() {
        expiry?.cancel()
        expiry = nil
        entry = nil
    }

    func lookup(_ key: SHA256Digest) -> ImageReader.Recognition? {
        entry?.0 == key ? entry?.1 : nil
    }

    func save(_ reading: ImageReader.Recognition, key: SHA256Digest) {
        clear()
        guard !reading.usedFastRecognition, !reading.uncertainRows, reading.weak == 0,
              !reading.lines.isEmpty, reading.lines.count <= 1500,
              reading.lines.reduce(0, { $0 + $1.text.utf8.count }) <= 256 * 1024 else { return }
        entry = (key, reading)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.entry = nil
        }
    }

    // Hash the visible raster, including crop boundaries. Never retain the source
    // provider or allocate a second full display-sized bitmap.
    nonisolated static func fingerprint(_ image: CGImage) -> SHA256Digest? {
        let w = image.width, h = image.height
        guard image.bitsPerComponent == 8, w <= 8192, h <= 8192,
              let space = image.colorSpace, space.model == .rgb,
              let context = CGContext(data: nil, width: w, height: 32, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buffer = context.data else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        var hash = SHA256()
        hash.update(data: Data("\(w)x\(h):\(String(describing: space.name))".utf8))
        for offset in stride(from: 0, to: h, by: 32) {
            guard !Task.isCancelled else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 32 - h + offset, width: w, height: h))
            hash.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: w * 4 * min(32, h - offset)))
        }
        return hash.finalize()
    }
}
