# RAVEN Synthesis Report

## 1. Flow

| Item | Value |
|---|---|
| Tool | Yosys 0.72+34 (OSS CAD Suite 2026-12-19) with Yosys-ABC |
| Script | [`synthesis/scripts/synth.tcl`](../synthesis/scripts/synth.tcl), ABC script [`abc_map.script`](../synthesis/scripts/abc_map.script) |
| Library | SkyWater `sky130_fd_sc_hd__tt_025C_1v80.lib` (typical, 25 °C, 1.80 V; Apache-2.0), downloaded on demand from ORFS commit `7241f5ae5` – not stored in this repository |
| Delay target | 25 000 ps (40 MHz) |
| Command | `make synth` (optimised) / `make ppa` (baseline + comparison) |

Steps: read RTL from `rtl/rtl_files.f` → `hierarchy -check` → generic
`synth -flatten` → `check` → `dfflibmap` → ABC (`&nf` delay-driven mapping,
buffering, gate sizing, `stime -p`) → tie cells (`conb_1`) → `check -assert`
(must report 0 problems) → `stat -liberty` → gate-level netlist.

No unsupported constructs were reported. During bring-up two front-end
compatibility issues were fixed in the RTL: Yosys' native SystemVerilog
reader does not accept `import pkg::*` (package constants are referenced as
`raven_pkg::NAME`) nor `return` in functions (function-name assignment used).

## 2. Results – optimised design (`ACC_W = 20`)

Source: [`synthesis/reports/final/area_stat.txt`](../synthesis/reports/final/area_stat.txt),
[`abc_timing.txt`](../synthesis/reports/final/abc_timing.txt), [`check.txt`](../synthesis/reports/final/check.txt).

| Metric | Value |
|---|---|
| Standard cells | **123 123** (88 cell types) |
| Standard-cell area | **1 462 486 µm²** (1.46 mm²) |
| Sequential cells | 30 661 (incl. 24 576 `edfxtp_1` memory bits, 6 038 `dfrtp_1`) |
| `check -assert` | 0 problems |
| ABC critical path (pre-placement, no wires) | **22.89 ns** vs. 25 ns target |
| Gate-level netlist | `build/synth/final/raven_soc_top.v` (regenerated, not committed – 18 MB) |

Largest contributors to area (from `area_stat.txt`):

| Cell | Count | Area (µm²) | What it is |
|---|---|---|---|
| `edfxtp_1` | 24 576 | ≈ 738 000 | IMEM (16 384) + DMEM (8 192) bits: flip-flops with enable |
| `dfrtp_1` | 6 038 | ≈ 151 000 | resettable registers: register file, pipeline, accelerator |
| `xnor2_1` / `xor2_1` | 8 426 / 3 597 | ≈ 74 000 / 31 500 | INT8 multipliers and adders |
| `nand2_1`, `nor2_1`, `o21ai_0`, `a21oi_1` | ~42 700 | ≈ 182 000 | memory read multiplexers, control |
| `mux4_2` / `mux2_2` | 1 276 / 1 641 | ≈ 47 000 | read-mux trees |
| `maj3_1` | 2 195 | ≈ 22 000 | carry logic of the MAC adders |

About **half of the cell area is the flip-flop based instruction/data
memory**; the 64-PE systolic array is the second-largest block. See
[ppa_analysis.md](ppa_analysis.md) for the per-block discussion and
[images/synthesis_visualization.png](../images/synthesis_visualization.png).

## 3. Baseline vs optimised

| Metric | Baseline (`ACC_W = 32`) | Optimised (`ACC_W = 20`) | Change |
|---|---|---|---|
| Standard-cell area (µm²) | 1 615 289 | 1 462 486 | **−9.5 %** |
| Standard cells | 143 524 | 123 122 | **−14.2 %** |
| Flip-flops | 31 429 | 30 661 | −768 (= 64 PEs × 12 bits) |
| ABC critical path (ps) | 24 852 | 22 887 | **−7.9 %** |

Both configurations pass the same 836 NumPy-golden accelerator vectors
(regression rows "DMA wait states 0 % / 40 %" for ACC_W = 20 and "Baseline
config ACC_W = 32"). Generated table: [results/area/ppa_comparison.md](../results/area/ppa_comparison.md).

## 4. Timing note

The ABC figure is the delay of the longest register-to-register combinational
path after mapping, buffering and sizing with the typical-corner library and
**no** interconnect, clock-tree or I/O delays. It shows the 40 MHz target is
plausible; the post-route static timing analysis from OpenROAD
([physical_design_report.md](physical_design_report.md)) is the authoritative
timing result.
