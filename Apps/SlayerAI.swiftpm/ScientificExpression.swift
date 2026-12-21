import Foundation

enum ScientificExpression {
    enum Failure: Error { case invalid }
    static func evaluate(_ text: String, degrees: Bool = false) throws -> Double {
        guard !text.isEmpty, text.utf8.count <= 512, text.unicodeScalars.allSatisfy({ $0.value <= 127 }) else { throw Failure.invalid }
        guard text.range(of: "[0-9.]\\s+[0-9.]", options: .regularExpression) == nil else { throw Failure.invalid }
        var p = Parser(chars: Array(text.lowercased().filter { !$0.isWhitespace }), degrees: degrees)
        let result = try p.expression()
        guard p.i == p.chars.count, result.isFinite else { throw Failure.invalid }
        return result
    }
    private struct Parser {
        let chars: [Character]
        let degrees: Bool
        var i = 0
        var depth = 0
        var peek: Character? { i < chars.count ? chars[i] : nil }
        mutating func take(_ c: Character) -> Bool {
            if peek == c { i += 1; return true }; return false
        }
        mutating func expression() throws -> Double {
            var x = try term()
            while true {
                if take("+") { x += try term() }
                else if take("-") { x -= try term() }
                else { return x }
            }
        }
        mutating func term() throws -> Double {
            var x = try unary()
            while true {
                if take("*") { x *= try unary() }
                else if take("/") { let y = try unary(); guard y != 0 else { throw Failure.invalid }; x /= y }
                else { return x }
            }
        }
        mutating func unary() throws -> Double {
            depth += 1; defer { depth -= 1 }
            guard depth <= 64 else { throw Failure.invalid }
            if take("+") { return try unary() }
            if take("-") { return -(try unary()) }
            let x = try atom()
            if take("^") { return pow(x, try unary()) }
            return x
        }
        mutating func atom() throws -> Double {
            if take("(") {
                let x = try expression()
                guard take(")") else { throw Failure.invalid }
                return x
            }
            if let c = peek, c.isLetter {
                let start = i
                while let c = peek, c.isLetter || c.isNumber { i += 1 }
                let name = String(chars[start..<i])
                if name == "pi" { return .pi }
                if name == "e" { return exp(1.0) }
                guard take("(") else { throw Failure.invalid }
                let x = try expression()
                guard take(")") else { throw Failure.invalid }
                let rad = degrees ? x * .pi / 180 : x
                switch name {
                case "sqrt": return sqrt(x)
                case "abs": return abs(x)
                case "ln": return log(x)
                case "log", "log10": return log10(x)
                case "exp": return exp(x)
                case "sin": return sin(rad)
                case "cos": return cos(rad)
                case "tan": return tan(rad)
                default: throw Failure.invalid
                }
            }
            let start = i
            while let c = peek, c.isNumber || c == "." { i += 1 }
            if take("e") {
                if !take("+") { _ = take("-") }
                while let c = peek, c.isNumber { i += 1 }
            }
            guard start < i, let v = Double(String(chars[start..<i])), v.isFinite else { throw Failure.invalid }
            return v
        }
    }
}
