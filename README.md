<div align="center">

# RAVEN – RISC-V Accelerated Vision and Neural-network SoC

**Design and Implementation of a RISC-V Based AI/ML Accelerator SoC using SystemVerilog, including functional verification, synthesis, PPA analysis and RTL-to-GDSII physical design.**

![RTL](https://img.shields.io/badge/RTL-SystemVerilog-blue)
![ISA](https://img.shields.io/badge/ISA-RV32I%20%2B%20Zicsr-green)
![Accelerator](https://img.shields.io/badge/Accelerator-8x8%20INT8%20systolic-orange)
![PDK](https://img.shields.io/badge/PDK-SKY130%20HD-lightgrey)
![Flow](https://img.shields.io/badge/flow-Yosys%20%7C%20OpenROAD-purple)
![License](https://img.shields.io/badge/license-MIT-yellow)

<img src="images/architecture_diagram.png" width="900" alt="RAVEN SoC architecture"/>

</div>

## Contents

[Overview](#overview) · [Motivation](#motivation) · [Features](#key-features) · [Status](#project-status) ·
[Architecture](#system-architecture) · [Processor](#processor) · [Accelerator](#aiml-accelerator) ·
[Tech stack](#technology-stack-and-eda-tools) · [Repository](#repository-structure) · [Methodology](#implementation-methodology) ·
[Install](#installing-dependencies) · [Simulate](#running-simulations) · [Verify](#running-verification) ·
[Synthesis](#running-synthesis) · [Physical design](#running-physical-design) · [Results](#implementation-results) ·
[PPA](#timing-area-and-power) · [GDSII](#gdsii-layout) · [Limitations](#known-limitations) · [Future work](#future-improvements) ·
[References](#references-and-acknowledgements)

## Overview

RAVEN is a complete, single-clock SoC written from scratch in synthesisable SystemVerilog:

* a **5-stage pipelined RV32I + Zicsr processor** with forwarding, hazard interlocks, precise exceptions and interrupts,
* a memory-mapped **INT8 8×8 output-stationary systolic-array accelerator** (64 MACs) with its own DMA, fused bias / ReLU / requantisation and completion interrupt,
* instruction and data memories, an interconnect with DMA/CPU arbitration, an interrupt controller, a timer and debug/status registers,

taken through **RTL simulation against Python golden models, Yosys synthesis to SkyWater SKY130 and an OpenROAD RTL-to-GDSII flow**.
A 2-layer INT8 neural network runs on the chip **bit-exactly against NumPy, 146.5× faster** than the same network in RV32I software.

## Motivation

Edge AI devices pair a small control processor with a dense MAC engine. RAVEN reproduces that system in miniature to exercise the
full front-to-back ASIC skill set: micro-architecture, RTL, hardware/software co-design, constrained-random and golden-model
verification, synthesis, PPA trade-offs and physical design – with every claim backed by a script that regenerates it.

## Key features

| | |
|---|---|
| **CPU** | RV32I + Zicsr, M-mode, 5-stage pipeline, full forwarding, 1-cycle load-use interlock, branch resolution in EX, precise traps (9 exception causes), external interrupts, 64-bit cycle/instret counters |
| **Accelerator** | 8×8 systolic array of signed INT8 MACs with 20-bit accumulators, M/K/N 1–8, saturating INT32 bias, ReLU, round-half-up requantisation to INT8, DMA master, polling or IRQ completion, error detection |
| **SoC** | 2 KiB IMEM, 1 KiB DMEM, custom single-cycle bus with DMA > CPU arbitration, 3-source interrupt controller, timer, GPIO, test-status pins, program-load (boot) port, reset synchronisers |
| **Software** | bare-metal crt0 + trap handler, accelerator driver, bit-exact CPU reference, 2-layer MLP demo, 7 assembly test programs |
| **Verification** | Python RV32I ISS + NumPy golden models, 50 constrained-random CPU programs with bus-stall injection, 836 accelerator vectors (all 512 shapes), exhaustive MAC test, assertions, functional coverage, stack-overflow monitor, gate-level simulation |
| **Implementation** | Yosys → SKY130 HD (123 k cells, 1.46 mm²), measured PPA optimisation (−9.5 % area, −7.9 % delay), OpenROAD RTL-to-GDSII: 3.70 mm² die, timing met with f_max 60 MHz, 106.9 mW |

## Project status

| Milestone | Status | Evidence |
|---|---|---|
| 1. Architecture specification, project structure | ✅ Complete | [docs/architecture.md](docs/architecture.md) |
| 2. RV32I 5-stage processor + verification | ✅ Complete | [regression report](verification/results/regression_report.md) |
| 3. INT8 systolic accelerator + verification | ✅ Complete | 836 NumPy-golden vectors, exhaustive MAC test |
| 4. Processor ↔ accelerator integration | ✅ Complete | [rtl/soc/raven_soc_top.sv](rtl/soc/raven_soc_top.sv) |
| 5. SoC verification + NN inference demo | ✅ Complete | [MLP demo report](verification/results/mlp_demo_report.md) |
| 6. Synthesis + baseline PPA | ✅ Complete | [docs/synthesis_report.md](docs/synthesis_report.md) |
| 7. Physical design → GDSII | ✅ GDSII produced, timing met (f_max 60 MHz), router DRC 0, LEC identical · ⚠️ KLayout DRC not completed (CI memory) | [docs/physical_design_report.md](docs/physical_design_report.md) |
| 8. Optimisation + documentation | ✅ Complete (ACC_W 32 → 20) | [docs/ppa_analysis.md](docs/ppa_analysis.md) |
| Gate-level simulation of the synthesised netlist | ✅ 4/4 programs pass (incl. accelerator) | [gls_report.md](verification/results/gls_report.md) |

## System architecture

```mermaid
flowchart LR
  PROG[program-load pins] --> IMEM[(IMEM 2 KiB)] & DMEM[(DMEM 1 KiB)]
  CPU[RV32I 5-stage CPU] -- fetch --> IMEM
  CPU -- data M0 --> BUS{{memory_bus<br/>decode + arbiter}}
  ACC[INT8 8x8 systolic<br/>accelerator] -- DMA M1 --> BUS
  BUS --> DMEM
  BUS -- CSR --> ACC & INTC[interrupt ctrl] & SYS[sys regs / timer]
  ACC -- irq --> INTC -- MEIP --> CPU
```

| Region | Address | Notes |
|---|---|---|
| IMEM | `0x0000_0000` | 2 KiB, fetch only |
| DMEM | `0x0001_0000` | 1 KiB, CPU + DMA |
| Accelerator CSRs | `0x4000_0000` | CTRL, STATUS, A/B/C/BIAS address, DIMS, QUANT, IRQ, CYCLES, ID |
| Interrupt controller | `0x4001_0000` | PENDING, ENABLE, SWI, ACTIVE |
| System registers | `0x4002_0000` | CHIP_ID, SCRATCH, GPIO, TIMER, TEST_STATUS |

Full specification: [architecture](docs/architecture.md) · [system overview](docs/system_overview.md) ·
[memory map](docs/memory_map.md) · [register map](docs/register_map.md)

## Processor

<img src="images/processor_block_diagram.png" width="850" alt="RV32I pipeline"/>

IF → ID → EX → MEM → WB with EX/MEM and MEM/WB forwarding, register-file write-through, a one-cycle load/CSR-use interlock,
static not-taken prediction (taken branch = 2 bubbles), precise traps and interrupts committed in MEM, and a whole-pipeline
freeze while the data bus is not granted. Details: [docs/processor_architecture.md](docs/processor_architecture.md).

## AI/ML accelerator

<img src="images/accelerator_block_diagram.png" width="800" alt="Systolic accelerator"/>

`C = post(A·B + bias)` for any 1 ≤ M, K, N ≤ 8. Operands are fetched by DMA, fed with a diagonal skew
(row *i* gets `A[i][t−i]`, column *j* gets `B[t−j][j]`), accumulated in place in 64 PEs over M+N+K−2 cycles, then each row
passes through 8 post-processing lanes (saturating bias add, ReLU, requantisation) and is written back. An 8×8×8 INT8 layer
takes **88 cycles** (formula and measurement agree). Details: [docs/accelerator_architecture.md](docs/accelerator_architecture.md).

## Technology stack and EDA tools

| Purpose | Tool (version used) |
|---|---|
| RTL | SystemVerilog-2012 |
| Simulation | Icarus Verilog 14.0 (devel), OSS CAD Suite 2026-12-19 |
| Lint | Verilator 5.055 `--lint-only -Wall` |
| Golden models / scripts | Python 3.10, NumPy 2.2, matplotlib |
| Firmware | xPack RISC-V GCC 15.2.0 (`-march=rv32i_zicsr -mabi=ilp32`) |
| Synthesis | Yosys 0.72 + ABC, SkyWater `sky130_fd_sc_hd` (tt, 25 °C, 1.8 V) |
| Physical design | OpenROAD-flow-scripts (Docker `openroad/orfs:26Q4-826-g7241f5ae5`): OpenROAD, TritonRoute, OpenSTA, KLayout |
| CI | GitHub Actions |

## Repository structure

```
RAVEN-RISC-V-AI-ML-SoC/
├── rtl/                    synthesisable RTL (single source list: rtl/rtl_files.f)
│   ├── pkg/                raven_pkg: memory map, opcodes, CSR/cause constants
│   ├── cpu/                riscv_core, decoder, control, ALU, register file, hazard,
│   │                       forwarding, CSR unit, pipeline registers
│   ├── accelerator/        ai_accelerator, controller, systolic_array, PE, MAC,
│   │                       activation (bias/ReLU), quantisation units
│   ├── memory/             instruction/data memory, activation/weight/result buffers
│   ├── interconnect/       memory_bus (decode + arbitration), accelerator CSR block
│   └── soc/                raven_soc_top, interrupt controller, reset controller, sys regs
├── verification/
│   ├── testbench/          core (ISS trace), accelerator (NumPy vectors), SoC, unit, gate-level
│   ├── assertions/         protocol / invariant checker
│   └── results/            regression report, coverage, logs (generated)
├── software/
│   ├── assembly/           self-checking RV32I test programs
│   ├── firmware/           accelerator driver, system tests, MLP demo
│   ├── common/             crt0, linker script, raven.h, mini libc
│   └── python_reference/   RV32I ISS, accelerator + MLP golden models, generators, checkers
├── synthesis/              Yosys/ABC scripts and reports (final + baseline)
├── physical_design/        ORFS config, SDC, scripts, reports/results (from CI)
├── results/                consolidated simulation / synthesis / timing / power / area summaries
├── docs/                   specification and reports
├── images/                 diagrams, waveform, synthesis and layout figures
├── scripts/                flow driver (raven_flow.py), run_*.sh, figure generator
└── .github/workflows/      CI: verification + synthesis, physical design
```

## Implementation methodology

```mermaid
flowchart LR
  A[Spec &<br/>address map] --> B[RTL] --> C[Lint<br/>Verilator]
  C --> D[Unit / block sims<br/>vs SV + NumPy] --> E[CPU random<br/>vs Python ISS]
  E --> F[SoC firmware<br/>+ MLP vs NumPy] --> G[Yosys synthesis<br/>SKY130 HD]
  G --> H[Gate-level sim] --> I[PPA analysis<br/>+ optimisation]
  I --> J[OpenROAD: floorplan, PDN,<br/>place, CTS, route, STA] --> K[GDSII + DRC]
```

Each stage is a script with a non-zero exit status on failure; the regression ends with a deliberately failing program that must be detected.

## Installing dependencies

Linux (or WSL2/macOS):

```bash
# 1. OSS CAD Suite (Icarus Verilog, Verilator, Yosys): https://github.com/YosysHQ/oss-cad-suite-build/releases
tar -xzf oss-cad-suite-linux-x64-*.tgz && source oss-cad-suite/environment
# 2. RISC-V GCC (any of riscv-none-elf / riscv32-unknown-elf / riscv64-unknown-elf)
curl -LO https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v15.2.0-1/xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz
tar -xzf xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz && export PATH=$PWD/xpack-riscv-none-elf-gcc-15.2.0-1/bin:$PATH
# 3. Python packages
pip install -r requirements.txt matplotlib
# 4. Physical design only: Docker (the flow pulls openroad/orfs:26Q4-826-g7241f5ae5)
```

Windows: unpack the Windows builds of OSS CAD Suite and xPack GCC, add their `bin` folders to `PATH`, set
`VERILATOR_ROOT=<oss-cad-suite>/share/verilator`, and use `python scripts/raven_flow.py <step>` (or `make` from Git Bash).
The SKY130 liberty file is downloaded automatically on first synthesis (it is not stored in the repository).

## Running simulations

```bash
make sim                                   # unit + accelerator + 1 random CPU seed + ALU and MLP SoC tests
python3 scripts/raven_flow.py sim --vcd    # same, with VCD waveforms in build/sim/
python3 scripts/make_figures.py --vcd build/sim/accel_wave.vcd   # regenerate figures from a VCD
```

## Running verification

```bash
make lint    # Verilator -Wall, 0 warnings expected
make test    # full regression -> verification/results/regression_report.md (≈5 min)
python3 scripts/raven_flow.py gls          # gate-level simulation of the synthesised netlist
```

## Running synthesis

```bash
make synth   # optimised design (ACC_W=20) -> synthesis/reports/final/
make ppa     # baseline (ACC_W=32) + comparison -> results/area/ppa_comparison.md
python3 scripts/raven_flow.py synth --variant final --hier   # per-block area breakdown
```

## Running physical design

```bash
make pnr     # = scripts/run_physical_design.sh: runs ORFS in Docker (or in an ORFS shell if $FLOW_HOME is set)
```

Outputs: `physical_design/reports/` (ORFS reports, logs, metrics, `pd_summary.md`), `physical_design/results/raven_soc_top.gds.gz`,
`images/gdsii_layout.png`. The same script runs in the [physical-design workflow](.github/workflows/physical_design.yml).

## Implementation results

### Verification (from [regression_report.md](verification/results/regression_report.md))

| Check | Result |
|---|---|
| Verilator lint (-Wall) | 0 errors, 0 warnings |
| Datapath unit tests (exhaustive 8×8 MAC, all 32 shifts, bias/ReLU) | 410 144 checks, 0 errors |
| Accelerator vs NumPy (836 vectors, 0 % / 40 % DMA wait states, baseline config) | all pass, 512/512 shapes |
| 50 random CPU programs vs Python ISS (trace + stores, bus stalls) | 50/50 pass |
| 7 directed assembly tests (ALU, branches, loads/stores, hazards, CSR/traps, IRQ, accelerator) | all pass |
| Gate-level simulation of the Yosys netlist (ALU, hazards, IRQ, accelerator) | 4/4 pass |
| SoC firmware: accelerator results, errors, IRQ, DMA arbitration | all pass |
| 2-layer MLP vs NumPy golden | bit-exact, 146.5× speed-up |
| Assertions / stack monitor | 0 violations |
| Functional coverage (SoC event bins) | 35/35 |
| Sanity: deliberately failing program | correctly reported as FAIL |

<img src="images/simulation_waveform.png" width="950" alt="Accelerator waveform from simulation"/>

*Waveform rendered from the VCD of a real `tb_ai_accelerator` run: CSR programming, START, DMA operand loads, 22 skewed compute steps, 8 row write-backs, interrupt.*

### Neural-network demo ([mlp_demo_report.md](verification/results/mlp_demo_report.md))

| Metric | Value |
|---|---|
| Network | 8 → 8 (ReLU, INT8 requant) → 8 logits, batch 8, synthetic weights |
| Hidden layer, logits, classes vs NumPy | all bit-exact |
| Accelerated inference (CPU + accelerator) | 1 226 cycles (accelerator busy 88 + 136) |
| Same network in RV32I software | 179 582 cycles |
| Speed-up | **146.5×** |

## Timing, area and power

| Metric | Value | Source |
|---|---|---|
| Standard cells / area (flat) | 123 123 cells / 1.462 mm² | [area_stat.txt](synthesis/reports/final/area_stat.txt) |
| Memories (flip-flop) share of area | 63 % | [ppa_analysis.md](docs/ppa_analysis.md) |
| Clock target | 25 ns (40 MHz) | [raven.sdc](physical_design/constraints/raven.sdc) |
| Pre-placement critical path (ABC) | 22.89 ns | [abc_timing.txt](synthesis/reports/final/abc_timing.txt) |
| **Post-route setup / hold WNS** | **+8.33 ns / +0.28 ns** (TNS 0 / 0) | [6_finish.rpt](physical_design/reports/orfs_reports/6_finish.rpt) |
| **Post-route f_max** | **59.97 MHz** | [pd_summary.md](physical_design/reports/pd_summary.md) |
| Die / utilisation | 1.925 × 1.925 mm (3.70 mm²) / 45.2 % | [physical_design_report.md](docs/physical_design_report.md) |
| **Total power** (OpenROAD, vectorless, 40 MHz) | **106.9 mW** – 97 % sequential + clock tree | [physical_design_report.md](docs/physical_design_report.md) |
| Optimisation ACC_W 32 → 20 | −9.5 % area, −14.2 % cells, −7.9 % delay | [ppa_comparison.md](results/area/ppa_comparison.md) |

<img src="images/synthesis_visualization.png" width="950" alt="Synthesis results"/>

## GDSII layout

<div align="center">
<img src="images/gdsii_layout.png" width="600" alt="RAVEN GDSII layout (KLayout)"/>
<img src="physical_design/reports/orfs_reports/final_worst_path.webp" width="330" alt="OpenROAD worst path"/>
</div>

*Left: full-chip rendering of the final SKY130 GDSII (KLayout, 1.925 × 1.925 mm). Right: OpenROAD rendering of the
post-route critical path (accelerator post-processing lane). Both from CI run
[50675760149](https://github.com/Chetanaganga/RAVEN-RISC-V-AI-ML-SoC/actions/runs/50675760149).*

| Implementation check | Result |
|---|---|
| Detailed-route DRC (TritonRoute) | 0 violations |
| Antenna | 0 violating nets |
| Logical equivalence (post-resize, final) | identical |
| Setup / hold | met (+8.33 ns / +0.28 ns) |
| KLayout full-chip DRC | not completed – out of memory on the 16 GB CI runner |
| Max-slew / max-cap DRVs | 26 / 8 remaining |

GDSII: [raven_soc_top.gds.gz](physical_design/results/raven_soc_top.gds.gz) · close-up: [gdsii_layout_zoom.png](images/gdsii_layout_zoom.png) ·
OpenROAD views: [routing](physical_design/reports/orfs_reports/final_routing.webp), [placement](physical_design/reports/orfs_reports/final_placement.webp),
[clock tree](physical_design/reports/orfs_reports/final_clocks.webp), [IR drop](physical_design/reports/orfs_reports/final_ir_drop.webp)

## Known limitations

RV32I + Zicsr only (no M/C extensions), flip-flop memories (63 % of area, 97 % of power with the clock tree), 8×8 tile per
operation with software tiling, DMA-bandwidth-bound accelerator (9 % array utilisation on 8×8×8), synthetic NN weights,
event-count (not covergroup) coverage, open-source non-sign-off PD flow with an incomplete KLayout DRC (CI memory) and
26 max-slew / 8 max-cap violations. Full list: [docs/limitations.md](docs/limitations.md).

## Future improvements

* SRAM macros (OpenRAM / SKY130) for IMEM/DMEM
* Pipelined post-processing lane to shorten the critical path
* Wider DMA, weight reuse and double buffering for higher array utilisation
* RV32IMC, vectored interrupts, debug module
* Formal verification (riscv-formal), SV covergroups / code coverage, SDF-annotated gate-level simulation
* Caravel harness integration for a tape-out-ready padframe

## References and acknowledgements

* *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA* and *Volume II: Privileged Architecture*, RISC-V International.
* H. T. Kung, "Why Systolic Architectures?", *IEEE Computer*, 1982.
* N. P. Jouppi et al., "In-Datacenter Performance Analysis of a Tensor Processing Unit", ISCA 2017.
* B. Jacob et al., "Quantization and Training of Neural Networks for Efficient Integer-Arithmetic-Only Inference", CVPR 2018.
* D. A. Patterson, J. L. Hennessy, *Computer Organization and Design – RISC-V Edition*.
* Open-source tools: [Yosys](https://github.com/YosysHQ/yosys), [Icarus Verilog](https://github.com/steveicarus/iverilog),
  [Verilator](https://github.com/verilator/verilator), [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts),
  [KLayout](https://www.klayout.de), [SkyWater SKY130 PDK](https://github.com/google/skywater-pdk),
  [xPack GNU RISC-V GCC](https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack).

Licensed under the [MIT License](LICENSE). See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution rules.
