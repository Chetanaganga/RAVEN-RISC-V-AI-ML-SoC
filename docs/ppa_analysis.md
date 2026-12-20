# RAVEN PPA Analysis

All numbers are taken from generated reports; the source of every figure is
given. SKY130 HD typical corner (tt, 25 °C, 1.80 V).

## 1. Area

Flat netlist (`synthesis/reports/final/area_stat.txt`): **123 123 cells,
1 462 486 µm²** standard-cell area. Per block, from the hierarchical run
(`synthesis/reports/final/area_hierarchical.txt`, total 1 498 533 µm² because
hierarchy blocks cross-boundary optimisation):

| Block | Area (µm²) | Share |
|---|---|---|
| Instruction memory (2 KiB flip-flops) | 624 891 | 41.7 % |
| Accelerator: systolic array (64 PEs) | 322 629 | 21.5 % |
| Data memory (1 KiB flip-flops) | 314 065 | 21.0 % |
| Accelerator: buffers (A, B + bias, result) | 59 216 | 4.0 % |
| CPU: pipeline, ALU, CSRs, control | 57 606 | 3.8 % |
| CPU: register file | 46 938 | 3.1 % |
| Accelerator: post-processing (8 lanes) | 41 149 | 2.7 % |
| Accelerator: controller + CSRs | 23 108 | 1.5 % |
| Bus, INTC, system registers, reset | 8 931 | 0.6 % |

![synthesis](../images/synthesis_visualization.png)

Observations
* **63 % of the area is memory built from flip-flops.** An SRAM macro (e.g.
  OpenRAM for SKY130) would be the single biggest area improvement but needs
  macro abstracts in the flow (see [limitations.md](limitations.md)).
* One processing element (8×8 multiplier + 20-bit accumulator + 2×8-bit pipeline
  registers) costs ≈ 5 041 µm²; the whole 64-MAC array ≈ 0.32 mm².
* The CPU is small (≈ 0.10 mm², 7 %) – the SoC is dominated by storage and MACs.

## 2. Performance

### Clock frequency

| Source | Result |
|---|---|
| Target (SDC) | 25 ns / 40 MHz |
| ABC pre-placement critical path (`synthesis/reports/final/abc_timing.txt`) | **22.89 ns** (no wire, clock-tree or I/O delay) |
| OpenROAD post-route STA | **setup WNS +8.33 ns, hold WNS +0.28 ns, f_max 59.97 MHz** ([physical_design_report.md](physical_design_report.md)) |

Critical path (ABC `stime -p`, start `u_acc.u_ctrl.row[2]`): accelerator
output-row select (8:1 mux of 20-bit accumulators) → 33-bit saturating bias
adder (ripple carry, 44 `maj3` stages on the path) → ReLU → rounding adder and
barrel shifter → INT8 saturation → result-buffer capture. It is the
single-cycle post-processing lane, not the CPU.

**Next optimisation identified:** register the bias-add result (one extra
POST cycle per row, +8 cycles per 8×8 operation) to split this path roughly in
half; alternatively use a faster adder architecture for the 33-bit add.

### Throughput (measured in simulation)

| Metric | Value | Source |
|---|---|---|
| CPU CPI, straight-line code | 1.036 | alu_test |
| CPU CPI, compiled C (-Os) | 1.38–1.39 | accel_soc_test, mlp_demo |
| 8×8×8 INT8 layer (bias, ReLU, requant) | 88 cycles = 512 MAC → 5.8 MAC/cycle | `ACC_CYCLES`, MLP demo |
| 8×8×8 layer with INT32 output | 136 cycles | `ACC_CYCLES`, MLP demo |
| Array peak | 64 MAC/cycle (2.56 GMAC/s at 40 MHz) | architecture |
| Effective (8×8×8 INT8) | 0.23 GMAC/s at 40 MHz (9 % of peak) | 512 MAC / (88 × 25 ns) |
| 2-layer MLP, batch 8: accelerated vs RV32I software | **1 226 vs 179 582 cycles → 146.5× speed-up** | [mlp_demo_report.md](../verification/results/mlp_demo_report.md) |

The accelerator is **memory-bandwidth bound**: of 88 cycles, 40 load operands
and 24 write results through the single 32-bit DMA port, and only 22 run the
array. Wider DMA, keeping weights resident across batches and double-buffering
would raise utilisation far more than a larger array.

## 3. Power

Yosys does not estimate power; the figures below are OpenROAD `report_power`
results of the routed design (vectorless default switching activity, typical
corner, 40 MHz) from [physical_design_report.md](physical_design_report.md):

| Group | Power | Share |
|---|---|---|
| Sequential cells | 55.2 mW | 51.7 % |
| Clock network | 48.3 mW | 45.2 % |
| Combinational logic | 3.3 mW | 3.1 % |
| **Total** (internal 83.1, switching 23.8 mW, leakage 0.62 µW) | **106.9 mW** | |

97 % of the estimated power is spent clocking ~31 000 flip-flops (mostly the
flop-based memories) every cycle. Clock gating (memories, idle accelerator)
or SRAM macros would cut this substantially. These are tool estimates, not
measurements.

## 4. Implemented optimisation: accumulator width 32 → 20 bits

For K ≤ 8 the largest possible accumulation magnitude is 8 · 128 · 128 =
131 072 < 2¹⁹, so a 20-bit signed accumulator is provably overflow-free; the
value is sign-extended to 32 bits before bias addition, leaving the
architectural behaviour identical (both configurations pass the same 836
NumPy-golden vectors in the regression).

| Metric | Baseline `ACC_W=32` | Optimised `ACC_W=20` | Change |
|---|---|---|---|
| Standard-cell area | 1 615 289 µm² | 1 462 486 µm² | **−9.5 %** |
| Standard cells | 143 524 | 123 122 | **−14.2 %** |
| Flip-flops | 31 429 | 30 661 | −768 (64 × 12) |
| ABC critical path | 24.85 ns | 22.89 ns | **−7.9 %** |

Source: [results/area/ppa_comparison.md](../results/area/ppa_comparison.md)
(`make ppa`).

## 5. Optimisation opportunities (not implemented)

| Opportunity | Expected effect |
|---|---|
| SRAM macros for IMEM/DMEM | largest area reduction (memories are 63 % of area) |
| Pipeline the post-processing lane | shorter critical path → higher f_max |
| Wider DMA / weight-stationary reuse / double buffering | accelerator utilisation well above 9 % |
| Clock gating of the idle accelerator and memories | dynamic power |
| RV32IM (hardware multiply) | faster software baseline and firmware |
