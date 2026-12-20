// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import JSON

/// Sendable, Foundation-free [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535.html)
/// JSONPath query expressions over `JSONValue` (from swift-json).
///
/// `JSONPath.parse(_:)` compiles a path expression into a
/// ``JSONPathExpression`` AST; `JSONPath.query(_:on:)` evaluates the
/// expression against a JSON document and returns the matching nodeset.
///
/// ```swift
/// import JSON
/// import JSONPath
///
/// let doc = try JSON.parse(#"""
/// {"store": {"book": [{"price": 8}, {"price": 12}, {"price": 5}]}}
/// """#)
///
/// let expr = try JSONPath.parse("$.store.book[?@.price < 10].price")
/// let prices = JSONPath.query(expr, on: doc)
/// // → [.integer(8), .integer(5)]
/// ```
///
/// **v0.1 scope:** the full RFC 9535 grammar including filter expressions
/// (`?@.foo == 1`), descendant operator (`..`), wildcards, slices, and the
/// four mandatory function extensions: `length()`, `count()`, `match()`,
/// `search()`. Custom function registration is deferred to v0.2.
public enum JSONPath: Sendable {
    /// The nesting limit that ``parse(_:)`` applies: 128 levels of filters,
    /// `!` operands, parenthesised expressions, function calls and brackets
    /// inside filters (RFC-0055).
    public static let defaultMaxDepth = 128

    /// Compile a JSONPath expression into a reusable ``JSONPathExpression``.
    ///
    /// At most ``defaultMaxDepth`` filters (`?`), `!` operands,
    /// parenthesised expressions, function calls and bracketed segments inside
    /// filters (`@[…]`) may nest. Deeper input
    /// throws ``JSONPathError/nestingTooDeep(position:)`` instead of
    /// exhausting the stack.
    public static func parse(_ source: String) throws(JSONPathError) -> JSONPathExpression {
        try Parser.parse(source, maxDepth: defaultMaxDepth)
    }

    /// Compile a JSONPath expression, allowing at most `maxDepth` nested
    /// filters, `!` operands, parenthesised expressions, function calls and
    /// bracketed segments inside filters.
    /// `maxDepth: 0` accepts paths without filters only.
    ///
    /// Parsing and evaluating recurse once per level, so keep `maxDepth`
    /// well within the thread's stack; a few thousand is safe on default
    /// stacks.
    public static func parse(_ source: String, maxDepth: Int) throws(JSONPathError) -> JSONPathExpression {
        try Parser.parse(source, maxDepth: maxDepth)
    }

    /// Evaluate a compiled path expression against a JSON document and
    /// return the matching nodeset (in document order).
    public static func query(_ expression: JSONPathExpression, on root: JSONValue) -> [JSONValue] {
        Evaluator.query(expression, root: root)
    }

    /// One-shot convenience: compile and evaluate in a single call.
    public static func query(_ source: String, on root: JSONValue) throws(JSONPathError) -> [JSONValue] {
        let expr = try parse(source)
        return query(expr, on: root)
    }
}
