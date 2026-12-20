# RAVEN System Overview

## 1. Chip interface

| Pin | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | Single system clock (target 40 MHz in SKY130 HD, see [ppa_analysis.md](ppa_analysis.md)) |
| `rst_n` | in | 1 | Asynchronous active-low reset (synchronised internally) |
| `fetch_en` | in | 1 | 0 = CPU held in reset (program loading allowed), 1 = run |
| `prog_we` | in | 1 | Program-load write strobe (accepted only while the CPU is in reset) |
| `prog_sel` | in | 1 | 0 = IMEM, 1 = DMEM |
| `prog_addr` | in | 9 | Word address (IMEM 0–511, DMEM 0–255) |
| `prog_wdata` | in | 32 | Data word |
| `gpio_o` | out | 8 | SYS `GPIO_OUT` register |
| `irq_o` | out | 1 | CPU machine-external interrupt line (observability) |
| `acc_busy_o` | out | 1 | Accelerator busy |
| `test_done_o` | out | 1 | SYS `TEST_STATUS != 0` |
| `test_pass_o` | out | 1 | SYS `TEST_STATUS == 1` |

58 signal pins in total.

## 2. Boot sequence

1. Assert `rst_n = 0`, keep `fetch_en = 0`.
2. Release `rst_n`; the reset controller de-asserts `sys_rst_n` two clocks later.
3. Write the code image into IMEM (`prog_sel = 0`) and the initialised-data
   image (`.rodata`/`.data`) into DMEM (`prog_sel = 1`) – one word per clock
   with `prog_we = 1`. (`scripts/build_sw.py` generates both images.)
4. Set `fetch_en = 1`; after the 2-flop synchroniser the CPU leaves reset and
   fetches from `0x0000_0000`.
5. Firmware reports completion through `SYS TEST_STATUS` → `test_done_o/test_pass_o`.

Every testbench (RTL and gate-level) boots the chip exactly this way.

## 3. Clock and reset

```mermaid
flowchart LR
  rst_n --> S1[FF] --> S2[FF] --> sys_rst_n
  fetch_en --> F1[FF] --> F2[FF] --> F3[FF] --> core_rst_n
  sys_rst_n -. async clear .-> F1 & F2 & F3
```

* One clock domain; no clock gating, no generated clocks.
* `sys_rst_n` resets the accelerator, interrupt controller and system
  registers; `core_rst_n` (= synchronised `fetch_en`) resets only the CPU.
* Flop-based IMEM/DMEM have no reset (contents are defined by loading).

## 4. Hardware / software responsibilities

| Function | Hardware | Software |
|---|---|---|
| Matrix multiply, bias, ReLU, requantisation (≤ 8×8×8 tile) | accelerator | configures and starts |
| Operand / result movement for a tile | accelerator DMA | places operands in DMEM |
| Tiling larger matrices, layer sequencing | – | firmware |
| argmax / classification, control flow | – | CPU |
| Completion | STATUS / IRQ | polling or interrupt handler |

The neural-network demo (`software/firmware/mlp_demo.c`) runs a **2-layer
fully connected INT8 network** (8 → 8 → 8, batch 8) with synthetic weights:
it demonstrates a bit-exact quantised inference datapath, not a trained model
or a CNN.
