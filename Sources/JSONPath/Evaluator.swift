// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import JSON

/// JSONPath evaluator. Walks a compiled ``JSONPathExpression`` against a
/// ``JSON/JSONValue`` and returns the resulting nodeset in document order.
///
/// Filter expressions evaluate against the root document and the
/// "current" node (the array element or object value being filtered).
/// Comparison semantics follow RFC 9535 § 2.3.5.2: numeric comparisons
/// across `integer` / `double` are unified; cross-type comparisons
/// (e.g. string vs. integer) yield `false` for ordered relations and
/// `false` for `==`.
enum Evaluator {
    static func query(_ expr: JSONPathExpression, root: JSONValue) -> [JSONValue] {
        var current: [JSONValue] = [root]
        for segment in expr.segments {
            current = applySegment(segment, to: current, root: root)
        }
        return current
    }

    // MARK: - Segments

    static func applySegment(
        _ segment: JSONPathExpression.Segment,
        to nodes: [JSONValue],
        root: JSONValue
    ) -> [JSONValue] {
        switch segment {
        case .child(let selectors):
            var out: [JSONValue] = []
            for node in nodes {
                for selector in selectors {
                    out.append(contentsOf: applySelector(selector, to: node, root: root))
                }
            }
            return out
        case .descendant(let selectors):
            var out: [JSONValue] = []
            for node in nodes {
                let allDescendants = collectDescendants(node)
                for descendant in allDescendants {
                    for selector in selectors {
                        out.append(contentsOf: applySelector(selector, to: descendant, root: root))
                    }
                }
            }
            return out
        }
    }

    /// Document-order traversal that yields the node and every node
    /// reachable through it (including the node itself).
    static func collectDescendants(_ node: JSONValue) -> [JSONValue] {
        var out: [JSONValue] = [node]
        switch node {
        case .array(let items):
            for item in items {
                out.append(contentsOf: collectDescendants(item))
            }
        case .object(let members):
            for m in members {
                out.append(contentsOf: collectDescendants(m.value))
            }
        default:
            break
        }
        return out
    }

    // MARK: - Selectors

    static func applySelector(
        _ selector: JSONPathExpression.Selector,
        to node: JSONValue,
        root: JSONValue
    ) -> [JSONValue] {
        switch selector {
        case .name(let key):
            guard case .object(let members) = node else { return [] }
            for m in members where m.key == key {
                return [m.value]
            }
            return []
        case .index(let i):
            guard case .array(let items) = node else { return [] }
            let normalized = normalizeIndex(i, count: items.count)
            guard let idx = normalized else { return [] }
            return [items[idx]]
        case .wildcard:
            switch node {
            case .array(let items): return items
            case .object(let members): return members.map { $0.value }
            default: return []
            }
        case .slice(let start, let end, let step):
            guard case .array(let items) = node else { return [] }
            return applySlice(items, start: start, end: end, step: step)
        case .filter(let logical):
            // Filter applies to children (array elements or object members).
            switch node {
            case .array(let items):
                return items.filter { evaluateLogical(logical, current: $0, root: root) }
            case .object(let members):
                return members.filter { evaluateLogical(logical, current: $0.value, root: root) }
                              .map { $0.value }
            default:
                return []
            }
        }
    }

    /// Convert a possibly-negative index to a non-negative one. Returns
    /// nil if the index is out of bounds.
    static func normalizeIndex(_ i: Int, count: Int) -> Int? {
        let normalized = i < 0 ? count + i : i
        guard normalized >= 0 && normalized < count else { return nil }
        return normalized
    }

    /// Python-style slice with arbitrary step. RFC 9535 § 2.3.4.
    static func applySlice(
        _ items: [JSONValue],
        start: Int?,
        end: Int?,
        step: Int?
    ) -> [JSONValue] {
        let n = items.count
        let stepValue = step ?? 1
        if stepValue == 0 { return [] }

        let lower: Int
        let upper: Int
        if stepValue > 0 {
            let defaultStart = 0
            let defaultEnd = n
            lower = clamp((start.map { $0 < 0 ? n + $0 : $0 }) ?? defaultStart, lo: 0, hi: n)
            upper = clamp((end.map { $0 < 0 ? n + $0 : $0 }) ?? defaultEnd, lo: 0, hi: n)
        } else {
            let defaultStart = n - 1
            let defaultEnd = -1
            lower = clamp((start.map { $0 < 0 ? n + $0 : $0 }) ?? defaultStart, lo: -1, hi: n - 1)
            upper = clamp((end.map { $0 < 0 ? n + $0 : $0 }) ?? defaultEnd, lo: -1, hi: n - 1)
        }

        var out: [JSONValue] = []
        if stepValue > 0 {
            var i = lower
            while i < upper {
                out.append(items[i])
                i += stepValue
            }
        } else {
            var i = lower
            while i > upper {
                out.append(items[i])
                i += stepValue
            }
        }
        return out
    }

    static func clamp(_ v: Int, lo: Int, hi: Int) -> Int {
        v < lo ? lo : (v > hi ? hi : v)
    }

    // MARK: - Logical / comparison evaluation

    static func evaluateLogical(
        _ expr: JSONPathExpression.Logical,
        current: JSONValue,
        root: JSONValue
    ) -> Bool {
        switch expr {
        case .and(let parts):
            return parts.allSatisfy { evaluateLogical($0, current: current, root: root) }
        case .or(let parts):
            return parts.contains { evaluateLogical($0, current: current, root: root) }
        case .not(let inner):
            return !evaluateLogical(inner, current: current, root: root)
        case .test(let test):
            return evaluateTest(test, current: current, root: root)
        case .comparison(let lhs, let op, let rhs):
            return evaluateComparison(lhs, op, rhs, current: current, root: root)
        }
    }

    static func evaluateTest(
        _ test: JSONPathExpression.TestExpr,
        current: JSONValue,
        root: JSONValue
    ) -> Bool {
        switch test {
        case .query(let q):
            // Truthy if the query yields at least one node.
            let nodes = evaluateQuery(q, current: current, root: root)
            return !nodes.isEmpty
        case .function(let f):
            // Function-as-test — true iff the function's result is truthy.
            return functionAsTest(f, current: current, root: root)
        }
    }

    static func functionAsTest(
        _ f: JSONPathExpression.FunctionCall,
        current: JSONValue,
        root: JSONValue
    ) -> Bool {
        switch evaluateFunction(f, current: current, root: root) {
        case .integer(let n): return n != 0
        case .double(let d): return d != 0
        case .bool(let b): return b
        case .string(let s): return !s.isEmpty
        case .array(let a): return !a.isEmpty
        case .object(let o): return !o.isEmpty
        case .null: return false
        }
    }

    /// Evaluate a query path inside a filter; current = `@`, root = `$`.
    static func evaluateQuery(
        _ q: JSONPathExpression.QueryPath,
        current: JSONValue,
        root: JSONValue
    ) -> [JSONValue] {
        var nodes: [JSONValue] = q.root == .absolute ? [root] : [current]
        for segment in q.segments {
            nodes = applySegment(segment, to: nodes, root: root)
        }
        return nodes
    }

    static func evaluateComparison(
        _ lhs: JSONPathExpression.Comparable,
        _ op: JSONPathExpression.Op,
        _ rhs: JSONPathExpression.Comparable,
        current: JSONValue,
        root: JSONValue
    ) -> Bool {
        let l = resolveComparable(lhs, current: current, root: root)
        let r = resolveComparable(rhs, current: current, root: root)
        switch op {
        case .eq: return jsonEqual(l, r)
        case .ne: return !jsonEqual(l, r)
        case .lt: return jsonCompare(l, r) == .lt
        case .le:
            let c = jsonCompare(l, r); return c == .lt || c == .eq
        case .gt: return jsonCompare(l, r) == .gt
        case .ge:
            let c = jsonCompare(l, r); return c == .gt || c == .eq
        }
    }

    /// "Resolve" a Comparable to a single JSONValue (or nil if the
    /// query yielded zero or multiple nodes — RFC 9535's "Nothing").
    /// We model "Nothing" as `JSONValue.null` only when comparing for
    /// equality with literal null. For correctness, we use an Optional.
    static func resolveComparable(
        _ c: JSONPathExpression.Comparable,
        current: JSONValue,
        root: JSONValue
    ) -> ResolvedValue {
        switch c {
        case .literal(let lit):
            return .value(literalToJSON(lit))
        case .singularQuery(let q):
            let nodes = evaluateQuery(q, current: current, root: root)
            if nodes.count == 1 { return .value(nodes[0]) }
            return .nothing
        case .function(let f):
            return .value(evaluateFunction(f, current: current, root: root))
        }
    }

    enum ResolvedValue: Equatable {
        case value(JSONValue)
        case nothing
    }

    static func jsonEqual(_ a: ResolvedValue, _ b: ResolvedValue) -> Bool {
        switch (a, b) {
        case (.nothing, .nothing): return true
        case (.nothing, _), (_, .nothing): return false
        case (.value(let x), .value(let y)):
            // RFC 9535 numeric equality across integer/double.
            if case .integer(let xi) = x, case .double(let yd) = y { return Double(xi) == yd }
            if case .double(let xd) = x, case .integer(let yi) = y { return xd == Double(yi) }
            return x == y
        }
    }

    enum CompareResult { case lt, eq, gt, incomparable }

    static func jsonCompare(_ a: ResolvedValue, _ b: ResolvedValue) -> CompareResult {
        switch (a, b) {
        case (.nothing, _), (_, .nothing): return .incomparable
        case (.value(let x), .value(let y)):
            switch (x, y) {
            case (.integer(let xi), .integer(let yi)):
                return xi < yi ? .lt : (xi == yi ? .eq : .gt)
            case (.double(let xd), .double(let yd)):
                return xd < yd ? .lt : (xd == yd ? .eq : .gt)
            case (.integer(let xi), .double(let yd)):
                let xd = Double(xi)
                return xd < yd ? .lt : (xd == yd ? .eq : .gt)
            case (.double(let xd), .integer(let yi)):
                let yd = Double(yi)
                return xd < yd ? .lt : (xd == yd ? .eq : .gt)
            case (.string(let xs), .string(let ys)):
                return xs < ys ? .lt : (xs == ys ? .eq : .gt)
            default:
                return .incomparable
            }
        }
    }

    // MARK: - Functions

    static func evaluateFunction(
        _ f: JSONPathExpression.FunctionCall,
        current: JSONValue,
        root: JSONValue
    ) -> JSONValue {
        switch f {
        case .length(let arg):
            switch resolveComparable(arg, current: current, root: root) {
            case .nothing: return .null
            case .value(let v):
                switch v {
                case .string(let s): return .integer(Int64(s.unicodeScalars.count))
                case .array(let a): return .integer(Int64(a.count))
                case .object(let o): return .integer(Int64(o.count))
                default: return .null
                }
            }
        case .count(let q):
            let nodes = evaluateQuery(q, current: current, root: root)
            return .integer(Int64(nodes.count))
        case .match(let s, let r):
            let strRes = resolveComparable(s, current: current, root: root)
            let regexRes = resolveComparable(r, current: current, root: root)
            guard case .value(.string(let str)) = strRes,
                  case .value(.string(let pattern)) = regexRes else {
                return .bool(false)
            }
            return .bool(regexMatch(str, pattern: pattern, anchored: true))
        case .search(let s, let r):
            let strRes = resolveComparable(s, current: current, root: root)
            let regexRes = resolveComparable(r, current: current, root: root)
            guard case .value(.string(let str)) = strRes,
                  case .value(.string(let pattern)) = regexRes else {
                return .bool(false)
            }
            return .bool(regexMatch(str, pattern: pattern, anchored: false))
        }
    }

    static func literalToJSON(_ lit: JSONPathExpression.LiteralValue) -> JSONValue {
        switch lit {
        case .integer(let n): return .integer(n)
        case .double(let d): return .double(d)
        case .string(let s): return .string(s)
        case .bool(let b): return .bool(b)
        case .null: return .null
        }
    }

    /// Minimal regex matcher for the four mandatory functions.
    /// **v0.1: shells out to Swift stdlib's `Regex`** via `wholeMatch(of:)`
    /// or `firstMatch(of:)`. RFC 9535 mandates the I-Regexp dialect (a
    /// strict subset of XSD-style); stdlib `Regex` is more permissive but
    /// covers every I-Regexp pattern. Strict-I-Regexp validation is a v0.2
    /// hardening item.
    static func regexMatch(_ input: String, pattern: String, anchored: Bool) -> Bool {
        guard let regex = try? Regex(pattern) else { return false }
        if anchored {
            return (try? regex.wholeMatch(in: input)) != nil
        } else {
            return (try? regex.firstMatch(in: input)) != nil
        }
    }
}
