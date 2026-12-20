# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [0.2.0] - 2026-12-20

### Security
- `JSONPath.parse` limits nesting to `JSONPath.defaultMaxDepth` (128) levels of filters (`?`), `!` operands, parenthesised expressions, function calls and bracketed segments inside filters (RFC-0055). Before, the parser recursed once per level with no limit, so `$[?((((…@.a…))))]`, `$[?!!!!…@.a]`, nested `length(` calls or filters nested inside filters, 200,000 levels deep, crashed the process with a stack overflow. Deeper input now throws `JSONPathError.nestingTooDeep(position:)`.

### Added
- `JSONPath.parse(_:maxDepth:)` and `JSONPath.defaultMaxDepth`.
- `JSONPathError.nestingTooDeep(position:)`. **Source-breaking** for an exhaustive `switch` over `JSONPathError`: add the case or a `default:`. `JSONPathError` is now documented as non-frozen.

### Changed
- Minimum toolchain raised to Swift 6.4 (`swift-tools-version: 6.4`), per [RFC-0044](https://github.com/bare-swift/bare-swift/blob/main/rfcs/0044-swift-6.4-toolchain-floor.md). CI now builds and tests on Swift 6.4 on macOS and Linux. No source or API changes.

## [0.1.0] - 2026-05-10

### Added
- `JSONPathExpression` — Sendable, Equatable AST. Segments (child, descendant), selectors (name, index, wildcard, slice, filter), logical filter expressions (and / or / not / test / comparison), comparable values (literal / singularQuery / function), and the four mandatory function calls (length / count / match / search).
- `JSONPath.parse(_ source: String) throws(JSONPathError) -> JSONPathExpression` — full RFC 9535 grammar parser. Recursive-descent with precedence-climbing for filter logical expressions.
- `JSONPath.query(_ expression: JSONPathExpression, on root: JSONValue) -> [JSONValue]` — evaluator returning the matching nodeset in document order.
- `JSONPath.query(_ source: String, on root: JSONValue) throws(JSONPathError) -> [JSONValue]` — one-shot convenience.
- `JSONPathError` typed-throws enum (9 cases including `unexpectedCharacter` with character-offset metadata, `malformedFilter`, `unknownFunction`).
- 50 tests across 9 suites covering: parser-AST shape for every selector kind; structural queries (root, child, nested, indexes, wildcards); slices (forward, reverse, negative bounds); descendant operator at multiple depths; filter expressions (comparison, equality, inequality, &&, ||, !, existence test); functions (length on string/array, count, match anchored, search anywhere); and the canonical RFC 9535 store/book example.

### Dependencies
- `swift-json` 0.1.0 — value type the queries operate over.

### Limitations (out of scope for v0.1)
- Custom function-extension registration (RFC 9535 allows it; defer to v0.2).
- Strict I-Regexp validation. v0.1 uses Swift stdlib's `Regex` — a permissive superset of I-Regexp.
- Streaming evaluation. v0.1 evaluates against a fully-materialized `JSONValue`.
- `Codable` bridging — same Foundation-free / non-Codable differentiator as the rest of the format tier.
