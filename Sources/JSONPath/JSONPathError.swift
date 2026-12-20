// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// Errors thrown by ``JSONPath/parse(_:)`` and ``JSONPath/parse(_:maxDepth:)``.
///
/// This enum is not frozen: a later minor release may add cases. Include a
/// `default:` case when you `switch` over it.
public enum JSONPathError: Error, Equatable, Sendable {
    /// Parser hit an unexpected character at this character offset.
    case unexpectedCharacter(Character, position: Int)

    /// Reached end of input while expecting more.
    case unexpectedEOF

    /// Numeric literal could not be parsed.
    case invalidNumber(String)

    /// Backslash escape inside a string literal was malformed.
    case invalidEscape(String)

    /// Filter expression had a structural problem (mismatched parens, missing operand, etc.).
    case malformedFilter(String)

    /// `[` opened but never closed before EOF.
    case unmatchedBracket

    /// Function name not recognised. v0.1 supports `length`, `count`, `match`, `search`.
    case unknownFunction(String)

    /// Function called with the wrong number / kind of arguments.
    case malformedFunction(String)

    /// Filters, `!` operands, parenthesised expressions, function calls and
    /// brackets inside filters were nested deeper than the parse's `maxDepth`
    /// (``JSONPath/defaultMaxDepth`` unless one was given). `position` is the
    /// character offset of the level that crossed the limit.
    case nestingTooDeep(position: Int)
}
