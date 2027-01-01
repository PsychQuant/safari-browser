## 1. Read the cache of a current Safari

- [x] 1.1 `Version 18` is read, and the newest version that is known is used (The cache layout is validated and unsupported layouts fail closed). Checked by `testAVersion18CacheIsRead`, `testTheNewestVersionThatIsKnownIsUsed` and `testAnUnknownVersionStopsAndPointsAtSavePDF`.
- [x] 1.2 Checked on a real Safari with PDFs from a server on the same Mac: opened in a tab, copied by `pdf-cache get` with the flag of the tab, equal in each byte, with one request to the server.
