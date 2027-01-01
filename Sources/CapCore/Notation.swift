import Foundation

extension Question {
    private static let superscripts = Dictionary(uniqueKeysWithValues: zip("⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻", "0123456789+-"))
    private static let fractions: [Character: String] = [
        "½": "1/2", "⅓": "1/3", "⅔": "2/3", "¼": "1/4", "¾": "3/4",
        "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8"
    ]

    // Provide an alternate reading without rewriting OCR or shifting line numbers.
    static func notationHint(_ text: String) -> String? {
        guard text.utf8.count <= 1024 else { return nil }
        var output = ""
        var exponent = false
        for ch in text {
            if let digit = superscripts[ch] {
                if !exponent { output += "^(" }
                exponent = true
                output.append(digit)
            } else {
                if exponent { output += ")"; exponent = false }
                if let fraction = fractions[ch] {
                    if output.last?.isNumber == true { output += " " }
                    output += fraction
                } else { output.append(ch) }
            }
        }
        if exponent { output += ")" }
        return output == text ? nil : output
    }
}
