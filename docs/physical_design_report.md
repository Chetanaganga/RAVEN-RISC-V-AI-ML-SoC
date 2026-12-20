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

**Status: pending the first CI run.** This section is filled in only from
the generated [`physical_design/reports/pd_summary.md`](../physical_design/reports/pd_summary.md)
and ORFS reports once the workflow has completed; no physical-design numbers
are claimed before then.
