// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import JSON
import JSONPath
import Testing

/// RFC-0055: hostile input throws instead of crashing.
@Suite("Hostile input")
struct HostileInputTests {
    /// `$[?` + `depth - 1` parentheses around `@.a` (the filter is one level).
    static func parens(_ depth: Int) -> String {
        "$[?" + String(repeating: "(", count: depth - 1) + "@.a" + String(repeating: ")", count: depth - 1) + "]"
    }

    @Test("the default limit is 128 levels")
    func defaultLimit() throws(JSONPathError) {
        _ = try JSONPath.parse(Self.parens(JSONPath.defaultMaxDepth))
        // The 129th level is the 128th "(", at offset 3 + 127.
        #expect(throws: JSONPathError.nestingTooDeep(position: 130)) { try JSONPath.parse(Self.parens(129)) }
    }

    static let hostile: [String] = {
        let n = 1_000_000, m = 200_000
        let bang = "$[?" + String(repeating: "!", count: n) + "@.a]"
        let calls = "$[?" + String(repeating: "length(", count: m) + "@.a" + String(repeating: ")", count: m) + " > 1]"
        let filters = String(repeating: "$[?@[?", count: m) + "@.a" + String(repeating: "]]", count: m)
        return [parens(n), bang, calls, filters]
    }()

    @Test("a million levels throw instead of overflowing the stack", arguments: hostile)
    func hostileDepth(source: String) {
        #expect {
            try JSONPath.parse(source)
        } throws: { error in
            guard case .nestingTooDeep = error as? JSONPathError else { return false }
            return true
        }
    }

    @Test("filters and brackets nested inside filters count")
    func nestedFilters() throws(JSONPathError) {
        // Levels: ? at 2, [ at 4, ? at 5, [ at 7, ? at 8.
        let source = "$[?@[?@[?@.a]]]"
        _ = try JSONPath.parse(source, maxDepth: 5)
        #expect(throws: JSONPathError.nestingTooDeep(position: 8)) { try JSONPath.parse(source, maxDepth: 4) }
        #expect(throws: JSONPathError.nestingTooDeep(position: 7)) { try JSONPath.parse(source, maxDepth: 3) }
        // Brackets outside filters don't count.
        _ = try JSONPath.parse("$['a'][0][1:2]..[*][?@[0]]", maxDepth: 2)
    }

    @Test("maxDepth is configurable; 0 allows paths without filters only")
    func custom() throws(JSONPathError) {
        _ = try JSONPath.parse("$.store.book[0:2]..price", maxDepth: 0)
        #expect(throws: JSONPathError.nestingTooDeep(position: 2)) { try JSONPath.parse("$[?@.a]", maxDepth: 0) }
        _ = try JSONPath.parse("$[?!(@.a)]", maxDepth: 3)
        #expect(throws: JSONPathError.nestingTooDeep(position: 4)) { try JSONPath.parse("$[?!(@.a)]", maxDepth: 2) }
    }

    @Test("depth is released when a level closes")
    func siblings() throws(JSONPathError) {
        let terms = Array(repeating: "!(@.a == 1)", count: 1000).joined(separator: " || ")
        let filters = Array(repeating: "?length(@.b) > 1", count: 100).joined(separator: ", ")
        let expr = try JSONPath.parse("$[?\(terms)][\(filters)]", maxDepth: 3)
        #expect(expr.segments.count == 2)
        // Still evaluates.
        #expect(JSONPath.query(expr, on: .array([])).isEmpty)
    }
}
