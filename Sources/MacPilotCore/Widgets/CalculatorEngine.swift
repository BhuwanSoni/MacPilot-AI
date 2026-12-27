import Foundation

enum CalculatorError: LocalizedError, Equatable {
    case invalidExpression(String)
    case divisionByZero
    case nonFinite

    var errorDescription: String? {
        switch self {
        case .invalidExpression(let detail): return "Invalid expression: \(detail)"
        case .divisionByZero: return "Division by zero"
        case .nonFinite: return "Result is outside the supported range"
        }
    }
}

struct CalculatorHistoryItem: Codable, Identifiable, Equatable {
    var id: UUID
    var expression: String
    var result: String
    var createdAt: Date
}

enum AngleMode: String, Codable, CaseIterable, Identifiable {
    case degrees, radians
    var id: String { rawValue }
    var label: String { self == .degrees ? "DEG" : "RAD" }
}

struct ExpressionEvaluator {
    private enum Token: Equatable {
        case number(Double)
        case identifier(String)
        case plus, minus, multiply, divide, power, modulo
        case leftParen, rightParen
        case end
    }

    private let tokens: [Token]
    private var index = 0
    private let angleMode: AngleMode

    init(expression: String, angleMode: AngleMode) throws {
        self.angleMode = angleMode
        self.tokens = try Self.tokenize(expression)
    }

    mutating func evaluate() throws -> Double {
        guard !tokens.isEmpty, tokens != [.end] else { throw CalculatorError.invalidExpression("empty input") }
        let value = try parseExpression()
        guard current == .end else { throw CalculatorError.invalidExpression("unexpected token") }
        guard value.isFinite else { throw CalculatorError.nonFinite }
        return value
    }

    private var current: Token { tokens[min(index, tokens.count - 1)] }

    private mutating func advance() -> Token {
        let token = current
        if index < tokens.count - 1 { index += 1 }
        return token
    }

    private mutating func parseExpression() throws -> Double {
        var value = try parseTerm()
        while current == .plus || current == .minus {
            let op = advance()
            let rhs = try parseTerm()
            value = op == .plus ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func parseTerm() throws -> Double {
        var value = try parsePower()
        while current == .multiply || current == .divide || current == .modulo {
            let op = advance()
            let rhs = try parsePower()
            switch op {
            case .multiply: value *= rhs
            case .divide:
                guard rhs != 0 else { throw CalculatorError.divisionByZero }
                value /= rhs
            case .modulo:
                guard rhs != 0 else { throw CalculatorError.divisionByZero }
                value = value.truncatingRemainder(dividingBy: rhs)
            default: break
            }
        }
        return value
    }

    private mutating func parsePower() throws -> Double {
        let base = try parseUnary()
        guard current == .power else { return base }
        _ = advance()
        let exponent = try parsePower()
        return pow(base, exponent)
    }

    private mutating func parseUnary() throws -> Double {
        if current == .plus { _ = advance(); return try parseUnary() }
        if current == .minus { _ = advance(); return -(try parseUnary()) }
        return try parsePrimary()
    }

    private mutating func parsePrimary() throws -> Double {
        switch advance() {
        case .number(let number):
            return number
        case .identifier(let name):
            if name == "pi" { return .pi }
            if name == "e" { return exp(1) }
            guard current == .leftParen else {
                throw CalculatorError.invalidExpression("expected parentheses after \(name)")
            }
            _ = advance()
            let argument = try parseExpression()
            guard current == .rightParen else {
                throw CalculatorError.invalidExpression("missing closing parenthesis")
            }
            _ = advance()
            return try applyFunction(name, to: argument)
        case .leftParen:
            let value = try parseExpression()
            guard current == .rightParen else {
                throw CalculatorError.invalidExpression("missing closing parenthesis")
            }
            _ = advance()
            return value
        default:
            throw CalculatorError.invalidExpression("expected a number or function")
        }
    }

    private func applyFunction(_ name: String, to argument: Double) throws -> Double {
        let radians = angleMode == .degrees ? argument * .pi / 180 : argument
        switch name {
        case "sin": return sin(radians)
        case "cos": return cos(radians)
        case "tan": return tan(radians)
        case "asin":
            let result = asin(argument)
            return angleMode == .degrees ? result * 180 / .pi : result
        case "acos":
            let result = acos(argument)
            return angleMode == .degrees ? result * 180 / .pi : result
        case "atan":
            let result = atan(argument)
            return angleMode == .degrees ? result * 180 / .pi : result
        case "sqrt":
            guard argument >= 0 else { throw CalculatorError.nonFinite }
            return sqrt(argument)
        case "ln":
            guard argument > 0 else { throw CalculatorError.nonFinite }
            return log(argument)
        case "log":
            guard argument > 0 else { throw CalculatorError.nonFinite }
            return log10(argument)
        case "abs": return abs(argument)
        case "exp": return exp(argument)
        case "floor": return floor(argument)
        case "ceil": return ceil(argument)
        case "round": return argument.rounded()
        default: throw CalculatorError.invalidExpression("unknown function \(name)")
        }
    }

    private static func tokenize(_ expression: String) throws -> [Token] {
        let normalized = expression
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")
        let characters = Array(normalized)
        var tokens: [Token] = []
        var position = 0
        while position < characters.count {
            let character = characters[position]
            if character.isWhitespace { position += 1; continue }
            if character.isNumber || character == "." {
                var text = String(character)
                position += 1
                var hasExponent = false
                while position < characters.count {
                    let next = characters[position]
                    if next.isNumber || next == "." {
                        text.append(next); position += 1
                    } else if (next == "e" || next == "E") && !hasExponent {
                        hasExponent = true
                        text.append(next); position += 1
                        if position < characters.count, characters[position] == "+" || characters[position] == "-" {
                            text.append(characters[position]); position += 1
                        }
                    } else { break }
                }
                guard let value = Double(text) else { throw CalculatorError.invalidExpression("bad number \(text)") }
                tokens.append(.number(value))
                continue
            }
            if character.isLetter {
                var text = String(character)
                position += 1
                while position < characters.count, characters[position].isLetter {
                    text.append(characters[position]); position += 1
                }
                let name = text.lowercased()
                guard ["sin", "cos", "tan", "asin", "acos", "atan", "sqrt", "ln", "log", "abs", "exp", "floor", "ceil", "round", "pi", "e"].contains(name) else {
                    throw CalculatorError.invalidExpression("unknown symbol \(text)")
                }
                tokens.append(.identifier(name))
                continue
            }
            switch character {
            case "+": tokens.append(.plus)
            case "-": tokens.append(.minus)
            case "*": tokens.append(.multiply)
            case "/": tokens.append(.divide)
            case "^": tokens.append(.power)
            case "%": tokens.append(.modulo)
            case "(": tokens.append(.leftParen)
            case ")": tokens.append(.rightParen)
            default: throw CalculatorError.invalidExpression("unexpected character \(character)")
            }
            position += 1
        }
        tokens.append(.end)
        return tokens
    }
}

@MainActor
final class CalculatorEngine: ObservableObject {
    @Published var expression = ""
    @Published private(set) var display = "0"
    @Published private(set) var history: [CalculatorHistoryItem] = []
    @Published var angleMode: AngleMode = .degrees {
        didSet { UserDefaults.standard.set(angleMode.rawValue, forKey: "MacPilotCalculatorAngleMode") }
    }
    @Published var errorMessage: String?

    private let store = JSONFileStore<[CalculatorHistoryItem]>(url: AppPaths.calculatorHistoryURL)

    init() {
        history = store.load(fallback: [])
        if let raw = UserDefaults.standard.string(forKey: "MacPilotCalculatorAngleMode"),
           let mode = AngleMode(rawValue: raw) { angleMode = mode }
    }

    func append(_ token: String) {
        expression += token
        display = expression
        errorMessage = nil
    }

    func insertFunction(_ name: String) {
        expression += "\(name)("
        display = expression
        errorMessage = nil
    }

    func backspace() {
        guard !expression.isEmpty else { display = "0"; return }
        expression.removeLast()
        display = expression.isEmpty ? "0" : expression
    }

    func clear() {
        expression = ""
        display = "0"
        errorMessage = nil
    }

    func evaluate() {
        guard !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            var evaluator = try ExpressionEvaluator(expression: expression, angleMode: angleMode)
            let value = try evaluator.evaluate()
            let formatted = Self.format(value)
            let item = CalculatorHistoryItem(id: UUID(), expression: expression, result: formatted, createdAt: Date())
            history.insert(item, at: 0)
            history = Array(history.prefix(40))
            store.save(history)
            expression = formatted
            display = formatted
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            display = "Error"
        }
    }

    func useHistory(_ item: CalculatorHistoryItem) {
        expression = item.result
        display = item.result
        errorMessage = nil
    }

    func clearHistory() {
        history = []
        store.save([])
    }

    static func format(_ value: Double) -> String {
        guard value.isFinite else { return "Error" }
        if abs(value) >= 1e12 || (abs(value) > 0 && abs(value) < 1e-8) {
            return String(format: "%.8e", value)
        }
        let rounded = (value * 1e10).rounded() / 1e10
        if rounded == rounded.rounded() { return String(Int64(rounded)) }
        return String(format: "%.10g", rounded)
    }
}
