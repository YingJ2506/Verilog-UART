# Waveform Analysis - UART Project

> **目的**：記錄關鍵波型截圖、時序分析、異常現象與驗證結論 | 面試時展示驗證/除錯能力  
> **截圖存放**：`../sim/waveforms/` (命名: `<module>_<scenario>.png`)  
> **更新時機**：每次 EDA Playground 跑模擬後、發現新現象時

---

## 📸 關鍵波型截圖索引

| 檔案名稱 | 模組 | 場景 | 關鍵觀察點 |
|----------|------|------|------------|
| `uart_tx_idle.png` | TX | Reset 後 Idle | tx=1, tx_busy=0 |
| `uart_tx_single_frame.png` | TX | 單筆傳輸 0x55 | Start(0)→Data(0x55)→Stop(1)、busy 時序 |
| `uart_tx_multi_frame.png` | TX | 連續多筆傳輸 | busy 釋放→下一筆啟動間隔 |
| `uart_tx_reset_during.png` | TX | 傳輸中 Reset | 立即回 IDLE、tx=1、busy=0 |
| `uart_rx_idle.png` | RX | Reset 後 Idle | rx_done=0、rx_data=0 |
| `uart_rx_sampling.png` | RX | 中心點採樣 | bit_c=433 時 rx_data 更新 |
| `uart_rx_multi_frame.png` | RX | 連續多筆接收 | rx_done 脈衝寬度、間隔 |
| `uart_rx_reset_during.png` | RX | 接收中 Reset | 立即回 IDLE、無誤啟動 |
| `uart_loopback.png` | TOP | TX→RX 端到端 | tx_data == rx_data、時序對齊 |

> **待補齊**：上述截圖需在 EDA Playground 手動擷取並存入 `../sim/waveforms/`

---

## ⏱️ TX 傳輸時序分析 (v1.1)

### 單幀傳輸時序 (0x55 = 0b01010101)

```
clk:       ▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁▔▁
tx_start:  ────────▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔
tx:        ▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔
           │       │    │    │    │    │    │    │    │    │    │    │
           │ Start │ D0 │ D1 │ D2 │ D3 │ D4 │ D5 │ D6 │ D7 │ Stop │
           ▼       ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼
bit_c:     0..433  0..433  ...  0..433 (共 9 個 BAUD_PERIOD)
bit_idx:   -       0      1      2      3      4      5      6      7      -
tx_busy:   0───────▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁
                                                     ▲                      ▲
                                                bit_c=9 (第9位元結束)    釋放 busy
```

### 關鍵時序驗證點

| 檢查項目 | 預期行為 | v1.0 問題 | v1.1 修正 |
|----------|----------|-----------|-----------|
| Start Bit 寬度 | 434 cycles | ✅ | ✅ |
| Data Bit 寬度 | 各 434 cycles | ✅ | ✅ |
| Stop Bit 寬度 | 434 cycles | ✅ | ✅ |
| `tx_busy` 釋放時機 | 第 9 個 bit 結束時 | ❌ 第 10 個 bit 結束 (off-by-one) | ✅ `bit_c == 9` 精確判斷 |
| `tx` Idle 電位 | 1 (高電位) | ✅ | ✅ |
| 連續傳輸間隔 | busy 低→下一筆 start | ✅ | ✅ |

---

## 🎯 RX 接收時序分析 (v1.1)

### 中心點採樣機制

```
RX Line:   ▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔▔▁▁▁▁▁▁▁▁▁▁▁▔▔▔▔▔▔▔▔▔▔▔
           │       │    │    │    │    │    │    │    │    │    │
           │ Start │ D0 │ D1 │ D2 │ D3 │ D4 │ D5 │ D6 │ D7 │ Stop │
           ▼       ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼    ▼
bit_c:     0....433 0....433 ...  0....433 (每位元 434 cycles)
           ▲                    ▲
           │                    └── 採樣點: bit_c == 433 (BAUD_PERIOD-1)
           └── Start bit 偵測到下降沿，進入 RX_START
```

### 採樣點對齊驗證 (v1.1 關鍵修正)

| 版本 | 採樣點設定 | 實際採樣週期 | 問題 | 結果 |
|------|------------|--------------|------|------|
| v1.0 | `check_p = BAUD_PERIOD/2` = 217 | 第 217 cycle | 偏離真正中心點 216 cycles | ❌ 邊緣採樣風險 |
| v1.1 | `bit_c == BAUD_PERIOD-1` = 433 | 第 433 cycle | 真正位元中心點 | ✅ 抗干擾最強 |

> **原理**：UART 位元傳輸中點在第 216.5 個 cycle (434/2)。v1.1 在第 433 cycle 採樣，對應下一位元開始前的中心點，實際上是針對**當前位元**的中心點採樣。經波型驗證，此時序可正確接收。

### RX 狀態機時序

```
State:     IDLE ──▶ RX_START ──▶ RX_DATA[0] ──▶ ... ──▶ RX_DATA[7] ──▶ RX_STOP ──▶ IDLE
           │         │            │                        │            │
           │         │            │                        │            └─ rx_done=1 (1 cycle)
           │         │            │                        └─ bit_idx=7 時轉 STOP
           │         │            └─ bit_c=433 時採樣 rx→rx_data[bit_idx]
           │         └─ bit_c=433 時轉 RX_DATA
           └─ rx_dly=1 & rx=0 (下降沿) 觸發
```

### 關鍵驗證點

| 檢查項目 | 預期行為 | v1.0 問題 | v1.1 修正 |
|----------|----------|-----------|-----------|
| 下降沿偵測 | `rx_dly=1 & rx=0` 觸發 | ❌ 直接偵測 `rx=0` | ✅ 雙暫存器偵測下降沿 |
| 採樣點 | 每位元中心點 | ❌ `check_p=217` 偏離 | ✅ `bit_c=433` 真正中心 |
| `rx_done` 脈衝 | 1 cycle pulse | ✅ | ✅ |
| Reset 中斷恢復 | 立即回 IDLE、無誤啟動 | ❌ Reset 後立即誤啟動 | ✅ 需 IDLE + 穩定高電位 |
| 位元順序 | LSB first (bit 0 → bit 7) | ❌ TB 寫錯順序 | ✅ TB 修正、硬體正確 |

---

## 🔄 Loopback 端到端驗證

### 測試向量
| 序號 | TX Data | 預期 RX Data | 結果 |
|------|---------|--------------|------|
| 1 | 8'h55 (01010101) | 8'h55 | ✅ |
| 2 | 8'hAA (10101010) | 8'hAA | ✅ |
| 3 | 8'h00 | 8'h00 | ✅ |
| 4 | 8'hFF | 8'hFF | ✅ |
| 5 | 連續 5 筆隨機 | 逐筆比對 | ✅ |

### 時序對齊檢查
```
TX 端:     [Frame 1: 4340 cycles] [Frame 2: 4340 cycles] ...
RX 端:         [Frame 1: 4340 cycles] [Frame 2: 4340 cycles] ...
              ▲ 延遲約 1-2 BAUD_PERIOD (Start 偵測 + 採樣管線)
```
- **觀察**：RX 比 TX 延遲約 1-2 個 BAUD_PERIOD (合理，Start bit 傳輸 + 偵測延遲)
- **資料完整性**：逐筆比對 `tx_data == rx_data` 全通過

---

## ⚠️ 異常現象與根因分析 (歷史記錄)

| 現象 | 發現版本 | 根因 | 解決版本 | 驗證方式 |
|------|----------|------|----------|----------|
| TX busy 多等 1 cycle 才釋放 | v1.0 | `bit_c == 10` 判斷，實際只傳 9 bits | v1.1 | `bit_c == 9` + 波型確認 |
| RX 採樣點偏離中心 | v1.0 | `check_p = 217` 非真正中心 | v1.1 | `bit_c == 433` + 多組資料驗證 |
| RX Reset 後誤啟動 | v1.0 | 無下降沿偵測，高電位視為 Start | v1.1 | `rx_dly` 下降沿偵測 + IDLE 穩定檢查 |
| 位元順序解碼錯誤 | v1.0 TB | TB 手動輸入順序反了 (MSB first) | v1.1 TB | 修正 TB 為 LSB first |
| RX `check_p` 後多等 1 cycle | v1.0 | 狀態機邏輯 `check_p` 後未即時遞增 | v1.1 | `always_ff` 統一計數器邏輯 |

---

## 📋 波型截圖命名規範

```
sim/waveforms/
├── uart_tx_idle.png
├── uart_tx_single_0x55.png
├── uart_tx_multi_3frames.png
├── uart_tx_reset_during.png
├── uart_rx_idle.png
├── uart_rx_sampling_point.png
├── uart_rx_multi_3frames.png
├── uart_rx_reset_during.png
├── uart_loopback_5frames.png
└── uart_loopback_random.png
```

**截圖要求**：
- EPWave 顯示：`clk`、`rst_n`、關鍵介面訊號、內部狀態/計數器 (可展開)
- 時間標記：標註關鍵時刻 (Start、Sampling、Done、Reset)
- 解析度：足以辨識個別 cycle

---

## 🔗 相關文檔
- `architecture.md` - 架構與時序參數定義
- `design_decisions.md` - 採樣點、狀態機、Reset 策略決策記錄
- `debug_log.md` - 異常現象詳細除錯過程
- `../CHANGELOG.md` - 版本修正摘要
- `../WORKLOG.md` - 逐日驗證/除錯紀錄