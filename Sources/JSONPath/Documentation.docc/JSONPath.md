# ``JSONPath``

RFC 9535 JSONPath query expressions over `JSONValue` — Sendable, Foundation-free.

## Overview

`JSONPath` compiles and evaluates [RFC 9535](https://www.rfc-editor.org/rfc/rfc9535.html)
JSONPath expressions against `JSON.JSONValue` documents. The full RFC
9535 grammar is supported, including:

- Root and child segments (`$`, `.foo`, `['foo']`, `["foo"]`)
- Array indices including negative (`[0]`, `[-1]`)
- Wildcards (`.*`, `[*]`)
- Slices (`[1:5]`, `[::2]`, `[::-1]`)
- Descendant operator (`..foo`, `..[*]`, `..*`)
- Multi-selectors (`['a','b']`, `[0,2,4]`)
- Filter expressions (`?@.foo`, `?@.x < 10`, `?@.a == 1 && @.b == 2`)
- Logical operators (`&&`, `||`, `!`)
- Comparison operators (`==`, `!=`, `<`, `<=`, `>`, `>=`)
- The four mandatory function extensions: `length()`, `count()`,
  `match()`, `search()`

```swift
import JSON
import JSONPath

let doc = try JSON.parse(#"""
{"store": {"book": [{"price": 8}, {"price": 12}, {"price": 5}]}}
"""#)

let cheap = try JSONPath.query("$.store.book[?@.price < 10]", on: doc)
// → [.object([Member(price=8)]), .object([Member(price=5)])]
```

## Topics

### Essentials

- ``JSONPathExpression``
- ``JSONPathError``
