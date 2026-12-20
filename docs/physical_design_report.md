# RAVEN Physical Design Report (RTL → GDSII, SKY130 HD)

## 1. Flow

| Item | Value |
|---|---|
| Flow | OpenROAD-flow-scripts (ORFS), Docker image `openroad/orfs:26Q4-826-g7241f5ae5` (ORFS commit `7241f5ae5`) |
| PDK / library | SkyWater SKY130, `sky130_fd_sc_hd` (high density), platform `sky130hd` as shipped with ORFS |
| Design config | [`physical_design/config/config.mk`](../physical_design/config/config.mk) |
| Constraints | [`physical_design/constraints/raven.sdc`](../physical_design/constraints/raven.sdc) – 25 ns clock (40 MHz), 20 % I/O budget, async `rst_n` / synchronised `fetch_en` false paths |
| Runner | GitHub Actions `ubuntu-latest` (workflow [`physical_design.yml`](../.github/workflows/physical_design.yml)) |
| Entry point | [`scripts/run_physical_design.sh`](../scripts/run_physical_design.sh) (`make pnr`) |

ORFS stages executed by the run:

```mermaid
flowchart LR
  S[1 synth<br/>Yosys] --> F[2 floorplan<br/>die/core sizing,<br/>I/O placement,<br/>tapcells, PDN]
  F --> P[3 place<br/>global + detailed,<br/>resizing]
  P --> C[4 CTS<br/>clock tree,<br/>hold repair]
  C --> R[5 route<br/>global + detailed<br/>(TritonRoute)]
  R --> FI[6 finish<br/>fill, parasitics,<br/>STA, power,<br/>GDSII (KLayout merge)]
  FI --> D[KLayout DRC<br/>(ORFS sky130hd deck)]
```

Floorplan choices: `CORE_UTILIZATION = 40 %`, aspect ratio 1, pins placed
automatically by ORFS. About half of the standard-cell area is the flip-flop
based IMEM/DMEM (24 576 `edfxtp_1` cells after Yosys mapping), which drives the
moderate utilisation target.

## 2. Why the flow runs in CI

The development machine is Windows without WSL2 virtualisation (disabled in
firmware) or Docker, and OpenROAD has no native Windows build. The flow
therefore runs in the pinned ORFS container on GitHub Actions; the workflow
commits the reports, the gzip-compressed GDSII and the KLayout renderings back
into this repository, so every number below comes from a logged run. The same
script runs locally on Linux with Docker (`make pnr`).

## 3. Results

Source: GitHub Actions run
[50675760149](https://github.com/Chetanaganga/RAVEN-RISC-V-AI-ML-SoC/actions/runs/50675760149)
(ORFS `make` wall time 6 163 s ≈ 1 h 43 min on a 4-vCPU runner), files in
[`physical_design/reports/`](../physical_design/reports/) – metrics in
[`pd_summary.md`](../physical_design/reports/pd_summary.md), timing/power in
[`orfs_reports/6_finish.rpt`](../physical_design/reports/orfs_reports/6_finish.rpt).

### Physical

| Metric | Value |
|---|---|
| Die | 1924.58 µm × 1924.58 µm = **3.704 mm²** (core 3.691 mm²) |
| Standard cells (excl. fill/tap/decap) | 153 953 (99 114 after synthesis, + buffers/resizing/CTS) |
| All instances incl. fill, tap and decap | 472 597 |
| Standard-cell area / utilisation | 1 666 460 µm² / **45.2 %** |
| I/O pins | 58 signal pins |
| Routed wirelength | 5 362 193 µm (5.36 m) |
| Clock skew (setup / hold) | 0.216 ns |

### Timing (OpenSTA in OpenROAD, post-route, typical corner)

| Metric | Value |
|---|---|
| Clock constraint | 25 ns (40 MHz) |
| Setup WNS / TNS | **+8.325 ns / 0** (0 setup violations) |
| Hold WNS / TNS | **+0.283 ns / 0** (0 hold violations) |
| Reported f_max | **59.97 MHz** |
| Critical path | `u_acc.u_ctrl.row[0]` → `u_acc.u_res_buf.row_q[199]`: accelerator row select → bias add → ReLU → requantisation → result buffer (the same path ABC identified before placement) |
| Electrical rule violations | max-slew: 26, max-capacitance: 8 (ORFS metrics `finish__timing__drv__max_slew_limit` = −0.074, `max_cap_limit` = −0.102); max-fanout: 0 – not fixed in this run, listed in [limitations.md](limitations.md) |

### Power (OpenROAD `report_power`, vectorless default activity, 40 MHz)

| Group | Internal | Switching | Leakage | Total | Share |
|---|---|---|---|---|---|
| Sequential | 55.2 mW | 0.04 mW | 0.3 µW | 55.2 mW | 51.7 % |
| Clock network | 27.2 mW | 21.1 mW | 0.05 µW | 48.3 mW | 45.2 % |
| Combinational | 0.6 mW | 2.7 mW | 0.3 µW | 3.3 mW | 3.1 % |
| **Total** | 83.1 mW | 23.8 mW | 0.62 µW | **106.9 mW** | |

The ~31 000 flip-flops (mostly IMEM/DMEM) are clocked every cycle with no
clock gating, so sequential + clock power is 97 % of the total – clock gating
of the memories and the idle accelerator is the obvious power optimisation.
These are estimates with default switching activity, not measured silicon.

### Verification of the implementation

| Check | Result |
|---|---|
| Detailed-route DRC (TritonRoute) | **0 violations** after 10 iterations |
| Antenna (detailed route) | **0** violating nets / pins |
| Logical equivalence, pre/post resizing (ORFS `4_rsz_lec_check`) | **IDENTICAL** |
| Logical equivalence, final netlist (ORFS `6_final_lec_check`) | **IDENTICAL** |
| KLayout full-chip DRC (ORFS SKY130 deck) | **not completed**: the job ran 17 min and was terminated at 14.5 GB peak memory (make error 247) on the 16 GB runner – see [`orfs_drc.log`](../physical_design/reports/orfs_drc.log). No sign-off DRC result is claimed. |
| LVS | not run (optional step, see `RAVEN_RUN_LVS`) |

### GDSII

* [`physical_design/results/raven_soc_top.gds.gz`](../physical_design/results/raven_soc_top.gds.gz)
  (20.1 MB gzip, 158.3 MB uncompressed; SHA-256 of the uncompressed file in
  [`raven_soc_top.gds.sha256`](../physical_design/results/raven_soc_top.gds.sha256),
  re-verified after download).
* Final netlist [`raven_soc_top_final.v.gz`](../physical_design/results/raven_soc_top_final.v.gz) and SDC.

![GDSII layout](../images/gdsii_layout.png)

*Full-chip rendering of the final GDSII with KLayout (SKY130 layer properties
from ORFS; die-boundary marker layer hidden). Close-up:
[gdsii_layout_zoom.png](../images/gdsii_layout_zoom.png).*

OpenROAD's own stage renderings from the same run:
[routing](../physical_design/reports/orfs_reports/final_routing.webp) ·
[placement](../physical_design/reports/orfs_reports/final_placement.webp) ·
[clock tree](../physical_design/reports/orfs_reports/final_clocks.webp) ·
[congestion](../physical_design/reports/orfs_reports/final_congestion.webp) ·
[IR drop](../physical_design/reports/orfs_reports/final_ir_drop.webp) ·
[worst path](../physical_design/reports/orfs_reports/final_worst_path.webp).

### Run history

| Run | Outcome |
|---|---|
| 50675141116 | stopped in ORFS synthesis: `SYNTH_MEMORY_MAX_BITS` guard against flop memories → limit raised explicitly in `config.mk` |
| 50675760149 | flow complete, GDSII produced, timing met; KLayout DRC out of memory; result commit failed because the layout PNG could not be rendered in the container (no `klayout` binary) → renderer now falls back to the KLayout Python module; results committed from the run's artifact |
