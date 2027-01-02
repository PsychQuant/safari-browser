<!-- SPECTRA:START v1.0.1 -->

# Spectra Instructions

This project uses Spectra for Spec-Driven Development(SDD). Specs live in `openspec/specs/`, change proposals in `openspec/changes/`.

## Use `/spectra:*` skills when:

- A discussion needs structure before coding → `/spectra:discuss`
- User wants to plan, propose, or design a change → `/spectra:propose`
- Tasks are ready to implement → `/spectra:apply`
- There's an in-progress change to continue → `/spectra:ingest`
- User asks about specs or how something works → `/spectra:ask`
- Implementation is done → `/spectra:archive`

## Workflow

discuss? → propose → apply ⇄ ingest → archive

- `discuss` is optional — skip if requirements are clear
- Requirements change mid-work? Plan mode → `ingest` → resume `apply`

## Parked Changes

Changes can be parked（暫存）— temporarily moved out of `openspec/changes/`. Parked changes won't appear in `spectra list` but can be found with `spectra list --parked`. To restore: `spectra unpark <name>`. The `/spectra:apply` and `/spectra:ingest` skills handle parked changes automatically.

<!-- SPECTRA:END -->

## Post-archive maintenance

`spectra archive` appends `<!-- @trace ... -->` HTML comments that list every file the archiving session wrote — including transient `.remember/logs/autonomous/save-*.log` and `.remember/tmp/*` paths. Without pruning, specs like `screenshot/spec.md` balloon to 35 000+ lines, 98% of which is log-file noise invisible in any rendered view.

After any `spectra archive` run that touches `openspec/specs/**`, run:

```bash
./scripts/prune-spec-traces.sh --dry-run   # preview line deltas
./scripts/prune-spec-traces.sh --apply     # strip transient refs, backup to /tmp/spec-prune-backup/<ts>/
```

The script is idempotent — re-running is a no-op once specs are clean. Real code refs (`Sources/`, `Tests/`, docs) are preserved; only `.remember/logs/` + `.remember/tmp/` lines are removed. Provenance headers (`source:` / `updated:`) always survive.

See `#41` for the bloat incident that motivated this.

## MCP worker lifecycle

`mcp` 預設 `--worker-mode persistent`；`--worker-mode isolated` 保留每次新程序的明示路徑。`--worker-idle-timeout` 預設 30 秒，有限值 0.001...86400。CLI business logic 由 `CLIExecution` 共用；persistent 每筆重新 parse，建立新的 gate／trace，`MCPRequestStdio` 封閉並 join 全部輸出後才宣告 complete。

`MCPPersistentRunner` 的唯一 I/O owner 持有 supervisor reservation 與 FD。取消只提交 intent；任何未知／部分結果都不得重播。只有 locally spawned 且尚未 reap 的 supervisor PID 可用來 signal group，不能用 reply 中的 worker PID。Pending cleanup 保留 owner 並拒絕新 pair；lost ownership 永久停止 signal。`waitid` 的 stopped event 不是 exit；group 尚有 live member 時繼續清理，最後 signal 必須先於 reap。

Supervisor 以唯一 host writer 的 lifetime pipe EOF 處理 host 死亡；actual worker 即使 SIGSTOP 也不需配合。Explicit daemon start 的 service 仍可 setsid 脫離。Warm executable probe 每筆重讀原 launch path，不使用 mtime cache；UUID 是 build consistency，不是 code-signing 認證。近 ARG_MAX 邊界只允許在任何 private request byte 前選擇受監督的一次性 runner；預選同樣保留原 kernel 接納與absolute deadline。

`MCPProcessRunner` 也有可持續存活的serial owner，重用`MCPChildReservation`，所有reap都是非阻塞。Pending保留原reservation；`MCPPersistentRunner`長期持有同一個one-shot runner，選任一engine前先確認舊owner已退休，不能每次重新建runner來掩蓋未完成清理。Shutdown會取消active call，清理截止後回報failure；lost ownership永久停止訊號。Bootstrap透過私有管線取得parent原始environment，避免Foundation新增欄位縮小ARG_MAX接納邊界。

Persistent supervisor（`MCPWorkerSupervisor`）在spawn actual CLI前忽略TERM；one-shot supervisor（`MCPIsolatedBootstrap`）不忽略：host以spawn的signal mask讓它從出生起阻擋TERM並保留pending，spawn前的檢查看到pending TERM就不啟動actual CLI。兩者都讓lease monitor及CLI grace仍存活；`MCPWorkerSpawn`必須為actual CLI恢復TERM預設，且不帶阻擋TERM的mask。`SAFARI_BROWSER_MCP_DIRECT`是私有context，值2保留給one-shot supervisor；沒有inherited channels的一般CLI會拒絕，不能當使用者設定。背景pending cleanup沒有總放棄期限，每次嘗試仍有界；KILL後的核心停頓不保證在host死亡後仍有userspace清理者。

`MCPSession.shutdown` 必須包含 idle runner cleanup，且清理未確認需由 terminalFailure 回報。`make test-mcp` 兩模式都跑；nested-process 測試在兩種模式都須檢查 host → supervisor → worker → nested CLI，PGID 屬於 supervisor。不得對僅由 ps／reply 找到、沒有 reservation 的 PID 盲目補送 kill。

## Plugin

Claude Code plugin 位於另一個 repo：

- **Plugin**: `/Users/che/Developer/psychquant-claude-plugins/plugins/safari-browser/`
- **SKILL.md**: plugin repo `skills/safari-browser/SKILL.md`
- **Marketplace**: `psychquant-claude-plugins/.claude-plugin/marketplace.json`

### Playbook skills（操作手冊）

每個操作流程是 plugin repo `skills/` 底下的獨立 skill，命名 `safari-<site>-<action>/SKILL.md`（單一網站），或（很多網站都有的一種頁面）`<kind>-<action>/SKILL.md`：後者是封閉清單，目前只有 `forms-fill`（#290，要多一個先改規格），與 main `safari-browser` skill 同層。Claude Code 依 description 自動 surface。

- **Contribution guide**: `psychquant-claude-plugins/plugins/safari-browser/skills/CONTRIBUTING-PLAYBOOKS.md`
- **Authoritative spec**: `openspec/specs/playbook-skills/spec.md`（本 repo）
- **Seeds**: `safari-plaud-upload`, `safari-github-star`
- **User-local override**: 個人 playbook 放 `~/.claude/skills/safari-<site>-<action>/SKILL.md`（針對一種頁面的可以叫 `<kind>-<action>`，不受上面的封閉清單限制）— Claude 原生 skill loader 直接吃，plugin 不做任何 custom precedence
- **跨 repo 同步**: 規範住本 repo，實作住 plugin repo —— 改規範時記得同步檢查 plugin 裡的 seeds 和 CONTRIBUTING-PLAYBOOKS.md 沒有 drift

## References

`references/` is gitignored local-only space for external-project clones. See [`REFERENCES.md`](REFERENCES.md) for the tracked map of expected local bundles (`agent-browser`, `mas`) plus the rationale for intentional omissions.

Key decision: **`browser-harness` is cited by URL, not bundled locally** (#36). Three in-flight specs (`playbook-skills`, `persistent-daemon` design + proposal) already cite browser-harness concepts via https://github.com/browser-use/browser-harness URLs; local clones under `references/` don't participate in PR diffs / history (dir is gitignored), so bundling offers no reviewer or reader benefit over URL citations.

## Design Principle: Non-Interference

所有指令預設不干擾使用者操作 — 使用者可以同時做其他事情不受影響。

- **不控制**滑鼠/鍵盤（除非 `--allow-hid` / `--native`）
- **不彈出**系統對話框
- **不發出**聲音（`screencapture -x`）
- **不搶**視窗焦點：Safari 不到前景、不抬升視窗，也不換掉最前面視窗的目前分頁（#494）

**到前景一律要旗標**（#494）：`--foreground`（`open`、`tab`）、`--native`／`--allow-hid`（`upload`、`pdf`、`open --new-window --profile`）。旗標可能是程式給的，不等於在螢幕前的人同意，所以 `--foreground` 與 `--native` 的 help 都寫著 agent 要先問人；系統設定裡給過的 Accessibility 授權不算這種旗標。錯誤與警告裡叫人切換分頁或到前景的句子（`tab focus`、`tab <N>`、`--allow-hid`、`--native`、`--foreground`）也都要寫這一句。`ForegroundTests` 有一份原始碼允許清單（哪個檔案、幾處會 `activate`／`set index`／`set current tab`），多一處就紅，加進清單要寫理由。

`open`／`tab new` 開在背景的分頁：stdout 印一行 `--window-id W --tab-in-window T`（`OpenedTab.report`），並在使用者的暫存資料夾（`confstr` 的 `_CS_DARWIN_USER_TEMP_DIR`，不用 `$TMPDIR`：它會隨環境不同）的 `safari-browser-background-tabs.json` 留一筆視窗 id、分頁序號與時間（`BackgroundTabs`，30 分鐘內有效，每個視窗只留最後一筆）。之後沒指定分頁的指令（只有 `--profile` 也算沒指定），除非 Safari 說前面的目前分頁就是**最後開的那一頁**：會改動頁面的失敗，只讀的在 stderr 說明。Safari 沒回答也算不是；不問那個分頁還在不在（不在的話前面那一頁更是人的）。`close` 之後那個視窗的紀錄跟著移位或標成已關閉。紀錄的讀改寫以旁邊的 `.lock` 鎖住（沒有鎖時同時結束的 `open` 會互相蓋掉），寫不進去時 `open` 在 stderr 說明。以前的版本記 20 筆、任一筆在前面就放行，會打在人原本就開著、又被 `open` 用過的頁面上。**每個指令以 `target.pinWindowAtStart(for: .changes / .reads / .stepsDecide)` 宣告自己是哪一種**，參數沒有預設值；不釘的指令（`js`、`wait`（`--js` 算改動）、`close`、`screenshot`、`pdf`、native `upload`）自己呼叫 `BackgroundTabs.check(target, for:)`；daemon 裡的 `exec` 每一步由 `InProcessStepDispatcher.changesThePage` 判斷，有分頁標記時在寫標記之前先檢查一次。會改動頁面的指令是 `non-interference` 規格裡的封閉列舉。XCTest 裡 `BackgroundTabs.file` 是 nil，測試不會讀到使用者自己的紀錄。

新增指令前須分類 interference level（Non-interfering / Passively interfering / Actively interfering）。
完整規範：`openspec/specs/non-interference/spec.md`

**選哪條執行路徑**：同一個操作通常有 HID（合成鍵盤滑鼠事件）與非 HID（AppleScript / Accessibility `AXPress`）兩條路。判準、逐操作盤點、以及「非 HID **已證實**可行時就刪掉 HID 路徑」的紀律，見 [`docs/operation-paths.md`](docs/operation-paths.md)。三件事別搞混：(a) `AXPress` **不是** HID —— 它不合成輸入事件，但**會**改變狀態、甚至拉起搶焦點的 sheet，非 HID ≠ 不干擾；(b) `AXPress` 與 keystroke 走同一個 System Events 通道、**需要同一個 Accessibility 授權**，換到非 HID 路徑不會降低要求的權限；(c) **這條規則到目前套用過兩次**（#107：原生檔案對話框的初始確認改按具名的 AX 按鈕，Return fallback 已移除；#101：`upload --native` 選檔改用檔案 URL 與選單「貼上」，「前往檔案夾」與按鍵已移除），此外沒有授權的刪除 —— pdf 的存檔目的地還沒有替代品，不要照規則去刪。

## Design Principle: Human Emulation (tab-targeting-v2)

safari-browser 預設行為應貼近人類用 Safari 的心智模型。**與 Non-Interference 衝突時以 Non-Interference 為先**（#494），人會怎麼做（spatial gradient）只在有 `--foreground` 時適用。四條衍生規則：

- **Tab bar 是 ground truth** — 所有 target-resolution 走 `tabs of windows` 而非 `documents` collection（documents 每 window 只看得到 front tab，不是人類看到的）
- **歧義時 fail-closed** — `.urlContains` 多 match 預設丟 `ambiguousWindowMatch`，不 silent first-match；想要舊行為加 `--first-match` opt-in（附 stderr warning）
- **已開的網址沿用而非重開** — `open <url>` 預設檢查 exact URL match：有就用那個分頁（在別的視窗：設成那個視窗的目前分頁、不抬升；在最前面的視窗：不切換；`--foreground`：走 spatial gradient），無就在背景 new-tab；想要 navigate front tab 語義加 `--replace-tab`。只帶 `--profile` 時同樣如此、範圍限定在該 profile（#360）：它說的是誰的視窗，不是哪一個分頁。`open` 要換掉一個分頁的頁面時，視窗**確認**有對話框就在導頁前失敗（`NavigationUnderDialog`）；探測不出來照舊導頁
- **空間感分級互動**（Spatial Gradient，只在 `--foreground`）— `focusExistingTab` 根據目標 tab 位置採不同動作：

  | Layer | 目標位置 | 行為 | Interference |
  |---|---|---|---|
  | 1 | Front tab of front window | Safari 到前景 | `--foreground` 要求的 (no warning) |
  | 2 | Background tab of front window | `set current tab`，Safari 到前景 | `--foreground` 要求的 (no warning) |
  | 3 | Different window, same Space | tab-switch，之後才把視窗移到最前（抬升會重新編號視窗）| Passively (stderr warning) |
  | 4 | Different macOS Space | 不跨 Space raise，改開 new tab 在當前 Space；帶 `--profile` 時開在該 profile 最前面的視窗。新分頁會去的視窗也不在這裡時，不開新分頁：這一頁在哪個視窗就在那裡切成目前分頁，不抬升 | Non-interfering；只切分頁時為 Passively (stderr note) |

  Space detection 在 `WindowSpaces`：視窗的 Space 用私有的 `CGSCopySpacesForWindows`，每個螢幕目前的 Space 用 `CGSCopyManagedDisplaySpaces`，都以 `dlsym` 取得、不需要權限；任一螢幕正顯示視窗的任一 Space 就算在這裡（#473）。原本的 `CGSGetWindowWorkspace` 在 macOS 27 對每個視窗都回 0。讀不到時 fallback 到 Layer 3（保守）並在 stderr 說明。`WindowSpacesTests` 直接問這台 Mac，系統改掉時會失敗。

完整規範：`openspec/specs/human-emulation/spec.md`（tab-targeting-v2 archive 後生成）

## Multi-window / Multi-document targeting (#17 #18 #21 #23 #26 #79)

只有一個視窗時，沒給目標就是 `document 1`（等於 `current tab of front window`）。
**有兩個以上的視窗時，沒給目標的指令一律拒絕（#287）**，讀取的也一樣，同一個 profile 的多個視窗也算。`WindowChoice.check` 先問視窗數（一個短問題），兩個以上才列舉；沒有分頁的視窗不算。頁面指令經由 `BackgroundTabs.check` 走到它，`open`、`tab`、`tab focus`、`tabs` 自己呼叫。`--profile` 或偏好的 profile（#554）就算有目標。錯誤訊息只列視窗 id、profile、分頁數，不列標題與網址，因為那可能是別人的。XCTest 底下預設關閉（`$isRequired`）；新指令要放進 `WindowChoiceTests` 的兩份清單之一。

**偏好的 profile（#554）**：`PreferredProfile` 依序讀 `SAFARI_BROWSER_PROFILE`（空字串＝沒有，且不讀檔）、`~/.config/safari-browser/config.json` 的 `profile`。只在 `CLIExecution.execute` 讀一次，放進 `@TaskLocal`；預設是沒有，所以測試與 daemon、MCP 主程式不會用到（主程式執行時明確清成 `.none`，client 的請求自己帶 profile）。`TargetOptions.profile` 是計算屬性：`profileFlag`（`--profile`）優先，再來是偏好值；要分辨「旗標給的」就看 `profileFlag`，錯誤訊息要寫出偏好值來自哪裡。設定不能用時（`.unusable`）在 `validate()` 就停，不退回所有 profile。`exec`／`script run` 裡自帶目標旗標、沒有 `--profile` 的步驟也用這次執行的 profile（`PreferredProfile.forSteps`）：逐步執行時由環境變數交給子程序（`variables`，沒有設定時也明確給空字串），不寫進步驟的參數，因為參數還會經過變數代入與選項解析；送進 daemon 時才寫成 `--profile`（`forDaemon`），名稱以 `-` 開頭或含 `$` 就不送。`pdf-cache get` 有偏好 profile 時不接受用分頁選，因為它只讀預設 profile 的快取。

**Identity-anchored resolution（#79）**：`--url` / `--document` 匹配結果收斂成 `TargetDocument.resolvedTab(windowID:tabInWindow:rematch:profile:)` — reference 形式 `tab T of window id W`（Safari 穩定 window id，z-order 免疫）。`doJavaScript` 在入口 normalize（raw `.urlMatch`/`.documentIndex` 一律先收斂，guard/retry 保證不可被 caller 繞過）。每個 roundtrip 在**同一段 AppleScript** 內以 URL guard（`considering case` — 與 Swift matcher 同為 case-sensitive）重驗目標（regex matcher 走 Swift-side 預檢 +1 roundtrip，check-then-execute 間有殘餘 TOCTOU 窗）；guard 失敗或 -1719 → 以原始 matcher **同 window、同 profile** re-resolve **一次**（跨 window 的 re-resolve 結果 fail-closed 丟 `targetTabChanged`，避免 protocol globals 讀到別的分頁；multi-match 仍 fail-closed），二次失敗丟 `targetTabChanged` — 永不 silent 打錯分頁。**顯式 `--window N` / `--tab-in-window M` 維持 positional 語意**（by design；#354 起範圍內的指令在開頭把 `--window N` 換成視窗 id，`--tab-in-window M` 在那個視窗內仍逐次是位置；讀不到 id 時 `--window N` 也仍是位置，見下一段）。已知邊界：(a) 同 tab 導航到**仍匹配** pattern 的 URL 會重置頁面 JS context，guard 無法區分（歸 #82 navigation family）；(b) `--url` current-tab match 的 reference 從 `document of window N` 變為 tab-scoped — #21 modal-sheet bypass 對此類 target 的行為需重驗（見 follow-up issue）。列舉沒有 window id（`missing value`：讀不到 id 的零分頁視窗；#355 起不是六個元素的紀錄一律讓列舉失敗）時自動 fallback positional。新抽象：`WindowInfo.windowID` / `ResolvedWindowTarget.windowID+anchorTabIndex` / `concreteTarget(from:original:profile:)` / `urlGuardClause(for:)` / `isTargetDangleError(_:)` / `SafariBrowserError.targetTabChanged`。e2e：`make test-target-identity`。

**`--window N` 在指令開頭釘成 id（#354）**：`TargetOptions.pinWindowAtStart(for:)` 讀出「現在排第 N 的視窗」的 id 一次，回傳一份 `--window N` 已換成 `--window-id W` 的 `TargetOptions`（`--tab-in-window`、`--profile` 保留；私有選項 `--pinned-from-window N` 記下 N，只用於訊息），之後每一步以 id 指定那個視窗：每個 Apple event 當下該視窗的目前分頁，或 `tab M of window id W`（**M 在視窗內仍逐次是位置**，#188）。讀法：沒有 `--profile` 用 `js` 的兩個小查詢（`readWindowAnchor(index:)`；`readTabAnchor(windowIndex:)` 加 `1 ≤ M ≤ 分頁數`），有 `--profile` 用一次 profile 篩選的列舉（`probeDialog: false`），**這次列舉就是整個指令的 profile 檢查**：`resolveScriptTarget`／`resolveToConcreteTarget` 對本行程檢查過的 id（`pinnedFrom.wasChecked(windowID:against:)`，見下方 exec 那條；`pinnedFrom` 非 nil 本身不算）不再逐次列舉。讀不到（沒有第 N 個視窗、零分頁、分頁越界、列舉紀錄無 id（Safari 對 id 回 `missing value`，或零分頁視窗讀不到 id）；沒有 `--profile` 時查詢沒回答）→ 原樣回傳並在 stderr 印一行 note（`pinFallbackNote`：「the id of window N could not be read when the command started (no such window or tab, or Safari did not answer in time), so --window N is looked up by its position at each step; a window raised mid-command can take its place.」，每一種讀不到都印，含單純的 N 超出範圍），第一步照舊以 #87／#97 的訊息失敗；`--profile` 下列舉逾時或失敗直接拋出，取消也拋出。已帶 `--pinned-from-window` 的 `--window-id`（exec 交給步驟的）在 `--profile` 下於開頭檢查一次歸屬。
- **miss**：pattern `window N (window id W at command start)`（`windowIDDescription`）。`runTargetedAppleScript` 的 `pinnedWindowMiss`：分頁不見而視窗還在 → 列那個視窗的分頁；視窗不見且呼叫者旁帶 profile → 列該 profile 的分頁（#362 的 `window i tab k (window id X)` 格式、`--window-id` 提示）；其餘一則 note（`windowIDMissNote`，兩種、封閉列舉：只以視窗為對象的查詢〔位置讀取、列舉〕找不到時說「is no longer open」；失敗的那一步指的是該視窗的目前分頁、之後又沒有再查的那一處〔沒有旁帶 profile 的視窗層級目標〕用 `checked: false`，說「視窗或其目前分頁找不到」，因為零分頁的視窗對那一步回同樣的錯誤），`targetingHint` 認得釘住的 pattern，視窗層級說「視窗已關，或目前分頁找不到」，並說明未改用其他視窗。`js`／`wait`／`save-pdf` 的錨定失敗也寫 N。document-targeting「Document not found」第 8 項。
- **呼叫方式**：每個範圍內指令的 `run()` 在**自己的參數檢查之後**（封閉列舉九項：`scroll` 方向、`set media` scheme、`press` 空鍵名、`find` locator、`exec` 腳本檔不存在／解析失敗／超過 `--max-steps`、`upload` 檔案不存在、`upload` 預設走 JavaScript 路徑時的 10 MB 上限、`pdf` 沒有 `--allow-hid` 的拒絕與目的地檢查、`screenshot` 的 session／Screen Recording／`--element`、`--content-only` 的 Accessibility 檢查）第一個碰 Safari 的動作之前 `let target = try await self.target.pinWindowAtStart(for: …)`（#494：`for:` 見〈Non-Interference〉）（遮蔽屬性，後面的 `target.resolve()` 等不改）；`--mark-tab` 因此在包標題之前就釘住。`open` 只在導航路徑釘（`--new-tab` 在自己的腳本裡先讀 id，#351），`upload` 的 JavaScript 與 native 路徑都釘（native 在 `nativeUploadPlan` 裡）。`save-image` 的 `resolveNativeTarget` 對釘住的 id 用一次 `get index of window id W`，不列舉；該查詢「找不到」以外的失敗（逾時）是指令的錯誤，不讀圖。`tab is-marked`／`tab unmark` 的 pin 寫在它們的 `do…catch` **裡面**：pin 在 `--profile` 下會丟錯（列舉逾時、別的 profile 的 id），要照這兩個指令的約定變成 exit 2；放在外面會以 exit 1 離開，而 exit 1 是 `tab is-marked` 的「沒有標記」。
- **exec 的值與共用目標**（#286、#241）：`js` 步驟的程式碼與 `wait --js` 的條件裡（封閉列舉兩種，`ScriptCode.positions`；`cmd` 以空白切開，切法與 `CommandDispatch.invocation` 相同），`$name` 由 `ScriptCode` 換成 JSON 字串字面值，站在字串、樣板、正規表示式、註解裡就以 `referenceIsNotAValue` 拒絕（用 JavaScriptCore 的語法檢查判斷，不自己寫詞法分析）；`${raw:name}` 才是原樣代入。`wait --js` 的條件裡有 `$name` 時只收運算式（`expressionOnly`，#500；再以中括號檢查一次，`$t); (1` 這種自己關掉外層括號的也擋，#514）；只有 `${raw:name}` 或沒有參照的條件不檢查。擷取值讓一個引數變成以 `-` 開頭時（寫的時候不是），步驟以 `valueReadAsOption` 停下（#492）；`--` 之後不算，`CommandDispatch.invocation` 把共用目標旗標插在 `--` 之前。daemon 路徑重用 `--url` 解析到的位置之前，比對解析當下的完整網址（`SharedTargetResolution` 的 `shown`），不只看樣式。
- **exec**：`ExecCommand.execute` 先解析腳本（含 `--max-steps`），有步驟用到共用目標（沒有自己的目標旗標、不是 `documents`）或要標記分頁時，在分派路線**之前**釘一次（`viaDaemon` 收到釘住的 `ExecCommand`，`encodeTargetArgs` 編出 `--window-id W --pinned-from-window N`）；`InProcessStepDispatcher` 對步驟自帶的 `--window N` 在那一步開頭釘，共用參數若仍是 `--window N`（開頭沒讀到）由 `SharedWindowPin` 在第一個需要的步驟再試一次、整個 request 共用結果（這條路上 `exec` 自己不印 note，daemon 的再試也失敗時 note 隨回覆回來；逐步路線 `exec` 自己不印那則 note〔#377：可能被下一次讀取推翻〕，視窗會被各自查兩次以上時，另於第一步之前印一行說明〔#563：`windowLookups`，步驟的 `before`、`after` 檢查各算一次；不算 `documents`、只等時間的 `wait`、自帶目標的步驟與 exec 不支援的指令〕；每一步是自己的指令，在自己開頭再讀 N、讀不到各印各的 note（`js`、`wait` 不經過 pin，由 `noteUnreadWindow` 印），所以讀不到之後兩步之間有視窗被拉到前面，兩步可能釘到不同視窗，屬「兩個指令之間」的已知邊界；`--profile` 下 `execute` 的 pin 列舉逾時或失敗是 `exec` 自己的錯誤，任何步驟都不跑；daemon 未標記路線上 `SharedWindowPin` 的嘗試丟錯時不記錄，是那一步的錯誤，下一個需要目標的步驟再試）；request 要包分頁標記時，`exec.runScript` 改在包標題之前做這一次，並以 `InProcessStepDispatcher(sharedTarget:)` 把結果交給步驟、步驟不再嘗試，包、每一步、拆指向同一個結果（id，或仍讀不到時的位置）。**`--pinned-from-window` 只管訊息文字，不是 profile 檢查的證明**：跳過逐次 profile 檢查要靠本行程做過的檢查，記在 `TargetOptions.profileCheckedAtStart`（不是選項，命令列、環境變數、daemon request 都設不了，`encodeTargetArgs` 也不帶）與 `SafariBridge.PinnedFrom.check`；紀錄寫明是哪個視窗 id 對哪個 profile 檢查過，所以之後改了 id 或 profile 的副本不帶著它；`resolveScriptTarget` 與 `resolveToConcreteTarget` 只認它。所以帶著 `--pinned-from-window` 到達的 id 由接手的行程再檢查一次：會釘的指令在開頭、daemon 的 exec 每個 request 一次（`SharedWindowPin`，有標記時在包標題之前）、其餘指令照 `--window-id` 的檢查。verify 第二輪之前這個跳過只看 N 在不在，直接送給 daemon 的 request 可以用它讀到別的 profile 的視窗。`--pinned-from-window` **不**在 `targetFlagNames`（script-exec 的目標旗標是十個的封閉列舉）。`execute` 的 `stepDispatcher` 參數是測試 seam。
- **不釘的**（封閉列舉，只有這七類，不得依性質相似類推；`WindowPinCommandTests` 的形狀檢查以 struct 為單位維護清單，新指令沒釘就紅）：(1) `js`／`wait`／`save-pdf`（開頭已錨定且多一層目前分頁檢查）；(2) `tabs`／`tab focus`／`tab new`／`open --new-tab`（自己先讀視窗 id 再動作）；(3) `tab <N> --window N` 沒有 `--profile` 時（單一 Apple event，以位置指定視窗；有 `--profile` 時用 profile 列舉讀到的 id）；(4) `open --new-window`、`documents`、`wait <ms>`（不讀也不動任何既有分頁）；(5) `pdf-cache get`（只經注入的 seam 讀一次網址，之後不再指定視窗）；(6) 沒有目標旗標的預設目標（每個 Apple event 取前面的視窗，#287）；(7) （#353 之前是 `close`／`screenshot`／`pdf` 與 `upload` 的 native 路徑；#353 起這四個都釘，這一類已空，見下方「視窗層級的指令以視窗 id 動作」）。`upload` 的每一條路徑都釘；`tab is-marked`、`tab unmark` 有釘，容易漏。`tab <N>` 與 `tab new` 同在 `TabSwitchCommand`，該 struct 本身在形狀檢查的已知清單上；與有釘住的路徑共用 struct 的有兩條，形狀檢查看不出來：`open --new-tab`（`OpenCommand`，腳本自己先讀 id）、`open --new-window`（`OpenCommand`，不讀既有分頁）。形狀檢查是文字比對（原始碼含 `.pinWindowAtStart(`），註解也會通過，行為靠 fake Safari 的測試。
- **成本**：沒有 `--profile` 時，釘住前每次 bridge 呼叫都先 `get id of window N`，釘住後只讀一次——單一呼叫不多不少、多次呼叫變便宜、`--tab-in-window` 從每次列舉變一次小查詢；有 `--profile` 時釘住的列舉取代第一步的列舉、之後不再逐次列舉。
- **已知邊界**：兩個指令之間不帶過；只解析一次 profile 的指令（`get text`、`get html`、`save-image`、`upload --js`、`open`）之後不帶 profile，釘住的視窗不見時只列 note；`open --window N <url>` 改為先讀參照（有 `--foreground` 時最後才 `activate`），開頭到導航之間視窗關掉是 miss 而不是新文件；exec 子行程的 `js`／`wait` 拿到釘住的 id，錨點讀取逾時會直接失敗。fake Safari：`PinFakeSafari`（`raiseAfterScripts`／`closeAfterScripts`／`dropLastTabAfterScripts`／`enumerationError`／`enumerationErrorCount`／`indexReadError`）。真機多視窗尚未驗收。

```bash
# 先發現可用的 targets
safari-browser documents

# 針對特定 document
safari-browser get url --url plaud
safari-browser click "button.upload" --url plaud
safari-browser get title --window 2

# #23: Storage / Wait / Snapshot / Upload(--js) 全部支援 TargetOptions
safari-browser storage local get token --url plaud    # per-origin token
safari-browser wait --for-url "/dashboard" --url plaud
safari-browser snapshot --url plaud
safari-browser upload --js "input[type=file]" file.mp3 --url plaud

# #26: Window-only commands 也全部接受 TargetOptions（native-path resolver）
safari-browser close --url plaud
safari-browser screenshot --url plaud out.png
safari-browser pdf --url docs --allow-hid out.pdf
safari-browser upload --native "input[type=file]" file.mp3 --url plaud
safari-browser close --document 3     # document N → owning window
safari-browser pdf --tab 2 --allow-hid out.pdf  # --tab alias for --document
```

**規則**：
- `--url` / `--window` / `--tab` / `--document` 四者**互斥**
- Read-only query 自動 document-scoped，modal sheet 不會 block（#21 fix）。標題是例外：視窗的 document 名稱前面有 profile，所以 `get title` 問目前分頁（`titleReference`，#599）；檔案面板與 `alert` 開著時量過，一樣答得出來
- **`--window-id W`（#352）**：以 Safari 的 `id of window`（`documents --json` 的 `window_id`）指定視窗，與上面四者及 `--window` 互斥；可配 `--tab-in-window`。**一律解析成 `TargetDocument.windowID(W, tabInWindow:)`**，不直接產生 `.resolvedTab`：`.resolvedTab` 在各處都被當成已驗證過（verify 第二輪：直接回它時 `open` 沒有視窗仍建新視窗、`js`／`wait`／`save-pdf` 把不存在的 id 報成 target changed）。參照一律 `window id W`；id 不存在、分頁越界或不屬於 `--profile` 時 `documentNotFound`，**絕不**退回 `front window`，訊息不列別的視窗、提示指向 `documents --json`（不是 `--window N`，#352）。`js`／`wait`／`save-pdf` 開頭以 id 確認後才收斂；其他指令以 `document of window id W` 取當下的目前分頁，有 `--profile` 時也一樣。`--window N` 維持位置語意（N 是指令開始時從前面數的第幾個視窗）；#354 之後，該段封閉列舉的指令在開頭把它解析成 id 一次，例外是該段「不釘的」封閉列舉。`open --new-tab` 不論哪個目標旗標都不 `activate`、也不設成目前分頁，有 `--foreground` 才會（#494、#350）；`--window N` 先讀 id；`--profile` 用列舉讀到的 id（`SafariBridge.NewTabWindow`）；`tab <N>`／`tab new` 同樣（`switchToTab(_:in:)`／`openNewTab(in:)`），`tab focus` 以解析出的 id 切分頁；`open --window-id`（與 `--profile` 收斂出的目標）導航前先 `get name of <ref>`，查的是參照本身而不只是視窗（`set URL` 打在不存在的物件上是 -10006，不在 `isObjectNotFound` 之內），有 `--foreground` 時最後才 `activate`。`close`／`screenshot`／`pdf`／`upload` 的 native 路徑（`--native`、`--allow-hid`）解析之後也以 `window id W` 動作（#353，見下方「視窗層級的指令以視窗 id 動作」）；使用者輸入的 `--window-id` 絕不退回位置。新增 `@Option` 時記得同步 `TargetOptionsTests.makeOptions`（它逐欄賦值，漏一欄會讓整個 XCTest 程序 trap）
- **`--profile` 底下的 `documentNotFound` 清單（#362）**：`--profile` 時 `--window N` 只數該 profile 的視窗，清單卻印 Safari 自己的視窗編號，照提示抄進 `--window` 會選錯或找不到。有 `--profile` 時，七個 miss 的清單每一列都加上視窗 id（**封閉列舉在 document-targeting「Document not found surfaces discoverable error」，不得類推**）：`listing(_:within:scope:)`（`.resolvedTab`／`.anchoredCurrentTab` 重進 resolver）、`runTargetedAppleScript` 的 miss 翻譯、`pickNativeTargetCore` 的 `.urlMatch`／`.windowTab` 分頁越界／`.documentIndex` 兩種 miss（`N` 小於 1 只有直接呼叫 resolver 才碰得到，CLI 會先擋），經 `SafariBridge.entryLabel` 寫成 `window 3 tab 1 (window id 4711): …`；以及 `pickNativeTarget` 在該 profile 沒有任何視窗時列出其他視窗的 `(profile: "X")` 清單，寫成 `window 2 (window id 303) [Work]: …`（沒有 profile 的視窗寫 `[(no profile)]`，任何 `--profile` 都選不到它；#374 起 id 註記排在方括號的 profile 之前，因為 profile 是從視窗名稱解出來的，沒有 profile 前綴的視窗就是頁面標題，內容不受控）。兩者共用 `windowIDNote`（沒有 id 的記錄寫 `(no window id)`；`checkWindowID` 也用這個拼法），編號仍是 Safari 的（document-listing「Discovery aid」不變）。miss 翻譯的範圍是 target 自帶的 profile，沒有時用呼叫端另外傳的 `profile:`（`runTargetedAppleScript(…, profile:)`；`get url`／`get title`／`get source`、`dispatchJS`（`--window N` 類 target） 都傳，verify r2 A；#353 起 `close`、`pdf`、`screenshot`、native `upload` 解析之後的每一步也傳（`closeResolvedTab`、`readCaptureGeometry`、`bringResolvedTabForward`、`translatingWindowLevelMarkers`）；`getCurrentText` 也收 profile 並往下傳，只為了與另外三個讀取函式一致，CLI 沒有呼叫端傳 profile 給它，`get text` 行為不變，r3）；`get text` 指令拿到 `concreteTarget` 降成位置的 target 又不傳 profile 的仍是全部 profile（#368）。**還沒傳 profile 的**（spec 例外清單有列）：視窗 id 讀不到、只能以位置指稱時，native `upload` 的讀取與點擊、`screenshot` 的兩段位置式讀取（以 id 指稱時 #353 已改成帶 profile）。`doJavaScriptLarge` 的後續讀取（長度、分塊、清除；`snapshot` 用到）原本也在這裡，#372 已修：有 `profile:` 而 target 是位置式（`.frontWindow`、`.windowIndex`、`.windowTab`）時，進入點以 `resolveToConcreteTarget` 解析一次，存放與之後每一趟都用這個結果，存放不再另外傳 profile（再傳一次，沒有視窗 id 的紀錄會把 Safari 的編號當成 profile 的序號再數一次）；miss 訊息因此寫的是解析出來的 `window id W`，不是使用者打的 `--window N`（紀錄沒有視窗 id 時解析結果仍是位置，miss 寫的是 Safari 自己的視窗編號，清單列出所有 profile 的分頁）。miss 行重複的是交給翻譯的 target：使用者打的（`--window N --profile P` 是 profile 序號）；視窗層級的指令（#353）則是解析的結果：`window id W`、`window id W tab T`，或 #354 的 `window N (window id W at command start)`，只有維持位置的情況才是 Safari 編號。視窗 id 的目標（不是從 `--window N` 釘來的）在 `--profile` 下找不到時，pattern 以 ` (profile: "P")` 結尾、列出該 profile 的視窗（`windowIDMiss`；視窗還在、屬於該 profile 而分頁不在時列該視窗的分頁）。`pickNativeTargetCore` 要知道是否被 profile 縮小，所以由 `pickNativeTarget` 傳 `scope`。標籤在 producer 建好，因為 daemon 印的是 payload（同 #227）；`URLText.redactURL(` 仍留在各 producer 讀 `.url` 的那一行，`URLTextTests` 的處數不變。`targetingHint` 依 pattern 選提示種類（`SafariBrowserError.profileMissPrefix`、`window `／`document ` 前綴、否則當 URL；使用者的 `--url` 文字若剛好以這些開頭也會拿到那種提示），再以 `listingWindowIDs` 讀**每列 `: ` 之前的標籤**（不讀 URL）分成 `.named`／`.missing`／`.mixed`／`.none`：有 id 的條目指向 `--window-id W`，條目有分頁編號時才加 `--tab-in-window M`；`(no window id)` 的條目用 `--window N` 不加 `--profile`；混合清單兩種都講（`checkWindowID` 的 `window id W` 也算有 id）。`(profile: "X")` 的提示由 `profileMissHint` 依清單組句（`wrapHint` 換行，`(no window id)`／`[(no profile)]` 不拆行）：整列以錨定的 regex 判斷有沒有 id（不在第一個 `: ` 切，profile 名稱可能含 `: `；#374：只讀方括號之前、由工具以數字寫出的 `window N (window id W) [`／`window N (no window id) [`，不讀 profile 文字，也不用 `.`），有條目帶 id 才給 `--window-id W`，都沒有就只給不加 `--profile` 的 `--window N`；`[(no profile)]` 由 producer 以 `SafariBrowserError.noProfileLabel` 組出。清單為空或只有註記時，位置式與 URL 的提示都不說各列有座標、不叫人抄編號。**例外**：`candidateSummary`（以序號標，`--window N` 在 `--profile` 下正好吃序號）、`checkWindowID` 與 `--window-id W --tab-in-window M` 分頁越界（有 id 的以 id 標）、`ambiguousWindowMatch`（維護者決定不在 #362 範圍，#370）、#368 的位置式翻譯、上面那些還沒傳 profile 的呼叫端（#353）、`--first-match` 沒有匹配時的清單（到不了）、清單為空或只有註記。不帶 `--profile` 時刻意改變的有五項：清單為空或只有註記的位置式 miss、同樣情形的 URL miss（`UnprofiledMissGoldenTests` 第四個測試釘住新文字，它在 ef8cdf7 上會失敗）、重新列舉失敗的 miss、重新列舉時被取消改成丟 `CancellationError`、`--url` 文字以 `(profile: "` 開頭時拿到 profile miss 的提示；其餘逐字不變（同一個檔案的前三個測試在 ef8cdf7 上也通過）。#371 之後位置式提示只在條目有分頁編號時才提 `--tab-in-window M`：沒有視窗 id 的清單（`.none`）裡，條目都帶分頁編號時文字不變；條目都只有視窗（視窗編號越界的 `candidateSummary`、不帶 `--profile` 的 `--document N` 越界）時改說「each entry above names a window, not a tab」並只給 `--window N`（`--document` 的 miss 另外保留 `--document N` 的說明）；清單為空或只有註記時，pattern 只有視窗（`window 4`）就只給 `--window N`。`tabs` 不收 `--tab-in-window`，`tabs --window N` 的 miss 因此不再提它。`UnprofiledMissGoldenTests` 第三個測試（`--document N` 越界）的提示文字因此刻意改了，不再與 ef8cdf7 相同；前兩個仍相同。`--profile` 下沒有分頁可列的清單不再傳空陣列（#373；空清單會印 `(no Safari documents are currently open)`，沒人查證過）：列 profile 分頁的清單（第 1、2、3、5 項與第 8 項視窗不見時）在 profile 有視窗但都沒有分頁時是一則 `(no window of profile "P" has a tab)`（`SafariBridge.noTabNote`），miss 翻譯改用 `listAllWindows()` 的結果分辨「沒有視窗」與「視窗沒有分頁」，只有列舉裡沒有該 profile 的視窗才印 `(no window of profile "P" is open)`；列單一視窗分頁的清單（第 4 項、`--window-id W --tab-in-window M` 越界、第 8 項視窗還在時）在該視窗沒有分頁時是 `(the window has no tabs)`。兩者都由 `orNote` 在 producer 組出，以 `(` 開頭，提示沿用「清單沒有條目」那一種。不帶 `--profile` 時空清單不變（單一視窗沒有分頁而其他視窗有分頁時仍印 `(no Safari documents are currently open)`）。miss 翻譯裡重新列舉失敗時不再當成「沒有東西開著」：清單只有一則 `enumerationFailureNote`（`(the open tabs could not be listed: AppleScript error -1712; …)`，只寫錯誤種類與代碼，不寫錯誤原文，原文可能含 URL），提示不再說各列有座標；`CancellationError` 原樣丟出。`tabs` 的關閉視窗檢查改以 resolver 解析出的 `resolved.windowID` 為準（不是使用者打的旗標），`--window N` 也走同一條：讀分頁時只有 -1719／-1728 或讀到空才重新列舉檢查，其他讀取錯誤原樣丟出（`--window-id` 也是；#352 原本任何錯誤都重新列舉），視窗不在就 `documentNotFound`（pattern 寫 id 與使用者給的旗標，`window id W (--profile "P"), closed during the command`；`--window-id` 維持 `checkWindowID` 的 pattern）；沒讀到 id 時（視窗不在、1 秒的 id 讀取沒回應、或 `--profile` 下記錄沒有 id）重新解析使用者打的目標，找得到就照丟讀取的錯誤或空結果。讀取失敗後重新列舉也失敗時丟**原本的讀取錯誤**（取消仍是取消）；讀到空時沒有讀取錯誤，列舉錯誤照丟。無旗標且沒有視窗仍是 exit 0；`tabs --window N` 在視窗不存在時是 miss（main 上沒有視窗時 exit 0、有其他視窗時是原始 -1719）。
- **Window-level UI ops**（`tabs` / `tab` / `open --new-tab`）只接受 `--window`、`--window-id`、`--profile`；`open --new-window` 不接受任何目標旗標
- **Window-only primitives**（`close` / `screenshot` / `pdf` / `upload --native` / `upload --allow-hid`）**接受完整 TargetOptions**（#26）— 透過 `SafariBridge.resolveNativeTarget` 把 `--url` / `--tab` / `--document` 映射到具體的視窗（序號與 id）與視窗內的分頁；`pdf`、native `upload` 會先切分頁、把視窗拉到前面再用選單與面板（都不送按鍵，#101、#102），`close` 與 `screenshot` 不切
- **視窗層級的指令以視窗 id 動作（#353，修 #348）**：`close`、`pdf`、`screenshot`、`upload` 的 native 路徑，以及 `open` 帶出既有分頁，解析之後每一段 AppleScript 都以 `window id W` 指稱目標視窗，不再出現 `window N`；Safari 的 `front window` 只出現在「`id of front window` 不是 `W` 就停」的檢查裡。決定用 id 還是位置只有一處：`SafariBridge.actingWindow(for:named:profile:)`，回 `ActingWindow.id(W)` 或 `.position(N)`。
  - **維持位置的兩種情況（封閉列舉，不得類推）**：(1) 沒有任何目標旗標、也沒有 `--profile`（只開一個視窗時才會走到，#287）；(2) 沒有 id 可用：`--window N` 在開頭釘不住（#354 的 note 已印出；即使之後 `resolveNativeTarget` 自己讀到 id 也整段用位置），或列舉紀錄沒有視窗 id。此時送出同樣的腳本、同樣的檢查，只是寫 `window N`；例外只有三個（封閉列舉）：native `upload` 的讀取與點擊不做「在指名分頁上執行的步驟」的三項檢查、dialog 腳本是 #353 之前的文字；`screenshot` 是之前的兩段讀取，頁面步驟則在 Accessibility 找到的那個視窗上執行（`CaptureTarget.settled(on:)`：編號就是 Safari 的 id；每一步重新查位置的話，中間有視窗被拉到前面就會量到、捲到別的視窗。列舉紀錄沒有 id 時才維持位置）；`pdf` 的匯出腳本以位置指稱時沒有自己的存在檢查，視窗不見時以 Safari 自己的錯誤結束，不是 `documentNotFound`。使用者輸入的 `--window-id` 一律是 `.id(W)`，不看列舉紀錄有沒有 id。
  - **每個目標旗標都算目標（#353 verify 第二輪）**：`--url`、`--url-exact`、`--url-endswith`、`--url-regex`、`--window`、`--window-id`、`--tab`、`--document`，以及單獨的 `--profile`。`screenshot` 以前不把 `--profile`（單獨）與後三個 URL 旗標當成目標，截的是最前面的視窗（#233 第 2 項）；現在 `resolveCaptureTarget` 以 `TargetOptions.hasExplicitTarget || profile` 判定，先解析（沒有匹配、多個匹配、profile 沒有視窗都在讀任何 geometry 之前失敗），截解析到的視窗。有目標旗標的截圖一律需要 Accessibility（`getWindowIDViaAX` 的第一行），這四個旗標因此在沒有 Accessibility 時從「截最前面的視窗」變成失敗；沒有任何旗標的 `screenshot` 不受影響。spec 的「Hidden window capture」寫的後備仍是 #382。**不要再把哪個旗標改回「驗過但忽略」**：第一輪修正在封存之後把解析整個拿掉，旗標打錯時截到別的 profile 的視窗並以 0 結束。
  - **在指名分頁上執行的步驟做三項檢查**（`AnchoredStepChecks`／`anchoredStepStatements(windowID:tab:checks:)`）：`screenshot` 的頁面步驟（`runPageJS`、`restoreScroll`、`getElementBoundsInViewport(stepChecks:)`）與 native `upload` 的讀取（`getCurrentURL(stepChecks:)`；點擊在 worker 裡，它的第一個 Safari 區塊做同樣的檢查），在同一段腳本、動作之前依序檢查：(1) 視窗在那個位置還有分頁（`SB_TAB_GONE` 9003 → `documentNotFound`；**順序不能換**：分頁數少於 T 時位置 T 既不存在也不是目前分頁，先查目前分頁就永遠報成「不再是目前分頁」）；(2) 仍是目前分頁（9001）；(3) 以網址找到的分頁通過網址檢查（9001；`stepChecks(for:named:firstMatch:)` 直接用 `tabGuardClause`，與第一個動作**同一條規則**，見下面「以網址比對的目標」；沒有讀到要比的網址時拒絕而不是不檢查）。第 (3) 項是分辨「原本的分頁」與「它關掉之後補上同一位置並成為目前分頁的鄰居」的唯一依據，網址完全相同（或前 2,000 字相同）的兩個分頁仍分不出來；位置是指令手上唯一的座標（#188），指名分頁左邊的分頁被關掉時步驟同樣不執行（位置 T 不在是 miss，否則是指名分頁的錯誤）；以位置指名的分頁（`--tab`、`--document`、`--tab-in-window`）沒有第 (3) 項，鄰居補位時步驟會在鄰居上執行（已知邊界，與 #180 的 `js` 相同）。`js`／`wait`／`save-pdf` 的 anchored 腳本不帶 `stepChecks`，文字與之前逐字相同。
  - **`close`**：一段腳本（`closeTabScript`／`closeResolvedTab`），有分頁時 `close tab T of window id W`（取 `anchorTabIndex`，即使它是目前分頁），沒有時關那個視窗的目前分頁；**不切換分頁**，關背景分頁不改變使用者正在看的分頁。#93 的零分頁檢查保留。
  - **以網址比對的目標在動手前重新確認**（`tabGuardClause`）：`--url`／`--url-exact`／`--url-endswith` 要兩件都成立：仍符合使用者給的條件（#79 的 `urlGuardClause`，區分大小寫），而且還是解析時讀到的那一頁（`sameButForTheFragmentClause`，`#` 後面可以不同，因為頁面會自己寫）。**只看條件不夠**：比對當時還在載入的鄰居，補上位置時可能剛好符合。有 `--first-match` 時（好幾個分頁都符合）、`--url-regex`（AppleScript 沒有正規表示式）、以及視窗以位置指稱時（那個位置可能是別的視窗），比對整個讀到的網址（`ResolvedWindowTarget.address`，超過 2,000 字元比對前 2,000 字元）；`open` 比對要開的網址。比對與動作在同一段腳本。不過就以 `targetChangedBeforeActing(expected:stage:)` 失敗；`stage`（`TargetChangeStage`）記錄當時已經做了什麼，訊息照實寫：`.beforeAnyAction` 說什麼都沒做，`.afterTabSwitch`（`upload` 的讀取與 worker 的第一個 Safari 區塊）說分頁腳本已經跑過（分頁若不是目前分頁就已被設成目前分頁）、沒有點檔案欄位。**不重新解析、不重試**（與 #79 的 JavaScript 派送不同：這裡的動作是關分頁或送按鍵）。`--tab`／`--document`／`--tab-in-window` 是位置，不比對。**不要讓第一個動作與後續步驟各用一條規則**：第四輪驗證前是那樣，`close --first-match` 會關掉補位的鄰居，頁面自己改網址又會讓 upload 停下。
  - **視窗不見**：經 `runTargetedAppleScript` 的步驟直接得到 `documentNotFound`；`pdf` 的匯出腳本與 `upload` 的 dialog 腳本不經它（直接交給 `osascript`），所以開頭自己檢查 `exists window id W`，不在就以 `SB_WINDOW_GONE`（9002）結束；解析指名的分頁不在時（視窗的分頁數少於那個位置）以 `SB_TAB_GONE`（9003）結束（`tabGoneCheck`，`bringTabForwardStatements` 的第一行）。`translatingWindowLevelMarkers` 把 9002／9003 轉成同一種錯誤（共用 `notFoundError(for:profile:windowLevel:)`；`windowLevel: true` 只由視窗層級的指令傳，它決定 `--profile` 下視窗 id 目標的 miss 列不列該 profile 的視窗，其他指令如 `get url --window-id W --profile P` 維持一則 note）、9001 轉成 `targetChangedBeforeActing`，**只看錯誤結尾的編號（`appleScriptErrorCode`），不看文字**：System Events 的錯誤文字可能帶視窗名稱，也就是網頁標題（#218）。對話框或儲存面板出現之後視窗才消失，是擁有者檢查（`upload`）或面板步驟（`pdf`）自己的錯誤，不是 `documentNotFound`。由 `--window N` 釘住的視窗，pattern 是 `window N (window id W at command start)`：`actedTarget(for:named:profile:)` 保留 `pinnedFrom`。`--profile` 下釘住時已檢查過歸屬，之後解析不再帶 profile（`profileStillToCheck`），整個指令只列舉一次。
  - **`pdf`**：分頁的處理都在同一段腳本（`openingScript`；存在檢查 → 分頁還在 → 取分頁 → 讀網址（只讀這一次）→ 比對網址 → 不是目前分頁才設成目前分頁 → 拉到前面 → `activate`），不再是另一個事件。腳本回答兩行：視窗 id 與讀到的網址（`ExportedPage`）；之前在最前面的 app 在那之前先問。之後全部經 Accessibility（#102，`PDFExport.swift`，共用 `PrintPanelPDF` 的步驟）：選單項目 `ExportAsPDF` 在 Safari 不在前景時是停用的（把視窗設成 `AXMain` 也沒有用），所以只有按它的那一下需要前景；按完**先把前景還回去**再回答面板，不要改成「全部做完再還」；唯一的例外是視窗在原本沒有顯示的 Space（切走之後就讀不到它，`WindowSpaces`），那時答完面板才還。還前景用 `NSRunningApplication.activate()`：把 `AXFrontmost` 設成 true 量過沒有作用，`tell application … to activate` 會動到別的 app 的 Automation 授權。面板不會替檔名加 `.pdf`（列印面板那一個會），所以名稱要自己帶。按「儲存」之前再問一次分頁網址，最多等 5 秒。`plannedExport` 做「釘住、解析、產生腳本」，`export(_:named:to:deadline:watch:controls:run:giveBack:now:wait:warn:)` 是其餘全部步驟，對外的部分都是參數，測試執行的就是它（`PDFExportTests`）。沒有權限、視窗上有對話框、另一個 `pdf` 或 native `upload` 正在跑（共用 `FileURLClipboard` 的鎖），都在 Safari 動之前就停。按過選單而沒有看到面板時，錯誤一律說「可能還開著」。
  - **`upload` native**（#101 #169 #171）：先拿鎖（同一個使用者一次一個；`FileURLClipboard.reserve`），再由 `nativeUploadPlan` 做「釘住、解析、對指名的分頁送一段腳本（以 id、帶比對，不是目前分頁才切；`bringResolvedTabForward`）、讀網址確認目標存在」，回傳 `NativeUploadPlan`；視窗沒有 id 就停下。`runNativeUpload` 警告、把檔案 URL 放進剪貼簿、叫起一個 worker（同一個 binary 的 `__native-upload`，請求是 `NativeUploadRequest`），結束後放回剪貼簿。點擊欄位、選單「貼上」、確認按鈕都在 worker 的一支 AppleScript 裡（`NativeUploadScript.make`）。第一個 Safari 區塊在拉視窗與點擊之前檢查視窗還在、分頁還在、仍是目前分頁、網址檢查通過（`NativeUploadTargetConstraint`，用 Swift 比，和 `guardClause` 對同一組網址要有同樣的答案）；不過就以 9001／9002／9003 結束，那時還沒有面板。**成敗只由頁面決定**：欄位收到 `input`／`change` 時留下的憑證（`initializeJS`）是唯一的證據；點了欄位之後，任何錯誤要回報之前都先再問頁面約一秒（`lastLookAtUpload`；面板還看得到也繼續問，它可能正在關），按下確認之後不再看焦點與剪貼簿。面板、焦點、剪貼簿只決定還能不能按、錯誤怎麼寫。不要加回「面板關了才算成功」或用視窗標題認視窗：頁面會改標題。Safari 的視窗、面板與按鈕一律經 `NativeUploadPanelReader` 直接讀（#169），**不要改回問 System Events**：每一問 70 到 160 ms，一次上傳要問五十次左右；只有「編輯」選單還經過它。`press` 不可放到 `BoundedAXWorker` 上：逾時後才開始的按下會發生在回報「沒有按」之後。時間到是 9004，和看門狗的逾時同一個錯誤。父程序結束時 worker 立刻結束。`runNativeUpload(_:file:turn:ensureLive:runRequest:warn:)` 的對外相依是參數，測試執行的就是這個函式。
  - **`screenshot`**：以 id 時「確認存在」與「讀 bounds 與名稱」合成一段（`readCaptureGeometry`，腳本是 #363 的 `windowBoundsAndNameScript(windowReference:)`，回 list、以 source form 讀，名稱裡沒有任何字元是分隔符）；之後在 Accessibility 清單以 id 找視窗（`listedWindow`，`_AXUIElementGetWindow` 的編號等於 AppleScript 的視窗 id，2026-12-29 在三個視窗上比過；#391），清單沒有那個編號就報 `windowNotListedByAccessibility`，不拍別的；Safari 沒給 id 時才用 bounds 加標題。目標是分頁時，拍之前以同一組檢查再看一次（`checkBeforeCapture`）。`--full`／`--element` 的頁面步驟（讀尺寸、捲動與還原、讀元素位置）在解析固定下來的文件上執行（`pageTarget(for:named:profile:)`：視窗目標是 `document of window id W`，分頁目標是 `.anchoredCurrentTab`），不重新解析旗標；`pageStep(_:capture:_:)` 依錯誤結尾的編號分辨兩種失敗：9001（分頁不再是目前分頁，或不再通過網址檢查）是 `anchoredTargetChanged`，9003／-1728／-1719（視窗不在，或那個位置沒有分頁）是解析出的目標的 `documentNotFound`；`run()` 不直接呼叫 `doJavaScript`，頁面步驟一律經 `runPageJS`／`restoreScroll`（還原失敗在 stderr 說一句、不失敗）／`readElementBounds`（元素位置讀取，帶 `stepChecks`），測試執行的就是這些函式；視窗目標的步驟不帶 profile（避免再列舉一次），所以 `--profile` 之下它的 miss 會由 `pageStep` 帶著 profile 重新表述，與指令的其他步驟一致；`run()` 從 `captureWindow(session:trusted:resolve:)` 開始，測試以 `resolve` 取代 Accessibility。`open` 的 Space 判斷以視窗 id 問視窗伺服器（#473）。
  - **`open` 帶出既有分頁**：`TabMatch` 帶視窗的 id；要切分頁或把視窗拉到前面時都是一段腳本（`focusExistingScript(window:tab:url:raise:)`，經 `SafariBridge.reveal`）：分頁還在、比對網址、不是目前分頁才切，有 `--foreground` 時最後才拉視窗與 `activate`。先切分頁再拉到前面；「已把視窗拉到前面」的警告在動作成功之後才寫。不帶 `--foreground` 的 `useExistingTab`、別的 Space 的 `.crossSpaceTabSwitch` 走同一段腳本，只是不拉視窗。比對不過就是 `targetChangedBeforeActing`，分頁或視窗不在就是 `documentNotFound`，都不改開新分頁。列舉沒有給 id 時同樣的腳本以位置指稱。Space 由 `shownSpaces`／`windowSpaces` 兩個 TaskLocal 給，測試替換它們。
  - **測試只到腳本邊界**：沒有測試執行 `osascript`、System Events、`screencapture` 或 Accessibility。`WindowLevelFakeSafari` 會套用關分頁／切分頁／拉視窗並依腳本裡的網址比對決定報錯（`considering case` 之外不分大小寫，與 AppleScript 相同）；測試執行正式程式的函式（`runNativeUpload`、`captureWindow`、`focusExistingTab`），不重建接線；`pdf` 測到計畫與腳本文字為止，`upload` 另外把腳本的片段換掉對外的讀取後真的執行（`NativeUploadScriptTests`、`NativeUploadReadinessTests`），並用真的 WebKit 測頁面那一段。「最前面不是 W 就不送按鍵」寫在 AppleScript 裡，只有腳本形狀的檢查；真機驗收項目在 #353 的 Diagnosis。
- **Multi-match fail-closed**（#26）：`--url plaud` 比對到 >1 個 window 會丟 `ambiguousWindowMatch` 並列出所有 match 要求更具體 substring；first-match 不是 valid behavior（silent-wrong-target 是 automation 的 nightmare）
- **Screenshot 不 tab-switch**（#26）：`pdf` 與 native `upload` 會切分頁（`close` 原地關閉，不切，#494、#353），但 screenshot 刻意不切 tab — 因為 screenshot 是觀察性的，切 tab 破壞非干擾契約。URL 指向 **background tab** 時，screenshot **fail-closed 拒絕**（`.backgroundTabNotCapturable`，Exit 1），印出 actionable stderr 訊息（指示先手動切到該 tab：Safari 點該 tab 或 `safari-browser tab N --window M`，或改用 document-scoped 的 `snapshot --url` / `get source --url` 讀 DOM content 而非 visible pixels）—— 因為 window-level 像素截圖無法 render 非當前 tab。**此拒絕是刻意的非干擾設計**（不偷偷切 tab、也不截到「錯的當前 tab」誤導 caller）。⚠ 錯誤訊息只在 stderr：**不要 `2>/dev/null` 抑制** screenshot，否則 designed refusal 退化成裸 `Exit code 1` 無法診斷（#68 doc-reconcile：先前本行誤述為「截當前 tab」，與實作 drift）。
- **`pdf` / `upload --native` 的 targeting flag 會 briefly raise 目標 window + 必要時 switch tab**（#23 verify R4 + #26）— 因為兩者用的選單都作用在 front window，raise 和 tab-switch 都是操作的一部分
- **`screenshot`（R7 C）全路徑使用 AXUIElement private SPI**（`_AXUIElementGetWindow`）：`--window N` / `--url` / `--document` 等所有有 flag 的 path 都走 AX 當 `AXIsProcessTrusted()` 為 true，可讀 hidden / background window bounds **不 raise**。預設 `screenshot`（無 flag）AX 可用時走 AX，不可用時回退 legacy CG name-match。`--full` mode 下 bounds read/write 也走 AX（`kAXPositionAttribute` / `kAXSizeAttribute`）同一個 AX element，消除 R6 cross-API mismatch。
- 不想授權 Accessibility → 改用 document-scoped 命令（`snapshot --url`, `get text --url`, `get source --url`）讀 DOM content 不需要 CG window ID。
- **Upload 路由**（#26 更新 #23 的 split path）：
  - Explicit `--js` → JS DataTransfer（受 10 MB 硬上限限制 from #24）
  - `--js --frame <css>`（#396）→ 欄位在同源 iframe 裡；frame 與欄位都要恰好一個，否則在傳檔案之前報錯（`UploadFrameFailure`）；檔案以 frame 自己的 `File`／`DataTransfer` 建立，送 `input` 與 `change` 之後不再讀欄位（頁面可能已經清空它）。分段放在這次呼叫自己的 `ResultSlot`，槽也記住欄位本身：頁面或欄位在傳輸中被換掉就失敗。頂層路徑刻意不變（第一個符合的、只送 `change`）。`make test-upload-frame-webkit` 用離屏 WKWebView 跑同一份腳本
  - Explicit `--native` / `--allow-hid` → native file dialog 走 resolver
  - 無 flag → JS，不看 Accessibility，也不問（#494）；超過 10 MB 在碰 Safari 之前失敗，錯誤指向 `--native`
  - `--url plaud` 搭配 11 MB 檔案要 `--native`；它會到前景並使用剪貼簿，agent 要先問人
- **Wait breaking change**（#23）：原本的 `wait --url <pattern>` 改為 `wait --for-url <pattern>`，因為 `--url` 現在是 targeting flag
- **`js` 的位置式目標在命令邊界 anchor**（#180）：`resolveToConcreteTarget` 只把 `.urlMatch` / `.documentIndex` 收斂成 `.resolvedTab`，而 `resolveScriptTarget` 只對已收斂的目標走捷徑——所以 `--window N --tab-in-window M` / `--window N` / 無 flag 的 `js` 過去**每一步**都重跑 resolver（`.windowTab` 每步一次完整列舉，六步六次，109 個分頁要 20 秒）。`JSCommand` 現在改走 `resolveToAnchoredTarget`，兩種收斂結果語意不同：
  - `--window N --tab-in-window M` → 收斂成 `.resolvedTab(rematch: nil)`（#255：無 `--profile` 時先用 `readTabAnchor` 一次小查詢讀「視窗 id 與分頁數」，分頁在範圍內就直接錨定、不列舉；視窗或分頁不存在、查詢失敗、或帶 `--profile`〔視窗序號只在該 profile 內計數〕時退回一次完整列舉，錯誤訊息與 #87 / #97 逐字相同）：視窗以穩定 id 固定、分頁維持**位置語意**（與 #79 寫明的「顯式 `--window` / `--tab-in-window` 維持 positional」一致）。**沒有**每步的身分檢查：指令中途左邊分頁被關掉，序號 M 會指向下一個分頁——這與 #180 之前每步依位置重新解析的結果相同，不是退化，但也沒有被修到（verify R3）。失敗路徑仍會先付一次全列舉再由 `anchoredFailure` 改寫錯誤。
  - 無 flag / `--window N` → 一個 `readWindowAnchor` round-trip 收斂成 `.anchoredCurrentTab(windowID:tabInWindow:profile:)`，**每一步在同一段 AppleScript 內檢查該序號仍是那個視窗的 current tab**（`dispatchJS`），否則以 `SB_TARGET_CHANGED` 失敗。檢查與 `do JavaScript` 仍是兩個 Apple event、不是原子操作：變化剛好落在同一步的檢查與派送之間時偵測不到（verify R3）。verify R2（Codex HIGH）證實只固定「視窗 id + 序號」時，左邊分頁被關掉會讓序號安靜地指向下一個分頁；發生在兩步之間的左邊關分頁、拖曳重排、使用者切分頁都 fail-closed。已知仍擋不住的一種：錨定的分頁本身被關、右邊分頁補上同一序號並成為 current——這在 #180 之前同樣會安靜地跑在那個分頁上，沒有退化。
  - anchor 腳本先讀出 `_id` 再以 `window id _id` 讀 current tab（兩次 z-order 查詢可能讀到不同視窗，R2）；`--profile` + 視窗層級目標直接以 resolved window id 讀 anchor。
  - 拿不到 anchor（0-tab window、無視窗）就原樣退回位置式目標，#87 / #97 的錯誤路徑逐字不變。anchor 後分頁中途改變，一律改報 `anchoredTargetChanged`（`JSCommand.anchoredFailure`），**不**走 `documentNotFound`——後者列出所有 profile 的全部分頁；`.anchoredCurrentTab` 在 `runTargetedAppleScript` 直接略過該翻譯，失敗路徑不付那次全列舉。
  - **`resolveToConcreteTarget` 的契約刻意不動**——它不讀目前分頁；`resolveProfileScoped` 的呼叫端把它的結果交給不帶 `profile:` 的 bridge 方法。視窗層級的解析有 id 就回 `.windowID`（#351／#305：回 `.windowIndex` 等於丟掉列舉讀到的 id，之後的 Apple event 依位置再查一次），只有紀錄沒有 id（Safari 對 id 回 `missing value`，或零分頁視窗讀不到 id）時才回 `.windowIndex`。
  - `listAllWindowsScript` 每視窗先讀視窗名稱、再讀目前分頁序號與分頁，最後再讀一次名稱與目前分頁序號（#364、#537）：名稱含目前分頁的標題，其中一個兩次不同就是途中換了標題、換到別的分頁或分頁被拖走，整個視窗重讀，最多三次；profile 由名稱去掉標題得到。分頁讀 `URL of every tab` / `name of every tab`，再讀一次 URL 比對（`considering case`；常見 3 個、最壞 6 個 Apple event 才退回逐分頁；A→B→A 在兩次讀之間來回的變化偵測不到），同數量的關開分頁或拖曳才不會把 URL 配到別的分頁標題；兩次都不穩才退回逐分頁讀。結構由 `WindowEnumerationBatchingTests` 與 `ZeroTabWindowGuardTests` 一起 pin。
  - **列舉回傳 AppleScript list，以 source form 讀回**（#355）：`listAllWindowsScript` 每個視窗一筆 `{w, winID, winName, currentIdx, urls, names}`（`urls` / `names` 就是整批讀回的 list，原樣放入；0 分頁視窗 `{w, winID, winName, 0, {}, {}}`；沒有視窗 `{}`）。以前以 GS/RS 串接文字，真機的標題與視窗名稱保留這兩個字元，網頁能偽造列、profile 與 window id。stateless 以 `osascript -s s` 執行（`SafariBridge.runAppleScriptSourceForm`）；daemon 以 `applescript.execute` 的 `resultForm: "sourceForm"`，或 `exec.runScript` 的 `DaemonRequestContext.appleScriptSourceFormRunner`（`DaemonDispatch.withInProcessRunners` 與文字 runner 一起裝），把 descriptor 轉成同一種文字（`AppleScriptSourceForm.render`，在 `CompileCache` 的 main actor 上）。source form 只跳脫 `"` 與 `\`，其餘字元原樣；孤立代理照 osascript 的規則（在 `"` / `\` 處分段、每段截在第一個孤立代理）；Safari 把標題截在 1000 個 UTF-16 單位、會切開代理對，所以這在真機上會發生（v2.9.0 因此整個列舉在那裡被截斷）。`render` 直接讀 descriptor 的 `utxt` 位元組，不可經過 `stringValue` 的 Swift `String`（其 `utf16` 檢視已把孤立代理換成 U+FFFD）。`AppleScriptSourceForm.parse` 以 UTF-8 位元組掃描（不可用 `Character`：`"` 後接組合字元會黏成一個字素）。`decodeWindowEnumeration` 失敗即關閉（`windowEnumerationCorrupt`，原因只寫位置、數量與型別）：空字串不是「沒有視窗」（list 的 `stringValue` 是 nil）；重複的 window id 也失敗（列舉途中提起視窗會讀到兩次）。目前分頁索引大於分頁數（讀取途中開了新分頁）**不**失敗：該視窗沒有目前分頁，`currentTabIndex` 為 0（不可為 1：解析器以 `currentTabIndex == tab` 決定是否切換分頁）；有分頁而索引小於 1 仍失敗。錯誤建議依 `WindowEnumerationProblem` 分三種（重複 id：再跑一次；id 是實數：說明 2^29 上限、不建議重跑；其他：再跑、一直失敗才回報）。daemon 在握手的 `protocol.capabilities` 宣告 `"sourceForm"`（`DaemonProtocol.serverCapabilities`）；source form 請求（`executeAppleScriptViaDaemon(sourceForm: true)`）與 `ExecCommand.runViaDaemon` 的 `exec.runScript` 以 `requiredCapability: .sourceForm` 送出，沒有宣告的 daemon（#355 之前、沒有 stamp 或 #304 之前的已安裝 release 而通過握手，#320）在送出前就得到 `missingCapability`，fallback 行指向 `safari-browser daemon stop` 再 `safari-browser daemon start`（不會自動啟動），改走 stateless／逐步執行；`exec` 逐步執行時，每個要列舉的步驟自己再印一行。送出之後不重跑：宣告了能力的 daemon 回空字串時交給解碼器、失敗。profile 是視窗名稱扣掉目前分頁標題之後剩下的部分（#364，`UrlMatcher.profile(ofWindowNamed:currentTabTitle:)`）：名稱等於標題就是沒有 profile，名稱以 ` — `＋標題結尾時前段就是 profile；以 Unicode scalar 比對，標題以組合字元開頭也不影響。兩者對不上時（讀取之間標題變了，或被 Safari 截斷）：標題含 ` — ` 就當成沒有 profile，其餘照舊取第一個分隔字串之前。**`parseProfile` 只看名稱，不要單獨拿來決定視窗屬於誰**（頁面標題可以冒充）。只裝了 `appleScriptRunner` 的假 Safari 也會被問到列舉，回 `FakeEnumeration.sourceForm(...)`；格式再變只改 `Tests/SafariBrowserTests/FakeEnumeration.swift`。對照真 `osascript` 的測試：`AppleScriptSourceFormRenderTests`、`WindowEnumerationTransportTests`、`FakeEnumerationTests`。量測：openspec change `structured-window-enumeration` 的 design.md。
  - Safari 的 AppleScript 沒有穩定的分頁 id；上述檢查都是以位置與 current 狀態近似身分。以頁面 JS 環境內的 token 做真正的身分檢查另案追蹤（見 #180 verify R3 開出的 follow-up）。
  - **`js` 的成功路徑是一次 `do JavaScript`**（#255；結果在 131072 單位以內；更大的結果另加讀取與 cleanup。原本七次 osascript：列舉、讀網址、preset、執行、讀長度、讀結果、cleanup）。包裝（`JSWrapper.inlineExpression` / `inlineStatement`）直接回傳帶 `SB1:` 前綴的字串（`OK:<len>:<payload>` / `ERR:<message>` / `BIG:<len>:<key>`），一般結果不再經頁面；讀網址併進同一段 AppleScript（`SafariBridge.jsDispatchScript`，`doJavaScript(captureURL:)` 回 `URL GS 結果`，`JSWrapper.splitCapturedURL`），而且排在**防護之前**，讓防護與 `do JavaScript` 相鄰。真機實測（自建 localhost fixture、117 個分頁、負載 15–35、交錯執行、中位數）：`--window N --tab-in-window M` 0.286 s（`main` 1.43 s、#189 之前 28.4 s），`--url` 0.85 s（`main` 1.76 s，各六次；剩下的是 `--url` 必需的那一次列舉約 0.57 s）。
  - **回覆怎麼讀**（`JSWrapper.parseInline`）：逐一比對 **Unicode scalar**，不可用 `Character`——payload 開頭是組合字元（U+FE0F、U+0301、ZWJ）時會與前面的 `:` 黏成同一個字素簇，抵達的回覆就被讀成「沒回覆」，而「沒回覆」在兩種形式都試的情況下會觸發另一種形式的重跑。`OK` 回覆以 **U+001E 結尾標記**收尾並宣告長度，payload 的 UTF-16 長度必須精確相等，否則（含缺標記）是 `.damaged`：不當成值、也不重跑。標記不是空白，所以 runner 剝結尾換行（連結果自己的最後一個換行一起剝掉、還有 CRLF 的怪癖，真機實測）與 daemon 路徑 trim 所有結尾空白（真機量過：daemon 模式下 `main` 把 `'a  '` 印成 `a`）都碰不到結果本身；值再丟掉**一個**結尾換行，維持 `js` 一向印出的位元組（`droppingOneTrailingNewline`）。孤立 surrogate 由包裝先 `toWellFormed()` 換成 U+FFFD（osascript 會靜默丟掉它，真機實測；內嵌與 `BIG` 路徑都一樣；沒有 `toWellFormed` 的 Safari 會因此得到 `.damaged`）。結果超過 `inlineResultLimit`（131072 個 UTF-16 單位）時由頁面存進自己命名的槽並回 `BIG:<len>:<key>`，由 `ResultSlot` 的分塊讀取接手（見下一條）。#256 的版本（一次普通讀取，失敗才分塊）在真機量過 8 種 ASCII 長度（1,000 至 1,048,576，含 131071／131072／131073 邊界）、恰為 131072 單位的 CJK 與 emoji（仍走內嵌），以及 131073 至 600,000 單位的 CJK、emoji、NFD 文字（走 `BIG`），輸出與 `main` 逐位元組一致；**改成每次都分塊讀取之後，這些尚未在真機重量**（#190 的 PR 列為待驗收）。`--large` / `--output` 共用便宜的錨定，結果通道見下一條。
  - **頁面沒有回應不算成功**（#569；`PageAnswer`）：程式碼在頁面裡丟出錯誤、或分頁還在載入時，Safari 都只回空字串。會改頁面的指令用 `SafariBridge.act`（要讀回答）或 `carryOut`（沒有東西要回答）；讀值的用 `answer(to:)`（值一定不空）或 `value(of:)`（值可能是空的；完全沒有回答時才再問一次長度，太大就分段讀）。回答的記號逐個 scalar 比對，因為值的開頭可能是會和記號合成一個字元的重音符號。新指令不要直接用 `doJavaScript` 再只比對 `NOT_FOUND`。例外是會離開頁面的 `back`／`forward`／`reload`。`find` 的搜尋、遮擋檢查與動作也都這樣做（#570）。陣列不是文字，回答時一樣加記號：它的第一項可能以 `!` 或 `=` 開頭（#570）。分段讀（`doJavaScriptLarge` 用自己的槽時）遇到頁面丟出錯誤也是錯誤，`snapshot` 靠這一條。經 daemon 時，一次讀完的值結尾的空白仍會去掉，`get text`／`get html` 兩端都會；分段讀的不會。
  - **存進頁面的結果，每個呼叫一個槽**（#190；`ResultSlot`）：`js --large`／`--output`、`SB1:BIG`、`get text`／`get html`（帶 selector）、`snapshot` 與 `get text` 的後備、`exec` 的 `get text` 步驟，過去把結果存在固定名稱（`window.__sbResult`／`__sbResultLen` 在全部路徑，`__sbLen` 給 BIG 標記，`__sbLargeErr` 給 `--large`），同一頁面上的兩個呼叫會讀到彼此的結果。現在每個呼叫存進 `window.__sbr_<名稱> = { text, len, err, started, threw }`，結束時**盡力**刪除（成功、空結果、失敗；刪除是多一次 `do JavaScript`，只有 `doJavaScriptLarge` 自己做的槽（`js` 以外的大型結果）由讀最後一塊的腳本順便刪，回覆前面的 `+` 表示已刪，沒有 `+` 才另外送一次；錯誤被忽略，所以硬終止、取消、逾時之後、分頁已不是被定址的那個、頁面給了不合格的槽名時都不會發生），只刪自己做的槽。刪不掉的（硬終止、取消、逾時）有**有界的回收**（#193）：槽帶最後使用時間 `u`（`Date.now()`，建立時寫、每次讀取更新），任何呼叫**建立新槽時**在同一段腳本裡刪掉頁面上 `__sbr_` 開頭、值是物件、`u` 是數字且早於 600000 毫秒前的屬性（`ResultSlot.retentionMilliseconds`、`sweepExpression`；零額外往返）。沒有 `u` 的槽、非數字的 `u`、非前綴屬性一律不動（前提是頁面沒有替換 `Object.keys` 或 `String.prototype.indexOf`；替換了也只會刪到頁面自己的屬性）；時鐘讀不到時建的槽沒有 `u`，時鐘恢復後第一次讀取會補上，之後與其他槽相同（#284）；頁面時鐘讀不到（常數、拋錯、非數字）時只是不回收。限制：回收發生在**下一個**建立大型結果槽的呼叫，不是計時器，之後若沒有任何大型呼叫，孤兒留到頁面卸載。時間用頁面的 `Date.now()`，所以它不是保證：頁面把時鐘往前撥（假計時器、系統時間跳動）超過 10 分鐘，另一個呼叫建槽時會把仍在使用的槽也刪掉；停滯超過 10 分鐘的呼叫（機器睡眠）同樣。結果：`js` 的各路徑與分塊讀取回「傳輸不完整」或「頁面已被替換」（失敗關閉、不重跑程式碼）；`get text`／`get html`／`snapshot`／`exec` 這幾條自己擁有槽的路徑，若讀長度得到未設（`undefined`），多讀一次 `progressScript`：精確回 `gone`（槽在「存入」與「讀長度」之間消失：頁面被替換，或停滯後被回收）是「傳輸不完整」的錯誤、不重跑（#272）；槽還在但沒存（運算式丟了錯）是錯誤，說頁面丟了錯（丟了什麼已經讀不到，#569）；長度 `0`（真的空字串）不多讀、回空、結束碼 0。自帶槽的 `js --large` 不受影響（`#76 INVARIANT`：它自己讀進度）。真機（自己的 127.0.0.1 fixture 分頁）：`kill -9` 掉三個讀 3000 萬字元結果的行程，`main` 與本變更都留下 3 個槽；頁面時鐘撥快 700 秒後的下一個大結果 `js`，`main` 留 3、本變更 0；撥快之後才產生的 2 個孤兒保留；一個慢讀（2000 萬字元）與一個快讀同時進行都完整；掃描每次約 0.095 ms（`window` 上約 5200 個屬性）。名稱：`--large` 由 CLI 取（`ResultSlot.make()`，要在程式碼執行前預設槽、事後讀錯誤與進度）；內嵌包裝由**頁面**取並在回覆裡帶回（`SB1:BIG:<len>:<key>`），因為包裝文字若含每次不同的名稱，每個 `js` 腳本都不同，daemon 的編譯快取對最常見的指令就失效。頁面取的名稱要通過 `ResultSlot.isValid`（`__sbr_` ＋ 8–64 個 `[0-9a-z]`）才會被貼進腳本，否則是 `.invalidSlot`（不讀、不重跑）；名稱由計數器（`window.__sbn`，強制成無號整數；頁面上唯一留下的東西）、時間與亂數組成，時間與亂數在 `try` 裡、只增加長度，非 `[0-9a-z]` 丟掉，接固定尾巴，所以頁面把 `Date.now`／`Math.random` 換成常數時名稱仍合格。名稱不是祕密，也不是認證邊界：它防的是這個 CLI 的不同呼叫互相讀到對方的結果。**包裝不得在使用者的範圍裡宣告變數**：使用者的程式碼放在包裝函式裡，任何 `var` 都會遮住頁面同名的全域變數（`s`、`r`、`k`…），使用者讀到 `undefined` 而沒有錯誤。`storeScript` 把運算式當引數傳給存入函式，大型包裝的 catch 以自帶參數的小函式把丟出的值轉成文字，內嵌的命名放在自己的函式裡；`ResultSlotShadowingTests` 與 `JSWrapperTests` 守住。內嵌包裝同樣（#259）：使用者的程式碼是包裝內一個函式的引數，包裝在使用者看得到的範圍不宣告任何變數（以前宣告 `r` 與 `m`，會遮住頁面同名全域）；`ResultSlotShadowingTests` 以 a–z 全部單字母全域檢查運算式、語句、錯誤與大結果四條路。改成呼叫引數之後有一份封閉的行為變更清單（(1)(2)(5) 與括號不平衡的輸入有關，(3) 是平衡的程式碼讀取、賦值或刪除 `r` 或 `m`，(4) 記的是沒有改變的事（`arguments`）；`JSInlineProtocolTests.testWhatChangedWithTheCallArgumentShape` 釘住內嵌包裝的 (1) 到 (3)，(3) 涵蓋讀取、賦值與 `delete` 的 `r` 和 `m`；(4) 由 `ResultSlotShadowingTests.testEachFormOfJsReadsTheWrappersOwnArgumentsNotAPageGlobalOfThatName` 在四種形式釘住（#285）；(5) 刻意不列入需求，沒有被釘住）：(1) 多一個 `)`（`a), (b`）是多一個引數，兩個都執行、結果取第一個的文字，語句形式的 `}), (function(){` 也被接受並回該函式的原始碼文字；(2) 早關括號後接 `;`（`1); f(); (0`）這個輸入不再能解析（刻意構造成關掉包裝的呼叫再重開 `try` 的輸入仍能解析，所以這不是屏障）；(3) 頁面沒有定義的 `r` 或 `m` 以前讀到包裝自己 hoist 的 `undefined`，現在是錯誤，賦值寫進頁面，和在 console 裡一樣，`delete r` 與 `delete m` 以前回 `false`（指的是包裝的區域變數），現在作用在頁面的全域：頁面沒有、或有可刪除的全域時回 `true`（並刪掉它），不能刪除（腳本裡的 `var`、`let`、`const`、`class` 或 `function` 宣告）時回 `false`；(4) `arguments` 在運算式形式仍是外層函式自己的（頁面同名全域仍被遮住，與以前相同）；(5) 早關括號後接一般的逗號分隔運算式、像 (1) 的 `'A'), ('B'` 時，`js` 取第一段、`js --large` 取最後一段（`--large` 保留 `return ('' + (code))`）；`1) + (2` 兩邊結果相同，`1); f(); (0` 兩邊都失敗，早關括號後接展開（`1), ...[2], (3`）時內嵌路徑能執行、`--large` 是語法錯誤。`JSSyntaxHint` 依路徑各編譯自己的形狀（`Shape.inline`／`.large`），`JSInlineProtocolTests` 檢查兩者對一批刁鑽輸入的判定一致。每一塊回覆是 `<end>:<text>` 加 U+001E（順便刪掉槽的最後一塊前面多一個 `+`）（`ResultSlot.readScript`／`parseFrame`）：塊的邊界落在 surrogate pair 中間時提早一個單位結束；結尾標記讓 runner 與 daemon 對結尾空白的處理碰不到文字；位置、長度或結尾標記有一項不符就是錯誤，不是較短的結果（同長度的改寫偵測不到）。槽被換掉、被移除或長度不同時讀取回空，讀取端當錯誤（以前讀一個不存在的全域變數回空，被當成空塊接在結果後面，結果靜默變短）。孤立 surrogate 存入前換成 U+FFFD（沒有 `toWellFormed` 的 Safari 會因長度不符而報錯）。整體結果最後只丟**一個**結尾換行（stateless 路徑本來就是如此）；塊與塊之間的換行、daemon 對塊首尾空白的 trim 不再發生。`SB1:BIG` 一律分塊讀（131073 到 262144 單位是一塊），不再先做一次無法驗證的普通讀取，所以「output was large, used chunked read」那行警告不再出現；更大的結果是 ceil(N/262144) 次讀取，真機量到比 #256 慢 0.14 秒（262,145 單位）到 0.46 秒（1,048,576 單位）。**導頁**：網址與執行前不同就是導頁（stderr 一行、結束碼 0、沒有值）；頁面在長度讀取與第一塊之間被換掉也是（網址沒變才是「傳輸不完整」的錯誤）。`js --output` 在沒有結果可寫時**失敗並保留原檔**（以前把檔案截成零位元組、結束碼 0；真機量過 main 與 #256）。逾時後不試清除（頁面主執行緒忙，清除會再等一個逾時）。**執行證據（#257 B2 後半、#260）**：`--large`／`--output` 是唯一「存進頁面而且執行使用者程式碼」且有第二次嘗試的路徑。包裝在使用者的程式碼**之前**先在槽上標 `started`（catch 在任何可能失敗的事之前先設 `threw`），`runLargePath` 讀 `ResultSlot.progressScript` 決定：槽在、沒標記＝什麼都沒跑，試另一種形式（兩種都沒有＝語法錯誤，沒跑過）；有標記＝程式碼跑過，永遠不再送；槽不在＝頁面被換掉，網址變了是導頁，沒變（或讀不到網址）就失敗說「不知道有沒有跑」，不再執行，`--output` 的檔案不動。不認得的回答（冒號後面不是 `undefined` 也不是長度）一律讀成槽不在；只有精確的 `idle:undefined` 能讓另一種形式被送出。只送本機編得過的那一種形式（`JSSyntaxHint.formsToTry`，與一般路徑相同），兩種都編不過或超過 1,000,000 單位才兩種都試。被丟出的值不論是什麼都報成 `JavaScript error: <文字>`（與一般路徑相同的文字：`throw null` 是 `…: null`，`throw ''` 仍是錯誤）：轉成文字分三步保護且永遠得到字串；訊息在頁面裡切到 16384 單位（單次回答更長會回空，回空會被讀成沒有錯誤）；`E:` 前綴按 Unicode scalar 比對（與 `:` 融合的組合符號不會讓它消失）；讀不回訊息時以 `threw` 旗標報「丟了錯但讀不回來」。長度 2 以上的結果記錄了卻沒讀回來是錯誤，不是空結果；結果恰好一個換行時印出空（輸出一向丟掉的那一個）。與 #192 不同：只有三種答案（沒開始／丟了錯／開始了），沒有 prepared／running／done／error 四個狀態，因為結果與錯誤本來就是槽的欄位。**仍然成立的限制**（design.md 有完整清單）：先丟錯再導頁，錯誤跟舊文件一起沒了，報成導頁（結束碼 0，有測試釘住）；頁面被換掉但程式碼其實沒跑，也報「不知道有沒有跑」且不再執行（安全方向的誤報）；`SB1:BIG` 保留一般路徑的第二次嘗試（兩種形式都編不過、回覆遺失而網址沒變時仍可能執行兩次）；讀碼推得、未重現：`--url` 目標的有界重新解析（#79）若在程式碼自己關掉所在分頁時觸發，會整段重送存入腳本。daemon **沒有**為此改動：槽的每個腳本都含槽名，每個呼叫的文字都不同，各占編譯快取（256 項、LRU，#170）一項；結果讀回來時 4 加塊數項，結果為空或程式碼丟了錯時 6 項，語句形式再多 1 項，迴圈裡跑幾十次就把快取換過一輪。快取有界、不影響正確性，對暖啟動的影響沒有量測（`docs/performance.md` 的說明已改為未量測）。daemon 模式下 34 個大型結果案例與 stateless 逐位元組相同；`main` 有 4 個不同（結尾空白被 trim、孤立 surrogate 與跨塊 surrogate pair 變成 daemon 錯誤）。硬終止、取消會把槽（大小同結果）留在頁面直到導走（讀碼推得、未重現：使用者在無旗標的 `js` 讀取途中切分頁也會，清除被身分檢查擋下），以前固定名稱會被下一次呼叫覆蓋、最多留一份；現在由有界回收處理（#193，見本條前面的說明）。**真機證據**（自己的 127.0.0.1 fixture 分頁，`main`／#256／本變更交錯）：兩個同時跑的 `js`（各 20 輪）`--large` 19／14／**40**（共 40 次）、超過內嵌上限 12／20／**40**；五種呼叫同時（`js --large`、BIG、兩個 `get text`、`exec` 的 `get text` 步驟，跑兩輪、第二輪是最終版）本變更每種都 20/20（兩輪皆然），`main` 的 `js --large` 2 與 1／20、BIG 6 與 12／20，#256 的 `js --large` 0 與 0／20；原始回報的形狀（兩條 `fetch`→`--large --output` 管線同時跑，20 個檔案，兩輪）本變更兩輪都是 **20/20**，`main` 16 與 20、#256 18 與 16 個是自己的批次（`main` 第一輪另 4 個、#256 第二輪另 4 個是別人的批次＝#190 的症狀，時有時無）；單獨一條管線三者都 20/20，所以原始單一 process 的事件**沒有重現**。`location.reload()` 的程式碼（伺服器數執行次數）：`main` 與 #256 執行兩次（3/3，加 `--output` 也是），本變更一次、檔案不動。**這個 Safari 上走不到的路徑**：普通讀取到試過的 30 MB 都成功，所以 `get text`／`snapshot` 只在普通讀取回空時才用槽（只有孤立 surrogate 的元素會這樣）；`snapshot` 沒有在真機上走過槽。測試：`FakePage` 在 JavaScriptCore 裡真的執行 CLI 送出的腳本（頁面狀態跨呼叫共用；`__count()` 數程式碼跑了幾次、`__reload()` 在腳本結束後換掉整個文件、`replaceDocument()` 可在任兩個往返之間換頁），`ResultSlot*Tests` 在讀取中途讓另一個呼叫存入，`ResultSlotExecutionEvidenceTests` 對每個換頁時點斷言「最多執行一次、失敗時 `--output` 的檔案不動、槽被清掉」；變異檢查把每個保護各移除一次，每個都有具名測試失敗（腳本沒有放進 repo）。`FakePage` 沒有 DOM 與網址，也不經真的 osascript，換頁的時序（真機上可落在任兩個往返之間、或讓某個往返出錯）只由真機量測證明。
  - **語法錯誤時 `do JavaScript` 完全不回傳值**（真機實測，假 Safari 不會這樣）：`set _r to do JavaScript …` 之後 `_r` 是**未定義**，不是 `missing value`，先賦值也沒用，第一次引用就 -2753。所以 `SafariBridge.captureReplyTail` 用 `try` 讀 `_r`；`do JavaScript` 自己丟出的真錯誤（-1719、身分防護）在 `set` 那一行，不受影響。`testAReplyThatNeverCameBackBecomesAnEmptyReply…` 用同樣沒有回傳值的 `delay 0` 釘住這個 AppleScript 語意。
  - **本機預判決定「送哪一種」**（`JSSyntaxHint.formsToTry`）：用 JavaScriptCore 的 `new Function(body)`（只編譯、不執行）。**運算式形式能編譯就只送運算式；否則語句形式能編譯就只送語句**（兩種都能編時送運算式）。Safari 對無法解析的程式碼回傳空，所以一個能解析的形式沒有回覆，就代表它跑過了或頁面導走了（推論；真機沒觀察到這種情形），此時再送另一種形式會把程式碼執行兩次，所以只送一種。只有兩種都編不過（真的語法錯誤，或本程序的引擎不認得的語法）、輸入超過 `maxHintedLength`、或建不出 `JSContext` 時才兩種都試（運算式優先，中間有 #82 的導頁檢查）。這時「本地沒編過」不代表 Safari 沒解析：回覆遺失而網址沒變（同網址的 `location.reload()`）時第二種形式仍會把程式碼再跑一次，`--large` / `--output` 自 #260 起不會（它們讀槽上的 `started`，見上一條）；`--url` 的 #79 bounded retry 在 -1719／-1728 時也會重送。只送一種形式時，預判與 Safari 不一致的後果是 `noReplyMessage`（措辭為 `most likely ran`），不是重跑。
  - 迴歸測試 `JSCommandRoundTripTests` 用假 Safari（`DaemonRequestContext.appleScriptRunner`）模擬 5 視窗 109 分頁，數列舉次數與整條指令的 AppleScript 次數（成功路徑恰為 2：錨定加一次 JS），並斷言印出的值。`JSInlineProtocolTests` 在 JavaScriptCore 裡真的執行包裝，並把五個目標形狀（三種腳本結構）的派送腳本（含惡意程式碼）交給 `NSAppleScript` 編譯。假 Safari 的限制：它回什麼是我們寫的，所以上面三件真機才看得到的事（無回傳值、換行剝除、孤立 surrogate）都要靠真機驗證，紀錄在 #255。


**看不到的頁面（#321）**：讀頁面的指令（`js`、`snapshot`、`wait --js`、`get text／source／html／value／attr／count／box`，封閉列舉）的 `run()` 包在 `PageVisibilityWatch.reading` 裡；裝了它之後，`dispatchJS`／`getCurrentText`／`getCurrentSource` 在**同一段 AppleScript** 裡、讀完頁面之後再讀 `document.visibilityState`（放在前面會隔開目標檢查與執行），回覆前面加一個空白、`SBV:<狀態>` 與 U+001D（daemon 會修剪空白，空白不見就照樣修剪內容），`take` 拆掉。沒有前綴的回覆原樣放行（假 Safari 不必懂它）；一個指令只問一次；狀態只認 `visible`／`hidden`（頁面能改寫那個屬性，放行任意文字就能偽造框架）。兩個例外：`wait --js` 在自己的 JavaScript 裡一起回（`|<狀態>`；條件先算、留在頂層，才不會改變它的作用域），回數字的讀取（`get count`、`<li>` 這類的 `get value`）加不了前綴，另外一段腳本問一次。**狀態要認得出是讀過的那一頁才算數（#467）**：回文字的讀取在目標檢查之前先記下該位置的網址（`addressStatement` 的 `_a`；計時起點 `_s` 在更前面的 `clockStatement`），問完之後網址要逐字相同；回數字的讀取在頁面留一個記號（`leaveMark`，固定名稱 `window.__sbr_visibility`，固定才不會讓 daemon 的編譯快取失效），另外那段腳本只在有十秒內記號的頁面回答並收走它；`wait` 比對最後讀到的網址，`documents` 比對列出的網址，不同就是 unknown。讀了超過 8 秒（`askedWithinSeconds`）就不在同一段腳本裡問：經過 daemon 時整段腳本只有 15 秒，問這一次不可以賠掉已經讀到的結果（回數字的讀取先印出結果才另外問，不受此限）。`js --large` 的預設槽那一步不問。`do JavaScript` 沒有回傳值時變數未定義，所以兩個讀取都包在 `try` 裡。`documents` 走另一條（`PageVisibility.states`，一段腳本問完所有視窗的目前分頁），沒有 `--json` 也沒有目標旗標時不跑 JavaScript。`open --new-window --profile P --allow-hid` 在 `ProfileWindow`：按選單前後各列舉一次視窗，以「先前沒有的 id 而且屬於 P」認新視窗，認不出就不導頁；選單的按下沒有在真的 Safari 上跑過。

**注意**：`documents` subcommand 列出 Safari `document` collection 的 MRU 順序，但 `--document N` 在 native path（#26）被解讀成「spatial window-major 第 N 個 tab」— 兩者在單視窗單 tab 等價，多 tab 情境下略有差異。JS path 保留 Safari 的 document-index semantics。

**錯誤、警告與註記裡的分頁 URL 不含 query／fragment／帳密（#227）**：七個位置（`documentNotFound` 清單、`ambiguousWindowMatch` 候選、`targetTabChanged` 的「Target position now shows」、`--first-match` 警告與其 no-match 清單、`js` 導頁註記、`upload` 導走錯誤、`open` 離開 PDF 的警告）以 `URLText.redactURL` 顯示 scheme／host／path；認得出的秘密被去掉並留標記：`?` 起的 query 與 fragment（`?…`／只有 fragment 時 `#…`）、authority 帳密（`…@`，含路徑裡另一個 URL 的帳密）、路徑參數（`;jsessionid=…` → `;…`；外層 authority 只認開頭的 `scheme://`）、`data:`／`javascript:` 的內容（`data:…`，前導空白不影響）、scheme／host／path 超過 200 個 scalar 的尾巴（留前 199 個加 `…`，`?…`／`#…` 標記在其後）。三則列 URL 的訊息（清單、ambiguous 候選、`--first-match` 警告）都說「URLs are shown shortened」（字串在 `URLText.shortenedNote`）。`?`／`#` 的切割不要求 URL 是階層式，分隔符在 Unicode scalar 上找（組合符藏不住）；`redactURL` 取不動點（再套一次不變）；路徑本身的秘密（`/reset/<token>`）認不出來，照原樣顯示。**在建構 payload 的地方套用，不是只在渲染**：daemon 的 log 的 `error` 欄位印的是 payload（`"\(error)"`），不經 `errorDescription`（wire error 自 #379 起是給人看的文字；log 的 `result` 與剩下的 params 由 `DaemonLog` 以 `URLText.redactingURLs(in:)` 縮短文字裡的每個網址，#230：先縮短再截到 256 bytes，反過來做時被切成兩半的 `user:pw@` 就認不出來；沒有 `scheme://` 的網址（`mailto:`、`about:` 也是）與路徑裡的秘密認不出來；分塊讀回的大型結果從第二塊起只記大小，因為它可能從網址中間開始；`error` 欄位不動）。`ambiguousWindowMatch` 渲染時再套一次（取不動點，無害）；`targetTabChanged` 的 URL 是 `RedactedURL`（建構時脫敏、沒有字串字面值轉換），目前沒有 producer 傳 URL 給它，保證是留給第一個會傳的；`documentNotFound` 沒有這種型別，靠各 producer 建構時脫敏。URL parser 先去掉 ASCII tab／LF／CR（`da<TAB>ta:` 是 `data:`，顯示時也不含它們）；其餘與字面讀法不同時取去掉較多的讀法：scheme 後的反斜線或多餘斜線開一個憑證用的 authority（`https:////u:p@host/`），唯獨路徑參數用的 authority 固定從兩個斜線後開始（`file:///app;jsessionid=…` 的參數要被去掉）；內嵌 URL 只有一個斜線或沒有（`https:u:p@host`）則認不出；`file:///` 第一段路徑含 `@` 會被當成帳密（`file:///a@b.pdf` → `file:///…@b.pdf`，接受的過度遮蔽）。`URLTextTests` 有三個**形狀檢查（不是證明；#234 決定維持檢查、不為清單的一行另做型別）**：(1) `Sources` 的**每一個檔**裡，把 `.url` 內插進文字而沒有經過 `URLText` 的行，只能是明列的五處（使用者明確要求的輸出）；(2) 建構 `documentNotFound`／`ambiguousWindowMatch` 的檔案（清單也釘住）裡，以其他方式取用 `.url` 的行（區域變數、`map`）要逐行列在測試裡，新增一行就要有人看過它最後有沒有被印出來；(3) 四個檔的 `URLText.redactURL(` 處數固定（`SafariBridge.swift` 16、`JSCommand.swift` 1、`UploadCommand.swift` 2、`Errors.swift` 1，增減都要有人決定；其他也呼叫它的檔不數）。它們只認得寫成 `.url` 的取用，看不到的有（不是完整清單）：不建構那兩種錯誤的檔案裡，先存進區域變數或以字串相加帶出的網址；`tabURLs()`／`getCurrentURL()` 的回傳值與 `.address` 這類別的名稱；變數帶到別的函式之後的去向。所以每一處改動仍要靠行為測試（真實產生端）。`ambiguousWindowMatch` 帶 `tabIndex`（脫敏後，只差 query 的候選靠序號區分，也是 `--window N --tab-in-window M` 要的；用了 `--profile` 時 `--window` 是該 profile 內視窗的序位，不是列出的 Safari 視窗編號，訊息會說明）。使用者自己輸入的 pattern、`documents`／`tabs`／`cloud-tabs`（明確要求的輸出）不在範圍內。`save-image` 錯誤裡的資源網址有自己的規則（同樣縮短，`--show-url` 才印完整，見 `save-image` 規格，#229）。

**`--first-match` 的接法（#231）**：帶 `TargetOptions` 的指令有兩種：把旗標交給 bridge（`resolveWithFirstMatch()`，或 `doJavaScript(..., firstMatch:, warnWriter:)`；原始的 `.urlMatch` 目標在 `doJavaScript` 與 `doJavaScriptLarge` 的入口各解析一次，`doJavaScriptLarge` 之後的讀取用那個分頁），或用 `TargetOptions.resolveFirstMatchOnce()`：有 `--first-match`、沒有 `--profile`、目標是 URL 類旗標時只解析一次成具體分頁（一次列舉、多個匹配時一則警告），之後的讀取都跟著那個分頁；其他組合與 `resolveProfileScoped()` 相同。**兩種不要「統一」**：後者的單次解析與單一警告是刻意的。`FirstMatchResolutionTests` 有逐指令的行為測試與逐 struct 的形狀檢查（形狀檢查不是證明）；#233 之後：`screenshot` 只解析一次（`resolveCaptureTarget`），頁面步驟沿用那次的結果（指名分頁的目標是 `.anchoredCurrentTab`，分頁不再是目前分頁就失敗；只指名視窗的目標跟著那個視窗的目前分頁）；`get text` 不帶 selector 時也先檢查網址（`propertyReadScript` 同一段 AppleScript；`--url-regex` 另一段），與 `doJavaScript` 共用 `withTabRetry`；重試遵守呼叫端傳入的 `firstMatch`，又有多個符合時，重讀成功之後再印一次警告。截圖的頁面步驟在同一段腳本裡查三件事：分頁還在、仍是目前分頁、以網址找到的還顯示當初的網址（#353）；兩個分頁網址完全相同時分辨不出來，擷取只認視窗 id。「有沒有給網址旗標」只問 `TargetOptions.hasURLFlag`，不要在指令裡自己列（`ResolvedReadGuardTests` 掃 `.url != nil`）。

AI agent 在多視窗環境建議：先跑 `safari-browser documents` 看有哪些 documents，然後用 `--url <substring>` 明確指定；要固定某個視窗，用 `documents --json` 的 `window_id` 配 `--window-id`。避免靠 `front window` 或 `--window N` 的 z-order 猜測。

新抽象：
- `SafariBridge.TargetDocument` enum — 四個 case（#23）
- `SafariBridge.resolveDocumentReference(_:) -> String` — AppleScript reference 產生器（#23）
- `SafariBridge.resolveNativeTarget(from:) async throws -> ResolvedWindowTarget` — native path resolver（#26）
- `SafariBridge.pickNativeTarget(_:in:)` — pure resolver 核心（#26）
- `SafariBridge.listAllWindows()` / `decodeWindowEnumeration(_:)` — 單一 AppleScript roundtrip enumeration（#26；#355 起為 source form 的結構化 list）
- `SafariBridge.bringResolvedTabForward(_:named:profile:)` / `bringTabForwardScript(windowReference:tab:guardClause:)` — tab 切換（#26 的 `performTabSwitchIfNeeded(window:tab:)` 在 #353 改成以解析結果與視窗 id 進行）
- `SafariBridge.ResolvedWindowTarget` / `WindowInfo` / `TabInWindow` structs（#26）
- `TargetOptions` ParsableArguments — 全域 CLI flags via `@OptionGroup`（#23，#26 擴展到 window-only primitives）
- `SafariBrowserError.documentNotFound(pattern:availableDocuments:)` — 錯誤路徑含 discovery（#23）
- `SafariBrowserError.ambiguousWindowMatch(pattern:matches:windowIDs:)` — 多 match 錯誤含 window + tab + 脫敏後 URL 的列表（#26；tab 與脫敏見 #227）；`--profile` 時 `windowIDs` 依 `matches` 順序帶每個候選的視窗 id，每列寫成 `window 2 tab 2 (window id 303)` 或 `(no window id)`，提示改成 `--window-id W --tab-in-window M`（沒 id 的候選：不加 `--profile` 的 `--window N --tab-in-window M`）；沒 `--profile` 時是 nil，文字不變（#370）

完整 spec 見：
- `openspec/specs/document-targeting/spec.md`
- `openspec/specs/document-listing/spec.md`
- `openspec/specs/non-interference/spec.md`
- `openspec/changes/archive/2026-04-13-multi-document-targeting/`（#23 原 design + trade-offs）
- `openspec/changes/native-url-resolution/`（#26 native path URL resolution）

## Persistent daemon (opt-in, Phase 1)

`safari-browser` 預設每次呼叫都 spawn 一個 `osascript` subprocess（耗時依機器與負載而定，不在這裡寫數字；量測方式見 [`docs/performance.md`](docs/performance.md)）。`persistent-daemon` 是 opt-in 長駐 process，把 AppleScript source pre-compile 成 `NSAppleScript` handle 放記憶體裡，**不快取 Safari state**（re-query each request，符合 `No Safari state cache` 契約）。**與 save-image-subcommand 的順序**：save-image 先 land，daemon 疊在它上面。

### 三個 opt-in signal（任一觸發即啟用）

| Signal | 用途 |
|---|---|
| `--daemon` flag | 單次顯式 opt-in |
| `SAFARI_BROWSER_DAEMON=1` env | session-wide opt-in |
| Live socket at `${TMPDIR}/safari-browser-<NAME>.sock` | 跑過 `daemon start` 後自動沿用 |

三者皆 off → **完全 stateless path**，沒有 daemon process，沒有 socket，和舊版行為位元級一致。

### Namespace

`<NAME>` 來源優先序：`--name` flag > `SAFARI_BROWSER_NAME` env > `"default"`。兩個不同 NAME 的 daemon 共存不會衝突（獨立 socket / pid / log）。

### Phase 1 coverage（daemon-routed）

`snapshot` `click` `fill` `type` `press` `js` `documents` `get url` `get title` `wait` `storage`

### 不在 Phase 1 的 commands（daemon 開著也走 stateless）

`screenshot` `pdf` `upload --native` `upload --allow-hid` — 這些走選單與面板（`pdf`、`upload`）/ CG / AX private SPI，daemon 化沒有顯著收益。

### Failure modes（六種都 silent-fallback）

1. Socket 不存在
2. Connection refused（daemon crashed 但 socket 殘留）
3. Version handshake mismatch（CLI vs daemon build 不同）
4. Non-domain error（socket IO / JSON parse）
5. 15 秒 timeout
6. Missing capability（#355：請求需要的能力，daemon 的握手沒有宣告；送出前檢查，見 Version handshake）

這六種會 fallback 到 stateless 並在 stderr 印一行 `[daemon fallback: <reason>]`。client 也不跟別的使用者的 socket 說話（`getpeereid`，#379），當成連不上、走 stateless。**Domain errors**（例如 `ambiguousWindowMatch`）**不 fallback** — 因為 stateless path 會產生一樣的 ambiguity，fallback 沒意義。

### Accepted connection lifecycle（#199）

每條已接納連線由唯一 Connection ID 與 fd owner 管理；nonblocking read/write 和 revoke／shutdown／close 在同一短鎖內執行單次 syscall。EAGAIN 在鎖外等原生 DispatchSource 就緒，避免固定輪詢延遲。通知 source 使用私有 CLOEXEC fd 副本，不做 stream I/O；副本僅在 cancel handler 關閉，避免取消中的 callback 遇到 fd 重用。每個等待中的 I/O 因此多用一個 fd；dup 資源不足會明確失敗，transport 關閉並記錄固定原因。停止會立即撤銷原始 socket，並取消／喚醒 readiness 等待。

完整 request 讀取／解析後，Instance 在同一 actor turn 驗證連線與世代、更新 activity、選取 handler 並接納工作。停止後收到的資料、解析完但尚未接納的 request、buffered 第二筆都不能啟動新 handler。正常完成的 transport 立即從 registry 退休；舊完成只能移除自己的 UUID，不能影響新 Run。stop 先撤銷並移除 active registry，已在進行的有界 JSON 解析仍可離開後才完成 task；active count 為零不代表已 join 所有 task。

transport 與 handler 工作分開：停止可完成 transport、釋放 reader／frame，已開始的不合作 handler 仍如實追蹤到返回。取消不是副作用回滾，也不會自動重播；晚到結果不存入已取消的完成物件、不寫入新連線。每筆 request 捕捉當時的 logger／redaction 設定；transport 診斷在所屬連線退休的同一 actor turn 準備 emission，晚到寫入不借用新 Run 的 logger 或 budget。

正常結果與 cancelled 回覆共用單次完成仲裁，只有 transport 寫出一個 frame。shutdown 先嘗試自己的 ACK（總預算 250 ms），再讓所有 in-flight cancelled 回覆共用另一個 250 ms 絕對期限；不逐 client／partial write 重設，耗盡仍繼續停止。已開始的正常 frame 不插入取消 JSON；完整 cancelled 仍是 domain error，部分／缺少回覆仍是結果未知且不重播。ACK 代表已接納停止要求，不是停止完成或 peer 收到的證明；真正 revoke 前的短暫窗口仍可接納新 request，snapshot 外的請求也可能只得到 EOF／結果未知。一般 RPC 不新增執行期限，單 Run host 的五秒退出 watchdog 保留。

測試 fixture 量到原生通知版 warm RPC 中位數約 0.140 ms（基準約 0.124 ms；各 40 次），移除了初版固定等待的約 6.83 ms 中位數。36 次 2 MiB request 的 RSS 樣本約 45,360–45,536 KiB，連線與未完成 operation 每次回到零；這是本機觀察，不推論 Foundation Data capacity 或整體行程記憶體上限。無效 JSON／非 object frame 的 log 只保留安全 byte-count marker，即使 LOG_FULL 也不保存原始壞 frame；有效請求的 full-log 語意不變。shutdown 與一般 request 的日誌階段見下方 #205 契約。

### Listener termination（#198）

永久 accept／poll 錯誤會結束所屬 daemon Run，清理自有 PID 與 socket，完成停止等待者；不再只結束 listener 而等 idle timeout。原因只含固定 operation 與 errno，`daemon __serve` 對永久 listener 失效回傳非零退出碼；一般 shutdown 與 idle timeout 仍正常退出。listener／wake-read 由迴圈先關閉，terminal 診斷寫入不阻擋通知，且維持 #197 的 best-effort 額度。terminal 診斷也可能因 log handle 已關閉而遺失；typed StopReason／CLI 錯誤仍傳達原因，不承諾落盤。

每次啟動各有 Run ID；並行 start 共用啟動工作，並行 stop 共用清理，新 start 等舊清理完成。啟動取消／失敗同樣走清理；舊 listener callback、shutdown hook 與 watchdog 不能停止新 Run。連線接納時即捕捉 shutdown 世代／hook，請求即使卡在日誌後才恢復，也必須重驗權限，不得取得新 Run 的 hook；新 Run 重新計算 idle 起點。多個 waiter 各自取得註冊 Run 的第一個停止原因，清理完成後才恢復。stop 不等待 accept loop 或診斷 writer；啟動中的 stop 會等本次啟動工作離開，避免晚到 bind，沒有任意系統負載下的硬牆鐘保證。

PID 身分以 close-on-exec 描述元保留原 inode，清理比對建立時的 device/inode，保留已替換或無法確認的 entry；寫入／dup 失敗時，仍能確認身分的自有 entry 會清理。外層不重複 unlink 內層已清理的 socket。身分檢查與 unlink 不是原子交易，不宣稱能防止任意同 UID 惡意檔案競態。沒有自動重建 listener 或重播 RPC；停止前已建立連線的讀取取消與回收見上面的「Accepted connection lifecycle（#199）」一節。

### Diagnostic event budget（#197）

accept、連線初始化與 request 拒絕的診斷事件共用 logging-session 額度：最多 8 筆突發、每秒補 2 筆；一般事件保留最後 1 筆給終止原因，所以初始一般事件最多連續 7 筆。成功、incident 重設、安靜間隔或同 writer 的 stop/start 不會額外重設額度；明確更換 writer 才開始新 logging session。此額度限制紀錄放行時間，不是底層 writer／檔案 flush 的物理速率。既有每請求日誌不受此額度控制。

被抑制的是候選日誌紀錄，並非底層 syscall 失敗總數。`suppressed` 包含 total、固定七種 byEvent 與五種 byDisposition 計數、first、lastRecovery、lastTerminal；只有固定事件／處置名稱及整數 errno／count，logFull 也不加入 source、URL、requestId 或前綴。摘要不保留逐 incident 首筆或完整 errno 分布；byDisposition 可保留曾發生 backoff 的類別訊號。下一筆可送事件會合併摘要；沒有新流量時，單一 500 ms flusher 依相同額度送出 diagnostics_suppressed 行。

writer 在 actor 外執行；request 拒絕先關閉 fd 並釋放 reader，再處理診斷。stop 不等額度、timer 或 writer，未送摘要會捨棄；日誌維持 best-effort，沒有終止前一定落盤的保證；timestamp 在呼叫 writer 前產生，不是放行時間，也不保證檔案中各行的先後順序。更換 logger 會使舊 timer 失效，已準備的紀錄只持有原 writer；舊 writer 卡住時不再新增另一個 flusher；新 session 的 timer 摘要也會等它結束，但新的放行事件仍可攜帶摘要。排程來源失敗不會在同世代自動忙轉重試，後續候選事件仍可再嘗試。

### Request log outcomes（#205）

同一檔案還可能包含 #197 的診斷事件；只有以下三種 request 事件帶 requestToken，消費端不可假設每筆 event 都是 request。

請求日誌依 `event` 區分，並用 daemon 產生的 `requestToken`（RequestWork UUID）關聯；不同操作即使重用同一 requestId，也有不同 token。三種事件都標記 `peerReceipt: "unconfirmed"`，不宣稱 peer 已收到，也不保證先前副作用已完成或被撤銷。

- `request_response_prepared` 保留 ts／method／requestId／durationMs／params／result／error。result 只是預備結果值經遮蔽／截斷後的預覽，不是完整 wire envelope；例如 shutdown 的 `{}` 還需通過 logging 後的世代守衛。既有 redaction、truncation、malformed marker 與 logFull 行為保留。
- `request_response_candidate` 只含時間、event、token、unconfirmed、固定 outcome（result／parse_error／method_not_found／handler_error／cancelled）與 selection（selected／not_selected／not_offered）。它在原 operation 的 complete/cancel gate 之後寫，僅報告該 operation 候選；不提供所有取消來源或 transport 的完整追蹤；同一 token 沒有 selected 行，不能推論沒有其他取消來源選中回覆。selected 是 gate 接受，不代表已送出；operation 起點的取消檢查已取消時是 cancelled/not_offered（較晚的既有 handler 前檢查仍可產生 handler_error），晚到 result 可是 result/not_selected。
- `request_shutdown_handoff` 只含時間、event、token、unconfirmed 與固定 outcome（rejected／hook_returned／instance_stopped），transport 在最後交接返回後交付固定 outcome，由原 operation task 寫出；transport 不等待此 writer。hook_returned 只證明捕捉的 hook 已返回，不假定任意 hook 都停止全部工作。

新增事件沿用 admission 的 writer，actor 外執行；不增加獨立 logging task／queue。候選事件不能延後 reply 仲裁，handoff 事件不能延後 stop 或 transport 退休；原 operation 若仍卡在 writer，會維持未完成追蹤。每 request 最多一筆 prepared、一筆原 operation candidate；有 shutdown plan 才最多再一筆 handoff。candidate metadata 不保留額外的 response frame 複本。

**消費端遷移**：原本「每行都是 request payload／每 request 一行」的假設不再成立；讀 payload 時以 `event == "request_response_prepared"` 篩選，再以 requestToken 關聯。歷史無 event 的行視為未分類候選，不補推傳送成功。不能用不同 request 的實體行序判定狀態先後。原 operation 使用不受 Task 取消抹除的固定 handoff observation；只在自己選中的 shutdown plan 上等待，沒有 plan／未選中／nil writer 不等待。

正式檔案 writer 由 Run 專屬的 `DaemonLogFile` owner 持有，captured writer 共用同一 owner。Run teardown 釋放自身與 underlying logger 的 reference，最後使用者退休才關閉 descriptor，不會 eager-close 仍在用的舊 sink，也不等待 writer。以 O_APPEND／O_CLOEXEC 開啟，新檔 mode 0600（受 umask 影響）；既有的一般檔案若屬於自己，拿掉 group 與 other 的權限，新舊檔都拿掉 ACL（#564，`DaemonLogFile.open`）；路徑是連結時照常附加，不動它指到的檔案的權限與 ACL；舊、新 Run 同路徑的獨立 writer 只追加，不靠舊 offset 覆寫新紀錄；rename 後舊 writer 仍指向原 inode。`daemon start` 的 stdout/stderr 啟動器用同一個 `DaemonLogFile.open` 先建檔；目錄權限契約維持原狀。日誌維持 best-effort，I/O 失敗或行程退出仍可使事件缺失；缺少後續事件代表未觀察或未落盤，不能推論成功或沒有執行。`__serve` 在停止 waiter 返回後即可退出，因此 candidate／handoff 可能與行程退出競速而缺席；三行齊全的檔案驗收是在持續存活的 in-process ServeLoop，不承諾 CLI 退出前完成寫入。nil writer 完全靜默。

### Request size limits（#194）

伺服端每筆 request 的完整 JSON 行上限為 128 MiB（134,217,728 bytes，不含結尾 LF），包含 method、params 與 requestId；大型 source／exec 共用此限制。超量時在讀取中關閉該連線，不解析、不呼叫 handler，也不掃描前綴取 requestId。客戶端沿用送出後結果未知／不重播的分類；其他連線仍可繼續服務。

#202：新 daemon 在既有 v2 握手的 `protocol.maxRequestLineBytes` 宣告實際 reader 上限，wire 值為 ASCII 十進位正整數字串（預設 `"134217728"`，形式 `[1-9][0-9]*`、值須落在 Int 範圍）。使用字串避免 JSON 數值解析把大數小數捨入成整數；JSON number、null、布林、空字串、前導零、符號、空白、小數、指數與溢位都是無效握手。新 client 在版本驗證後，先編碼完整 method／params／requestId，再於加 LF 和傳送前比較 bytes；等於上限可送，超量回報 `requestTooLarge`，只含長度、上限和縮小請求指引，本筆 RPC 零送出且不自動 fallback。這不代表同一命令先前的 RPC 未執行，也不避免 JSON 編碼的記憶體配置。舊 daemon 缺欄位時保留原傳送流程，不由版本猜測上限；舊 client 可忽略新欄位。宣告只是傳輸 metadata，並非 caller 授權。server 仍獨立限制輸入；legacy／失準宣告或其他送出後失敗仍是結果未知、不重播。無效握手沿用既有送出前 protocolError 分類。typed version 同時拒絕以數字 0／1 冒充 JSON boolean 的 dirty 欄位；正式 server 一律輸出 true／false，舊版有效握手不受影響。

分段讀取每次最多 8 KiB，只掃新增資料並保存多行剩餘資料。沒有 LF 的行最多累積上限加 1 byte 即拒絕；恰好上限加 LF 可接受。真 EOF 保留舊有最後一行可無 LF 的行為，但 EINTR 會重試，其他讀取錯誤直接結束連線，不把部分資料當作完整請求。這是刻意的輸入相容界線，超過上限的合法 JSON 也會拒絕；不是全行程記憶體上限；即使只有一條連線，buffer、複本、JSON 解析與字串轉換仍有額外配置，多條連線會疊加。已接納連線的取消／回收另見 #199。

### Reply size limits（#174）

These limits count the complete wire line, including timing and all envelope fields, before the line-ending LF—not total process memory. JSON parsing, Foundation bridging, and re-encoding the returned result can allocate additional memory. The timing lower-bound precheck only avoids the Collector's own encoding pass when its bound already exceeds 64 KiB; rejected timing fields are not removed from the result envelope. Server-side request-line limits are tracked separately in #194.

Client 每讀一行都有上限：握手 64 KiB、回覆 128 MiB（`DaemonClient.maxHandshakeLineBytes` / `maxResponseLineBytes`）。超過時在讀取當下丟錯，不等換行或 deadline。stateless `osascript` 路徑沒有輸出上限，所以 128 MiB 刻意遠高於實際輸出；回覆超量時請求已送出，歸類為 outcome-unknown、**不重播**；握手超量發生在送出請求之前，照 pre-send 規則可回退 stateless。沒有換行的行在拒絕時最多只多緩衝 1 byte（每次 read 以剩餘額度為上限）。遠端 timing metadata 先以 `PerformanceTrace.jsonSizeLowerBound` 估下界（字串位元組與跳脫、整數與布林的文字長度；浮點數只算 1 byte），下界超過 64 KiB 就不重新編碼；否則照舊編碼後以實際長度檢查。下界只證明「一定超標」，不證明「一定沒超標」。

### Idle timeout

預設 600 秒（10 分鐘）沒收到 request 就 clean-exit（移除 socket + pid）。可用 `SAFARI_BROWSER_DAEMON_IDLE_TIMEOUT` env 調整，clamped 到 `[60, 3600]`。

### Version handshake

Daemon 連線時送 handshake（`protocol` 物件另有選用欄位：#202 的 `maxRequestLineBytes`、#355 的 `capabilities` 字串陣列，目前宣告 `"sourceForm"`；舊 daemon 沒有、舊 client 忽略；需要能力的請求在送出前、#202 的大小檢查之前檢查，見列舉段落；能力清單是功能宣告，不是呼叫端身分驗證），身分是 `(semver, commit, dirty, vendor)` 四元組（戳記，顯示成 `<semver>+<commit>[-dirty](<vendor>)`）加選用的 `image`（#320：執行中 binary 的 `LC_UUID`，32 位小寫 hex，從記憶體裡的映像讀，`self-update` 換掉檔案不影響）。**兩邊都有 `image` 時只比 `image`**，戳記不管；任一邊沒有（#320 之前的建置、讀不到、或 `SAFARI_BROWSER_BUILD_SEMVER`／`_COMMIT`／`_VENDOR` 任一個非空、`_DIRTY` 是 `1` 或 `0`）才照戳記比，本段以下講 dirty 與未蓋章的都是這種情形。戳記相同而 `image` 不同時，訊息多寫 `binary <前 8 碼>`。`version` 物件**只能加欄位**，拿掉或改型別會讓含 #304 的 CLI 停不掉新 daemon。Universal binary 每個架構一個 UUID、同一份原始碼兩次建置也可能不同：不符就走 stateless，慢但不會錯。比對只在 client 做：不符時不送 request、退回 stateless 並印 `[daemon fallback: remote versionMismatch: daemon …, client …]`。蓋章的 dirty build（`make build`／`make install` 時 `git describe --dirty` 帶 `-dirty`：工作樹裡任何已追蹤檔案有修改，包括不編譯的檔案；未追蹤的原始碼不算）在照戳記比時**永遠 mismatch**，連自己啟動的 daemon 也一樣（兩邊都有 `image` 時，跟自己啟動的 daemon 相符），所以照戳記比時，除了 `daemon stop`／`daemon status` 之外一律走 stateless。未蓋章的 `swift build`（`make build-debug`、e2e 用的 `.build/debug`）身分是 `unknown`；除非設了 `SAFARI_BROWSER_BUILD_DIRTY=1` 或殘留了 dirty 戳記（#281），否則不算 dirty。#304 之前的建置不論有沒有戳記，都宣告同一個未蓋章身分，所以跟 #304 之後的未蓋章建置互相相符（舊的蓋章 daemon 會用舊程式碼服務新的 `.build/debug` CLI）。**例外**：`daemon.shutdown` 與 `daemon.status`（`DaemonProtocol.buildIndependentMethods`，明寫的兩個；server 的 `LifecycleMethod` 是 `CaseIterable`，多一個 case 時 `DaemonLifecycleAcrossBuildsTests` 會失敗）不受身分閘門限制，含 #304 的 client 的 `daemon stop`／`daemon status` 碰得到任何建置的 daemon，前提是握手解得開（多一個 `Vendor` case、改了 `version` 物件的形狀、把 `capabilities` 的元素改成字串以外的型別都會解不開）；#304 之前的 client 停不掉較新的蓋章 daemon，要用較新的 binary 停，或等 idle timeout。`status` 遇到不符時在 stderr 多印一行（`DaemonProtocol.mismatchNote`：另一個建置、dirty 的 daemon、dirty 的 CLI 三種說法），stdout 不變（`scripts/benchmark-performance.py` 以 fullmatch 比對）。測試裡的假 daemon 若宣告固定身分，要用四個 `SAFARI_BROWSER_BUILD_*` 把 CLI 的身分固定成同一個（`DIRTY=0` 會清掉 dirty 戳記），否則有戳記的 CLI 會改走 stateless、碰到真的 Safari。

**身分來源（#304）**：取自蓋章的 `BuildVersion`（`git describe`），從右邊拆：結尾 `-dirty` 設 dirty；`<tag>-N-g<hash>`（4–64 位小寫 hex）→ (`<tag>` 去掉 `v`, `<hash>`)；裸 hash → (`0.0.0`, `<hash>`)；其餘整段當 tag → (`<tag>` 去掉 `v`, `<tag>`)，prerelease 如 `v2.8.0-rc1` 也是；vendor 皆為 `git`。只有 `unknown`（未蓋章的 `swift build`／`swift test`）維持舊的 `1.0.0+unknown(source)`，只看戳記時所有未蓋章的建置彼此相同，要靠 `image` 分（#320）。`SAFARI_BROWSER_BUILD_*` 每個非空的變數只覆寫自己那一欄；`DIRTY` 只認 `1`（設定）與 `0`（清除），其他值不改戳記的旗標。#304 之前沒有任何流程設那四個變數，所有建置都握手成 `1.0.0+unknown(source)`，舊 daemon 會安靜地服務新 CLI。實測（`v2.7.0-2-gbfc830c` 的 daemon 對已安裝的 v2.7.0）：`[daemon fallback: remote versionMismatch: daemon 2.7.0+bfc830c(git), client 1.0.0+unknown(source)]`。注意與 #281 第 1 項的交互：被 SIGKILL 硬殺的 `make build` 會把戳記留在 `BuildVersion.swift`，之後的 `swift build`／`swift test` 都帶著那個身分，直到下一次蓋章（`make build` 等）先把佔位值放回去（`stamp-version.sh` 會說它清掉了殘留）；#320 之後同一支 binary 的 server 與 client 靠 `image` 相符，所以殘留的戳記不再讓 daemon 測試失敗；沒有 `image` 的那個建置的 daemon 仍可能被判為相符。

### 相關 specs

- `openspec/specs/persistent-daemon/spec.md`（archive 後生成）
- `openspec/changes/persistent-daemon/`（while in-flight）

## Exec scripts (`safari-browser exec`)

Multi-step automation in single invocation。Agents 用 JSON 描述 step sequence，binary 處理 variable capture / conditional flow / shared target resolution，避免 shell pipelining 的 plumbing。

### Script format

```json
[
  {"cmd": "get url", "var": "u"},
  {"cmd": "js", "args": ["1+1"], "if": "$u contains \"plaud\""},
  {"cmd": "click", "args": ["button.upload"], "onError": "continue"}
]
```

| Key | Required | Meaning |
|---|---|---|
| `cmd` | yes | Subcommand name（`get url`, `click`, `js`, `wait`, `storage local get`, ...） |
| `args` | no | Positional args（default `[]`） |
| `var` | no | Bind result to `$name` for later steps |
| `if` | no | Skip step when expression is false |
| `onError` | no | `"abort"`（default）or `"continue"` |
| `pacing` | no | `"cauchy"` or `"off"`：只管這一步（#289），蓋過整個 run 的設定；有 `"cauchy"` 的腳本不走 daemon，逐步執行 |

### `if:` expression mini-language

| Form | Example |
|---|---|
| `$var contains "<literal>"` | `$url contains "plaud"` |
| `$var equals "<literal>"` | `$title equals "Dashboard"` |
| `$var exists` | `$token exists` |

無 `and` / `or` / `not` / parens — 複雜邏輯讓 host language（Python / shell）生 JSON。

### Error codes

`invalidScriptFormat` `invalidStepSchema` `undefinedVariable` `invalidCondition` `maxStepsExceeded` `unsupportedInExec` `tabNotNamed`（#494：步驟沒指定分頁，而剛開的那一頁在背景；只有 daemon 路徑用這個代碼） `unsupportedArguments`（#220：指令 in-process 支援、但參數不是它認得的形狀，含沒有程式碼的 `js`；daemon 端的 dispatcher 才會丟，client 預檢會先把這樣的腳本送到 subprocess 路徑）— 加上每 step 自己 dispatch 出來的標準 error codes（`elementNotFound`, `documentNotFound`, `ambiguousWindowMatch`, ...）。

### v1 implementation note

V1 dispatch 透過 subprocess 跑同個 binary（不是 design 原本的 daemon-shared-connection）。當 daemon mode opt-in 時每個 step 還是 ~50ms 透過 warm daemon。Connection-sharing 是 v2 enhancement。

之後（#170）：腳本全部由 `js`、`documents`、`get url/title/text/source`、`click`、`fill`、`type`、`press`、`storage` 子指令（#219；參數形狀為封閉列表，位置參數不得以 `-` 開頭）組成、pacing 沒有開啟（`SAFARI_BROWSER_PACING` 未設、空字串或 `off`；設為 `cauchy` 即開啟，設定方式見 README；#289 起也可以在指令名稱**之前**寫 `--pacing cauchy|off`，`CLIExecution` 在解析之前取出，放進 task-local `CommandPacing.variables`，只管那一次與它啟動的步驟子行程，蓋過環境變數；步驟的 `pacing` 鍵也走這條路）、且 daemon 已 opt-in（`--daemon`、`SAFARI_BROWSER_DAEMON=1`，或 socket 檔已存在）並在握手宣告 `sourceForm`（程式碼裡有 `$name` 或 `${raw:name}` 時還要 `valuesInCode`，#286）（#355：沒有宣告的舊 daemon 會用舊的列舉跑步驟，所以不送，改逐步執行；被擋下的 `exec.runScript` 印一行 fallback，每個要列舉視窗的步驟再各印一行，`--window N --profile P` 在父行程以 `pinWindowAtStart` 列舉時也再印一行）時，整份腳本以一個 `exec.runScript` 請求在 daemon 內執行（`InProcessStepDispatcher`），不再每步一個子行程。這些條件要同時成立：pacing 只是其中一個，任一個不成立（腳本無法解析也算）就逐步執行、每步一個子行程（單純的固定時間 `wait` 除外，由 `exec` 自己等，#654）；pacing 開啟時一律逐步執行，讓每個步驟的指令各自套用 pacing，`exec` 本身不整體等待（#184）。`--url` 類目標在第一個需要它的步驟解析並在該請求內重用（每次重用前做一次檢查，只比對該位置顯示的網址，不比對是否仍是原本那個分頁）；其他目標形式每步解析。請求被取消時不再開始新的步驟。`js` 步驟套用 `js` 指令同一份「最多一次真實 probe、逾時只回報原始錯誤」的 allowance（#226；每步一份，其他步驟不受此限；步驟本身仍是一次原始的 `doJavaScript`，不像 `js` 指令那樣錨定位置型目標、也不包結果協定）。兩條路徑不保證結果相同，已知差異追蹤於 #220；規格見 `openspec/specs/script-exec/spec.md`。

`screenshot` / `pdf` / `upload` 觸發 `unsupportedInExec`（面板 / CG / AX path 不適合 exec script）。

### 具名腳本（`script`，#493）

`script run|list|show|save`：同一個步驟格式，外面可加 `description` 與 `params`。位置是封閉列舉：專案（git 頂層的 `.safari-browser/scripts/`）、個人（`~/.config/safari-browser/scripts/`），`--dir` 指定後只找那一個。

- 參數在碰到頁面之前全部檢查完（`NamedScript.values`），以 `ScriptInterpreter(values:)` 綁進 `VariableStore`，所以在 `js` 裡是字串常值；`${raw:參數}` 在讀腳本時就拒絕。
- **機密值不可成為任何行程的參數**：`SecretStepDispatcher` 讓用到它的步驟在本行程執行（`InProcessStepDispatcher`），AppleScript 由 `SafariBridge.osascript(_:input:)` 從標準輸入交給 `osascript`，也不送 daemon（它把請求寫進 log）。新增會另開行程的步驟種類時，要確認它走 `runsInProcess` 的檢查。帶機密的 `js` 也走 `InProcessStepDispatcher`，它和 `js` 指令用同一個 `JSCommand.value`（#283）；不要改回裸的 `do JavaScript`，Safari 會吞掉例外與語法錯誤；註記與警告收進這一步的 `DaemonRequestContext`，遮蔽後才寫出。
- **先遮蔽，再截斷或跳脫**：檢查的訊息引用頁面或腳本的文字，經 `ScriptInterpreter.redact` 處理原文之後才加工；順序相反時，截斷或跳脫過的機密比對不到。分頁網址由 `URLText.redactURL` 縮短，它先套用這次執行的 `URLText.secretsOut`。
- 只有參數值才看得出來的錯（以 `-` 開頭會被讀成選項、`--arg-env` 的值進了要另開行程的步驟）由 `NamedScript.check` 在第一步之前拒絕。訊息不印使用者給的任何文字。
- 測試走 `ScriptCommand.Run.execute`，兩個啟動行程的地方由 `ScriptProcesses` 注入；接線（遮蔽、註記、`osascript` 的標準輸入）只有這樣才測得到。
- `script run` 不把整份腳本送 daemon（每一步仍可用 daemon）；`before`／`after` 是步驟的鍵，`exec` 也有，帶著它的腳本不送 daemon（舊版不認得）。檢查不過就結束，不受 `onError: continue` 影響；沒辦法問的檢查（名稱沒有值）也一樣。引用放在程式碼裡放不了值的地方，`NamedScript.checkCode` 在讀腳本時就拒絕（`save` 因此也擋），只有含 `${raw:…}` 的程式碼留到執行時判斷。檢查用哪個分頁，由 `CommandDispatch.targetWords` 與派送步驟的同一套判斷決定，不另寫一份。
- 遮蔽只認得 `ScriptSecrets.asGivenBack` 列的形式（頭尾換行與空白、換行被拿掉或統一）與它們的 JSON／JavaScript 字串。頁面自己轉的形式（`%20`）與值的一部分認不得：對話框的文字由各指令自己截斷（`TerminalText`），截斷過的機密會留下一段。新增會改動文字再輸出的地方時，把那個形式加進去。
- **步驟的 `dialog`**（`StepDialog`）：來源網址、完整文字、按鈕三項都相同才按，不同、沒出現或又跳出第二個就結束這次執行，不受 `onError` 影響。標題（Safari 寫的，含來源）與內文（頁面寫的）分開比對，用 `BlockingDialog.parts`，不用合在一起的 `message`：頁面可以把別的網址寫進內文。頁面在確認框關掉之前是停住的，所以邊跑步驟邊找；執行步驟的 `Task` 不是子工作，沒人按的確認框不會拖住整次執行。只看那一步的視窗；視窗顯示的不是那個分頁時不跑。可用的指令是封閉列舉 `StepDialog.commands`。
- 還沒做：`safari-browser` skill 說明何時存成腳本（驗收第 7 點，在 plugin 的 repo，跟著有這個指令的版本發布）。

### 相關 specs

- `openspec/specs/script-library/spec.md`
- `openspec/specs/script-exec/spec.md`（archive 後生成）
- `openspec/changes/script-exec-command/`（while in-flight）

## Tab ownership marker (`--mark-tab`)

讓多個 agent / process 在同台機器上互相偵測「這個 tab 現在被別人操作」的 advisory probe。**不是 lock**，只是 hint — 兩個 agent 都可以 wrap 而第三個 query 看到 marker 後決定是否 yield 屬於 caller-policy。

### Opt-in signals（三選一）

| Signal | Mode |
|---|---|
| `--mark-tab` flag | Ephemeral — wrap before, unwrap after this command |
| `--mark-tab-persist` flag | Persist — wrap before, leave marker until `tab unmark` |
| `SAFARI_BROWSER_MARK_TAB=1` env | Ephemeral session-wide (env value `2` or `persist` → persist mode) |

兩個 flag 互斥；flag 永遠贏 env。預設完全 OFF — `safari-browser click ...` 不加 flag 永遠不 mutate title。

### Marker format（不可配置）

兩個 zero-width-space (`U+200B`) 包住原 title。**對使用者不可見**，AX / Spotlight / Stage Manager / screenshot 都讀不到任何 visible 變化。Hardcoded — 沒有 `--mark-tab "[my-agent]"` API（spec 層級禁止以避免 cross-process side-channel for agent identity）。

讀 title 一律經 `SafariBridge.getDocumentTitle`（加框：`SBT:` + title + U+001E）。daemon 會 trim 回覆兩端的空白，而 Foundation 的空白集合含 U+200B，不加框就會把 marker 剝掉（#329）。

### Probe 與 cleanup

```bash
# 在 PR pipeline / 多 agent 場景：先 query，再決定動作
safari-browser tab is-marked --url plaud   # exit 0 = marked, 1 = unmarked, 2 = error

# 從 crash 過的 --mark-tab-persist 殘留 marker 救援
safari-browser tab unmark --url plaud
```

### Title race

如果 page 在 operation 中途 navigate 或 JS 改寫 `document.title`，cleanup 偵測到 expected wrapped title 不見就印一行 `[mark-tab: title changed during operation; original not restored]\n` to stderr 然後 no-op。**不重試、不強制 force-set**（避免 Layer 3 oscillation）。

標題不傳進傳出（#476）：當時 Foundation 的 `Process` 會把參數裡的字元分解成 NFD（以為是 `osascript` 做的），傳過去比對的 `Café` 對不上頁面裡的。#566 起子行程一律由 `MCPCommandProcess` 以 `posix_spawn` 啟動，參數逐 byte 照原樣；新增啟動外部程式的地方也用它，不用 `Process`（自我更新跑 `--version` 那一處除外，參數只有 ASCII）。包標題的那一步把原標題與包好的標題留在頁面的一個 `ResultSlot` 名稱下，拆的時候以那個名稱認出是哪一個分頁（先看原位置，再看同視窗裡網址相同或符合樣式的分頁），在同一步比對、寫回並收走名稱。沒有名稱的頁面不是那一個，不論位置、網址或標題像不像。

先定下一個分頁再標記（`tabToMark`，#534 #545 #555）：視窗用 id、分頁用編號，視窗的目前分頁只有在標記當下仍是目前分頁時才標。Safari 不說視窗的 id 或目前是哪一個分頁時不標記，因為下一步在那個位置的可能是別的分頁：`click` 失敗、什麼都不點，`exec` 的步驟照跑並印一行。開頭已核對過 profile 的 id 不再列舉。`click` 用 `SafariBridge.doJavaScript(_:in:)` 點**那一個**分頁：在同一步檢查頁面裡的名稱，找不到就失敗、不點別的；`--mark-tab-persist` 時由點擊那一步收走名稱。`exec --mark-tab` 的步驟仍各自解析目標（`markTabIfRequested`）。

### v1 scope

V1 wires marker 到 `ClickCommand` 作為 reference integration。其他 30+ commands 的批量 wiring + daemon-protocol-level 整合是 v2。`tab is-marked` / `tab unmark` 已可用，可作為 manual probe 起點。

### 相關 specs

- `openspec/specs/tab-ownership-marker/spec.md`（archive 後生成）
- `openspec/changes/tab-ownership-marker/`（while in-flight）

## Local Safari data (`history` / `bookmarks` / `cloud-tabs` / `downloads`, #109)

其餘三十多個指令都驅動**正在跑的** Safari。這四個不是——它們讀 `~/Library/Safari/` 底下的
磁碟檔案，是本 repo **唯一**能回答「我之前看過什麼」的路徑，也是唯一的 filesystem read path。

| 指令 | 來源檔 | 備註 |
|---|---|---|
| `history` | `History.db` (SQLite, WAL) | 長期行為紀錄 → **有預設筆數上限** |
| `bookmarks` | `Bookmarks.plist` (binary plist) | 含 Reading List（`reading_list` 欄位區分） |
| `cloud-tabs` | `CloudTabs.db` (SQLite, WAL) | 其他裝置的分頁；沒開 iCloud 同步時檔案不存在 |
| `downloads` | `Downloads.plist` (binary plist) | 日期是**原生 plist `Date`**，見下方 epoch 警告 |

`settings show --host H`（#303）也讀這個資料夾的 `PerSitePreferences.db`，但不算在上面四個裡：它只看指名的一個網站，刻意沒有列出所有網站的
選項（那等於造訪紀錄）。值的意義只寫量過的（`Downloads` 的 `0` 是允許），其餘照存的顯示。不帶 `--host` 時只讀下載位置
（偏好網域 `com.apple.Safari.SandboxBroker`，#388），不需要 FDA。spec：`openspec/specs/safari-settings/spec.md`。

### 四個容易安靜出錯的地方

1. **Full Disk Access 綁在 code signature 上，不是綁在路徑上。** 「裸 CLI 拿不到自己的 FDA」
   是錯的——Developer ID 簽章的 binary 放在 `~/bin` 一樣持有自己的 grant。`CodeSigningState`
   就是為此存在：ad-hoc 簽章的 binary 叫使用者去系統設定加 FDA 是**錯的建議**，那筆授權綁不住。
   讀取用保留 errno 的 open/read，不能用 `fileExists` 推論授權；EIO/ENOSPC 等不得誤導成 FDA。
2. **Core Data epoch = 2001-01-01**，與 Unix epoch 差 `978307200` 秒。`History.db` 要加這個 offset；目前
   `cloud-tabs` 不讀日期欄位；**`Downloads.plist` 不要**（它是原生 plist `Date`）。
   搞錯不報錯，只讓時間安靜偏移 31 年。
3. **WAL 要由 SQLite 管理一致性。** #111–#113 已退休逐檔 `withCopy` 與零長度 WAL
   stand-in，改用唯讀來源連線、read transaction 與 Backup API 備份到 `:memory:`。
   SQLite 會參與正常讀鎖／WAL index 管理；不寫來源資料內容。讀 transaction 在消費
   記憶體快照前結束。Plist 直接讀成 Data，沒有新的磁碟複本，因此 signal 也不會留下
   `safari-data-*`。舊殘留不憑 prefix 刪除；0700/0600 也不是同 UID 隔離。
4. **需要權限 ≠ 有干擾。** 四個指令都是 **Non-interfering**：干擾等級講的是「對使用者當下的
   操作做了什麼」，不是「需要什麼權限」。但它們另有一個正交維度——**資料敏感度**：`history`
   與 `downloads` 暴露長期行為紀錄，因此帶預設上限，不讓裸呼叫傾倒整份紀錄。

輸出紀律沿用 `documents`（#46）：說明文字走 stderr、可解析的列走 stdout，所以
`safari-browser history 2>/dev/null` 直接就是乾淨資料。

完整 spec：`openspec/specs/local-data-query/spec.md`、`non-interference/spec.md`、
`json-output/spec.md`（`local-safari-data-query` archive 後生成）。

## Cached PDFs (`pdf-cache`, #210)

`pdf-cache list` / `pdf-cache get <path>` read the PDFs that Safari's WebKit network cache already
holds (`~/Library/Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari/WebKitCache/Version 18/`, written by Safari on macOS 27.3 and 27.4, or `Version 17`; the newer one is read, and a version that nobody checked stops the command, #375, #245).
The reason it exists: a page-level or script-level request to a publisher can be judged automated
traffic, and a copy Safari already has cannot. **Nothing here may send a request or drive Safari** —
`Tests/SafariBrowserTests/PDFCacheTests.swift` pins that structurally (the implementation files name no
network, script, or UI-automation API; the command file's only `SafariBridge` call is `getCurrentURLAndProfilePrefix`,
used when a tab flag is given: it reads the target tab's URL and, in the same script, the name of its window, and a name that looks like a named profile's gives a warning, #243).

- **Non-interference**: Non-interfering (reads files; writes only the destination). Data sensitivity:
  it exposes a record of every PDF viewed, so `list` has a default limit and `get` acts only on an
  explicit selection. Needs Full Disk Access; errors reuse `SafariDataStore.ioError`.
- **Selection is a closed list of three** (tab flag / `--key` / `--source webkit-pdfs --file`); no
  selection is refused before anything is read; two forms is a usage error; `--first-match` alone is not
  a selection (`TargetOptions.hasExplicitTarget`) and `--profile` is a usage error (only the default
  profile's store is read; a named profile has its own). That does not identify the profile of a tab
  chosen with `--url` / `--window`: such a tab's URL is still looked up in the default store, so a miss or
  the default profile's version of the same URL is possible (#243). Never "newest" or "the only one".
- **A listing row is not a next step** (#340): it is not tied to any tab and shows no query, and an agent reads the CLI's words at the moment of failure. On 2026-11-02 one followed "run `pdf-cache list`", picked a row with the same displayed URL, and copied another PDF with exit 0. Do not bring back wording that offers the listing or `--key` as the way out of a tab miss; `PDFCacheGuidanceTests` pins this.
- **Matching is byte equality** (UTF-8, not Swift's canonical-equivalence `==`) of the tab URL (fragment removed)
  with the record's request URL.
  Several matches stop and list the candidates; zero matches stop and say so (with a count of the PDFs
  the scan could not interpret, because the one meant may be among them); there is no near-match
  fallback and no fallback between the two sources.
- **URLs are shown without query, fragment, credentials or path parameters** (`PDFCacheURL.redact` cuts the query, keeps `has_query` as its own field, and hands the rest to `URLText.redactURL`, #342; delimiters found among Unicode
  *scalars* — `String.firstIndex(of: "?")` compares grapheme clusters and misses a `?` followed by a
  combining mark); matching uses the full string.
  The tests plant a `SECRET` query and assert it appears in no row, JSON, or error message of this
  command. The shared tab-resolution errors (`documentNotFound`, `ambiguousWindowMatch`) show open tabs'
  URLs without query, fragment or credentials for every command (`URLText.redactURL`, #227), so they agree with
  this guarantee. `--file` names and filesystem paths are
  printed as given (`--file` needs the actual name, or `<folder>/<name>` when several folders hold it, #337; rows and candidates escape odd characters, so what they show is not what to type for such a name; they are local file names, not URLs). Sizes and times come
  from the `lstat` that decided the entry is regular, never invented when a later lookup fails; the
  `readdir` loop clears errno before each call and reads it right after; the verification provider latches
  the first non-EINTR `pread` error so a read failure is never taken for end of file.
- **The record format is WebKit-private.** Observed 2026-09-30 and pinned by a byte-literal test:
  `uint32 version (17)`, then three strings — partition, `"Resource"`, identifier (= request URL) —
  each `uint32 length`, one `is8Bit` byte, the characters, **no alignment padding**; then the range
  (`0xFFFFFFFF` = none, else a string) and a 20-byte SHA-1 that **equals the record's file name**. That
  last equality is the drift detector: if WebKit reshapes the key the bytes read as the hash stop being
  the name and the record is rejected, not trusted. All 9221 records of the cache it was observed on fit
  (8-bit 8572, 16-bit 649, non-empty partition 658, every range null, every hash = file name). After
  the key only two fields are read: 56 bytes after the key hash the body's 20-byte SHA-1 and at 76 bytes its
  length as `uint64` (observed 2026-10-01 on the default store: 4602 of 4603 records that have a `-blob`
  agree with the file's size and with a `Blobs/` link that is the same inode; one disagreed). A record that
  does not describe its body is left out and counted (`outOfSyncKeys`), never copied. The file name must be **exactly 40 ASCII hex characters** (checked before any
  case-folding: `uppercased()` turns `ﬀ` into `FF`); a PDF body with any other name is only *counted*, its
  name never printed — and the name is judged **before** anything touches the file, because an I/O
  error carries the path (a failure looking at such an entry is skipped, deliberately). Folder names under `Records/` must be hashes (hex) and the names a layout error prints must be plain (ASCII letters, digits, space, `.`, `_`, `-`, at most 64 characters); the rest are counted, never named. 16-bit strings with an unpaired surrogate are rejected, not repaired to U+FFFD. The body is `<key>-blob` (a regular file — folders and symlinks are skipped)
  and is judged a PDF by its first five bytes; a record with a range holds part of a resource and is
  never listed. Any departure (other `Version N`, no `Records`, PDF bodies whose records all fail to
  parse) is an error that names what was seen — never an empty result. Small bodies stored inside the
  record (no `-blob`) are not covered; a PDF in a private window is not cached (#245); the eviction rules are unverified.
- **Copy**: `PDFCacheOutput.copyVerified` — the destination folder is opened **once** and everything
  after names entries relative to that fd (`fstatat`/`openat`/`renameatx_np`/`unlinkat`); source opened
  read-only; exclusive `0600` temp file (fixed-length name); `%PDF-` check on the first chunk;
  `CGPDFDocument` reads **the fd the copy was written with** (not the path) and every page's entry in the
  page tree must read (CoreGraphics is lazy: content streams and images are not decoded, so a document
  with an intact page tree and damaged content passes); the staging name must still be the verified inode;
  then `renameatx_np(RENAME_EXCL)` (`renameat` with `--force`). The destination text is split at the last `/`
  as plain text — never `standardizedFileURL`, which folds `..` lexically and expands a leading `~`, so
  with `--force` it replaced a file the person did not name — and the staged file is `fchmod`ed to 0600 and
  stripped of ACL entries before a byte is written (a folder can hand down an inheritable ACL). A
  destination inside Safari's cache folder, or the chosen PDF's temporary folder, is refused with or
  without `--force` (canonical paths through descriptors); the same-file check runs again right before the
  rename. The early "destination exists" refusal
  comes before the source is read, and a destination that is the source (same path, symlink or hard link,
  by device and inode) is refused even with `--force` — the real cache bodies are hard-linked into
  `Blobs/`. The staged-name check is an identity check, not a content check. A symlink destination is replaced as an entry; its target is never touched. If the staged file cannot be
  removed after a failure (an ACL can allow creating and deny removing), the error says it was left and where. The
  `beforePublish` parameter is a test seam that lets `PDFCacheTests` create the two races (destination
  appears after the early check; staged file replaced). **Threat model**: mistakes and stale state, not
  another same-user process rewriting the destination folder mid-run (it could read and write those
  files directly); symlinks *inside* Safari's cache folder are not defended against for the same reason.
- `--source webkit-pdfs` reads `WebKitPDFs-*` under the container's `tmp`. Those folders appeared after
  "Open with Preview" was pressed (one observation, no controlled experiment); the command never
  creates them or presses anything.

## Release binary（`make release-signed`, #280）

給**別人**用的 binary：Universal、Developer ID 簽章（hardened runtime ＋ **secure timestamp**）、
`NOTARIZE=1` 時送 Apple 公證。邏輯在 `scripts/release.sh`，`make test-release` 用 shim 測（不需憑證、
不連網）。步驟與「還沒量到的事」見 [`docs/release.md`](docs/release.md)。

- **腳本從不 `git tag`、`git push`、呼叫 `gh`。** 發出 release 是維護者親手的事，腳本只印指令。
  守住這條的是 `release-test.sh` 的 git shim 與「**每一次**執行都檢查 log」的結尾斷言，不是某一組斷言。
  shim 是 **allowlist**：只放行腳本實際用到的唯讀 subcommand（`rev-parse`、`status`、`ls-files`、`describe`、
  只做列表的 `tag`、`remote get-url`，以及目的地是 `.build/release-checkout/src` 的 `clone` 與在那份 clone 裡的 `checkout --detach`），其他一律拒絕並記錄；它不認得的帶值選項（如 `--config-env`）會讓值被
  當成 subcommand，同樣被拒（往安全的方向失敗）。腳本要多用一個 git subcommand，先確認它唯讀，再加進
  allowlist。它防的是回歸、不是沙箱：絕對路徑的 git 或 alias 繞得過。改腳本時不要為了「方便」加進去。
  **腳本跑完不等於 release 已發出**：它印出的指令才會發出，所以不要把「`scripts/release.sh` 成功」當成
  `common-release-flow` 的 post-release 觸發條件。
- `NOTARIZE` 預設 `0`：誤打 `make release-signed` 不會**送公證**，只產出 `dist/<tag>-DRYRUN/`。但預設的
  dry run 仍會用 `--timestamp` 向 Apple 的 timestamp 伺服器要時間戳（簽章雜湊會送出去），所以文件**不要**
  寫「什麼都不會送出」。`RELEASE_TIMESTAMP=none` 只拿掉 timestamp 伺服器；簽章與第一次執行時 macOS 會不會
  上網查憑證沒有量過，所以也**不要**把它寫成離線。`release-test.sh` 第 24 組守這兩類字句。
- 與 `install-signed` 的差別：Universal 建置、`--timestamp`、公證來回、以及「乾淨樹且 HEAD 恰好一個 release
  tag」的前置檢查。`install-signed` 不要加前三項。（兩者都用 hardened runtime。）
- 「乾淨樹」包含 `Sources/` 底下 git 忽略但 SwiftPM 仍會編譯的未追蹤檔；`status.showUntrackedFiles`、
  `.git/info/exclude`、全域 excludes 都不得讓它漏掉。HEAD 上有多個 `v[0-9]*` tag 時 `git describe` 會安靜地挑
  一個（annotated 的 rc 贏過 lightweight 的正式版），所以腳本要求恰好一個（浮動的 `v2` 也算，會被拒）。
- `Info.plist` 的 `CFBundleVersion` 必須是字串，而且逐位元組等於 tag 去掉 `v`（含 prerelease 那一段），否則建置之前就停（#672、#725）。讀的是 clone 裡 tag 的那一份，
  不是 checkout 的；`--version` 看不出這個值，因為它來自 `BuildVersion`。準備發布的 commit 要先改好再打 tag。
- 下載驗證的 `-R=` 要包含 Developer ID 的兩個 marker OID（`certificate 1[field.1.2.840.113635.100.6.2.6]`、
  `certificate leaf[field.1.2.840.113635.100.6.1.13]`），否則同 team 的 Apple Development 簽章也會過；2026-10-27
  對真的 Developer ID binary 實測過。team ID 取自 release notes 時，notes 與 binary 同一個通道，文件要照實寫，
  不要寫成「把檔案綁到你的 Developer ID」。
- **不要**把 Makefile 的 `NOTARIZE` 改成只收命令列（`$(origin NOTARIZE)`）：文件寫的
  `DEVELOPER_ID=<sha1> NOTARIZE=1 make release-signed` 就是環境變數形式，會壞掉。ENTITLEMENTS／DIST_DIR／
  BINARY_NAME 則由配方的 `env -u` 擋掉。
- 送審的 zip 用 `ditto -c -k --norsrc --noextattr`，**不要照 Apple 範例加 `--keepParent`**：對單一檔案它會把
  隨機暫存目錄名壓進去（實測）。
- 已量（2026-10-25 dry-run）：兩個切片都跑得動（x86_64 經 Rosetta）、DR 與 `install-signed` 的 binary 逐字相同。
  第一次真實送審（v2.7.0，2026-10-28）：`Accepted`，ticket 列出兩個切片的 cdhash；裸 Mach-O **不能** staple
  （`stapler` error 73）；`spctl`（連 `--ignore-cache`、`assessment:remote` 為 true）、`syspolicy_check`、
  `codesign --check-notarization` 對**已公證**的它都回答「未公證」，所以下載檢查不放 `spctl`。建置可重現：
  同一個 commit 的預演與正式 binary 程式碼逐位元組相同、cdhash 相同，ticket 也涵蓋預演 binary。
  **未量**：Gatekeeper 第一次執行下載（quarantine）檔時的行為、真 Intel Mac、Full Disk Access 授權實際延續。
  寫文件時不要把未量的寫成已證實。建置會警告 x86_64 對該 SDK 預設部署目標（macOS 27.0）已 deprecated（仍可建，
  binary 本身是 `minos 15.0`）。
- 印出的指令不帶行尾 `#` 註解（zsh 沒開 interactivecomments 時會當成參數）；該看到什麼另起一行寫。
  `gh` 那行的 `--repo` 從 `origin` 推出，只認 github.com 的 owner/name。
- 建置在 tag 的一份獨立 clone 裡跑（`.build/release-checkout/src`，#309），不在活的 checkout：建置要幾分鐘，別的
  session 會 commit 或切分支。**位置要固定**：binary 記著目的檔的絕對路徑，換位置 cdhash 就可能不同，而預演與正式版
  靠 cdhash 比對（`PROVENANCE`；不同只警告，不擋）。`mkdir` 也讓兩個 release 不會同時用它；被 SIGKILL 時會留下，下一次
  會拒絕並說明。依賴沿用這個 checkout 的 `Package.resolved`（`--force-resolved-versions`，沒有就拒絕）；這個檔不受 git
  追蹤，所以同一個 tag 在兩個 checkout 仍可能用不同的依賴，輸出裡有它的複本。要改成追蹤，得先改 `build-and-install`
  規格「git 忽略它」那一條。
- 簽章用什麼是釘住的（#310）：entitlements 必須**逐字等於** `release.sh` 裡的 `EXPECTED_ENTITLEMENTS_JSON`
  （建置前比檔案、簽完比每個切片實際帶的），改 `Entitlements.plist` 要同一個 commit 改那一行；team 由
  `EXPECTED_TEAM_ID` 指定，來自環境變數或 repo 根目錄被 git 忽略的 `.env`（**team ID 不寫進 repo**），沒有就拒絕；
  簽完再要求簽章滿足「`Info.plist` 的 identifier ＋ 該 team 的 Developer ID」這條 requirement。`.env` 只讀那一行，
  **不要改成 `source`**。這些檢查在 2026-12-20 的 v2.10.0 預演（`RELEASE_TIMESTAMP=none`、沒有公證）第一次遇到真的 Developer ID 簽章，全部通過。

## Self-update (`self-update`, #314)

`self-update` replaces the running binary with the latest release of
`PsychQuant/safari-browser`; `--check` (with `--json`) only reports. **Non-interfering**: it
never drives Safari or the UI. It requests `api.github.com` and the release download URLs
(GitHub redirects downloads to its asset storage; the redirect target is GitHub's choice, and
the bytes are held to the checksum and the designated requirement). In the install directory
it writes its binary, `<binary>.previous`, a lock file that stays, and transient
`.safari-browser.self-update.*` / `-prev.*` files (removed on exit, or by the next run that
takes the update lock after a kill).

- **Trust anchor = the installed binary's designated requirement.** Both binaries go through
  the shared `SignatureAssessment` (Developer ID durable shape, Apple Events entitlement);
  the new one also needs the hardened runtime flag and must pass
  `SecStaticCodeCheckValidity(new, all architectures, installedDR)`. Not "same team": the DR
  also pins the identifier, and it is what TCC compares for a Full Disk Access grant. An
  ad-hoc or Apple Development install is refused (no identity to compare).
- **Order matters**: lookup → classify → installed identity → directory writable → `flock`
  the lock file → running binary is the installed one → sweep leftovers → checksum asset →
  binary (cancelled past its limit) → sha256 in memory → stage at 0600 → candidate identity
  (strict) → mode 0755 → `--version` probe (one deadline for run and output) →
  `link(target, tmp)` → `rename(tmp, target.previous)` → `unlink(tmp)` → `rename(staged, target)` → stop daemons.
  Any failure removes the staging file and leaves the target's bytes and inode unchanged.
- **A daemon it did not stop keeps running the old binary.** Before #304 the handshake
  version was `SAFARI_BROWSER_BUILD_*`, not `BuildVersion`, so such a daemon also kept serving
  the new CLI with old code; after #304 the CLI sees a mismatch and runs stateless. The output
  says only what holds either way (searched directory, daemons not stopped). A running `mcp`
  server fails closed (`imageChangedError`) until restarted.
- **The running-binary check reads the file at the launch path**: a plain `mv` over it makes
  the hash comparison compare the new file with itself, so `SecCodeCheckValidity(running)` is
  required too (errSecCSStaticCodeChanged, -67034). Not covered by an automated test.
- **Never call `Process.waitUntilExit()` in async code here**: it spins a run loop and hung
  the probe on a cooperative thread. Poll `isRunning` with a bound.
- **Asset names are a contract with `scripts/release.sh`** (`SelfUpdateReleaseContractTests`).
- **Versions**: `vX.Y.Z[-N-g<hash>][-dirty]` is comparable; a build with a suffix on the
  latest tag is `ahead` and is never "updated" to it. A bare hash and `unknown` are
  `not-comparable`.
- **Kept out of the MCP catalog**, like `mcp`: it replaces the binary the MCP server runs
  from. `MCPToolCatalogTests` mirrors the exclusion.
- Logic lives in `Sources/SafariBrowser/SelfUpdate/` behind injected `SelfUpdateReleaseSource`,
  `SelfUpdateSignatureVerifier`, probe and daemon stopper; tests never use the network.
  A running-binary test compiles a tiny C program with `cc` (a copy of an arm64e Apple binary
  such as `/bin/sleep` is killed at launch off the system volume) and skips without a compiler.

## Tab PDFs (`save-pdf`, #338)

`pdf-cache` 讀磁碟快取，而 `no-store` 的回應不會進去。`save-pdf <path>` 在明確鎖定的分頁裡以 `fetch(location.href, {cache:'only-if-cached', mode:'same-origin'})` 讀 WebKit 持有的文件。**它與 pdf-cache 分開是刻意的**：pdf-cache 的契約是不執行 JavaScript、不操作 Safari（`PDFCacheTests` 在結構上釘住），不要把兩者合併，也不要在 pdf-cache 裡呼叫它（只有 no-match 訊息提到它）。

- **唯一的網路 API 是那一個 fetch**，失敗就失敗，不換 cache mode、不改走對話框（`testTheScriptNamesNoOtherWayToTheNetwork`）。`only-if-cached` 沒持有時不連網（沒有 service worker 控制、或沒帶 `--allow-service-worker` 的分頁；帶旗標的受控分頁見下一條），是在 Safari 27.2 上以伺服器紀錄量到的（`make test-save-pdf`，會開前景視窗，要 `E2E_SAVE_PDF_OK=1`），新版 Safari 要重跑。**一個例外擋不了**：回應的 CSP 擋 `connect-src` 又設了回報端點時，fetch 被擋的同時瀏覽器會 POST 違規報告，內含完整網址（離屏 WKWebView 量到）。頁面事前讀不到 CSP。
- **回應是 WebKit 為 PDF 文件合成的**（Safari 上量到存檔結果，離屏 WKWebView 上另外看得到回應本身，`make test-save-pdf-webkit` 不碰 Safari）：`TabPDFWebKitTests` 跑真正的 `TabPDFReader.read`，每個 `do JavaScript` 在真的 WebKit 裡執行，預設跳過（要開 WebKit 程序）。伺服器回 404、500、206，fetch 一律 200；經 302 到達的分頁 `redirected:false`；同網址兩個 view 內容不同時各回自己的；`no-store` 的 HTML 文件則回 TypeError。所以**不要加 `r.redirected`、`r.url` 這類檢查**（第 1 輪加過，是死碼，而 ScienceDirect 本身就走轉址），status 也不是保證：多數截斷檔由發布前的頁面檢查（`PDFCacheOutput.verifiedPageCount`）擋下（5% 到 99% 都打不開；206 回 100,162／250,406 bytes 時 fetch 回 200，到 publish 才被擋），但**不是全部**：有增量更新的 PDF 切在較早的 revision 是完整的 PDF，頁數較少、exit 0。指令存的是分頁持有的內容，也看不到伺服器說的完整長度，所以 README 明說這個限制（`testAPDFCutAtAnEarlierRevisionIsSavedAsTheTabHoldsIt`）。線性化 PDF 在慢速主串流時 WebKit 自己發 Range（量到 4 個），讀取期間 0 個、取回完整；fixture 的頁面要真的被引用，否則 `qpdf` 會把內容丟掉，什麼都沒量到。`r.status !== 200` 留著，給不這樣回答的引擎。**shim 回答什麼是測試自己寫的**，這些行為只有真的 WebKit 量得出來。
- **受 service worker 控制的分頁，沒帶 `--allow-service-worker` 就不讀**（#390，維護者 2026-11-27 的決定，comment 7201248012）。頁面腳本在 content type 檢查之後、`fetch` 之前看 `navigator.serviceWorker.controller`，有值而沒帶旗標就以 `service-worker` 結束，不呼叫 `fetch` 與 `performance`；訊息開頭固定是「A service worker controls this tab」（取全文的 skill 依它分類）。帶旗標才讀：網址在讀之前取一次，fetch 與判定共用；`blob()` 之後、大小檢查與編碼之前，以這次讀取的 resource entry（名稱去掉 fragment 後與讀取的網址相同、`initiatorType` 是 fetch、`startTime` 不早於讀取開始）取最大的 `workerStart`，判成 `not-seen`／`seen`／`unconfirmed`，有 `workerStart` 大於 0 的 entry 就是 `seen`，其次才看無法判讀的 entry；帶旗標時每一種判定都存。Swift 側再檢查一次：沒帶旗標的呼叫收到判定不是 `none` 的成功回覆，在讀 chunk 之前當成損壞的回覆。**不受控的分頁完全不呼叫 `performance`**（`testAnUncontrolledTabNeverReadsResourceTiming`）。**「service worker 不經手」只在 WebKit 還持有那份文件時成立**：Safari 27.3 上三種 service worker 都量過，位元組相同、伺服器與 service worker 都沒看到讀取；沒持有時（被丟掉，或網址被頁面改過），帶旗標的讀取照一般的 fetch 交給 service worker，`net` 那種會向網路送出請求（`testAControlledTabWhoseDocumentIsNotHeldReachesTheServiceWorker`、`testAControlledTabWhoseDocumentIsNotHeldAndIsAnsweredIsSeen`）。帶旗標而文件沒被持有時，寫出的檔是 service worker 的回答，可能與畫面上的不同；判定通常是 `seen`（timing 紀錄缺了是 `unconfirmed`），回答不是 200 或不是 PDF 就不寫檔。**判定是觀察值**：同網址在讀取期間的另一個 fetch 也算進去。**事前拒絕與判定都來自頁面自己的 JavaScript**：service worker 改不了，同源的腳本改得了（重新定義 `navigator.serviceWorker` 就能讓受控分頁看起來不受控，那時讀取在沒帶旗標的情況下送出，文件沒被持有時仍交給實際的 controller）。所以 `notHeld`、`badStatus`、`readFailed`、`bytesNotPDF` 只在可能經過 service worker 時提到它（`SavePDFFailure.ServiceWorkerPart`）：帶了旗標、頁面記下分頁受控時寫出這次讀取的判定與意思（帶旗標、受控而失敗時，頁面腳本的 `fail()` 以失敗當下已有的 timing 項目算出判定（讀完本文之後的失敗沿用那時算出的）；不受控的分頁從不設 `t0`，判定函式在碰 `performance` 之前就回傳）；頁面記下不受控時不提；紀錄讀不回來時寫條件句。頁面腳本判斷受控之後記在 slot 的 `s.ctl`，失敗時照 `shownScript` 的方式讀回 `<ctl>:<verdict>`，封閉狀態格式不動（#390 fix3）。`bytesNotPDF` 帶回傳那批位元組的讀取的判定。沒帶旗標的讀取直接說沒有送出請求。帶旗標時收到 `fail:service-worker:` 是這次呼叫不可能產生的回覆，當成損壞（`TabPDFReader.awaitCompletion`，#390 fix2、fix3）。說明句只講「這個網址的 timing 項目顯示……」，不寫成確定的事；超過大小上限的失敗也帶判定。**訊息的開頭照 v2.9.0**（取全文的 skill 依開頭分類），只有判定是 `seen`、`unconfirmed` 或紀錄讀不回來時，`bytesNotPDF` 才改說「What the read returned」（#390 fix4）。帶旗標、受控而讀回的位元組以 `%PDF-` 開頭卻讀不了時，丟出 `SavePDFFailure.unreadablePDF`：pdf-cache 那則訊息逐字照用，後面加判定（#390 fix5）。讀取被 WebKit 拒絕（`notHeld`）時沒有回答，說明句不說回答可能來自 service worker；讀回頁面的受控紀錄只在 60 秒期限之內做，讀回之後再檢查取消；受控紀錄只認 `no:none` 與 `yes:<判定>`（#390 fix6）。**WebKit 測試的「沒有請求」靠哨兵**：讀完之後頁面再 fetch 一個 service worker 會回報的網址，等它的回報與請求都進了紀錄、再等一下，才斷言期間只有哨兵的紀錄，以及瀏覽器在 fetch event 之後檢查 `sw.js` 有沒有更新的請求（它不是讀取文件，在紀錄裡的先後不一定，`onlySentinel` 不看順序）。這是很可能成立的推斷，不是保證：測試伺服器是多執行緒的，先前的回報可能走另一條連線（`flushThroughServiceWorker`；拿掉事前拒絕的 mutant 會讓這幾支測試列出漏進紀錄的請求）。WebKit 測試的 service worker 頁開在非持久的資料儲存，註冊不會留在測試程序裡。Safari 上的 e2e 這一支要人在旁邊跑（會開前景視窗，`open --new-window` 不照 `--profile`，#383；fixture 視窗一開好、任何案例之前就核對它在 `E2E_SAVE_PDF_PROFILE`，預設「個人」，不是就整輪停；設成 `-` 就在前景的 profile 跑、跳過 service worker 那一段，最後以 77 結束；埠沒指定時每次隨機挑，開頭印出 origin，伺服器起來了才繼續；開任何視窗之前先核對前景視窗的 profile，並記下已開的視窗，之後只收養、只關閉新開的那一個；問不到 Safari 的視窗或前景視窗就停；那兩個 scope 在這個 origin 已有註冊、或查舊註冊的頁面沒回答時，不跑 service worker 那一段；清理只註銷那兩個精確的 scope，主流程確認不了就算失敗；被 SIGKILL 時註冊會留在那個 origin，要到 Safari 的網站資料裡刪）。MCP 的 `safari.save-pdf` 由指令的參數定義產生，也帶這個旗標；維護者 2026-12-04 決定保留，MCP 用戶端跟 CLI 一樣可以選擇承擔這個代價（#390 comment 7406236967，`MCPToolCatalogTests` 釘住選項與說明）。
- **這個指令寫的腳本不含網址**：腳本會出現在 daemon log（#590 之前也是 `osascript` 的參數，行程清單看得到；現在由標準輸入交給它，例外是 `document-targeting`〈No script in the arguments of a process〉的封閉列舉；新增執行腳本的地方用 `SafariBridge.osascript(_:input:)`，不要用 `-e`）（逾時錯誤訊息自 #518 起只有程式名稱）（第 1 輪把網址放進腳本比對，兩條 verify 都抓到）。頁面只回 protocol、host、path，再經 `URLText.redactURL` 去路徑參數。頁面內的錯誤只回 `e.name`。**範圍只到這裡**：解析 `--url` 時會讀所有分頁的 URL（每個指令都如此），daemon 開著時 log 留下每個字串的前 256 bytes，網址去掉 query（#230）；`--url-exact` 要打完整網址，query 就在每個腳本的 guard 裡。不要寫成「簽章網址不離開頁面」。
- **身分靠 slot，不靠網址**：`ResultSlot` 只存在那份文件的 JS 環境裡，啟動之後分頁換了任何東西，下一步就讀不到（`pageReplaced`）。啟動之前，位置就是位置、pattern 就是 pattern，與其他指令相同（第 1 輪的「先讀網址再比對」只是把時間窗往前移）；輸出會列出讀到的網址。
- **傳輸**：50 MB 在 Safari 上約 31 秒（WKWebView 上 2 到 5 秒，不是同一條路）。base64 存進這次呼叫的 slot，`readBase64` 分塊讀回、逐塊解碼，解碼後的 byte 數要等於頁面報的 `Blob.size`，而頁面報的數字先複核才拿來配置。不要改用 `fetchResourceWithCookies`：它會發網路請求（#341 之前還用固定全域名稱，現在也是每個呼叫一個槽）。沒做在頁面上算雜湊比對：同長度的改寫偵測不到。
- **不需要 Full Disk Access，也不碰 Safari 的資料夾**：`PDFCacheOutput` 發布時的保護資料夾檢查原本假設呼叫者打得開（pdf-cache 打得開）。第一版因此在沒有 FDA 時整份傳完才失敗；測試程序有 FDA，2301 個測試都過，是 verify 讀碼抓到的。`writeVerified` 一律用 `protectedFoldersByPathOnly`，只比對路徑文字（`TabPDFReader.cacheFolderPath` 只解析到 `~/Library/Containers`，搬走過也看得到），不開也不 stat 那個資料夾（呼叫者把目的地指到裡面時例外，那是他要求的，隨後被拒）：沒有 FDA 時那是別的 app 的資料，碰了可能跳權限對話框，而 `sandbox-exec` 只重現 errno，重現不了對話框。重現沒有 FDA 的 errno 用 `sandbox-exec`，**但 Safari 拒絕 sandbox 裡的行程送 Apple Event**（`-10004`，連什麼都不禁止的 sandbox 也一樣），所以那個案例不能跑真的 Safari，只能跑 `FakePage`（`make test-save-pdf-webkit` 第二步）。
- **發布**（#712）：`PDFCacheOutput.writeVerified` 把記憶體裡的位元組直接寫進**目的資料夾**裡只有本人能讀的暫存檔（`.pdf-cache-<UUID>.tmp`，0600，寫入前去掉繼承的 ACL），確認 `%PDF-` 與每一頁讀得到之後才改名；失敗時刪掉暫存檔，原有的檔案不動。不另建資料夾，`$TMPDIR` 裡沒有副本。與 `pdf-cache` 的 `copyVerified` 共用 `publish`，差別在來源是記憶體（沒有同一檔案的檢查），以及保護資料夾只比對路徑。`refuseExistingDestination` 只是傳輸前的提早判斷，最終判定在 `writeVerified`。硬終止時暫存檔會留在目的資料夾（owner-only）。
- **錯誤**：`SavePDFFailure` 是封閉列舉。`notHeld` 只在 fetch 本身 reject 時使用，涵蓋「WebKit 沒持有完整文件」（被丟掉，或載入中止）與「CSP 擋下」：都是 `TypeError`，分不出來，訊息照實說；fetch 回答之後的失敗是 `readFailed`。啟動腳本沒回 `started` 是 `notScriptable`：WebKit 在 PDF 載入期間不執行任何腳本。分頁消失時經 `JSCommand.anchoredFailure` 指名目標，不列出全部 profile 的分頁。
- **daemon**：AppleScript 在有 live socket 時走 daemon（所有指令都一樣），寫檔留在 CLI 程序。每個腳本含槽名，各占編譯快取一項；第一塊的前 256 bytes 會進 daemon log（網址已縮短，#230），之後的塊只記大小。
- **實例**：ScienceDirect 上指令 1.7 秒存下 10 頁（2026-11-03）。**未量測**：WebKit 能持有多久（ScienceDirect 分頁 8 分鐘後仍在）；Safari 上 `text/pdf`（WKWebView 顯示成 PDF，e2e 不跑，怕觸發下載）；無 FDA 的環境下在真 Safari 上跑一次（見上，`sandbox-exec` 做不到）。
- 頁面可以覆寫 `fetch`、`FileReader`，連 `document.contentType` 也可以（檢查跑在同一個頁面世界裡），所以有腳本的頁面騙得過它。實際顯示 PDF 的文件沒有頁面腳本；威脅模型是失誤，不是惡意頁面。

## Install-signature guard：suite 本身被 gate 管（#119, round 10）

#122 後的 authoritative policy 位於 `Sources/SafariBrowser/Utilities/SignatureAssessment.swift`，
由 runtime 與 guard 共用；`scripts/verify-install-signature.swift` 只負責 CLI 參數、訊息與退出碼。
使用 `scripts/build-signature-guard.py` 編譯：它將兩份原始碼組成臨時 compilation unit。
Mutation gate 也以相同 helper 產生的完整 source 為輸入，因此把 policy 搬檔不會漏掉 mutant。
新增修法的 `@mutant` 宣告放在實際修法旁，無論它位於 shared assessment 或 CLI wrapper。


`scripts/verify-install-signature.swift` 回答一個問題：這支 binary 上的 Full Disk Access
授權，之後還會不會生效？（TCC 存的是 designated requirement，ad-hoc 簽章的 DR 就是 cdhash
本身，所以 rebuild 後授權安靜失效。）它的測試是 `Tests/install-signature-test.sh`。

**改這支 guard 或改它的 suite，要跑的是 `make test-mutation-gate`，不是只看 suite 綠。**

```bash
make test-mutation-gate                # 18/18 mutant 全殺才算過
make test-install-signature-strict     # 斷言數看結尾的 Passed: 行；需兩個 signing identity，拒絕部分執行
```

### 為什麼 suite 綠不算證據

九輪 review 之後這份 suite 有 35 個綠斷言。Round 9 用 mutation test 量它值多少——把修法
逐一退回：R5 的 `isOurInstall`、R7 的 `targetIsPrintable`、R8 的 entitlement 型別階梯，
**每一個都是 35/35、exit 0**。Round 10 推廣後的數字是**十六個宣告的修法，八個存活**。

（上面指令寫 18 不是 16：第十七個宣告是 round 10 自己修掉的 `isOurInstall` 路徑正規化
缺陷——新斷言抓到的，當場補上宣告；第十八個是 #139 的 `all-architecture-seals`。先量到的是
16 個裡有 8 個存活，現在 gate 管 18 個。）

這是**一個**缺陷不是八個：每一輪都為「剛修好的那個輸入」加斷言，而從來沒有一輪問過那些
斷言看不看得見修法被拿掉。所以 suite 綠從第一輪起就不是關於那些修法的證據，而九次連續
綠燈是同一個非證據的九個實例。

兩個存活方式說明問題是結構性的：

- `usage-unknown-option` 存活，而斷言「misspelled flag is a usage error」**仍然綠**——退回
  修法後 `--require-shapee` 變成 positional、湊成三個 positional、觸發 *extra-path* 檢查，
  照樣回 64。那個斷言走的是它從未測到的另一條分支。
- **三個存活者是「印了不該印的東西」** —— 對別人的軟體印 `rm -f`。既有 35 個斷言全部檢查
  exit code 或工具**會印**的字串；任何關於「印了什麼」的斷言都看不見這一類。因此有了
  `assert_says_not` 與 `assert_no_forged_line`。

### 三件不可混淆的事（每一件都至少犯過一次）

| 不是 | 是 |
|------|-----|
| suite exit code 非零 | **具名斷言**由 PASS 翻 FAIL（fixture 損壞與 skip 記帳也會讓 suite 非零退出，兩者都不證明任何東西看得見那個 mutation）|
| mutant 編譯失敗算 kill | 算 **gate error**——把它當 kill 就是 gate 在認證自己的故障 |
| baseline 有 skip 也能跑 | **拒絕起跑**——不能對沒跑到的 case 下任何結論 |

為了第一條，suite 有 `INSTALL_SIGNATURE_RESULT_LOG`（每個斷言一行 `PASS|FAIL|SKIP` + label）。
**label 是 gate 的 join key，不可隨 verifier 的答案變動** —— `(exit $rc)` 這類細節放
`pass` 的第二個參數，印但不記錄。寫新斷言時守住這點。

### Mutant 宣告寫在修法那一行之上，不寫在清單裡

格式：`// @mutant(<id>) <from> => <to>`，目標是下一個非空白非註解行，`<from>` 在該行必須
恰好出現一次。

這個位置不是風格選擇。**Round 7（`^[0-5]$`）與 round 8（硬寫的 `10`）都敗在同一件事：
關於這支 guard 的事實被手抄了第二份。** 清單放在 gate 裡就是同一個物件。宣告綁在原始碼上，
refactor 掉那段文字會讓 gate **報錯**，而不是安靜地無事可退。

同理，**宣告裡不要寫 `exit(N)` 字面值**——suite 會從原始碼 grep `exit(N)` 來比對「有文件的
退出碼」與「可達的退出碼」，註解裡的字面值會污染那個 cross-check。改用條件式 mutation
（`sealStatus == errSecCSUnsigned => false`）。

### 兩個邊界（gate 管不到的部分）

1. **gate 不保證「每個修法都有宣告」。** 修法可以只有一個字元，沒有任何抽取能分辨哪一行
   在關一個 review finding。**新修法要附一個宣告，這是 review 義務，不是機械檢查。**
2. **宣告的替換若編譯通過但不改變行為，會被誤讀成存活者。** 原始碼相同會被機械擋掉；語意
   no-op 不會——實測 `swiftc` 對相同輸入**不是位元可重現**，比較編譯產物這條路不可用。
   看到存活者時，先確認那個 revert 真的改變了某個答案，再去補斷言。

`make test-mutation-gate` 刻意不併入 `test-all`：19 次編譯＋跑 suite（baseline 加 18 個
mutant 各一次）、需兩個 signing identity。Round 6 已經量過「為少數人設的閘把所有人的綠燈弄紅」的後果。
