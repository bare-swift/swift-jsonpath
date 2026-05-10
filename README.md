# swift-jsonpath

RFC 9535 JSONPath query expressions over `JSONValue` (swift-json) — Sendable, Foundation-free.

Part of the [bare-swift](https://github.com/bare-swift) ecosystem.

## Install

Add to your `Package.swift`:

```swift
.package(url: "https://github.com/bare-swift/swift-jsonpath.git", from: "0.1.0")
```

Then depend on the `JSONPath` product:

```swift
.product(name: "JSONPath", package: "swift-jsonpath")
```

## Usage

```swift
import JSON
import JSONPath

let doc = try JSON.parse(#"""
{
  "store": {
    "book": [
      {"category": "fiction",  "title": "Moby Dick",   "price": 8.99},
      {"category": "fiction",  "title": "LOTR",        "price": 22.99,  "isbn": "0-395-19395-8"},
      {"category": "reference","title": "Sayings",      "price": 8.95}
    ],
    "bicycle": {"price": 399}
  }
}
"""#)

// Cheap books (price < 10)
let cheap = try JSONPath.query("$.store.book[?@.price < 10]", on: doc)

// All authors anywhere in the document
let titles = try JSONPath.query("$.store.book[*].title", on: doc)

// Books with an ISBN
let withISBN = try JSONPath.query("$.store.book[?@.isbn]", on: doc)

// Every price (descendant operator)
let allPrices = try JSONPath.query("$..price", on: doc)
```

## Scope

`swift-jsonpath` v0.1 implements the full RFC 9535 grammar:

- **Segments:** root (`$`), child (`.foo`, `['foo']`), descendant (`..foo`, `..[*]`).
- **Selectors:** name, integer index (negative supported), wildcard (`*`), slice (`[1:5]`, `[::2]`, `[::-1]` reverse), filter (`?...`).
- **Filter expressions:**
  - Comparisons: `==`, `!=`, `<`, `<=`, `>`, `>=`.
  - Logical: `&&`, `||`, `!`, parenthesized grouping.
  - Existence/truthiness tests: `?@.foo`.
  - Literals: integer, double, string, `true`, `false`, `null`.
  - Current node `@`, root reference `$`.
- **Function extensions** (the four mandatory per RFC 9535):
  - `length(arg)` — string length, array count, object member count.
  - `count(query)` — number of nodes matching a query.
  - `match(string, regex)` — anchored regex match.
  - `search(string, regex)` — substring regex search.

Public API:

- `JSONPath.parse(_ source: String) throws(JSONPathError) -> JSONPathExpression` — compile.
- `JSONPath.query(_ expression: JSONPathExpression, on root: JSONValue) -> [JSONValue]` — evaluate.
- `JSONPath.query(_ source: String, on root: JSONValue) throws(JSONPathError) -> [JSONValue]` — one-shot convenience.

Out of scope for v0.1:

- Custom function-extension registration. RFC 9535 allows it; v0.2 may add an API if asked.
- Strict I-Regexp validation. v0.1 uses Swift stdlib's `Regex` (a permissive superset); patterns valid under I-Regexp work, but stdlib also accepts patterns I-Regexp would reject.
- Streaming evaluation. v0.1 fully evaluates against an in-memory `JSONValue`.

## Documentation

Full DocC documentation: <https://bare-swift.github.io/swift-jsonpath/>

## Source

No upstream Rust crate; this is a native bare-swift package implementing RFC 9535 directly.

## License

Apache 2.0 with LLVM exception. See [LICENSE](./LICENSE) and [NOTICE](./NOTICE).
