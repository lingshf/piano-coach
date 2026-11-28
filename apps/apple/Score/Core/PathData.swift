/// Parses SVG path data (`d`) into absolute path elements. Arcs are approximated by lines;
/// Verovio does not emit them.
public enum PathDataParser {
    public static func parse(_ data: String) -> [PathElement] {
        var scanner = NumberScanner(data)
        var elements: [PathElement] = []
        var current = Point(0, 0)
        var subpathStart = Point(0, 0)
        var lastControl: Point?
        var lastCommand: Character = " "
        var command: Character = " "

        while let next = scanner.nextCommandOrNumber() {
            if case .command(let c) = next {
                command = c
            } else {
                scanner.pushBack()
                // Implicit repetition; a repeated moveto becomes lineto.
                if command == "M" { command = "L" } else if command == "m" { command = "l" }
            }
            let relative = command.isLowercase
            func point() -> Point? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return relative ? Point(current.x + x, current.y + y) : Point(x, y)
            }
            switch command.uppercased().first! {
            case "M":
                guard let p = point() else { return elements }
                elements.append(.move(p))
                current = p
                subpathStart = p
                lastControl = nil
            case "L":
                guard let p = point() else { return elements }
                elements.append(.line(p))
                current = p
                lastControl = nil
            case "H":
                guard let x = scanner.number() else { return elements }
                current = Point(relative ? current.x + x : x, current.y)
                elements.append(.line(current))
                lastControl = nil
            case "V":
                guard let y = scanner.number() else { return elements }
                current = Point(current.x, relative ? current.y + y : y)
                elements.append(.line(current))
                lastControl = nil
            case "C":
                guard let c1 = point(), let c2 = point(), let p = point() else { return elements }
                elements.append(.cubic(p, control1: c1, control2: c2))
                current = p
                lastControl = c2
            case "S":
                let c1 = "CcSs".contains(lastCommand) ? reflect(lastControl, about: current) : current
                guard let c2 = point(), let p = point() else { return elements }
                elements.append(.cubic(p, control1: c1, control2: c2))
                current = p
                lastControl = c2
            case "Q":
                guard let c = point(), let p = point() else { return elements }
                elements.append(.quad(p, control: c))
                current = p
                lastControl = c
            case "T":
                let c = "QqTt".contains(lastCommand) ? reflect(lastControl, about: current) : current
                guard let p = point() else { return elements }
                elements.append(.quad(p, control: c))
                current = p
                lastControl = c
            case "A":
                guard scanner.number() != nil, scanner.number() != nil, scanner.number() != nil,
                      scanner.number() != nil, scanner.number() != nil, let p = point()
                else { return elements }
                elements.append(.line(p))
                current = p
                lastControl = nil
            case "Z":
                elements.append(.close)
                current = subpathStart
                lastControl = nil
            default:
                return elements
            }
            lastCommand = command
        }
        return elements
    }

    private static func reflect(_ control: Point?, about p: Point) -> Point {
        guard let control else { return p }
        return Point(2 * p.x - control.x, 2 * p.y - control.y)
    }
}

/// Tokenizer for SVG number lists (`points`, `d`, `transform` arguments, `viewBox`).
struct NumberScanner {
    enum Token {
        case command(Character)
        case number
    }

    private let chars: [Character]
    private var position = 0
    private var tokenStart = 0

    init(_ text: String) {
        chars = Array(text)
    }

    mutating func nextCommandOrNumber() -> Token? {
        skipSeparators()
        guard position < chars.count else { return nil }
        tokenStart = position
        let c = chars[position]
        if c.isLetter, c != "e", c != "E" {
            position += 1
            return .command(c)
        }
        return .number
    }

    mutating func pushBack() {
        position = tokenStart
    }

    mutating func number() -> Double? {
        skipSeparators()
        let start = position
        if position < chars.count, chars[position] == "-" || chars[position] == "+" { position += 1 }
        var seenDot = false
        var seenDigit = false
        while position < chars.count {
            let c = chars[position]
            if c.isASCII, c.isNumber {
                seenDigit = true
            } else if c == ".", !seenDot {
                seenDot = true
            } else {
                break
            }
            position += 1
        }
        if seenDigit, position < chars.count, chars[position] == "e" || chars[position] == "E" {
            var lookahead = position + 1
            if lookahead < chars.count, chars[lookahead] == "-" || chars[lookahead] == "+" { lookahead += 1 }
            if lookahead < chars.count, chars[lookahead].isASCII, chars[lookahead].isNumber {
                position = lookahead
                while position < chars.count, chars[position].isASCII, chars[position].isNumber { position += 1 }
            }
        }
        guard seenDigit else {
            position = start
            return nil
        }
        return Double(String(chars[start..<position]))
    }

    mutating func numbers() -> [Double] {
        var values: [Double] = []
        while let value = number() {
            values.append(value)
        }
        return values
    }

    private mutating func skipSeparators() {
        while position < chars.count, chars[position].isWhitespace || chars[position] == "," {
            position += 1
        }
    }
}
