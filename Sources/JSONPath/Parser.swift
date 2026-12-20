// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import JSON

/// RFC 9535 JSONPath parser. Recursive descent over Unicode scalars.
///
/// Top-level grammar (RFC 9535 § 2):
/// ```
/// jsonpath-query  = root-identifier *segment
/// root-identifier = "$"
/// segment         = child-segment / descendant-segment
/// ```
///
/// Filter expressions (`?...`) are parsed via a precedence-climbing
/// helper that handles `||`, `&&`, `!`, `(...)`, comparisons, function
/// calls, and queries-as-tests.
enum Parser {
    static func parse(_ source: String, maxDepth: Int) throws(JSONPathError) -> JSONPathExpression {
        var ctx = ParserContext(source, maxDepth: maxDepth)
        try ctx.expectChar("$")
        var segments: [JSONPathExpression.Segment] = []
        while !ctx.atEnd {
            ctx.skipWhitespace()
            if ctx.atEnd { break }
            segments.append(try ctx.parseSegment())
        }
        return JSONPathExpression(segments: segments)
    }
}

struct ParserContext {
    let scalars: [Unicode.Scalar]
    var cursor: Int = 0
    /// Filters, `!` operands, parenthesised expressions and function calls
    /// enclosing the current position (RFC-0055).
    var depth: Int = 0
    let maxDepth: Int

    init(_ source: String, maxDepth: Int) {
        self.scalars = Array(source.unicodeScalars)
        self.maxDepth = maxDepth
    }

    /// Enters one nesting level that opens at `position`. Pair with
    /// `defer { depth -= 1 }`.
    mutating func descend(at position: Int) throws(JSONPathError) {
        depth += 1
        guard depth <= maxDepth else { throw .nestingTooDeep(position: position) }
    }

    var atEnd: Bool { cursor >= scalars.count }

    func peek(offset: Int = 0) -> Unicode.Scalar? {
        let i = cursor + offset
        return i < scalars.count ? scalars[i] : nil
    }

    mutating func advance(_ n: Int = 1) {
        cursor = min(cursor + n, scalars.count)
    }

    mutating func skipWhitespace() {
        while let c = peek(), c == " " || c == "\t" || c == "\n" || c == "\r" {
            advance()
        }
    }

    mutating func expectChar(_ expected: Unicode.Scalar) throws(JSONPathError) {
        guard let c = peek() else { throw .unexpectedEOF }
        guard c == expected else {
            throw .unexpectedCharacter(Character(c), position: cursor)
        }
        advance()
    }

    func matches(_ literal: String) -> Bool {
        let lit = Array(literal.unicodeScalars)
        guard cursor + lit.count <= scalars.count else { return false }
        for i in 0..<lit.count {
            if scalars[cursor + i] != lit[i] { return false }
        }
        return true
    }

    // MARK: - Segments

    mutating func parseSegment() throws(JSONPathError) -> JSONPathExpression.Segment {
        if peek() == "." && peek(offset: 1) == "." {
            // descendant `..`
            advance(2)
            return .descendant(try parseSelectorList())
        }
        if peek() == "." {
            // child `.name` or `.*`
            advance()
            guard let c = peek() else { throw .unexpectedEOF }
            if c == "*" {
                advance()
                return .child([.wildcard])
            }
            let name = try parseShorthandName()
            return .child([.name(name)])
        }
        if peek() == "[" {
            advance()
            let selectors = try parseBracketed()
            return .child(selectors)
        }
        throw .unexpectedCharacter(Character(peek() ?? "?"), position: cursor)
    }

    /// `..name`, `..*`, or `..[selector,...]`. RFC 9535 § 2.5.2.
    mutating func parseSelectorList() throws(JSONPathError) -> [JSONPathExpression.Selector] {
        if peek() == "*" {
            advance()
            return [.wildcard]
        }
        if peek() == "[" {
            advance()
            return try parseBracketed()
        }
        // `..name` shorthand
        let name = try parseShorthandName()
        return [.name(name)]
    }

    /// Shorthand member name after `.` — RFC 9535 § 2.5.1 member-name-shorthand.
    /// Accepts identifiers in the `[A-Za-z_][A-Za-z_0-9]*` form (the spec's
    /// non-ASCII subset is rare in practice; v0.1 sticks to ASCII).
    mutating func parseShorthandName() throws(JSONPathError) -> String {
        guard let first = peek() else { throw .unexpectedEOF }
        guard isNameStart(first) else {
            throw .unexpectedCharacter(Character(first), position: cursor)
        }
        var s = ""
        s.unicodeScalars.append(first)
        advance()
        while let c = peek(), isNameContinue(c) {
            s.unicodeScalars.append(c)
            advance()
        }
        return s
    }

    func isNameStart(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        if v >= 0x41 && v <= 0x5A { return true }  // A-Z
        if v >= 0x61 && v <= 0x7A { return true }  // a-z
        return c == "_"
    }

    func isNameContinue(_ c: Unicode.Scalar) -> Bool {
        if isNameStart(c) { return true }
        let v = c.value
        return v >= 0x30 && v <= 0x39  // 0-9
    }

    // MARK: - Bracketed selectors

    /// Consume one or more comma-separated selectors inside `[ ... ]`.
    ///
    /// Inside a filter, the bracket is a nesting level of its own: a filter
    /// nested in a filter's query costs about eight stack frames, so counting
    /// only the `?` let 128 levels overflow a 512 KiB stack in a debug build.
    mutating func parseBracketed() throws(JSONPathError) -> [JSONPathExpression.Selector] {
        let nested = depth > 0
        if nested { try descend(at: cursor - 1) }
        defer { if nested { depth -= 1 } }
        var selectors: [JSONPathExpression.Selector] = []
        skipWhitespace()
        while true {
            selectors.append(try parseOneSelector())
            skipWhitespace()
            if peek() == "," {
                advance()
                skipWhitespace()
                continue
            }
            if peek() == "]" {
                advance()
                return selectors
            }
            guard let c = peek() else { throw .unmatchedBracket }
            throw .unexpectedCharacter(Character(c), position: cursor)
        }
    }

    mutating func parseOneSelector() throws(JSONPathError) -> JSONPathExpression.Selector {
        guard let c = peek() else { throw .unmatchedBracket }
        switch c {
        case "*":
            advance()
            return .wildcard
        case "'", "\"":
            let s = try parseQuotedString(quote: c)
            return .name(s)
        case "?":
            try descend(at: cursor)
            defer { depth -= 1 }
            advance()
            let logical = try parseLogicalOr()
            return .filter(logical)
        case "-", "0"..."9", ":":
            return try parseIndexOrSlice()
        default:
            throw .unexpectedCharacter(Character(c), position: cursor)
        }
    }

    /// Parse `[index]`, `[start:end]`, `[start:end:step]`, or `[:]` etc.
    mutating func parseIndexOrSlice() throws(JSONPathError) -> JSONPathExpression.Selector {
        let first = try parseOptionalSignedInt()
        skipWhitespace()
        if peek() != ":" {
            // bare index
            guard let n = first else {
                throw .unexpectedCharacter(Character(peek() ?? "?"), position: cursor)
            }
            return .index(n)
        }
        // slice
        advance()  // consume first ':'
        skipWhitespace()
        let second = try parseOptionalSignedInt()
        skipWhitespace()
        var third: Int? = nil
        if peek() == ":" {
            advance()
            skipWhitespace()
            third = try parseOptionalSignedInt()
        }
        return .slice(start: first, end: second, step: third)
    }

    /// Parse a signed integer if a digit (or `-` followed by digit) is at
    /// the cursor; otherwise return `nil` without advancing.
    mutating func parseOptionalSignedInt() throws(JSONPathError) -> Int? {
        let savedCursor = cursor
        var negative = false
        if peek() == "-" {
            negative = true
            advance()
        }
        guard let c = peek(), c >= "0" && c <= "9" else {
            cursor = savedCursor
            return nil
        }
        var n = 0
        while let d = peek(), d >= "0" && d <= "9" {
            n = n * 10 + Int(d.value - 0x30)
            advance()
        }
        return negative ? -n : n
    }

    /// Quoted string inside `[ ]` — basic JSON-style escapes.
    mutating func parseQuotedString(quote: Unicode.Scalar) throws(JSONPathError) -> String {
        advance()  // opening quote
        var s = ""
        while let c = peek() {
            if c == quote {
                advance()
                return s
            }
            if c == "\\" {
                advance()
                s.unicodeScalars.append(try parseEscape(quote: quote))
            } else {
                s.unicodeScalars.append(c)
                advance()
            }
        }
        throw .unexpectedEOF
    }

    mutating func parseEscape(quote: Unicode.Scalar) throws(JSONPathError) -> Unicode.Scalar {
        guard let c = peek() else { throw .unexpectedEOF }
        advance()
        switch c {
        case "\\": return "\\"
        case "/": return "/"
        case "b": return Unicode.Scalar(0x08)!
        case "f": return Unicode.Scalar(0x0C)!
        case "n": return "\n"
        case "r": return "\r"
        case "t": return "\t"
        case "'": return "'"
        case "\"": return "\""
        case "u":
            // Surrogate-pair handling identical to JSON's; small reuse.
            return try parseUnicodeEscape()
        default:
            throw .invalidEscape("\\\(Character(c))")
        }
    }

    mutating func parseUnicodeEscape() throws(JSONPathError) -> Unicode.Scalar {
        let high = try readHex4()
        if high >= 0xD800 && high <= 0xDBFF {
            guard peek() == "\\", peek(offset: 1) == "u" else {
                throw .invalidEscape("incomplete surrogate pair")
            }
            advance(2)
            let low = try readHex4()
            guard low >= 0xDC00 && low <= 0xDFFF else {
                throw .invalidEscape("invalid low surrogate")
            }
            let code: UInt32 = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
            guard let s = Unicode.Scalar(code) else {
                throw .invalidEscape("\\u\(String(high, radix: 16))")
            }
            return s
        }
        if high >= 0xDC00 && high <= 0xDFFF {
            throw .invalidEscape("lone low surrogate")
        }
        guard let s = Unicode.Scalar(high) else {
            throw .invalidEscape("\\u\(String(high, radix: 16))")
        }
        return s
    }

    mutating func readHex4() throws(JSONPathError) -> UInt32 {
        var v: UInt32 = 0
        for _ in 0..<4 {
            guard let c = peek() else { throw .unexpectedEOF }
            let d: UInt32
            let value = c.value
            if value >= 0x30 && value <= 0x39 { d = value - 0x30 }
            else if value >= 0x41 && value <= 0x46 { d = value - 0x41 + 10 }
            else if value >= 0x61 && value <= 0x66 { d = value - 0x61 + 10 }
            else { throw .invalidEscape(String(c)) }
            v = (v << 4) | d
            advance()
        }
        return v
    }

    // MARK: - Filter (logical) expressions

    /// `logical-or-expr = logical-and-expr *(S "||" S logical-and-expr)`
    mutating func parseLogicalOr() throws(JSONPathError) -> JSONPathExpression.Logical {
        var parts: [JSONPathExpression.Logical] = [try parseLogicalAnd()]
        while true {
            skipWhitespace()
            if matches("||") {
                advance(2)
                skipWhitespace()
                parts.append(try parseLogicalAnd())
            } else { break }
        }
        return parts.count == 1 ? parts[0] : .or(parts)
    }

    mutating func parseLogicalAnd() throws(JSONPathError) -> JSONPathExpression.Logical {
        var parts: [JSONPathExpression.Logical] = [try parseBasicExpr()]
        while true {
            skipWhitespace()
            if matches("&&") {
                advance(2)
                skipWhitespace()
                parts.append(try parseBasicExpr())
            } else { break }
        }
        return parts.count == 1 ? parts[0] : .and(parts)
    }

    /// `basic-expr = paren-expr / comparison-expr / test-expr`
    mutating func parseBasicExpr() throws(JSONPathError) -> JSONPathExpression.Logical {
        skipWhitespace()
        if peek() == "!" {
            try descend(at: cursor)
            defer { depth -= 1 }
            advance()
            skipWhitespace()
            // `!` may precede a paren or a test; we handle both via recursion.
            let inner = try parseBasicExpr()
            return .not(inner)
        }
        if peek() == "(" {
            try descend(at: cursor)
            defer { depth -= 1 }
            advance()
            let inner = try parseLogicalOr()
            skipWhitespace()
            try expectChar(")")
            return inner
        }
        // Look ahead to decide: comparison vs test.
        // Read a comparable, then peek for an operator; if missing, it was a test.
        let leftStart = cursor
        let left = try parseComparable()
        skipWhitespace()
        if let op = peekComparisonOp() {
            consumeComparisonOp()
            skipWhitespace()
            let right = try parseComparable()
            return .comparison(left, op, right)
        }
        // No comparison op — must be a test. left must be a query or a function;
        // a literal-only test is a parse error per the spec.
        switch left {
        case .literal:
            throw .malformedFilter(literal(from: leftStart))
        case .singularQuery(let q):
            return .test(.query(q))
        case .function(let f):
            return .test(.function(f))
        }
    }

    func peekComparisonOp() -> JSONPathExpression.Op? {
        switch (peek(), peek(offset: 1)) {
        case ("=", "="): return .eq
        case ("!", "="): return .ne
        case ("<", "="): return .le
        case (">", "="): return .ge
        case ("<", _):   return .lt
        case (">", _):   return .gt
        default:         return nil
        }
    }

    mutating func consumeComparisonOp() {
        // Two-char ops first.
        if matches("==") || matches("!=") || matches("<=") || matches(">=") {
            advance(2)
        } else if peek() == "<" || peek() == ">" {
            advance()
        }
    }

    /// `comparable = literal / singular-query / function-expr`.
    /// (RFC 9535 separately defines "singular-query" but for v0.1 we accept
    /// any query path; evaluation collapses non-singular results to nothing.)
    mutating func parseComparable() throws(JSONPathError) -> JSONPathExpression.Comparable {
        skipWhitespace()
        guard let c = peek() else { throw .unexpectedEOF }
        switch c {
        case "$":
            return .singularQuery(try parseQueryPath(rootIs: .absolute))
        case "@":
            return .singularQuery(try parseQueryPath(rootIs: .current))
        case "'", "\"":
            return .literal(.string(try parseQuotedString(quote: c)))
        case "-", "0"..."9":
            return .literal(try parseNumber())
        default:
            // keyword (true/false/null) or function call
            if matches("true") {
                advance(4)
                return .literal(.bool(true))
            }
            if matches("false") {
                advance(5)
                return .literal(.bool(false))
            }
            if matches("null") {
                advance(4)
                return .literal(.null)
            }
            return .function(try parseFunctionCall())
        }
    }

    mutating func parseNumber() throws(JSONPathError) -> JSONPathExpression.LiteralValue {
        let start = cursor
        if peek() == "-" { advance() }
        var sawDot = false
        var sawExp = false
        while let c = peek() {
            if c >= "0" && c <= "9" { advance() }
            else if c == "." && !sawDot && !sawExp {
                sawDot = true
                advance()
            } else if (c == "e" || c == "E") && !sawExp {
                sawExp = true
                advance()
                if peek() == "+" || peek() == "-" { advance() }
            } else { break }
        }
        let raw = literal(from: start)
        if sawDot || sawExp {
            guard let d = Double(raw) else { throw .invalidNumber(raw) }
            return .double(d)
        }
        guard let n = Int64(raw) else { throw .invalidNumber(raw) }
        return .integer(n)
    }

    mutating func parseFunctionCall() throws(JSONPathError) -> JSONPathExpression.FunctionCall {
        // function names are identifiers ending at "("
        let start = cursor
        try descend(at: start)
        defer { depth -= 1 }
        while let c = peek(), isNameContinue(c) { advance() }
        let name = literal(from: start)
        if name.isEmpty {
            throw .unexpectedCharacter(Character(peek() ?? "?"), position: cursor)
        }
        skipWhitespace()
        try expectChar("(")
        skipWhitespace()
        switch name {
        case "length":
            let arg = try parseComparable()
            skipWhitespace()
            try expectChar(")")
            return .length(arg)
        case "count":
            let q = try parseQueryComparable()
            skipWhitespace()
            try expectChar(")")
            return .count(q)
        case "match":
            let s = try parseComparable()
            skipWhitespace()
            try expectChar(",")
            skipWhitespace()
            let r = try parseComparable()
            skipWhitespace()
            try expectChar(")")
            return .match(s, r)
        case "search":
            let s = try parseComparable()
            skipWhitespace()
            try expectChar(",")
            skipWhitespace()
            let r = try parseComparable()
            skipWhitespace()
            try expectChar(")")
            return .search(s, r)
        default:
            throw .unknownFunction(name)
        }
    }

    /// `count()` argument must be a query (not a literal). Wrap parseComparable
    /// and demand the singularQuery case.
    mutating func parseQueryComparable() throws(JSONPathError) -> JSONPathExpression.QueryPath {
        skipWhitespace()
        guard let c = peek() else { throw .unexpectedEOF }
        switch c {
        case "$": return try parseQueryPath(rootIs: .absolute)
        case "@": return try parseQueryPath(rootIs: .current)
        default:
            throw .malformedFunction("count() requires a query argument")
        }
    }

    mutating func parseQueryPath(rootIs: JSONPathExpression.QueryPath.Root) throws(JSONPathError) -> JSONPathExpression.QueryPath {
        // Consume the leading $ or @ (caller verified it's there).
        advance()
        var segments: [JSONPathExpression.Segment] = []
        while true {
            // Stop at any non-segment character (whitespace, operator, comma, paren, bracket-close).
            guard let c = peek() else { break }
            if c == "." || c == "[" {
                segments.append(try parseSegment())
            } else {
                break
            }
        }
        return JSONPathExpression.QueryPath(root: rootIs, segments: segments)
    }

    func literal(from start: Int) -> String {
        var s = ""
        for i in start..<cursor { s.unicodeScalars.append(scalars[i]) }
        return s
    }
}
