# RAVEN Architecture Specification

**RAVEN** – *RISC-V Accelerated Vision and Neural-network SoC* – is a single-clock,
32-bit SoC that couples a 5-stage pipelined RV32I processor with a memory-mapped
INT8 8×8 systolic-array neural-network accelerator.

This document is the top-level specification. Details live in:

| Topic | Document |
|---|---|
| Chip-level view, pins, boot, clock/reset | [system_overview.md](system_overview.md) |
| RV32I pipeline, hazards, CSRs, traps | [processor_architecture.md](processor_architecture.md) |
| Systolic array, dataflow, post-processing | [accelerator_architecture.md](accelerator_architecture.md) |
| Address map and memory organisation | [memory_map.md](memory_map.md) |
| Every software-visible register | [register_map.md](register_map.md) |
| Verification strategy, plan and results | [verification_plan.md](verification_plan.md) |
| Synthesis flow and results | [synthesis_report.md](synthesis_report.md) |
| RTL-to-GDSII flow and results | [physical_design_report.md](physical_design_report.md) |
| Power / performance / area, optimisation | [ppa_analysis.md](ppa_analysis.md) |
| Known limitations | [limitations.md](limitations.md) |

## 1. Complete SoC architecture

```mermaid
flowchart LR
  subgraph PINS[Chip pins]
    CLK[clk]:::pin
    RST[rst_n]:::pin
    FE[fetch_en]:::pin
    PROG["prog_we / prog_sel /<br/>prog_addr[8:0] / prog_wdata[31:0]"]:::pin
    OUT["gpio_o[7:0], irq_o, acc_busy_o,<br/>test_done_o, test_pass_o"]:::pin
  end

  RSTC[reset_controller<br/>2-FF sync, core hold]
  CPU["riscv_core<br/>RV32I + Zicsr<br/>5-stage pipeline"]
  IMEM["instruction_memory<br/>2 KiB (512 x 32)"]
  BUS["memory_bus (RSB)<br/>address decode +<br/>DMEM arbiter (DMA > CPU)"]
  DMEM["data_memory<br/>1 KiB (256 x 32)"]
  ACC["ai_accelerator<br/>8x8 INT8 systolic array<br/>+ DMA + CSRs"]
  INTC["interrupt_controller<br/>3 sources"]
  SYS["sys_regs<br/>ID, scratch, GPIO,<br/>timer, test status"]

  CLK --> RSTC
  RST --> RSTC
  FE --> RSTC
  RSTC -- core_rst_n --> CPU
  RSTC -- sys_rst_n --> ACC & INTC & SYS
  PROG -- boot load --> IMEM
  PROG -- boot load --> DMEM
  CPU -- fetch --> IMEM
  CPU -- "data port (M0)" --> BUS
  ACC -- "DMA (M1)" --> BUS
  BUS --> DMEM
  BUS -- CSR --> ACC
  BUS -- CSR --> INTC
  BUS -- CSR --> SYS
  ACC -- done irq --> INTC
  SYS -- timer irq --> INTC
  INTC -- MEIP --> CPU
  SYS --> OUT
  classDef pin fill:#eef,stroke:#88a
```

## 2. Major architectural decisions

| # | Decision | Rationale |
|---|---|---|
| D1 | **Harvard memories** (separate IMEM and DMEM) | Fetch and load/store in the same cycle without arbitration; IMEM is not data-readable (documented, faults with mcause 5). |
| D2 | **Flip-flop based memories** (no SRAM macros) | Keeps the design portable and fully synthesisable through Yosys/OpenROAD on SKY130 without macro abstracts. Sizes chosen as small as the firmware allows: IMEM 2 KiB, DMEM 1 KiB (see D9). |
| D3 | **Classic 5-stage in-order pipeline**, branches resolved in EX, predict not-taken | Well-understood, verifiable; full forwarding keeps CPI close to 1 except for taken branches (2-cycle penalty) and load-use (1 cycle). |
| D4 | **Precise traps committed in MEM** | All older instructions have completed, younger ones are flushed; MRET handled at the same point. |
| D5 | **Custom single-cycle request/grant bus ("RSB")** | Simple, synthesisable, no claim of AXI/AHB compliance. Combinational read data keeps the pipeline simple. |
| D6 | **DMA in the accelerator, fixed priority DMA > CPU on DMEM** | The accelerator fetches operands and writes results itself; CPU only freezes if it touches DMEM while DMA is active (peripheral accesses are never blocked). |
| D7 | **Output-stationary 8×8 systolic array** | Each PE keeps its C[i][j] accumulator; A flows right, B flows down. Results are read directly from the PEs row by row. |
| D8 | **Accumulator width 20 bits** (PPA optimisation, baseline 32) | Worst case for K ≤ 8 is 8·128·128 = 131 072 < 2¹⁹, so 20-bit signed accumulators can never overflow. See [ppa_analysis.md](ppa_analysis.md). |
| D9 | **IMEM grown from 1 KiB to 2 KiB** during development | The C firmware (crt0 with trap entry, driver, bit-exact software reference with software multiply) does not fit in 1 KiB; measured images are 1.4–1.7 KiB. |
| D10 | **Single clock domain, no clock gating** | Avoids CDC and ICG cells; reset is asynchronous-assert / synchronous-deassert. |
| D11 | **Program-load (boot) port on pins** | IMEM/DMEM are volatile flop arrays; an external host writes them while `fetch_en = 0`, then releases the CPU. This is also exactly how all testbenches boot the chip. |

## 3. Data flow of an accelerated layer

```mermaid
sequenceDiagram
  participant SW as Firmware (CPU)
  participant ACC as Accelerator CSRs
  participant DMA as Accelerator DMA
  participant DM as DMEM
  participant SA as Systolic array
  SW->>DM: place A (MxK INT8), B (KxN INT8), bias (INT32)
  SW->>ACC: A/B/C/BIAS addresses, DIMS, QUANT
  SW->>ACC: CTRL = mode bits | START
  ACC->>DMA: LOAD_A (2M words), LOAD_B (2K words), LOAD_BIAS (N words)
  DMA->>DM: word reads (DMA has priority)
  ACC->>SA: CLEAR, then M+N+K-2 COMPUTE cycles (skewed feed)
  loop each output row i
    SA->>ACC: row i accumulators -> bias, ReLU, requantise (8 lanes)
    ACC->>DMA: write N words (INT32) or ceil(N/4) words (INT8)
    DMA->>DM: word writes
  end
  ACC-->>SW: STATUS.DONE (+ IRQ via INTC if enabled)
```

## 4. Implementation status

| Milestone | Status | Evidence |
|---|---|---|
| M1 Architecture specification, project structure | Complete | this document, [memory_map.md](memory_map.md), [register_map.md](register_map.md) |
| M2 RV32I 5-stage pipeline + verification | Complete | `rtl/cpu/`, random ISS comparison + directed tests in [verification/results/regression_report.md](../verification/results/regression_report.md) |
| M3 INT8 systolic accelerator + verification | Complete | `rtl/accelerator/`, 836 NumPy-golden vectors, exhaustive MAC unit test |
| M4 Processor/accelerator integration | Complete | `rtl/soc/raven_soc_top.sv` |
| M5 SoC verification, NN demo | Complete | SoC firmware tests, 2-layer MLP demo bit-exact vs NumPy |
| M6 Synthesis + baseline PPA | Complete | [synthesis_report.md](synthesis_report.md) |
| M7 Physical design / GDSII | Complete (GDSII, timing met at 40 MHz, f_max 60 MHz); KLayout DRC not completed (runner memory) | [physical_design_report.md](physical_design_report.md) |
| M8 Optimisation + final documentation | Complete (ACC_W 32 → 20) | [ppa_analysis.md](ppa_analysis.md) |
