import Foundation

/// Counts subsets of 1...upperBound with an exact size, spacing, and sum residue.
public struct CountProblem: Codable, Equatable, Sendable {
    public let upperBound: Int
    public let count: Int
    public let minimumGap: Int
    public let modulus: Int
    public let residue: Int

    public init(upperBound: Int, count: Int, minimumGap: Int, modulus: Int, residue: Int) {
        self.upperBound = upperBound
        self.count = count
        self.minimumGap = minimumGap
        self.modulus = modulus
        self.residue = residue
    }

    public func solve() throws -> UInt64 {
        guard (0...500).contains(upperBound), (0...100).contains(count),
              (1...500).contains(minimumGap), (1...100).contains(modulus),
              (0..<modulus).contains(residue) else {
            throw CountError.invalidArguments
        }
        let stride = (count + 1) * modulus
        guard (upperBound + 1) * stride <= 3_000_000 else { throw CountError.tooLarge }
        if count == 0 { return residue == 0 ? 1 : 0 }
        if upperBound == 0 || 1 + (count - 1) * minimumGap > upperBound { return 0 }

        let cellCount = (upperBound + 1) * stride
        var table = [UInt64](repeating: 0, count: cellCount)
        var overflowBits = [UInt64](repeating: 0, count: (cellCount + 63) / 64)

        func overflowed(_ index: Int) -> Bool {
            overflowBits[index / 64] & (UInt64(1) << (index % 64)) != 0
        }

        table[0] = 1
        for i in 1...upperBound {
            try Task.checkCancellation()
            let current = i * stride
            let skip = (i - 1) * stride
            let take = max(0, i - minimumGap) * stride
            table[current] = 1
            for k in 1...min(count, 1 + (i - 1) / minimumGap) {
                for r in 0..<modulus {
                    let priorResidue = (r - i % modulus + modulus) % modulus
                    let previous = skip + k * modulus + r
                    let selected = take + (k - 1) * modulus + priorResidue
                    let destination = current + k * modulus + r
                    let (value, overflow) = table[previous].addingReportingOverflow(table[selected])
                    if overflow || overflowed(previous) || overflowed(selected) {
                        overflowBits[destination / 64] |= UInt64(1) << (destination % 64)
                    } else {
                        table[destination] = value
                    }
                }
            }
        }
        let target = upperBound * stride + count * modulus + residue
        guard !overflowed(target) else { throw CountError.overflow }
        return table[target]
    }

    public static let recurrence = "D(i,k,r) = D(i−1,k,r) + D(max(0,i−gap),k−1,(r−i) mod m), with D(0,0,0) = 1 and other initial states zero."

    /// Accepts only unambiguous questions whose complete constraints match this calculator.
    static func parse(_ text: String) -> CountProblem? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"\A(?:[\p{L} .:]{1,60}\n+)?how many\s+([0-9]+)\s*[-–−]?\s*element\s+subsets\s+of\s+(?:\{\s*1\s*,\s*2\s*,\s*(?:(?:\.\s*){0,3}…(?:\s*\.){0,3}|(?:\.\s*){3,6})\s*,?\s*([0-9]+)\s*\}|(?:the\s+)?integers\s+(?:from\s+)?1\s+to\s+([0-9]+))\s+(?:have\s+no\s+two\s+consecutive\s+integers|have\s+a\s+minimum\s+gap\s+of\s+([0-9]+)(?:\s+between\s+selected\s+numbers)?)\s+and\s+(?:have\s+)?(?:an?\s+)?(?:element\s+)?sum\s+(?:divisible\s+by\s+([0-9]+)|congruent\s+to\s+([0-9]+)\s+modulo\s+([0-9]+))\s*\?(?:\s*give the exact integer and a recurrence that computes it\.?)?\s*\z"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func number(_ group: Int) -> Int? {
            Range(match.range(at: group), in: text).flatMap { Int(text[$0]) }
        }
        let gap = match.range(at: 4).location == NSNotFound ? 2 : number(4)
        let residue = match.range(at: 6).location == NSNotFound ? 0 : number(6)
        guard let count = number(1), let upper = number(2) ?? number(3),
              let gap, let modulus = number(5) ?? number(7), let residue else { return nil }
        return CountProblem(upperBound: upper, count: count, minimumGap: gap,
                            modulus: modulus, residue: residue)
    }
}

public enum CountError: LocalizedError {
    case invalidArguments
    case tooLarge
    case overflow

    public var errorDescription: String? {
        switch self {
        case .invalidArguments: "The counting problem has invalid inputs or exceeds supported bounds."
        case .tooLarge: "The counting problem exceeds the calculator’s memory limit."
        case .overflow: "The exact count exceeds 64-bit arithmetic."
        }
    }
}
