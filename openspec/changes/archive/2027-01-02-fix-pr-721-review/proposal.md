## Why

The review of the change for #691, #692, #693 and #707 found two points. To read arrays of strings quickly, `JSONValue` asked every object for an array container once more, so objects took longer and deep nesting reached the end of the stack a little earlier. And `performance-mcp` holds the text of the issues: how the code was before, and what was to be measured, written as requirements.

## What Changes

- The elements of an array are read by a type of their own. An object asks for an array once, as it did before #692, and arrays of strings stay quick.
- A test compares the early size check of #693 with the encoder at the limit, one byte below and one above.
- The capability `performance-mcp` is removed. Nothing that an MCP client can notice changed, so no requirement takes its place.

## Impact

- Affected specs: performance-mcp (removed)
- Affected code:
  - Modified: Sources/SafariBrowser/MCP/JSONValue.swift, Tests/SafariBrowserTests/MCPJSONTests.swift
