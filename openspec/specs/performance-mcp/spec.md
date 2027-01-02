# performance-mcp Specification

## Purpose

MCP request processing with bounded work and stable command behavior.

## Requirements

### Requirement: MCP request processing

The implementation SHALL preserve existing success and failure semantics except for explicit opt-in behavior. Reduce repeated input work and bound response construction while preserving wire semantics, valid arguments and errors.

#### Scenario: MCP JSON 尾逗號檢查改用連續位元組掃描 (#691)

- **WHEN** JSONValue.decode 在 JSONDecoder 前逐 byte 走訪 Data，以拒絕字串以外的尾逗號。候選只改為在 Data.withUnsafeBytes 範圍內執行同一檢查。
- **THEN** 保留原本狀態機，不放寬 JSON-RPC 解析。測試空資料、非零起點切片、無效 UTF-8、反斜線及引號、字串內的逗號與括號、真正的尾逗號和框架上限。比較錯誤型別與輸出。

#### Scenario: MCP JSONValue 減少字串陣列逐項嘗試多種錯誤型別的成本 (#692)

- **WHEN** JSONValue.init(from:) 依序嘗試 Bool、Int64、Double、String。大量字串參數會對每個元素產生多次失敗解碼。
- **THEN** 驗收包含混合型別、巢狀物件、陣列、布林、null、整數精度與錯誤訊息，並避免因快速路徑重複解碼異常輸入。同時公布文字與數字案例。

#### Scenario: MCP 超出回應上限時避免先建完整雙份文字或 Base64 回應 (#693)

- **WHEN** MCPSession.toolResult 同時建立 structuredContent 與 content。result 先完整編碼，再檢查 8 MiB 上限。控制字元、二進位和大量輸出可讓最終被捨棄的暫存資料遠大於上限。
- **THEN** 量測臨界值上下、UTF-8、跳脫密集、Base64、同時有 stdout/stderr 和帶 _meta 的回應。比較 p95、峰值 RSS、輸出一致性與取消行為。先核對實際捕獲上限下哪些案例可達。

#### Scenario: MCP 工具目錄建立時預先完成引數分組與允許鍵集合 (#707)

- **WHEN** MCPToolCatalog 初始化已區分位置參數和選項。每次 invocation 仍對同一份 definitions 做兩次 filter、兩次 map 並建立兩個 Set，object 還會先排序所有鍵再找未知鍵。
- **THEN** 比較初始化成本、常駐記憶體與重複呼叫；驗證所有工具的 schema、選項、重複旗標、--、必填項目、錯誤訊息及 argv 相同。若啟動和記憶體代價不值得，保留原設計。

<!-- @trace
source: idd-691-mcp
updated: 2027-01-02
code:
  - Sources/SafariBrowser/MCP/JSONValue.swift
  - Tests/SafariBrowserTests/MCPJSONTests.swift
  - Sources/SafariBrowser/MCP/MCPToolCatalog.swift
  - Sources/SafariBrowser/MCP/MCPSession.swift
-->
