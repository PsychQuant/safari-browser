## Why

`idd-372-chunked-read-profile-target` 封存之後才送跨模型審查（Codex），審出新 requirement 的幾處說得比程式做的多。封存的 change 不再修改，所以放在這個新的 change。

1. 標題「…is read from the window it was stored in」對沒有視窗 id 的記錄不成立：那時解析結果是位置，每一趟重新照位置找，中途有視窗被提到前面就會換視窗。requirement 的內文自己也這樣寫。
2. 「`snapshot` 兩次讀取各自解析，第一次的 miss 寫使用者打的目標、第二次寫解析後的」只在目標仍是位置時成立；`--window N` 已在指令開頭讀到 id 時，兩次拿到的是同一個 id。第二次也可能在自己的解析就失敗。
3. 四個 scenario 用 CLI 旗標描述，但「視窗只列一次」是 bridge 以位置式目標被呼叫時的行為；CLI 的 `--window N --profile P` 通常在指令開頭就已換成 id。
4. 往返的清單把清除寫成一定會做（呼叫端自備 slot 時不做），也漏了進度讀取。「不讀列舉」只對解析目標成立。

## What Changes

- requirement 改名為「A large JavaScript result under a profile resolves a positional target once」，內文照上面四點改寫；「Document not found surfaces discoverable error」裡引用的名稱跟著改。
- CHANGELOG 的 #372 條目：往返的清單補上存放那一步（verify 的 F7），並寫明「讀不到東西」只在那是另一個視窗時發生。

## Non-Goals

- 不改程式行為，也不改程式裡的註解。
- 沒有視窗 id 的記錄改成直接失敗（verify 的 F1）是另一件事。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `document-targeting`: 一個 requirement 改名並改寫；「Document not found surfaces discoverable error」改一處引用。

## Impact

- Affected specs: `document-targeting`
- Affected code:
  - Modified: `CHANGELOG.md`
  - New: (none)
  - Removed: (none)
