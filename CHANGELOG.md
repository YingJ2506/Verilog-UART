# Changelog - UART Project

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased] - v1.1 Development Head

### Added
- Full parameterization for TX/RX modules (`CLK_FREQ`, `BAUD_RATE`, `DATA_WIDTH`, `STOP_BITS`)
- `assert` statements in RTL for counter width, state machine coverage, protocol checks
- Task-based testbench encapsulation (`send_data()`, `check_receive()`)
- Parameterized testbench supporting multiple clock/baud configurations

### Fixed
- **TX off-by-one error**: Changed transmission complete check from `bit_c == 10` to `bit_c == 9` (9 bits: 1 start + 8 data)
- **RX state machine**: Refactored from if-else to `always_comb` + `case` structure for clarity and correctness
- **RX sampling timing**: Corrected sampling to occur at `BAUD_PERIOD - 1` cycle (true center point)
- **RX start detection**: Added falling-edge detection (`rx_dly == 1'b1 && rx == 1'b0`) to prevent false starts
- **Reset behavior**: RX now requires explicit IDLE + stable signal before restarting after reset

### Changed
- Output logic: Separated combinational logic from registered outputs using `assign output = output_reg` pattern
- Counter width: Adjusted to accommodate full `BAUD_PERIOD` range (prevents overflow)
- Testbench idle time: Extended post-reset IDLE to ≥1 baud period for reliable start detection

## [1.0.0] - 2025-07-07 - Tag: v1.0-uart-txrx

### Added
- **UART TX Module** (`uart_tx_rtl.v1.0.sv`):
  - 8-bit data transmission @ 115200 bps / 50 MHz
  - Start bit (1) + 8 data bits + Stop bit (1) = 10 bits/frame
  - `tx_busy` status signal
  - Synchronous active-low reset (`rst_n`)
  - Fixed baud counter (434 cycles/bit)

- **UART RX Module** (`uart_rx_rtl.v1.0.sv`):
  - 8-bit data reception @ 115200 bps / 50 MHz
  - Center-point sampling (217 cycles/bit)
  - `rx_done` completion pulse
  - Synchronous active-low reset (`rst_n`)
  - If-else based state machine

- **Loopback TOP** (`uart_lookback_rtl.v1.0.sv`):
  - Direct TX→RX connection for end-to-end verification

- **Testbenches** (v1.0):
  - `uart_tx_tb.v1.0.sv`: Reset, idle high, single/multi-frame, reset during transmission
  - `uart_rx_tb.v1.0.sv`: Reset, idle high, multi-frame, reset during reception
  - `uart_lookback_tb.v1.0.sv`: TX→RX data integrity verification

- **Simulation**: EDA Playground (Icarus Verilog + EPWave) validated

### Known Issues (v1.0)
- TX releases `busy` one cycle late (off-by-one at bit_c == 10)
- RX state machine uses if-else, harder to maintain
- RX sampling at `check_p` has 1-cycle timing ambiguity
- No parameterization (hardcoded 50MHz/115200/8N1)
- No assertions or automated checking
- Testbench uses procedural stimulus without task encapsulation

---

## Version Tag Mapping

| Tag | Commit | Description |
|-----|--------|-------------|
| `v1.0-uart-txrx` | <initial> | Baseline: TX/RX/Loopback functional on EDA Playground |
| `v1.1-uart-param` | (planned) | Parameterized + Assert + Task TB + Fixes |
| `v2.0-uart-axi-parity` | (future) | AXI4-Lite + Parity + FIFO + Protocol Checker |

---

## Commit Message Convention

```
<type>(<scope>): <subject>

<body> (motivation, approach, key decisions)

<footer> (Task ID, breaking changes)
```

**Types**: `feat` | `refactor` | `fix` | `doc` | `test` | `release` | `chore`  
**Scopes**: `uart` | `fifo` | `counter-uvm` | `stock` | `common` | `tb` | `rtl` | `uvm` | `docs`

**Example**:
```
feat(uart): AXI4-Lite write channel state machine and address map

- Add axi_lite_if with AR/AW/W/R/B channels
- Implement write FSM (IDLE → ADDR → DATA → RESP)
- Address map: 0x00 CTRL, 0x04 STATUS, 0x08 TX_DATA, 0x0C RX_DATA, 0x10 BAUD_DIV, 0x14 INT_EN
- Parameterized CLK_FREQ/BAUD_RATE via AXI write

Closes: U-01
```