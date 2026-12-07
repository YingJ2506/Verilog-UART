# WORKLOG - UART_1

> **記錄原則**：每次工作 session 結束前更新 | 記錄「思考過程、嘗試失敗方向、決策理由、AI 問答摘要、卡關點」| 供未來的自己續做、面試佐證

---

## 2026-12-06 | 專案結構標準化、v1.0/v1.1 基線整理、文檔建立

**觸發原因**：Side Project workspace 重組，建立統一專案結構與文檔體系  
**參考規範**：`../AGENT.md`、`.workspace_index.md`、`../research/B_Side_Project_Iteration_Checklists.md`

### 執行動作

1. **目錄結構重組** (依標準模板)
   - 建立 `rtl/`、`tb/`、`sim/`(scripts/waveforms/reference)、`docs/`、`local_ref/`(legacy)
   - 將分散在根目錄的 `.sv` 檔案歸位：
     - `uart_tx_rtl.v1.1.sv` → `rtl/uart_tx.sv`
     - `uart_rx_rtl.v1.1.sv` → `rtl/uart_rx.sv`
     - `uart_lookback_rtl.v1.1.sv` → `rtl/uart_top.sv`
     - `uart_tx_tb.v1.1.sv` → `tb/uart_tx_tb.sv`
     - `uart_rx_tb.v1.1.sv` → `tb/uart_rx_tb.sv`
     - `uart_lookback_tb.v1.1.sv` → `tb/uart_loopback_tb.sv`
   - 舊版本 (v1.0) 移至 `local_ref/legacy/`
   - 大型二進位 (`uart_tx_dumpfile.pptx`)、手動筆記 (`uart_read.txt`) 移至 `local_ref/`
   - 重複 README 合併歸檔

2. **核心文檔建立**
   - `.gitignore` (專案級：忽略 local_ref、sim logs、大型二進位)
   - `README.md` (合併舊版 + v3 內容、加入專案結構、規格表、路線圖)
   - `CHANGELOG.md` (Keep a Changelog 格式、v1.0 基線 + v1.1 變更記錄)
   - `WORKLOG.md` (本檔，首條記錄)
   - `docs/` 4 核心文檔骨架 (architecture.md, waveform_analysis.md, design_decisions.md, debug_log.md)

3. **Git 初始化準備**
   - 確認檔案歸位完整
   - 準備首次 Commit: `chore(uart): v1.0 baseline structure and documentation`
   - 準備 Tag: `v1.0-uart-txrx`

### 思考與決策

| 議題 | 決策 | 理由 |
|------|------|------|
| 專案是否採用 Monorepo？ | **否，各專案獨立 Git Repo** | 面試時可單獨展示、Remote 管理彈性大、避免 Submodule 複雜度 |
| `sim/` 要進 Git 嗎？ | **是，但只放腳本、波型截圖、參考資料** | EDA Playground 無本地產物；波型截圖是面試鐵證；參考資料精選後有價值 |
| 大型 PPT/舊版本怎麼處理？ | **統一進 `local_ref/`，不進 Git** | 保留歷史脈絡供自己查閱，不污染 Repo 體積與歷史 |
| 版本號如何管理？ | **Git Tag + CHANGELOG** | Tag 對應發布版本，CHANGELOG 記錄變更細節，符合 Keep a Changelog |
| 文檔要不要寫「給面試官看」的話術？ | **不刻意，重點記錄「怎麼思考、怎麼解決」** | 真實的工程思考過程比包裝話術更有說服力，面試時自然能講出來 |

### 遺留問題 / 待驗證

- [ ] 實際在 EDA Playground 跑一次 v1.1 版本確認無退化
- [ ] 擷取關鍵波型截圖存入 `sim/waveforms/` (需手動操作 EDA Playground)
- [ ] 補齊 `docs/architecture.md` 架構圖 (Mermaid/PlantUML)
- [ ] 補齊 `docs/design_decisions.md` 關鍵決策細節 (參數化範圍、介面定義依據)
- [ ] Git Commit + Push + Tag 實作 (待 Remote URL + Token)

### AI 協助摘要

- 整理專案結構規範、文檔模板、Git 策略
- 合併兩版 README 內容去重
- 產出 CHANGELOG v1.0/v1.1 對照表

---

## 2025-08-13 (回溯記錄) | v1.1 版本開發完成 (原始開發時期)

> **補記**：此段回溯自原始開發記憶與 `README_v3.md` 內容重建

### 開發背景
- 目標：解決 v1.0 遺留問題 (off-by-one、if-else 狀態機維護難、無參數化、無自動檢查)
- 環境：EDA Playground (Icarus Verilog + EPWave)

### 主要修正與心得 (對應 CHANGELOG v1.1)

| 問題 | 根因 | 解決 | 驗證方式 |
|------|------|------|----------|
| TX busy 釋放晚 1 cycle | `bit_c == 10` 判斷，實際只傳 9 bits (1 start + 8 data) | 改為 `bit_c == 9` | EPWave 觀察 busy 訊號時序 |
| RX 狀態機 if-else 難維護 | 邏輯分散、易漏 case、合成警告 | 重構為 `always_comb` (next_state) + `always_ff` (state_reg) + `case` | 邏輯更清晰、無 latch 警告 |
| RX 採樣時機模糊 | `check_p = BAUD_PERIOD/2` 但實際比對時機未對齊 | 改為 `BAUD_PERIOD - 1` cycle 做判讀 (真正中心點) | 波型確認 rx_done 在正確位元後產生 |
| RX 錯誤啟動 | Reset 後無下降沿檢測，直接進入 RX_START | 加入 `rx_dly` 偵測 1→0 下降沿 | 多次 Reset 測試無誤啟動 |
| TB 重複代碼多 | 每次送資料重複寫時序 | 封裝 `task send_data(input [7:0] data)` | TB 可讀性大幅提升、易擴展測試案例 |

### 關鍵 AI 互動 (開發期間)
- 問題：「RX 為什麼要在 check point 後再等 1 cycle？」
  - AI 回覆：這是 center sampling 抗抖動設計，非 bug
  - 後續驗證：確認是合理行為，但 v1.1 修正為真正中心點採樣
- 問題：「bit_c 位寬設多少？」
  - AI 回覆：需容納 BAUD_PERIOD (434) → 至少 9 bits
  - 實作：`reg [8:0] bit_c` (0-511)

### 版本標記
- 對應 Git Tag: `v1.0-uart-txrx` (基線，含 v1.0+v1.1 累積成果)
- 實際開發時間：2025-07 ~ 2025-08
- 當時無 Git 版控，靠檔名版本管理 (v1.0/v1.1)

---

## Template for Future Entries

```markdown
## YYYY-MM-DD | Task <ID>: <Task Name>
**目標**: <具體目標，對應 Checklist>

### 思考過程
- 參考資料 / 規範 / 先前經驗
- 方案比較 (選項 A vs B，為什麼選 A)
- 關鍵設計決策

### 執行動作
1. 具體步驟 1
2. 具體步驟 2
...

### 卡關 / 除錯
- **問題**: 現象描述
- **假設**: 可能原因
- **驗證**: 怎麼驗證 (波型、log、assert、AI 問答)
- **修正**: 最終解法
- **心得**: 學到什麼

### 待辦
- [ ] 後續項目 1
- [ ] 後續項目 2

### Commit 規劃
- `<type>(<scope>): <subject>`
- `<type>(<scope>): <subject>`

### AI 協助摘要
- 關鍵問答、生成代碼片段、除錯建議
```