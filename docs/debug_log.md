# Debug Log - UART Project

> **目的**：記錄除錯過程「現象→假設→驗證→修正→心得」| 面試時展示系統化除錯方法論  
> **格式**：時間 + 現象 + 假設 + 驗證方式 + 根因 + 修正 + 學到什麼  
> **更新時機**：每次遭遇異常、卡關 > 30 分鐘、或發現新問題時

---

## 除錯索引

| 日期 | 專案版本 | 模組 | 現象摘要 | 狀態 | 關鍵學習 |
|------|----------|------|----------|------|----------|
| 2025-07-15 | v1.0 | TX | `tx_busy` 多等 1 cycle 才釋放 | ✅ 解決 | 計數器邊界條件 off-by-one |
| 2025-07-20 | v1.0 | RX | 採樣點偏離中心、錯誤率高 | ✅ 解決 | 採樣點需在真正中心點 |
| 2025-07-25 | v1.0 | RX | Reset 後立即誤啟動 | ✅ 解決 | 需下降沿偵測 + IDLE 穩定檢查 |
| 2025-08-01 | v1.0 | TB | 位元順序解碼錯誤 (0x6F→0xF6) | ✅ 解決 | Verilog LSB first、TB 需對齊 |
| 2025-08-05 | v1.0 | RX | `check_p` 後多等 1 cycle | ✅ 解決 | 計數器邏輯分支不完整 |
| 2025-08-10 | v1.1 | RX | 狀態機 if-else 合成警告、行為異常 | ✅ 解決 | 雙段式狀態機避免 latch |
| 2026-12-06 | v1.1 | 全專案 | 專案結構重組、文檔建立 | ✅ 完成 | 標準化流程建立 |

---

## 詳細除錯記錄

### DBG-001: TX busy 釋放晚 1 Cycle (v1.0 → v1.1)

**現象**
- TX 傳輸 10 bits (Start + 8 Data + Stop) 結束後，`tx_busy` 維持高電位多 1 個 BAUD_PERIOD 才降低
- 波型顯示：第 9 個 bit (Stop bit) 結束時 `bit_c == 9`，但 `tx_busy` 在 `bit_c == 10` 才釋放

**假設**
1. 計數器邊界條件寫錯：`bit_c == 10` 應為 `bit_c == 9`
2. 狀態機跳轉邏輯有誤，多執行 1 個狀態
3. `bit_c` 計數器初始值或遞增邏輯有誤

**驗證方式**
1. 在 TB 加入 `$display("bit_c=%d, state=%s", bit_c, state.name())` 追蹤
2. EPWave 觀察 `bit_c`、`state`、`tx_busy` 時序關係
3. 手動計算：10 bits × 1 個 BAUD_PERIOD = `bit_c` 應計數 0→9 (共 10 個值)

**根因**
- 程式碼：`if (bit_c == 10) tx_busy <= 1'b0;`
- 實際位元索引：0(Start) ~ 9(Stop) = 共 10 個位元
- `bit_c` 從 0 遞增到 9 即完成第 10 個位元，`bit_c == 9` 應釋放 busy
- 錯誤將「位元數量 10」與「計數器終值 9」混淆

**修正**
```systemverilog
// v1.0 錯誤
if (bit_c == 10) tx_busy <= 1'b0;

// v1.1 修正
if (bit_c == 9) tx_busy <= 1'b0;  // 9 = 10 bits - 1
```

**心得**
- 計數器邊界條件永遠要手動推算：N 個項目 → 索引 0 到 N-1
- 波型觀察時要同時看計數器值、狀態、輸出訊號三者關係
- 這類 off-by-one 是最常見也最隱蔽的 bug，單元測試必須覆蓋邊界

---

### DBG-002: RX 採樣點偏離真正中心點 (v1.0 → v1.1)

**現象**
- 特定資料模式 (如 0x55, 0xAA) 接收正確，但隨機資料偶發錯誤
- 錯誤率隨時脈頻率偏離、鮑率誤差增加而上升
- v1.0 使用 `check_p = BAUD_PERIOD/2 = 217` 作為採樣點

**假設**
1. 採樣點設定錯誤：`BAUD_PERIOD/2` 非真正中心點
2. 時脈抖動導致採樣點漂移
3. Start bit 偵測時機有誤，導致後續位元對齊偏移

**驗證方式**
1. 理論分析：UART 位元傳輸週期 = BAUD_PERIOD，中心點 = BAUD_PERIOD/2
2. 但實際狀態機：偵測到下降沿 → 進入 RX_START → 等待 1 個 BAUD_PERIOD → 進入 RX_DATA[0]
3. 此時已過 1 個完整 BAUD_PERIOD，正處於 Data bit 0 的**開始**，非中心
4. 在 `RX_DATA` 狀態中，每過 1 個 BAUD_PERIOD 採樣 1 次
4. 第 1 個 BAUD_PERIOD 結束時 (bit_c == BAUD_PERIOD-1) 正好是 Data bit 0 的**中心點**
5. 波型驗證：在 `bit_c == 433` 時採樣，多組隨機資料 100% 正確

**根因**
- 誤以為 `check_p = BAUD_PERIOD/2` 即中心點
- 實際上狀態機已「前進」1 個 BAUD_PERIOD，需在當前 BAUD_PERIOD 結束時採樣
- `BAUD_PERIOD/2` 是相對於位元開始的中心點，但狀態機進入 `RX_DATA` 時位元已開始 1 個週期

**修正**
```systemverilog
// v1.0
localparam CHECK_P = BAUD_PERIOD / 2;  // 217
if (bit_c == CHECK_P) rx_data[bit_idx] <= rx;

// v1.1
if (bit_c == BAUD_PERIOD - 1) rx_data[bit_idx] <= rx;  // 433
```

**心得**
- 狀態機進入時機會影響後續時序基準，必須從「進入狀態的那一刻」重新計算
- 中心點採樣是 UART 抗干擾核心，偏離中心點 1-2 cycles 就會顯著增加錯誤率
- 理論推導 + 波型驗證 兩者缺一不可

---

### DBG-003: RX Reset 後立即誤啟動 (v1.0 → v1.1)

**現象**
- TB 中測試「接收過程 Reset 中斷」：Reset 釋放後，RX 模組立即進入 `RX_START` 狀態
- 即使 RX 輸入線維持高電位 (Idle)，模組仍誤判為 Start bit
- 導致接收錯亂、產生錯誤的 `rx_done` 和 `rx_data`

**假設**
1. Reset 釋放時的時序問題：`rst_n` 釋放與 `clk` 上升沿競爭
2. 無下降沿偵測：直接偵測 `rx == 0`，Reset 後 RX 線若為 0 即誤觸發
3. 狀態機 Reset 後初始狀態設定錯誤

**驗證方式**
1. 波型觀察：Reset 釋放瞬間 `rx` 訊號狀態、狀態機跳轉
2. TB 測試：Reset 釋放後強制 `rx = 1` 維持 100 cycles，觀察是否誤啟動
3. 代碼檢視：`IDLE` 狀態啟動條件

**根因**
- v1.0 啟動條件：`if (rx == 1'b0) next_state = RX_START;`
- Reset 釋放瞬間若 `rx` 為 0 (或仿真初始值為 0)，立即滿足條件
- UART 線路 Idle 應為高電位 (1)，Start bit 為下降沿 (1→0)
- 缺少下降沿偵測機制

**修正**
```systemverilog
// v1.1 新增下降沿偵測
logic rx_dly;
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rx_dly <= 1'b1;
    else rx_dly <= rx;
end

// 啟動條件：偵測 1→0 下降沿
if (state == IDLE && rx_dly == 1'b1 && rx == 1'b0) 
    next_state = RX_START;
```

**心得**
- 通訊協議的啟動條件通常基於邊緣而非電平 (UART Start bit、I2C Start condition、SPI CS 邊緣)
- 同步 Reset 釋放後的第一個 cycle 需特別小心訊號初始值
- `rx_dly` 雙暫存器也是 CDC (Clock Domain Crossing) 基礎技巧

---

### DBG-004: 位元順序解碼錯誤 (TB 問題)

**現象**
- TB 手動輸入資料 `8'b01101111` (0x6F = 111)，但解碼後變成 `8'b11110110` (0xF6 = 246)
- 硬體 RX 輸出與 TB 預期不符，最初懷疑 RTL 有誤

**假設**
1. RTL 移位方向錯誤 (MSB first vs LSB first)
2. TB 預期值計算錯誤
3. UART 協議本身是 LSB first，但 TB 寫成 MSB first

**驗證方式**
1. 查閱 UART 協議標準：傳輸順序 = Start bit → **LSB first** → MSB → Stop bit
2. 檢視 RTL：`rx_data[bit_idx] <= rx;` 其中 `bit_idx` 從 0 遞增到 7 → **LSB first 正確**
3. 檢視 TB：手動構建預期值時用了 `8'b01101111` (MSB first 寫法)，但實際傳輸順序是 LSB first
4. 修正 TB：`8'b11110110` (0xF6) 才是 LSB first 傳輸 `0x6F` 的線上波型

**根因**
- TB 測試向量寫錯：以人類閱讀習慣 (MSB left) 寫入，但 UART 線上是 LSB first
- RTL 實作正確，純屬 TB 理解偏差

**修正**
```systemverilog
// TB 修正：LSB first 寫法
// 要傳 0x6F (01101111)，線上順序：1→1→1→1→0→1→1→0
localparam logic [7:0] TEST_DATA_1 = 8'h6F;  // RTL 內部正確儲存為 0x6F
// TB 預期值直接用 0x6F，驗證 rx_data == 8'h6F
```

**心得**
- 協議層面的位元順序 (LSB/MSB first) 是最容易搞錯的地方
- RTL 實作時要註解清楚移位方向
- TB 測試向量要從「線上波型」角度思考，而非「記憶體數值」角度
- 這也是為什麼 v1.1 導入 Task 封裝：`send_data(8'h6F)` 直接用數值，內部處理順序

---

### DBG-005: RX check_p 後多等 1 Cycle (v1.0)

**現象**
- RX 在每個 `check_p` 採樣點後，需再等 1 個 clock cycle 才繼續 `bit_c` 遞增
- 波型顯示：`check_p` 觸發 → 1 cycle 空檔 → `bit_c` 繼續計數
- 最初誤以為是 clock 錯位或狀態機 bug

**假設**
1. 計數器遞增邏輯有條件分支漏掉
2. 狀態機在 `RX_CHECK` 狀態多停留 1 cycle
3. 組合邏輯延遲導致時序錯位

**驗證方式**
1. 代碼細讀：發現 `if (bit_c == check_p) ... else bit_c <= bit_c + 1;` 結構
2. 當 `bit_c == check_p` 時，進入 `if` 分支，**未執行 `bit_c <= bit_c + 1`**
3. 下一 cycle `bit_c` 維持原值，再下一 cycle 才進入 `else` 繼續遞增
4. 這導致每個位元實際佔用 `check_p + 2` cycles 而非 `check_p + 1`

**根因**
- `if-else` 結構導致計數器在特定條件下「少加 1」
- 應該無條件遞增 `bit_c`，採樣作為並行動作

**修正 (v1.1 雙段式狀態機統一計數器)**
```systemverilog
// v1.1: 統一在 always_ff 中無條件遞增
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) bit_c <= 0;
    else if (state == RX_START || state == RX_DATA || state == RX_STOP) begin
        if (bit_c == BAUD_PERIOD - 1) bit_c <= 0;
        else bit_c <= bit_c + 1;
    end else begin
        bit_c <= 0;
    end
end

// 採樣為並行動作，不影響計數器
if (state == RX_DATA && bit_c == BAUD_PERIOD - 1)
    rx_data[bit_idx] <= rx;
```

**心得**
- 計數器遞增邏輯應與狀態機條件分離，避免條件分支導致計數異常
- 「採樣」是觀察動作，「計數」是時序動作，兩者應正交
- 這也是雙段式狀態機優於單段式 if-else 的原因之一

---

### DBG-006: RX 狀態機 if-else 合成警告與行為異常 (v1.0 → v1.1)

**現象**
- v1.0 RX 使用單一 `always_ff` + 大量 if-else 實作狀態機
- 合成器警告：`inferred latch for next_state`、`incomplete case`
- 波型行為不穩：有時狀態卡住、有時跳錯狀態

**假設**
1. if-else 未覆蓋所有情況 → 推測 latch
2. 組合邏輯與時序邏輯混雜 → 競爭條件
3. 狀態編碼非 one-hot → 狀態轉換邏輯複雜

**驗證方式**
1. 啟用 Lint 檢查：確認 latch 警告
2. 代碼重構嘗試：改為 `always_comb` + `always_ff` 分離
3. 形式化驗證 (若可用)：檢查狀態機完整性

**根因**
- 單一 `always_ff` 中混合組合邏輯 (next_state 決定) 與時序邏輯 (state 更新)
- if-else 分支未完整覆蓋所有 state × input 組合
- 合成器對不完整條件推測 latch 以保持先前值

**修正**
- 重構為標準雙段式 (DD-003)
- 使用 `typedef enum` 明確狀態編碼
- `always_comb` 強制全域賦值，漏 case 編譯報錯
- `always_ff` 只負責暫存器更新

**心得**
- **永遠使用雙段式狀態機**：組合邏輯決定下一狀態、時序邏輯更新狀態暫存器
- `always_comb` 是防呆利器：漏 case 直接編譯錯誤，不會產生 latch
- SystemVerilog `enum` + `case` 是狀態機最佳實踐
- 形式化驗證工具 (Jasper) 要求此架構

---

### DBG-007: 專案結構重組與文檔標準化 (2026-12-06)

**現象**
- 專案檔案散亂根目錄、版本靠檔名管理、無 Git 歷史、文檔缺失
- 無法證明迭代過程、面試時無法展示工程化能力

**假設**
1. 需建立標準專案結構 (rtl/tb/sim/docs/local_ref)
2. 需引入 Git 版控 + CHANGELOG + WORKLOG
3. 需標準化文檔體系 (architecture/waveform/design_decisions/debug_log)

**驗證方式**
1. 參考 `research/B_Side_Project_Iteration_Checklists.md` 規範
2. 重組現有檔案到標準目錄
3. 建立核心文檔模板
4. 初始化 Git、建立 v1.0 基線 Tag

**修正/執行**
- 完成目錄結構重組 (見 `architecture.md` 專案結構圖)
- 現有檔案歸位：最新版 → `rtl/`/`tb/`、舊版 → `local_ref/legacy/`
- 大型二進位 → `local_ref/`
- 建立：`.gitignore`、`README.md`、`CHANGELOG.md`、`WORKLOG.md`
- 建立：`docs/` 4 核心文檔骨架
- 準備 Git Commit + Tag `v1.0-uart-txrx`

**心得**
- **工程化從「整理」開始**：亂糟糟的專案無法證明任何能力
- **文檔是為了未來的自己**：6 個月後你會忘記為什麼這樣設計
- **標準化有成本但回報極高**：每次新專案複製模板即可、面試官一眼識別專業度
- **Git 歷史是鐵證**：檔名版本管理 (v1.0/v1.1) 完全無法取代 Commit 歷史

---

## 🔧 除錯方法論總結

| 步驟 | 動作 | 工具/技巧 |
|------|------|-----------|
| 1. 現象確認 | 複現問題、記錄波型/Log/錯誤訊息 | EPWave、$display、EDA Playground |
| 2. 假設產生 | 列出 3-5 個可能原因、按可能性排序 | 代碼閱讀、協議標準、經驗直覺 |
| 3. 驗證設計 | 設計最小實驗、單一變因測試 | 波型觀察、Assertion、TB 隔離測試 |
| 4. 根因定位 | 縮小範圍至具體行邏輯、訊號 | 代碼走查、時序分析 |
| 5. 修正實施 | 最小化修改、保持向後相容 | 重構而非重寫、加註解 |
| 6. 回歸驗證 | 全測試向量跑通、邊界條件驗證 | EDA Playground 批次跑 |
| 7. 記錄沉澱 | 寫入 `debug_log.md`、更新 `design_decisions.md` | 模板化記錄、關聯 Commit |

---

## 🔗 相關文檔
- `design_decisions.md` - 修正對應的設計決策 (DD-001~007)
- `waveform_analysis.md` - 驗證用波型截圖
- `architecture.md` - 修正後的架構實作
- `../CHANGELOG.md` - 版本修正摘要
- `../WORKLOG.md` - 逐日除錯紀錄