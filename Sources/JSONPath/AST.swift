// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import JSON

/// A compiled JSONPath query — sequence of segments to apply against the
/// root node. Each segment yields a (possibly empty) set of nodes; the
/// next segment evaluates against each of those.
public struct JSONPathExpression: Sendable, Equatable {
    public let segments: [Segment]

    public init(segments: [Segment]) {
        self.segments = segments
    }
}

extension JSONPathExpression {
    /// One step in a JSONPath: a child segment (`.x`, `[...]`) or a
    /// descendant segment (`..x`, `..[...]`).
    public enum Segment: Sendable, Equatable {
        case child([Selector])
        case descendant([Selector])
    }

    /// One selector inside a segment's `[ ... ]`. RFC 9535 § 2.3 lists
    /// five kinds; "name" and "index" are the dot-style shorthands.
    public indirect enum Selector: Sendable, Equatable {
        case name(String)
        case index(Int)
        case wildcard
        case slice(start: Int?, end: Int?, step: Int?)
        case filter(Logical)
    }

    /// Filter (logical) expression. RFC 9535 § 2.3.5.
    public indirect enum Logical: Sendable, Equatable {
        case and([Logical])
        case or([Logical])
        case not(Logical)
        case test(TestExpr)
        case comparison(Comparable, Op, Comparable)
    }

    public enum Op: Sendable, Equatable {
        case eq, ne, lt, le, gt, ge
    }

    /// A test in a filter — checks for existence/truthiness without
    /// comparing to anything. e.g. `?@.foo` or `?match(@, "...")`.
    public indirect enum TestExpr: Sendable, Equatable {
        /// Relative path starting at `@` (current node), or absolute `$`.
        case query(QueryPath)
        case function(FunctionCall)
    }

    /// A "comparable" — left or right side of a `==`/`!=`/`<` etc.
    public indirect enum Comparable: Sendable, Equatable {
        case literal(LiteralValue)
        case singularQuery(QueryPath)
        case function(FunctionCall)
    }

    /// JSONPath spec literals: number, string, true, false, null.
    public enum LiteralValue: Sendable, Equatable {
        case integer(Int64)
        case double(Double)
        case string(String)
        case bool(Bool)
        case null
    }

    /// A query path used inside filter expressions. May be rooted at
    /// `$` (absolute) or `@` (current node, only meaningful inside a
    /// filter).
    public struct QueryPath: Sendable, Equatable {
        public enum Root: Sendable, Equatable {
            case absolute  // `$`
            case current   // `@`
        }
        public let root: Root
        public let segments: [Segment]

        public init(root: Root, segments: [Segment]) {
            self.root = root
            self.segments = segments
        }
    }

    /// One of the four RFC 9535 mandatory function extensions.
    public enum FunctionCall: Sendable, Equatable {
        /// `length(arg)` — string length, array count, or object member count.
        case length(Comparable)
        /// `count(query)` — node-count of the result set.
        case count(QueryPath)
        /// `match(string, regex)` — anchored regex match (whole-string).
        case match(Comparable, Comparable)
        /// `search(string, regex)` — substring regex search.
        case search(Comparable, Comparable)
    }
}
