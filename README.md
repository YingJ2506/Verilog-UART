# UART TX/RX + Loopback Verification

**SystemVerilog · 參數化 · 斷言驗證 · Task 封裝 TB**  
**環境**：EDA Playground (Icarus Verilog + EPWave)  
**狀態**：v1.1 基線 · 目標：AXI4-Lite Slave + Parity + FIFO + SVA Checker  
**結構**：`rtl/` `tb/` `docs/` `sim/` `local_ref/` — 專案自包含

---

## 專案概覽

**目標**：實作參數化 UART TX/RX 並完成 Loopback 功能驗證，作為後續 AXI4-Lite 整合基線。

**模組架構**：
- `uart_tx`：啟始位元 + 8 資料位元 + 停止位元，移位暫存器架構，`tx_busy` 指示傳輸中
- `uart_rx`：下降沿啟動、中心點採樣 (`BAUD_PERIOD-1`)、雙段式狀態機、`rx_done` 脈衝輸出
- `uart_top`：TX→RX 直連，端到端資料完整性驗證

**關鍵參數**：`CLK_FREQ=50MHz`、`BAUD_RATE=115200`、`DATA_WIDTH=8`、`STOP_BITS=1`，全參數化可重設

**驗證策略**：
- Module-based TB，Task 封裝 (`send_data`/`check_receive`) 支援參數化測試向量
- Assertion 檢查：計數器邊界、介面協議 (`tx_start → ##1 tx_busy`)、單熱狀態
- 測試覆蓋：Reset、Idle、單幀/多幀、中途 Reset、連續傳發、Loopback 端到端

**環境**：EDA Playground (Icarus Verilog + EPWave)，無本地模擬器

---

## 技術亮點

| 能力 | 實作方式 |
|------|----------|
| **全參數化 RTL** | `CLK_FREQ`、`BAUD_RATE`、`DATA_WIDTH`、`STOP_BITS` 參數化；`localparam BAUD_PERIOD = CLK_FREQ / BAUD_RATE` 編譯期計算 |
| **中心點採樣** | RX 在 `BAUD_PERIOD-1` 採樣（真正位元中心），非傳統 `BAUD_PERIOD/2` — 狀態機對齊後最大化抗雜訊容限 |
| **穩健啟動偵測** | 雙暫存器下降沿偵測 (`rx_dly`)；Reset 後需 IDLE + 訊號穩定才啟動 — 消除誤觸發 |
| **斷言驗證** | 計數器邊界、介面協議 (`tx_start \|-> ##1 tx_busy`)、單熱狀態編碼 — EDA Playground 可跑 `-assert svaext` |
| **雙段式狀態機** | `always_comb` (next_state) + `always_ff` (state_reg) — 零 Latch 風險、形式化友善、覆蓋率就緒 |
| **Task 封裝 TB** | `send_data()`、`check_receive()` — 參數化、自檢查、支援連續傳送 |
| **除錯可追溯** | 7 筆完整除錯循環：現象 → 假設 → 驗證 → 根因 → 修正 → 心得 |

---

## 關鍵設計決策

### 採樣點選 `BAUD_PERIOD-1` 而非 `BAUD_PERIOD/2`
狀態機在偵測到 Start bit 下降沿後，經過 1 個完整 BAUD_PERIOD 進入 `RX_DATA`。此時 `bit_c == BAUD_PERIOD-1` 對應的是**當前位元真正中心點**。以 0x55、0xAA、0x00、0xFF、隨機向量全通過驗證。

### 雙段式狀態機 (`always_comb` + `always_ff`)
取代 v1.0 單一 `always_ff` + if-else。消除綜合器推測 Latch、符合形式化驗證標準架構、狀態轉換顯式便於覆蓋率收集。

### 同步 Reset + 下降沿保護
Reset 釋放瞬間 RX=0 會誤判為 Start bit。雙暫存器 `rx_dly` 偵測 1→0 下降沿；狀態機僅從 IDLE 且訊號穩定時啟動。單時脈域 — 無 CDC 複雜度。

### 輸出暫存器 + Assign 分離
`logic tx_reg; assign tx = tx_reg;` — 組合邏輯與時序暫存器分離，輸出無毛刺、形式化可觀察、維護性佳。

---

## 驗證收斂

| 檢查項目 | 方法 | 結果 |
|----------|------|------|
| 功能正確性 | Loopback 5 幀 + 4 幀連發 + TX/RX 中間 Reset | PASS |
| 協議檢查 | SVA：計數器邊界、介面時序、單熱狀態 | PASS (`-assert svaext`) |
| 邊界情況 | TX off-by-one、RX 採樣偏移、Reset 毛刺、位元順序 | 已修正並回歸 |
| 參數掃描 | 3 組配置 (50M/115k、100M/115k、50M/9600) | 手動 PASS |
| 覆蓋率 | Code + Toggle (Icarus)；Functional Coverage 規劃 v2.0 | 進行中 |

---

## 深度文檔索引

| 文檔 | 內容 |
|------|------|
| `docs/architecture.md` | 模組介面、狀態機圖、時序參數表、v2.0 擴充架構 |
| `docs/waveform_analysis.md` | TX/RX/Loopback 時序圖、採樣點對齊分析、異常現象彙總 |
| `docs/design_decisions.md` | 9 大決策權衡分析 (DD-001~009) |
| `docs/debug_log.md` | 7 筆除錯完整記錄：DBG-001 (off-by-one) → DBG-007 (專案重組) |
| `CHANGELOG.md` | v1.0 → v1.1 完整變更對照 (Keep a Changelog) |
| `WORKLOG.md` | 逐日思考/決策/AI 互動軌跡 |

---

## 路線圖 (v2.0 目標：`v2.0-uart-axi-parity`)

| Task | 聚焦 | 技術挑戰 |
|------|------|----------|
| **U-01** | AXI4-Lite Slave | 位址映射、獨立讀寫 Channel FSM、SLVERR 處理 |
| **U-02** | Parity (Even/Odd/None/Mark/Space) | TX 插入、RX 檢查、錯誤旗標/中斷 |
| **U-03** | TX/RX FIFO Buffer | 參數化深度、Watermark 中斷、AXI 可讀狀態 |
| **U-04** | 全參數化 (BAUD/DATA/STOP/PARITY) | 自動除頻係數、`localparam` 驗證 |
| **U-05** | SVA Protocol Checker | `bind` 模組、Start/Stop/Parity/Baud/Line-held 違規 |
| **U-06** | Loopback + 隨機 + 錯誤注入 | 自檢查 TB、Parity/Frame/Overrun 注入 |

---

## 快速開始 (EDA Playground)

```bash
# 1. 複製 sim/scripts/eda_playground_template.txt 到 EDA Playground
# 2. 選擇：Icarus Verilog + EPWave
# 3. Run → Console 顯示 PASS/FAIL、EPWave 觀察波型
```

```systemverilog
// 核心 Loopback 測試 (來自 template)
initial begin
    send_data(8'h55); check_receive(8'h55);
    send_data(8'hAA); check_receive(8'hAA);
    send_data(8'h00); check_receive(8'h00);
    send_data(8'hFF); check_receive(8'hFF);
    // 連續傳送
    fork
        send_data(8'h11); send_data(8'h22);
        send_data(8'h33); send_data(8'h44);
    join_none
    repeat (4) wait (rx_done); check_receive(...);
end
```

---

## 倉庫結構

```
.
├── rtl/
│   ├── uart_tx.sv      # 參數化 TX、斷言、assign 輸出
│   ├── uart_rx.sv      # 參數化 RX、雙段式 FSM、中心點採樣
│   └── uart_top.sv     # Loopback 整合
├── tb/
│   ├── uart_tx_tb.sv
│   ├── uart_rx_tb.sv
│   └── uart_loopback_tb.sv   # Task 封裝、自檢查
├── sim/
│   ├── scripts/eda_playground_template.txt
│   ├── waveforms/              # PNG 截圖 (待補)
│   └── reference/              # 精選規格/片段
├── docs/
│   ├── architecture.md
│   ├── waveform_analysis.md
│   ├── design_decisions.md
│   └── debug_log.md
├── local_ref/                  # 私有：PPT、舊版本、筆記 (gitignored)
├── .gitignore
├── CHANGELOG.md
├── WORKLOG.md
└── README.md
```

---

> **Repository**：`https://github.com/YingJ2506/Verilog-UART`  
> **Tag**：`v1.0-uart-txrx` (基線) → `v2.0-uart-axi-parity` (目標)