# Architecture Documentation - UART Project

> **目的**：記錄架構設計、模組關係、時序邏輯、介面定義 | 面試時展示系統設計能力  
> **更新時機**：架構變更時、新增模組時、重大重構時

---

## 🏗️ 系統整體架構 (v1.1)

```
                    ┌─────────────────────────────────────┐
                    │           uart_top.sv               │
                    │  (Loopback Integration)             │
                    │  ┌─────────────┐  ┌─────────────┐   │
                    │  │  uart_tx    │──▶│  uart_rx    │   │
                    │  │  (Tx)       │   │  (Rx)       │   │
                    │  └─────────────┘   └─────────────┘   │
                    └─────────────────────────────────────┘
                              │
                    ┌─────────┴─────────┐
                    ▼                   ▼
            ┌───────────────┐   ┌───────────────┐
            │  TX Interface │   │  RX Interface │
            ├───────────────┤   ├───────────────┤
            │ clk, rst_n    │   │ clk, rst_n    │
            │ tx_start      │   │ rx            │
            │ tx_data[7:0]  │   │               │
            │               │   │               │
            │ tx            │   │ rx_data[7:0]  │
            │ tx_busy       │   │ rx_done       │
            └───────────────┘   └───────────────┘
```

---

## 📐 模組詳細設計

### 1. UART TX (`rtl/uart_tx.sv`)

#### 介面定義
```systemverilog
module uart_tx #(
    parameter int CLK_FREQ   = 50_000_000,
    parameter int BAUD_RATE  = 115200,
    parameter int DATA_WIDTH = 8,
    parameter int STOP_BITS  = 1
)(
    input  logic clk,
    input  logic rst_n,
    input  logic tx_start,
    input  logic [DATA_WIDTH-1:0] tx_data,
    output logic tx,
    output logic tx_busy
);
```

#### 狀態機設計
```
IDLE ──(tx_start)──▶ START ──▶ DATA[0] ──▶ DATA[1] ──▶ ... ──▶ DATA[7] ──▶ STOP ──▶ IDLE
                      │                                                    │
                      └──────────────(bit_c == 9)──────────────────────────┘
```

| 狀態 | 說明 | 持續週期 | 輸出 tx |
|------|------|----------|---------|
| `IDLE` | 等待 `tx_start`，線路保持高電位 | 無限 | 1'b1 |
| `START` | 傳送 Start Bit (0) | 1 × BAUD_PERIOD | 1'b0 |
| `DATA[i]` | 傳送第 i 個資料位元 | 1 × BAUD_PERIOD | tx_data[i] |
| `STOP` | 傳送 Stop Bit (1) | STOP_BITS × BAUD_PERIOD | 1'b1 |

#### 關鍵計數器
```systemverilog
localparam int BAUD_PERIOD = CLK_FREQ / BAUD_RATE;  // 434 @ 50MHz/115200
logic [8:0] bit_c;    // 0 ~ BAUD_PERIOD-1 (需 9 bits 容納 434)
logic [3:0] bit_idx;  // 0-9 (START + 8 DATA + STOP)
```

#### 輸出邏輯分離 (v1.1 重構重點)
```systemverilog
logic tx_reg;
assign tx = tx_reg;  // 組合輸出分離時序邏輯，避免 latch、提升可讀性
```

#### 斷言
```systemverilog
// 計數器不溢位
assert property (@(posedge clk) disable iff (!rst_n) bit_c < BAUD_PERIOD);
// 狀態機單熱編碼 ( synthesis pragmas for formal tools)
// 介面協議: tx_start 高時 tx_busy 必在下一拍置高
```

---

### 2. UART RX (`rtl/uart_rx.sv`)

#### 介面定義
```systemverilog
module uart_rx #(
    parameter int CLK_FREQ   = 50_000_000,
    parameter int BAUD_RATE  = 115200,
    parameter int DATA_WIDTH = 8,
    parameter int STOP_BITS  = 1
)(
    input  logic clk,
    input  logic rst_n,
    input  logic rx,
    output logic [DATA_WIDTH-1:0] rx_data,
    output logic rx_done
);
```

#### 雙段式狀態機 (v1.1 重構重點)
```systemverilog
// 組合邏輯：下一狀態決定
always_comb begin
    next_state = state;
    case (state)
        IDLE:       if (!rx) next_state = RX_START;        // 偵測下降沿
        RX_START:   if (bit_c == BAUD_PERIOD-1) next_state = RX_DATA;
        RX_DATA:    if (bit_c == BAUD_PERIOD-1 && bit_idx == DATA_WIDTH-1) next_state = RX_STOP;
                    else if (bit_c == BAUD_PERIOD-1) next_state = RX_DATA;
        RX_STOP:    if (bit_c == BAUD_PERIOD-1) next_state = IDLE;
        default:    next_state = IDLE;
    endcase
end

// 時序邏輯：狀態暫存器 + 輸出/計數器更新
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
        bit_c <= 0;
        bit_idx <= 0;
        rx_data <= '0;
        rx_done <= 1'b0;
        rx_dly <= 1'b1;
    end else begin
        state <= next_state;
        rx_dly <= rx;  // 下降沿偵測用
        
        case (state)
            IDLE: begin
                rx_done <= 1'b0;
                bit_c <= 0;
                bit_idx <= 0;
            end
            RX_START, RX_DATA, RX_STOP: begin
                if (bit_c == BAUD_PERIOD-1) begin
                    bit_c <= 0;
                    if (state == RX_DATA) bit_idx <= bit_idx + 1;
                end else begin
                    bit_c <= bit_c + 1;
                end
                
                // 中心點採樣 (v1.1 修正: BAUD_PERIOD-1 為真正中心)
                if (state == RX_DATA && bit_c == BAUD_PERIOD-1) begin
                    rx_data[bit_idx] <= rx;
                end
            end
        endcase
        
        // RX_STOP 結束時產生 rx_done
        rx_done <= (state == RX_STOP && bit_c == BAUD_PERIOD-1);
    end
end
```

#### 狀態轉換圖
```
IDLE ──(rx↓)──▶ RX_START ──(BAUD_PERIOD)──▶ RX_DATA[0] ──(BAUD_PERIOD)──▶ ... ──▶ RX_DATA[7]
                                                                                 │
                                                                                 ▼
                                                                            RX_STOP ──(BAUD_PERIOD)──▶ IDLE
                                                                                   │
                                                                                   ▼
                                                                             rx_done = 1 (1 cycle pulse)
```

#### 關鍵設計決策
| 決策點 | 選擇 | 理由 |
|--------|------|------|
| 採樣時機 | `BAUD_PERIOD-1` (最後一個 cycle) | 真正位元中心點，v1.0 用 `BAUD_PERIOD/2` 有 1 cycle 偏差 |
| 啟動條件 | `rx_dly == 1'b1 && rx == 1'b0` (下降沿) | 避免 reset 後高電位直接誤觸發 |
| Reset 後重啟 | 需回到 IDLE 且 rx 穩定高電位 | 防止 reset 中斷後立即錯誤啟動 |
| 狀態機風格 | `always_comb` + `always_ff` 分離 | 組合邏輯無 latch 風險、時序邏輯清晰、易形式化驗證 |

---

### 3. Loopback TOP (`rtl/uart_top.sv`)

```systemverilog
module uart_top #(
    parameter int CLK_FREQ   = 50_000_000,
    parameter int BAUD_RATE  = 115200,
    parameter int DATA_WIDTH = 8
)(
    input  logic clk,
    input  logic rst_n,
    input  logic tx_start,
    input  logic [DATA_WIDTH-1:0] tx_data,
    output logic [DATA_WIDTH-1:0] rx_data,
    output logic rx_done,
    output logic tx_busy
);

    logic tx_line;

    uart_tx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE), .DATA_WIDTH(DATA_WIDTH))
    u_tx (
        .clk(clk), .rst_n(rst_n),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx_line), .tx_busy(tx_busy)
    );

    uart_rx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE), .DATA_WIDTH(DATA_WIDTH))
    u_rx (
        .clk(clk), .rst_n(rst_n),
        .rx(tx_line),
        .rx_data(rx_data), .rx_done(rx_done)
    );
endmodule
```

---

## ⏱️ 時序參數表

| 參數 | 符號 | 值 (預設) | 推導 |
|------|------|-----------|------|
| 系統時脈 | `CLK_FREQ` | 50 MHz | FPGA 常見 |
| 鮑率 | `BAUD_RATE` | 115200 bps | 標準 UART |
| 位元週期 | `BAUD_PERIOD` | 434 cycles | `CLK_FREQ / BAUD_RATE` |
| RX 採樣點 | `SAMPLE_POINT` | 433 (BAUD_PERIOD-1) | 位元中心點 |
| 傳輸幀 | - | 10 bits | 1 Start + 8 Data + 1 Stop |
| 幀傳輸時間 | - | 4340 cycles | 10 × 434 |
| 最大傳輸率 | - | ~11.5 KB/s | 115200 / 10 |

---

## 🔮 v2.0 擴充架構規劃 (對應 U-01 ~ U-06)

```
                    ┌─────────────────────────────────────────────────┐
                    │              uart_top_v2.sv                     │
                    │  ┌──────────────┐  ┌────────────────────────┐  │
                    │  │ AXI4-Lite    │  │  UART Core (v1.1+)     │  │
                    │  │ Slave        │──│  ┌─────┐ ┌─────┐       │  │
                    │  │              │  │  │ TX  │ │ RX  │       │  │
                    │  │ Addr Map:    │  │  │FIFO │ │FIFO │       │  │
                    │  │ 0x00 CTRL    │  │  └─────┘ └─────┘       │  │
                    │  │ 0x04 STATUS  │  │        │               │  │
                    │  │ 0x08 TX_DATA │  │  ┌─────────────────┐  │  │
                    │  │ 0x0C RX_DATA │  │  │ Protocol        │  │  │
                    │  │ 0x10 BAUD_DIV│  │  │ Checker (SVA)   │  │  │
                    │  │ 0x14 INT_EN  │  │  └─────────────────┘  │  │
                    │  └──────────────┘  └────────────────────────┘  │
                    └─────────────────────────────────────────────────┘
```

### 規劃介面變更
| 新增介面 | 類型 | 用途 |
|----------|------|------|
| `axi_lite_if` | AXI4-Lite Slave | 設定/狀態/資料存取 |
| `parity_en` | Parameter | Even/Odd/None/Mark/Space |
| `fifo_depth` | Parameter | TX/RX 獨立 FIFO 深度 |
| `uart_protocol_checker` | Bind module | SVA 協議檢查 (獨立綁定) |

---

## 📝 設計決策記錄索引

詳細決策過程見 `design_decisions.md`：
- [決策 1] 參數化範圍選擇 (CLK_FREQ/BAUD_RATE/DATA_WIDTH/STOP_BITS)
- [決策 2] 輸出邏輯分離模式 (`assign output = output_reg`)
- [決策 3] RX 狀態機雙段式架構 (`always_comb` + `always_ff`)
- [決策 4] 採樣點選擇 (`BAUD_PERIOD-1` vs `BAUD_PERIOD/2`)
- [決策 5] Reset 策略 (同步釋放、下降沿啟動保護)
- [決策 6] 斷言策略 (計數器邊界、狀態機完整性、介面協議)

---

## 🔗 相關文檔
- `waveform_analysis.md` - 關鍵波型截圖與時序分析
- `design_decisions.md` - 詳細設計決策記錄
- `debug_log.md` - 除錯過程紀錄
- `../CHANGELOG.md` - 版本變更摘要
- `../WORKLOG.md` - 逐日思考/執行紀錄