## 1. The limit of the fetch

- [x] 1.1 Tests in TransferBudgetTests for a reply after the limit and for the text of the limit, seen failing first
- [x] 1.2 CookieFetch.poll uses a finished reply that arrives after the limit and names whole seconds (--with-cookies uses JS fetch with 10 MB hard cap)

## 2. The specs

- [x] 2.1 Say what the slot and its last chunk report, with a test for a slot that the page keeps (Per-call result slot, Checked chunk transfer)
- [x] 2.2 Say when the tab is listed again, and name the reader that is used (The tab of save-image is looked up once, The transfer belongs to one call and one document, A large JavaScript result under a profile resolves a positional target once)
- [x] 2.3 Remove performance-transfer (Large page transfers)
- [x] 2.4 CLAUDE.md names the reader of save-pdf and says how a slot is removed
