## 1. Literal escaping parity

- [x] 1.1 Record the existing output with StringExtensionsTests and measure the original replacement cost.
- [x] 1.2 Compare one UTF-8 pass with the original replacements and retain byte-for-byte behavior. Verify with StringExtensionsTests and the related command tests.

## Measurement

A local Swift -O harness alternated the previous literal replacements and the new implementation for seven batches per input. Median microseconds per call for escapedForAppleScript / escapedForJS / jsStringLiteral follow. The harness compared UTF-8 bytes before timing. These figures exclude Safari and process startup.

| Input | Bytes | Original (µs) | Single pass (µs) |
|---|---:|---|---|
| document.body.innerText | 23 | 1.158 / 1.765 / 1.974 | 0.100 / 0.090 / 0.109 |
| Repeated plain statement | 98,304 | 937 / 1,248 / 1,205 | 208 / 188 / 182 |
| One newline per statement | 102,400 | 1,157 / 1,508 / 1,594 | 198 / 201 / 206 |
| Han, emoji, marks, quotes and controls | 82,500 | 2,261 / 3,675 / 3,505 | 270 / 302 / 293 |
| Quotes, backslashes and line endings | 60,000 | 2,398 / 2,691 / 2,667 | 382 / 330 / 355 |
