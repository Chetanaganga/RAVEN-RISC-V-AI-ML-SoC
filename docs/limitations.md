# RAVEN – Known Limitations

This list is deliberately explicit: everything here is a known, documented
boundary of the current implementation, not a hidden defect.

## Architecture / RTL

| Area | Limitation | Rationale / possible improvement |
|---|---|---|
| ISA | RV32I + Zicsr, machine mode only. No M (multiply/divide), C (compressed), A (atomics), U/S modes, PMP, debug module. | Scope. Software multiply (`__mulsi3`) is used; adding M would speed up the CPU-only baseline. |
| Interrupts | Only machine external interrupt (via INTC); no CLINT `mtime`/`msip` (the timer is routed through the INTC); vectored `mtvec` mode not supported. | Simplicity. |
| WFI | Executed as a no-op (no clock gating / sleep). | No power management implemented. |
| Branch prediction | Static not-taken, resolved in EX (2-cycle penalty). | A BTB or ID-stage resolution would lower CPI on branch-heavy code (measured CPI 1.52 on branch_test). |
| Memories | IMEM 2 KiB, DMEM 1 KiB built from standard-cell flip-flops – roughly two thirds of the cell area. IMEM is not readable through the data port (no constants in IMEM). | Portability through open-source synthesis/P&R without SRAM macros. An OpenRAM/SKY130 SRAM macro would cut area substantially. |
| Bus | Custom single-cycle RSB, not AXI/AHB/APB/Wishbone. No bus error responses other than the decode error, no outstanding transactions. | Simplicity; documented interface. |
| Accelerator tile | Maximum 8×8×8 per operation; larger layers must be tiled in software. Operands use a fixed row pitch (8 bytes for INT8, 32 bytes for INT32 output). | Matches the array size; a strided DMA and K-accumulation across tiles would remove software tiling overhead. |
| Accelerator throughput | One 32-bit DMA word per cycle: an 8×8×8 INT8 op takes 88 cycles of which 22 are array compute. No double buffering. | Wider DMA, operand double-buffering and keeping B resident would raise utilisation. |
| Quantisation | Single per-tensor shift (power-of-two scale), round half toward +∞; no per-channel scales or zero points. | Kept simple and exactly modelled in Python. |
| Clock/reset | Single clock domain, no clock gating, no PLL/clock generation on chip. | Out of scope for a digital-only open flow. |
| I/O | No pad ring / I/O cells; pins are core-level ports placed by the P&R tool. | ORFS designs are core macros; a padframe (e.g. Caravel harness) would be needed for tape-out. |

## Verification

* Coverage is event-count functional coverage implemented in the testbenches
  (35/35 SoC bins, 512/512 accelerator shapes). No SystemVerilog covergroups
  and no code/toggle coverage were collected (Icarus has no covergroups;
  Verilator coverage needs a C++ toolchain not available on the Windows
  machine used). **100 % coverage is not claimed.**
* Assertions are immediate assertions in a checker module, not SVA
  properties checked formally. No formal verification (e.g. riscv-formal) was run.
* The random CPU tests exclude traps and backward branches (directed tests
  cover those); the ISS models RV32I only.
* The neural-network demo uses synthetic (random) weights – it demonstrates a
  bit-exact quantised inference datapath, **not** a trained model or a CNN.
* Gate-level simulation is zero-delay (no SDF back-annotation).

## Implementation flow

* Pre-layout timing from ABC has no wire load, clock tree or I/O constraints;
  the authoritative timing/power numbers are those from OpenROAD.
* The physical-design run uses the open-source OpenROAD flow on SKY130; this is
  not a sign-off flow (single typical corner, vectorless power). Router DRC and
  antenna checks are clean and logical equivalence passes, but the **KLayout
  full-chip DRC ran out of memory on the 16 GB CI runner and did not complete**,
  LVS was not run, and **26 max-slew / 8 max-capacitance violations** remain
  in the routed design. See [physical_design_report.md](physical_design_report.md).
* Physical design could not run on the development machine (Windows without
  WSL2 virtualisation or Docker); it is executed in GitHub Actions inside the
  pinned `openroad/orfs` container, and the results are committed back by
  that workflow.
