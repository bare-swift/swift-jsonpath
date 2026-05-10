// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

import Testing
@testable import JSONPath
import JSON

private func parse(_ s: String) throws -> JSONValue { try JSON.parse(s) }
private func q(_ path: String, on root: JSONValue) throws -> [JSONValue] {
    try JSONPath.query(path, on: root)
}

@Suite("Parser — basic structural")
struct ParserBasicsTests {
    @Test("$ alone")
    func rootOnly() throws {
        let expr = try JSONPath.parse("$")
        #expect(expr.segments.isEmpty)
    }

    @Test("$.foo")
    func dotName() throws {
        let expr = try JSONPath.parse("$.foo")
        #expect(expr.segments.count == 1)
        if case .child(let sels) = expr.segments[0], case .name(let s) = sels[0] {
            #expect(s == "foo")
        } else { Issue.record() }
    }

    @Test("$.foo.bar")
    func nestedDotName() throws {
        let expr = try JSONPath.parse("$.foo.bar")
        #expect(expr.segments.count == 2)
    }

    @Test("$['name']")
    func bracketString() throws {
        let expr = try JSONPath.parse("$['name']")
        if case .child(let sels) = expr.segments[0], case .name(let s) = sels[0] {
            #expect(s == "name")
        } else { Issue.record() }
    }

    @Test("$[0]")
    func bracketIndex() throws {
        let expr = try JSONPath.parse("$[0]")
        if case .child(let sels) = expr.segments[0], case .index(let n) = sels[0] {
            #expect(n == 0)
        } else { Issue.record() }
    }

    @Test("$[-1]")
    func negativeIndex() throws {
        let expr = try JSONPath.parse("$[-1]")
        if case .child(let sels) = expr.segments[0], case .index(let n) = sels[0] {
            #expect(n == -1)
        } else { Issue.record() }
    }

    @Test("$[*]")
    func wildcardBracket() throws {
        let expr = try JSONPath.parse("$[*]")
        if case .child(let sels) = expr.segments[0], case .wildcard = sels[0] {} else { Issue.record() }
    }

    @Test("$.*")
    func wildcardDot() throws {
        let expr = try JSONPath.parse("$.*")
        if case .child(let sels) = expr.segments[0], case .wildcard = sels[0] {} else { Issue.record() }
    }

    @Test("$..name (descendant)")
    func descendantName() throws {
        let expr = try JSONPath.parse("$..name")
        if case .descendant(let sels) = expr.segments[0], case .name(let s) = sels[0] {
            #expect(s == "name")
        } else { Issue.record() }
    }

    @Test("$..* (descendant wildcard)")
    func descendantWildcard() throws {
        let expr = try JSONPath.parse("$..*")
        if case .descendant(let sels) = expr.segments[0], case .wildcard = sels[0] {} else { Issue.record() }
    }
}

@Suite("Parser — slices")
struct ParserSlicesTests {
    @Test("$[1:5]")
    func startEnd() throws {
        let expr = try JSONPath.parse("$[1:5]")
        if case .child(let sels) = expr.segments[0],
           case .slice(let s, let e, let step) = sels[0] {
            #expect(s == 1 && e == 5 && step == nil)
        } else { Issue.record() }
    }

    @Test("$[::2]")
    func stepOnly() throws {
        let expr = try JSONPath.parse("$[::2]")
        if case .child(let sels) = expr.segments[0],
           case .slice(let s, let e, let step) = sels[0] {
            #expect(s == nil && e == nil && step == 2)
        } else { Issue.record() }
    }

    @Test("$[::-1] reverse")
    func reverseStep() throws {
        let expr = try JSONPath.parse("$[::-1]")
        if case .child(let sels) = expr.segments[0],
           case .slice(_, _, let step) = sels[0] {
            #expect(step == -1)
        } else { Issue.record() }
    }

    @Test("$[:5]")
    func endOnly() throws {
        let expr = try JSONPath.parse("$[:5]")
        if case .child(let sels) = expr.segments[0],
           case .slice(let s, let e, _) = sels[0] {
            #expect(s == nil && e == 5)
        } else { Issue.record() }
    }
}

@Suite("Parser — multi-selector and quoted")
struct ParserMultiTests {
    @Test("$['a','b']")
    func multipleNames() throws {
        let expr = try JSONPath.parse("$['a','b']")
        if case .child(let sels) = expr.segments[0] {
            #expect(sels.count == 2)
        } else { Issue.record() }
    }

    @Test("escaped chars in quoted name")
    func escapedQuote() throws {
        let expr = try JSONPath.parse(#"$['a\'b']"#)
        if case .child(let sels) = expr.segments[0],
           case .name(let s) = sels[0] {
            #expect(s == "a'b")
        } else { Issue.record() }
    }
}

@Suite("Evaluator — basic queries")
struct EvalBasicsTests {
    @Test("root selector")
    func root() throws {
        let doc = try parse(#"{"a":1}"#)
        let r = try q("$", on: doc)
        #expect(r.count == 1 && r[0] == doc)
    }

    @Test("child name")
    func childName() throws {
        let doc = try parse(#"{"name":"alice"}"#)
        #expect(try q("$.name", on: doc) == [.string("alice")])
    }

    @Test("nested child")
    func nested() throws {
        let doc = try parse(#"{"a":{"b":{"c":42}}}"#)
        #expect(try q("$.a.b.c", on: doc) == [.integer(42)])
    }

    @Test("array index")
    func arrayIndex() throws {
        let doc = try parse(#"[10, 20, 30]"#)
        #expect(try q("$[0]", on: doc) == [.integer(10)])
        #expect(try q("$[2]", on: doc) == [.integer(30)])
    }

    @Test("negative index")
    func negativeIndex() throws {
        let doc = try parse(#"[10, 20, 30]"#)
        #expect(try q("$[-1]", on: doc) == [.integer(30)])
        #expect(try q("$[-3]", on: doc) == [.integer(10)])
    }

    @Test("out-of-bounds index returns empty")
    func outOfBounds() throws {
        let doc = try parse(#"[10, 20]"#)
        #expect(try q("$[5]", on: doc) == [])
        #expect(try q("$[-5]", on: doc) == [])
    }

    @Test("missing key returns empty")
    func missingKey() throws {
        let doc = try parse(#"{"a":1}"#)
        #expect(try q("$.missing", on: doc) == [])
    }

    @Test("wildcard over object")
    func wildcardObject() throws {
        let doc = try parse(#"{"a":1, "b":2, "c":3}"#)
        let r = try q("$.*", on: doc)
        #expect(r == [.integer(1), .integer(2), .integer(3)])
    }

    @Test("wildcard over array")
    func wildcardArray() throws {
        let doc = try parse(#"[10, 20, 30]"#)
        #expect(try q("$[*]", on: doc) == [.integer(10), .integer(20), .integer(30)])
    }

    @Test("multi-selector union")
    func multiSelector() throws {
        let doc = try parse(#"{"a":1, "b":2, "c":3}"#)
        #expect(try q("$['a','c']", on: doc) == [.integer(1), .integer(3)])
    }
}

@Suite("Evaluator — slices")
struct EvalSlicesTests {
    @Test("$[1:3]")
    func startEnd() throws {
        let doc = try parse("[1, 2, 3, 4, 5]")
        #expect(try q("$[1:3]", on: doc) == [.integer(2), .integer(3)])
    }

    @Test("$[::2]")
    func step() throws {
        let doc = try parse("[1, 2, 3, 4, 5]")
        #expect(try q("$[::2]", on: doc) == [.integer(1), .integer(3), .integer(5)])
    }

    @Test("$[::-1] reverse")
    func reverse() throws {
        let doc = try parse("[1, 2, 3]")
        #expect(try q("$[::-1]", on: doc) == [.integer(3), .integer(2), .integer(1)])
    }

    @Test("negative slice indexes")
    func negativeBounds() throws {
        let doc = try parse("[1, 2, 3, 4, 5]")
        #expect(try q("$[-3:-1]", on: doc) == [.integer(3), .integer(4)])
    }
}

@Suite("Evaluator — descendant")
struct EvalDescendantTests {
    @Test("$..name finds at multiple depths")
    func descendantName() throws {
        let doc = try parse(#"{"name":"top","child":{"name":"mid","leaf":{"name":"deep"}}}"#)
        let names = try q("$..name", on: doc)
        #expect(names == [.string("top"), .string("mid"), .string("deep")])
    }

    @Test("$..* visits every descendant value")
    func descendantWildcard() throws {
        let doc = try parse(#"{"a":[1,2]}"#)
        let all = try q("$..*", on: doc)
        // [1,2], 1, 2 — the array, then its items.
        #expect(all.count == 3)
    }
}

@Suite("Evaluator — filters")
struct EvalFiltersTests {
    @Test("comparison: ?@.price < 10")
    func priceLessThan() throws {
        let doc = try parse(#"{"items":[{"price":5},{"price":15},{"price":8}]}"#)
        let cheap = try q("$.items[?@.price < 10]", on: doc)
        #expect(cheap.count == 2)
        // Should be the price-5 and price-8 items.
        if case .object(let m1) = cheap[0], case .integer(let p1) = m1[0].value { #expect(p1 == 5) }
        if case .object(let m2) = cheap[1], case .integer(let p2) = m2[0].value { #expect(p2 == 8) }
    }

    @Test("equality: ?@.name == 'alice'")
    func nameEqualsAlice() throws {
        let doc = try parse(#"[{"name":"alice"},{"name":"bob"},{"name":"alice"}]"#)
        let alices = try q("$[?@.name == 'alice']", on: doc)
        #expect(alices.count == 2)
    }

    @Test("inequality")
    func notEquals() throws {
        let doc = try parse(#"[{"x":1},{"x":2},{"x":3}]"#)
        #expect(try q("$[?@.x != 2]", on: doc).count == 2)
    }

    @Test("logical &&")
    func logicalAnd() throws {
        let doc = try parse(#"[{"a":1,"b":2},{"a":3,"b":4},{"a":1,"b":4}]"#)
        let r = try q("$[?@.a == 1 && @.b == 4]", on: doc)
        #expect(r.count == 1)
    }

    @Test("logical ||")
    func logicalOr() throws {
        let doc = try parse(#"[{"x":1},{"x":2},{"x":3}]"#)
        let r = try q("$[?@.x == 1 || @.x == 3]", on: doc)
        #expect(r.count == 2)
    }

    @Test("logical !")
    func logicalNot() throws {
        let doc = try parse(#"[{"x":1},{"y":2},{"x":3}]"#)
        // Items where @.x does NOT exist.
        let r = try q("$[?!@.x]", on: doc)
        #expect(r.count == 1)
    }

    @Test("existence test (truthy if @.foo exists)")
    func existenceTest() throws {
        let doc = try parse(#"[{"id":1},{"name":"x"},{"id":2}]"#)
        let withID = try q("$[?@.id]", on: doc)
        #expect(withID.count == 2)
    }
}

@Suite("Evaluator — functions")
struct EvalFunctionsTests {
    @Test("length() on string")
    func lengthString() throws {
        let doc = try parse(#"[{"name":"abc"},{"name":"de"},{"name":"fghi"}]"#)
        let r = try q("$[?length(@.name) == 3]", on: doc)
        #expect(r.count == 1)
    }

    @Test("length() on array")
    func lengthArray() throws {
        let doc = try parse(#"[{"a":[1,2]},{"a":[1,2,3,4]},{"a":[]}]"#)
        let r = try q("$[?length(@.a) > 1]", on: doc)
        #expect(r.count == 2)
    }

    @Test("count() on a query")
    func countQuery() throws {
        let doc = try parse(#"{"items":[1,2,3,4,5]}"#)
        // Filter the items themselves — not an obvious count() use, but tests evaluation.
        let r = try q("$.items[?count(@.foo) == 0]", on: doc)
        #expect(r.count == 5)  // all items, since none has @.foo
    }

    @Test("match() (anchored)")
    func matchAnchored() throws {
        let doc = try parse(#"[{"v":"abc"},{"v":"abcd"},{"v":"xabc"}]"#)
        // Only "abc" matches the whole-string pattern.
        let r = try q(#"$[?match(@.v, "abc")]"#, on: doc)
        #expect(r.count == 1)
    }

    @Test("search() (anywhere)")
    func searchAny() throws {
        let doc = try parse(#"[{"v":"abc"},{"v":"abcd"},{"v":"xabc"}]"#)
        // "abc" appears as substring in all three.
        let r = try q(#"$[?search(@.v, "abc")]"#, on: doc)
        #expect(r.count == 3)
    }
}

@Suite("End-to-end — the RFC 9535 store/book example")
struct EndToEndTests {
    static let store = try! JSON.parse(#"""
    {
      "store": {
        "book": [
          {"category": "reference", "author": "Nigel Rees", "title": "Sayings of the Century", "price": 8.95},
          {"category": "fiction",   "author": "Evelyn Waugh", "title": "Sword of Honour",        "price": 12.99},
          {"category": "fiction",   "author": "Herman Melville", "title": "Moby Dick", "isbn": "0-553-21311-3", "price": 8.99},
          {"category": "fiction",   "author": "J. R. R. Tolkien", "title": "The Lord of the Rings", "isbn": "0-395-19395-8", "price": 22.99}
        ],
        "bicycle": {"color": "red", "price": 399}
      }
    }
    """#)

    @Test("$.store.book[*].author")
    func allAuthors() throws {
        let r = try q("$.store.book[*].author", on: Self.store)
        #expect(r.count == 4)
        #expect(r[0] == .string("Nigel Rees"))
    }

    @Test("$..author finds every author at any depth")
    func descendantAuthor() throws {
        let r = try q("$..author", on: Self.store)
        #expect(r.count == 4)
    }

    @Test("$.store.book[?@.price < 10]")
    func cheapBooks() throws {
        let r = try q("$.store.book[?@.price < 10]", on: Self.store)
        #expect(r.count == 2)
    }

    @Test("$.store.book[?@.isbn]")
    func booksWithISBN() throws {
        let r = try q("$.store.book[?@.isbn]", on: Self.store)
        #expect(r.count == 2)
    }

    @Test("$..book[2]")
    func thirdBook() throws {
        let r = try q("$..book[2]", on: Self.store)
        #expect(r.count == 1)
    }

    @Test("$.store..price counts all prices")
    func allPrices() throws {
        let r = try q("$.store..price", on: Self.store)
        #expect(r.count == 5)  // four books + bicycle
    }
}
