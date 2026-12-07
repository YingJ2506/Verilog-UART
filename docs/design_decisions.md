# Design Decisions Log - UART Project

> **目的**：記錄關鍵設計決策、替代方案比較、選擇理由、影響範圍 | 面試時展示設計判斷力、權衡思維  
> **格式**：決策編號 + 背景 + 方案比較 + 選擇 + 理由 + 影響  
> **更新時機**：每次重大設計選擇時

---

## 決策索引

| 決策編號 | 主題 | 狀態 | 相關模組 | 日期 |
|----------|------|------|----------|------|
| DD-001 | 參數化範圍選擇 | ✅ 完成 | uart_tx, uart_rx | 2025-08 |
| DD-002 | 輸出邏輯分離模式 | ✅ 完成 | uart_tx, uart_rx | 2025-08 |
| DD-003 | RX 狀態機架構風格 | ✅ 完成 | uart_rx | 2025-08 |
| DD-004 | 採樣點選擇 | ✅ 完成 | uart_rx | 2025-08 |
| DD-005 | Reset 策略與啟動保護 | ✅ 完成 | uart_rx, uart_tx | 2025-08 |
| DD-006 | 斷言策略 | ✅ 完成 | uart_tx, uart_rx | 2025-08 |
| DD-007 | TB 封裝風格 | ✅ 完成 | uart_tx_tb, uart_rx_tb | 2025-08 |
| DD-008 | 介面訊號命名慣例 | ✅ 完成 | 全專案 | 2025-07 |
| DD-009 | 版本管理與發布策略 | ✅ 完成 | 專案級 | 2026-12 |

---

## DD-001: 參數化範圍選擇

### 背景
v1.0 硬編碼：`CLK_FREQ=50MHz`、`BAUD_RATE=115200`、`DATA_WIDTH=8`、`STOP_BITS=1`。需支援不同 FPGA 平台、不同鮑率需求。

### 方案比較

| 方案 | 參數化範圍 | 優點 | 缺點 |
|------|------------|------|------|
| A: 最小參數化 | 僅 `BAUD_RATE` | 簡單、改動最小 | 無法支援不同時脈、資料寬度 |
| B: 完整參數化 | `CLK_FREQ`、`BAUD_RATE`、`DATA_WIDTH`、`STOP_BITS`、`PARITY_EN` | 最大彈性、可復用性強 | 參數驗證複雜、BAUD_PERIOD 需整除 |
| C: 參數化 + localparam 驗證 | B + `initial` block 檢查 | 編譯期捕獲錯誤參數 | 需支援 SystemVerilog |

### 選擇：方案 B (v1.1 實作) + 規劃方案 C (v2.0)

### 理由
- `CLK_FREQ` 與 `BAUD_RATE` 分離 → 支援不同 FPGA 時脈 (50/100/200 MHz)
- `DATA_WIDTH` 參數化 → 未來支援 7/9 bits (UART 變體)
- `STOP_BITS` 參數化 → 支援 1/1.5/2 stop bits
- `PARITY_EN` 預留 → v2.0 Parity 功能擴充
- `BAUD_PERIOD = CLK_FREQ / BAUD_RATE` 在 `localparam` 計算，編譯期常數

### 影響
- 所有計數器位寬需根據 `BAUD_PERIOD` 動態決定 → 使用 `$clog2(BAUD_PERIOD)` (SystemVerilog)
- Testbench 同步參數化，驗證多組參數組合
- 文檔需記錄參數合法範圍 (如 `CLK_FREQ / BAUD_RATE` 需 ≥ 16 以確保採樣精度)

---

## DD-002: 輸出邏輯分離模式 (`assign output = output_reg`)

### 背景
v1.0 直接在 `always_ff` 中對 `output` 賦值，邏輯與暫存器混雜，易產生 latch、難以形式化驗證。

### 方案比較

| 方案 | 風格 | 優點 | 缺點 |
|------|------|------|------|
| A: 直接賦值 | `always_ff: output <= ...` | 簡潔、少一個訊號 | 組合/時序邏輯混雜、難以加 `assert`、輸出可能有毛刺 |
| B: 暫存器 + assign | `always_ff: output_reg <= ...` + `assign output = output_reg` | 邏輯/時序分離、輸出無毛刺、易加斷言、形式化友善 | 多一個訊號宣告 |

### 選擇：方案 B

### 理由
- **無毛刺輸出**：暫存器輸出天然無組合邏輯毛刺，關鍵介面訊號 (tx、rx_done、tx_busy) 需乾淨
- **形式化驗證友善**：`output_reg` 可直接被 SVA 觀察、約束
- **除錯可見性**：波型中同時可見 `output_reg` (時序) 與 `output` (輸出)
- **擴充性**：未來加入輸出邏輯 (如 parity 計算) 只改組合邏輯，不動時序

### 影響
- 所有輸出訊號統一採用此模式
- 內部暫存器命名慣例：`<signal>_reg` 或 `<signal>_s`

---

## DD-003: RX 狀態機架構風格 (`always_comb` + `always_ff`)

### 背景
v1.0 使用單一 `always_ff` 搭配 if-else 實作狀態機，邏輯分散、易漏 case、合成器可能推測 latch。

### 方案比較

| 方案 | 架構 | 優點 | 缺點 |
|------|------|------|------|
| A: 單一 always_ff + if-else | 時序+組合混在一起 | 代碼行數少 | 易漏 else→latch、難閱讀、形式化困難 |
| B: always_comb (next_state) + always_ff (state_reg) | 標準雙段式 | 組合/時序分離、無 latch 風險、易閱讀、形式化標準 | 多一個 next_state 訊號 |
| C: One-hot 編碼 + case | B 的變體 | 狀態轉換表驅動、覆蓋率友善 | 編碼手動維護 |

### 選擇：方案 B (v1.1 實作)

### 理由
- **零 Latch 風險**：`always_comb` 強制全域賦值，漏 case 編譯報錯
- **形式化驗證標準**：Jasper/VC Formal 期望此架構
- **覆蓋率友善**：狀態轉換明確、易收集 state/transition coverage
- **可維護性**：新增狀態只改 `always_comb` 的 case 表

### 實作細節
```systemverilog
typedef enum logic [2:0] {
    IDLE      = 3'd0,
    RX_START  = 3'd1,
    RX_DATA   = 3'd2,
    RX_STOP   = 3'd3
} state_t;

state_t state, next_state;

// 組合邏輯：下一狀態
always_comb begin
    next_state = state;
    case (state)
        IDLE:       if (!rx) next_state = RX_START;
        RX_START:   if (bit_c == BAUD_PERIOD-1) next_state = RX_DATA;
        RX_DATA:    if (bit_c == BAUD_PERIOD-1 && bit_idx == DATA_WIDTH-1) next_state = RX_STOP;
        RX_STOP:    if (bit_c == BAUD_PERIOD-1) next_state = IDLE;
        default:    next_state = IDLE;
    endcase
end

// 時序邏輯：狀態暫存 + 輸出/計數更新
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= IDLE;
    else state <= next_state;
    // ... 輸出與計數器邏輯
end
```

### 影響
- 所有新增狀態機採用此架構
- 現有 TX 狀態機較簡單維持單段式，但規劃 v2.0 統一重構

---

## DD-004: 採樣點選擇 (`BAUD_PERIOD-1` vs `BAUD_PERIOD/2`)

### 背景
UART 接收需在位元中心點採樣以最大化抗干擾容限。v1.0 使用 `check_p = BAUD_PERIOD/2`。

### 方案比較

| 方案 | 採樣點 | 抗干擾容限 | 實作複雜度 |
|------|--------|------------|------------|
| A: `BAUD_PERIOD/2` | 第 217 cycle (434/2) | 理論最佳，但實際偏離 | 簡單 |
| B: `BAUD_PERIOD-1` | 第 433 cycle (最後一 cycle) | 真正中心點 (下一位元開始前) | 簡單 |
| C: 可程式化採樣點 | 參數化 `SAMPLE_POINT` | 最大彈性 | 複雜 |

### 選擇：方案 B (v1.1 實作)

### 理由
- **時序對齊分析**：
  - Start bit 偵測到下降沿 → 進入 `RX_START` → 等待 `BAUD_PERIOD` cycles → 進入 `RX_DATA[0]`
  - 此時已過 1 個 BAUD_PERIOD，正好在 Start bit 結束、Data bit 0 開始
  - `RX_DATA` 狀態持續 `DATA_WIDTH` 個 BAUD_PERIOD
  - 每個 BAUD_PERIOD 結束時 (`bit_c == BAUD_PERIOD-1`) 即為**當前位元的中心點**
- **波型驗證**：多組測試向量 (0x55, 0xAA, 0x00, 0xFF, 隨機) 全部通過
- **簡潔性**：無需額外參數、計數器邏輯統一

### 影響
- 文檔需清楚說明為什麼不是 `/2` (常見誤區)
- 若未來支援過採樣 (16x/8x)，需重新設計採樣邏輯

---

## DD-005: Reset 策略與啟動保護

### 背景
v1.0 使用同步 Reset (active-low `rst_n`)，但 RX 缺乏啟動保護，Reset 釋放後若 RX 線為低電位會誤觸發。

### 方案比較

| 方案 | Reset 類型 | 啟動條件 | 優點 | 缺點 |
|------|------------|----------|------|------|
| A: 同步 Reset + 直接偵測 | 同步 | `rx == 0` | 簡單 | Reset 後誤觸發風險高 |
| B: 同步 Reset + 下降沿偵測 | 同步 | `rx_dly==1 && rx==0` | 避免靜態低電位誤觸發 | 需額外暫存器 |
| C: 非同步 Assert + 同步 Release | 非同步/同步 | B + 同步釋放 | 亞穩態防護最強 | Reset 樹複雜 |

### 選擇：方案 B (v1.1 實作) + 規劃方案 C (v2.0 正式環境)

### 理由
- **下降沿偵測 (`rx_dly`)**：UART 線路 Idle 為高電位，Start bit 為下降沿 (1→0)。唯有真正的 Start bit 會產生下降沿，靜態低電位 (Reset 後、線路故障) 無下降沿
- **雙重保護**：
  1. 下降沿偵測：`rx_dly == 1'b1 && rx == 1'b0`
  2. IDLE 穩定檢查：Reset 釋放後需在 IDLE 狀態觀察到穩定高電位才允許啟動
- **同步 Reset 簡化**：無非同步 Reset 跨時脈域問題，適合單時脈 UART

### 實作細節
```systemverilog
logic rx_dly;
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rx_dly <= 1'b1;
    else rx_dly <= rx;
end

// IDLE 狀態啟動條件
if (state == IDLE && rx_dly == 1'b1 && rx == 1'b0) begin
    next_state = RX_START;
end
```

### 影響
- Testbench 需驗證：Reset 釋放時 RX=0 不啟動、Reset 後 RX=1 穩定再拉低才啟動
- 文檔記錄 Reset 時序要求：`rst_n` 保持 ≥ 2 cycles、釋放後 RX 需維持高電位 ≥ 1 BAUD_PERIOD

---

## DD-006: 斷言策略

### 背景
v1.0 無斷言。v1.1 導入 `assert` 提升設計健壯性、支援形式化驗證。

### 斷言分類與實作

| 類別 | 斷言範例 | 用途 | 工具支援 |
|------|----------|------|----------|
| **邊界檢查** | `assert (bit_c < BAUD_PERIOD)` | 防計數器溢位 | 仿真/形式化 |
| **單熱編碼** | `assert ($onehot(state))` | 狀態機合法性 | 形式化 |
| **介面協議** | `assert (tx_start |-> ##1 tx_busy)` | TX 啟動→Busy 時序 | 仿真/形式化 |
| **資料完整性** | `assert (rx_done |-> rx_data == expected)` | 端到端正確性 | 仿真 (TB 中) |
| **參數合法性** | `initial assert (CLK_FREQ % BAUD_RATE == 0)` | 編譯期參數檢查 | 編譯期 |

### 實作範例 (uart_tx.sv)
```systemverilog
// 計數器不溢位
assert_counter_range: assert property (@(posedge clk) disable iff (!rst_n) bit_c < BAUD_PERIOD);

// TX 啟動後下一拍 busy 必高
assert_busy_timing: assert property (@(posedge clk) disable iff (!rst_n) 
    tx_start |-> ##1 tx_busy);

// 輸出邏輯一致性
assert_output_consistency: assert property (@(posedge clk) disable iff (!rst_n)
    tx == tx_reg);
```

### EDA Playground 啟用方式
- Icarus Verilog: 需加入編譯參數 `-assert svaext` (或在 TB 中用 `$asserton`)
- EPWave: 可觀察斷言通過/失敗

### 影響
- 所有新模組必須包含基本斷言
- v2.0 規劃導入 SVA Protocol Checker (獨立模組 `bind` 到 UART)

---

## DD-007: Testbench 封裝風格 (Task-based)

### 背景
v1.0 TB 程序化重複代碼。v1.1 導入 `task` 封裝。

### 方案比較

| 方案 | 風格 | 優點 | 缺點 |
|------|------|------|------|
| A: 程序化重複 | `repeat/for` 直接寫時序 | 簡單、直觀 | 重複代碼多、難維護、擴展困難 |
| B: Task 封裝 | `task send_data(input [7:0] data)` | 可重用、參數化、可讀性高 | 需理解 task 語法 |
| C: Class-based (UVM) | `class uart_tx_driver` | 標準化、可重用性最高 | 過重、EDA Playground 不支援 |

### 選擇：方案 B (v1.1 實作)

### 理由
- **EDA Playground 相容**：Icarus Verilog 完整支援 `task`/`function`
- **輕量級**：無需 UVM 架構、單檔案即可
- **可擴展**：Task 參數化支援不同資料、延遲、錯誤注入
- **遷移路徑**：v2.0 UVM 遷移時，Task 邏輯可直接移植到 Driver class

### 實作範例
```systemverilog
task automatic send_data(input logic [7:0] data);
    @(posedge clk);
    tx_start <= 1'b1;
    tx_data <= data;
    @(posedge clk);
    tx_start <= 1'b0;
    // 等待 busy 釋放
    wait (!tx_busy);
    @(posedge clk);
endtask

// 使用
initial begin
    send_data(8'h55);
    send_data(8'hAA);
    send_data(8'h00);
end
```

### 影響
- 所有 TB 統一採用 Task 封裝
- 共用 Task 可放入 `tb/uart_pkg.sv` (v2.0 規劃)

---

## DD-008: 介面訊號命名慣例

### 規範

| 類別 | 命名規則 | 範例 |
|------|----------|------|
| 時脈/Reset | `clk`, `rst_n` (active-low 同步) | `clk`, `rst_n` |
| 輸入資料 | `<module>_<field>` 或 `<field>_in` | `tx_data`, `rx_data_in` |
| 輸出資料 | `<module>_<field>` 或 `<field>_out` | `tx`, `rx_data`, `rx_done` |
| 狀態/旗標 | `<module>_<flag>` | `tx_busy`, `rx_done` |
| 內部暫存器 | `<signal>_reg` 或 `<signal>_s` | `tx_reg`, `state_s` |
| 計數器 | `<purpose>_c` 或 `<purpose>_cnt` | `bit_c`, `baud_cnt` |
| 參數 | 大寫加底線 | `CLK_FREQ`, `BAUD_RATE` |
| Localparam | 大寫加底線 | `BAUD_PERIOD` |
| 狀態機 Enum | `<module>_state_t` | `uart_rx_state_t` |

### 原則
- **一致性**：全專案統一慣例
- **可讀性**：名稱即文檔，無需查註解
- **工具友善**：符合 Lint 規則、易於波型分組

---

## DD-009: 版本管理與發布策略

### 背景
專案重組前無 Git 版控，靠檔名版本管理 (v1.0/v1.1)。重組後建立標準化流程。

### 策略定義

| 層級 | 格式 | 觸發條件 | 範例 |
|------|------|----------|------|
| **Git Tag** | `v<major>.<minor>-uart-<milestone>` | 里程碑完成、可發布版本 | `v1.0-uart-txrx`, `v2.0-uart-axi-parity` |
| **CHANGELOG** | Keep a Changelog 格式 | 每次版本級變更 | `## [1.1.0] - 2025-08-13` |
| **Commit** | Conventional Commits | 每個 Task 完成 | `feat(uart): parameterized TX/RX with assertions` |
| **分支策略** | `main` + feature branches | Task 開發 | `feature/uart-axi-lite` |

### 版本號語義
- **Major**: 架構破壞性變更 (如 AXI 介面導入、UVM 遷移)
- **Minor**: 功能新增、重大重構 (如參數化、斷言導入)
- **Patch**: Bug 修復、文檔更新

### 發布清單 (每個 Tag 必備)
- [ ] 所有測試通過 (EDA Playground)
- [ ] CHANGELOG 更新
- [ ] 關鍵波型截圖存入 `sim/waveforms/`
- [ ] `docs/` 同步更新
- [ ] `WORKLOG.md` 記錄發布心得
- [ ] `git tag -a vX.Y-uart-xxx -m "Release notes"`
- [ ] `git push origin main --tags`

---

## 🔗 相關文檔
- `architecture.md` - 架構實作細節
- `waveform_analysis.md` - 時序驗證結果
- `debug_log.md` - 除錯過程與決策關聯
- `../CHANGELOG.md` - 版本變更歷程
- `../WORKLOG.md` - 逐日決策記錄