# UART Project - Verilog/SystemVerilog

> **專案定位**：IC Design Engineer 作品集專案 | 目標：AXI4-Lite Slave + Parity + FIFO Buffer + Protocol Checker  
> **目前版本**：v1.1 (Parameterized TX/RX + Loopback 驗證完成)  
> **開發環境**：EDA Playground (Icarus Verilog + EPWave) — 無本地模擬器  
> **迭代規範**：每 Task = 1 Commit + CHANGELOG + 波型截圖 + WORKLOG 記錄思考

---

## 📁 專案結構

```
UART_1/
├── rtl/                    # 可綜合設計原始碼
│   ├── uart_tx.sv          # TX 傳送模組 (v1.1 參數化)
│   ├── uart_rx.sv          # RX 接收模組 (v1.1 參數化、case 狀態機)
│   └── uart_top.sv         # Loopback TOP 模組 (TX-RX 串聯)
├── tb/                     # Module-based Testbench
│   ├── uart_tx_tb.sv       # TX 測試平台 (含 task 封裝、參數化)
│   ├── uart_rx_tb.sv       # RX 測試平台 (含 task 封裝、參數化)
│   └── uart_loopback_tb.sv # Loopback 整合測試
├── sim/                    # 模擬輔助 (進 Git)
│   ├── scripts/
│   │   └── eda_playground_template.txt  # EDA Playground 快速貼上模板
│   ├── waveforms/          # 關鍵波型截圖 (.png) - 面試證據
│   └── reference/          # 精選參考碼/規格摘要
├── docs/                   # 思考紀錄/架構/決策/分析 (進 Git)
│   ├── architecture.md     # 架構圖 + 設計決策記錄
│   ├── waveform_analysis.md# 關鍵波型分析心得
│   ├── design_decisions.md # 關鍵決策記錄
│   └── debug_log.md        # 除錯過程紀錄
├── local_ref/              # ❌ 不進 Git - 私有參考/臨時/下載
│   ├── uart_read.txt       # 手動筆記
│   ├── uart_tx_dumpfile.pptx # 原始波型 PPT
│   └── legacy/             # 舊版本備份 (v1.0、README_v3.md)
├── README.md               # 本檔
├── CHANGELOG.md            # 版本級變更摘要 (Keep a Changelog)
├── WORKLOG.md              # 逐日/逐 Task 細緻動作紀錄
└── .gitignore
```

---

## 🎯 設計規格 (v1.1 參數化版)

| 參數 | 預設值 | 說明 |
|------|--------|------|
| `CLK_FREQ` | 50_000_000 | 系統時脈頻率 (Hz) |
| `BAUD_RATE` | 115200 | 鮑率 |
| `DATA_WIDTH` | 8 | 資料位元寬度 |
| `STOP_BITS` | 1 | 停止位元數 |
| `PARITY_EN` | 0 | Parity 功能啟用 (v1.1 暫未實作，規劃中) |

**關鍵時序**：
- **TX**: 每個位元 `BAUD_PERIOD = CLK_FREQ / BAUD_RATE` = 434 cycles @ 50MHz/115200
- **RX**: 採樣點 `CHECK_POINT = BAUD_PERIOD / 2` = 217 cycles (位元中心點採樣，anti-jitter)

---

## 🧱 模組架構

### `uart_tx.sv` (傳送模組)
- **介面**: `clk`, `rst_n`, `tx_start`, `tx_data[7:0]`, `tx`, `tx_busy`
- **架構**: 狀態機 (IDLE → START → DATA[7:0] → STOP → IDLE)
- **關鍵特性**:
  - 參數化 `CLK_FREQ`、`BAUD_RATE`、`DATA_WIDTH`
  - `assign tx = tx_reg` 輸出分離邏輯，提升可維護性
  - `assert` 檢查計數器位寬、狀態機完整性
  - `bit_c == 9` 精確判斷傳輸結束 (修正 v1.0 的 off-by-one)

### `uart_rx.sv` (接收模組)
- **介面**: `clk`, `rst_n`, `rx`, `rx_data[7:0]`, `rx_done`
- **架構**: `always_comb` 狀態轉換 + `always_ff` 時序邏輯
- **狀態**: `IDLE` → `RX_START` → `RX_DATA` → `RX_CHECK` → `RX_STOP` → `IDLE`
- **關鍵特性**:
  - 中心點採樣 (`check_p = BAUD_PERIOD/2`) 抗雜訊
  - 啟動條件：`rx` 從 1→0 下降沿偵測
  - Reset 保護：需 `IDLE` 且訊號穩定才重新啟動
  - 完整參數化

### `uart_top.sv` (Loopback 整合)
- 直接將 `uart_tx.tx` 連接 `uart_rx.rx`
- 驗證 TX→RX 資料完整性

---

## 🧪 測試平台

| TB 檔案 | 測試重點 | v1.1 改進 |
|---------|----------|-----------|
| `uart_tx_tb.sv` | Reset、單筆/多筆傳輸、Busy 信號、Reset 中斷 | Task 封裝 `send_data()`、參數化、`assert` 自動檢查 |
| `uart_rx_tb.sv` | Reset、中心點採樣、多筆接收、Reset 中斷、位元順序 | Task 封裝、參數化、`assert` 自動檢查 |
| `uart_loopback_tb.sv` | TX→RX 端到端資料完整性 | 驗證 v1.1 參數化版本相容性 |

**模擬環境**：EDA Playground (Icarus Verilog + EPWave)  
**波型截圖**：存放於 `sim/waveforms/` (命名規則: `<module>_<scenario>.png`)

---

## 📈 版本演進

| 版本 | 標籤 | 關鍵特性 | 狀態 |
|------|------|----------|------|
| v1.0 | `v1.0-uart-txrx` | 基本 TX/RX 模組、Loopback 測試通過 | ✅ 已標記 |
| v1.1 | (HEAD) | 全模組參數化、TX off-by-one 修正、RX case 狀態機重構、Task 封裝 TB、Assert 加強 | ✅ 當前 HEAD |
| v2.0 (規劃) | `v2.0-uart-axi-parity` | AXI4-Lite Slave、Parity、FIFO Buffer、Protocol Checker | 📋 規劃中 |

> 詳細版本歷程見 `CHANGELOG.md`、設計決策見 `docs/design_decisions.md`

---

## 🚀 快速開始 (EDA Playground)

1. 開啟 [EDA Playground](https://www.edaplayground.com/)
2. 選擇 **Icarus Verilog** + **EPWave**
3. 複製 `rtl/uart_tx.sv` + `tb/uart_tx_tb.sv` 到編輯器 (或使用 `sim/scripts/eda_playground_template.txt`)
4. Run → 觀察 EPWave 波型
5. 重複測試 RX 與 Loopback

---

## 📋 迭代路線圖 (對應 `research/B_Side_Project_Iteration_Checklists.md`)

| Task ID | 名稱 | 狀態 | 目標 Commit |
|---------|------|------|-------------|
| U-01 | AXI4-Lite Slave 接口整合 | ⏳ 待啟動 | `feat(uart): AXI4-Lite write channel` |
| U-02 | Parity Bit (Even/Odd/None) | ⏳ 待啟動 | `feat(uart): parity bit support` |
| U-03 | 內建 FIFO Buffer (TX/RX) | ⏳ 待啟動 | `feat(uart): integrated FIFO buffers` |
| U-04 | 參數化 Baud/Data/Stop Bit | ✅ v1.1 完成 | — |
| U-05 | SVA Protocol Checker | ⏳ 待啟動 | `feat(uart): protocol checker` |
| U-06 | Loopback 整合測試 + 隨機驗證 | ⏳ 待啟動 | `feat(uart): loopback random test` |
| U-07 | v2.0 發布版整理 | ⏳ 待啟動 | `release: v2.0-uart-axi-parity` |

---

## 📝 文檔導覽

| 文檔 | 內容 | 面試價值 |
|------|------|----------|
| `CHANGELOG.md` | 版本級變更摘要 | 展示工程化版本管理 |
| `WORKLOG.md` | 逐日思考/除錯/決策紀錄 | **核心證據**：展示如何思考、如何解決問題 |
| `docs/architecture.md` | 架構圖、模組關係、時序圖 | 系統設計能力 |
| `docs/waveform_analysis.md` | 關鍵波型截圖 + 分析 | 驗證/除錯能力 |
| `docs/design_decisions.md` | 參數化選擇、介面定義、時序處理決策 | 設計判斷力 |
| `docs/debug_log.md` | 除錯過程: 現象→假設→驗證→修正 | 系統化除錯方法論 |

---

## 🔗 相關連結

- **Workspace 總覽**: `../AGENT.md`
- **專案狀態索引**: `../.workspace_index.md`
- **迭代規範與 Task 定義**: `../research/B_Side_Project_Iteration_Checklists.md`
- **面試概念卡片**: `../research/A_DE_DV_Key_Concepts_80.md`