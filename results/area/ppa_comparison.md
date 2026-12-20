# Baseline vs optimised synthesis (Yosys + ABC, SKY130 HD tt_025C_1v80)

Optimisation: systolic-array accumulator width reduced from 32 to 20 bits (proven overflow-free for K <= 8: |sum| <= 8*128*128 = 131072 < 2^19). Results are sign-extended to 32 bits before bias/ReLU/requantisation, so the architectural behaviour is unchanged (same regression passes for ACC_W=20).

| Metric | Baseline (ACC_W=32) | Optimised (ACC_W=20) | Change |
|---|---|---|---|
| Standard-cell area (um^2) | 1615289 | 1462486 | -9.5% |
| Standard cells (excl. tie cells) | 143524 | 123122 | -14.2% |
| Flip-flops / latches | 31429 | 30661 | -2.4% |
| ABC critical path estimate (ps) | 24851.57 | 22887.14 | -7.9% |

## Area by block (hierarchical synthesis, optimised design)

From `synthesis/reports/final/area_hierarchical.txt` (`synth --hier`): local module area x instance count. Hierarchical synthesis prevents cross-boundary optimisation, so its total (1498533 um^2) is slightly above the flat netlist.

| Block | Area (um^2) | Share |
|---|---|---|
| Instruction memory (2 KiB flops) | 624891 | 41.7% |
| Data memory (1 KiB flops) | 314065 | 21.0% |
| Accelerator: systolic array (64 PEs) | 322629 | 21.5% |
| Accelerator: buffers (A, B+bias, result) | 59216 | 4.0% |
| Accelerator: post-processing (8 lanes) | 41149 | 2.7% |
| Accelerator: controller + CSRs | 23108 | 1.5% |
| CPU: register file | 46938 | 3.1% |
| CPU: pipeline, ALU, CSRs, control | 57606 | 3.8% |
| Bus, INTC, system regs, reset | 8931 | 0.6% |
