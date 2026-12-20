# RAVEN Verification Plan and Results

All results below come from `make test` (`scripts/raven_flow.py regression`).
The generated report with per-seed details is
[verification/results/regression_report.md](../verification/results/regression_report.md);
logs are in [verification/results/logs/](../verification/results/logs/).

## 1. Strategy

```mermaid
flowchart TB
  subgraph Golden models
    ISS[Python RV32I ISS<br/>rv32i_iss.py]
    NP[NumPy accelerator model<br/>raven_ref.py]
    MLP[NumPy MLP model<br/>mlp_model.py]
  end
  subgraph Testbenches
    TU[tb_unit_datapath<br/>exhaustive MAC, quant, bias/ReLU]
    TA[tb_ai_accelerator<br/>vector driven, random DMA stalls]
    TC[tb_riscv_core<br/>trace compare, random bus stalls]
    TS[tb_raven_soc<br/>boot via pins, assertions,<br/>coverage, stack monitor]
    TG[tb_gls<br/>gate-level netlist]
  end
  NP --> TA
  ISS --> TC
  MLP --> TS
  SW[Assembly tests + C firmware] --> TS & TG
```

| Level | Method | Checker |
|---|---|---|
| Datapath units | exhaustive / randomised stimulus | SystemVerilog reference arithmetic (64-bit) |
| Accelerator | 836 vectors: directed corners, all 512 (M,K,N) shapes, 300 random configurations, 6 error cases; run with 0 % and 40 % DMA wait states | NumPy golden model; full 64-word C region (incl. untouched sentinels), STATUS, IRQ |
| CPU | 50 constrained-random programs (300–1200 instructions, 0–59 % bus stall injection) | Python ISS: retirement trace (pc, instr, rd, value) and store trace (addr, byte-enable, data) must match exactly |
| CPU / SoC directed | 7 self-checking assembly programs | in-program checks → `TEST_STATUS` |
| SoC | 2 C firmware tests + MLP demo booted through the program-load pins | in-firmware bit-exact software reference + NumPy comparison of the DMEM dump |
| Infrastructure | `selftest_must_fail` must be reported as FAIL; mutated vector must be detected | regression script |
| Netlist | gate-level simulation of the Yosys netlist: alu, hazard, irq and accel_quick tests – **4/4 PASS** ([gls_report.md](../verification/results/gls_report.md)) | pins only (`test_done_o` / `test_pass_o`) |

## 2. Feature checklist

| Feature | Test(s) | Status |
|---|---|---|
| Arithmetic / logical / shift / compare / LUI / AUIPC | alu_test, random ISS | PASS |
| Branches (all 6, signed/unsigned edges), JAL, JALR (bit-0 clear) | branch_test, random ISS | PASS |
| Loads/stores all widths & alignments, sign/zero extension | loadstore_test, random ISS | PASS |
| EX/MEM and MEM/WB forwarding, priority, WB→ID write-through | hazard_test, random ISS | PASS |
| Load-use interlock (ALU, branch, store data/address, JALR) | hazard_test | PASS |
| CSR-use interlock | hazard_test | PASS |
| Pipeline freeze on bus wait states | random ISS with stall injection (4 081 freeze cycles), accel_sys_test | PASS |
| Flush after taken branch / jump | hazard_test, branch_test | PASS |
| Reset behaviour, x0 immutability | all tests (assertions), alu_test | PASS |
| Zicsr: CSRRW/S/C(+I), counters, read-only CSR protection | csr_trap_test | PASS |
| Exceptions: mcause 0,1,2,3,4,5,6,7,11 with mepc/mtval | csr_trap_test (15 traps) | PASS |
| External interrupts: SW, timer, accelerator; masking; precise return | irq_test, accel_sys_test | PASS |
| INT8 signed multiply (all 65 536 pairs) | tb_unit_datapath | PASS |
| Accumulation, all shapes 1..8 | accelerator vectors (512/512 shapes) | PASS |
| Bias addition incl. INT32 saturation | bias_saturation vectors, unit test | PASS |
| ReLU | vectors, unit test | PASS |
| Requantisation: all shifts 0..31, rounding ties, INT8 saturation | vectors, unit test | PASS |
| Accelerator error handling (bad dims, misaligned, out-of-range DMA) | vectors, accel_sys_test | PASS |
| Processor ↔ accelerator communication, polling and IRQ | accel_soc_test, accel_sys_test | PASS |
| DMA / CPU arbitration on DMEM | accel_sys_test (70 freeze cycles), assertion | PASS |
| START ignored while busy | accel_sys_test, assertion | PASS |
| End-to-end NN inference (2-layer INT8 MLP) | mlp_demo vs NumPy | PASS (bit-exact) |
| Accelerator from assembly: bias/INT32, ReLU/INT8, rounding shift, CYCLES = 136 | accel_quick_test (RTL and gate level) | PASS |

## 3. Assertions (`verification/assertions/raven_assertions.sv`)

Evaluated every cycle in all SoC simulations (immediate assertions, portable
to Icarus Verilog):

* PC never X after reset, always word aligned; x0 always reads 0
* CPU bus requests word aligned with a non-zero byte enable
* a request waiting for grant stays stable (address, write data, byte enables) and is only dropped by a trap
* load-use stall never coincides with an EX redirect; trap never coincides with MRET or bus freeze
* CPU is never granted DMEM while the DMA owns it; DMA addresses word aligned
* systolic enable/clear mutually exclusive and only while busy; DMA only while busy
* START never accepted while busy; controller FSM never in an illegal state

0 assertion failures in the regression. Separately, a **stack monitor**
flags any sp-relative access below the firmware's `__bss_end` (it found a real
stack overflow in an early version of the MLP demo).

## 4. Functional coverage

Icarus Verilog has no SystemVerilog covergroups, so coverage is collected with
event counters in the testbenches (honestly labelled as such):

* SoC tests: 35/35 bins hit (instruction classes, forwarding paths, load-use,
  redirects, freezes, 9 exception causes, interrupts, MRET, accelerator modes,
  error completions, DMA reads/writes) – table in the regression report.
* Accelerator: 512/512 (M,K,N) shapes; INT8 / ReLU / bias each ≈ 50 % of vectors.
* Not covered: code (line/toggle) coverage – Verilator coverage needs a C++
  toolchain that was not available in the Windows environment used.

## 5. Bugs found by verification

| # | Found by | Bug | Fix |
|---|---|---|---|
| 1 | accel_soc_test (coverage showed `bias=0` for a bias op) | Mode bits written in the same `sw` as START were not used: the controller latched the old register values | register_interface forwards the write data's mode bits on a START write |
| 2 | MLP demo (`ACC_CYCLES` reported 0) | Cycle count was registered on the same edge the CSR block captured it → previous operation's value | controller drives the live counter during DONE |
| 3 | MLP demo vs NumPy (hidden layer corrupted) | Firmware stack overflowed into `.bss` (1 KiB DMEM) | firmware restructured; stack monitor added to the SoC testbench |
| 4 | csr_trap_test review | `minstret` reads lagged by the instruction retiring in WB | read value includes the concurrent retirement |
| 5 | Yosys `check -assert` in the synthesis script | Spurious "undriven wire" reports on mapped cells | script bug, not an RTL bug: the SKY130 cells were not loaded as blackboxes, so `check` did not know cell output ports; fixed with `read_liberty -lib` (also verified by gate-level simulation) |

## 6. How to run

```bash
make lint      # Verilator -Wall
make sim       # quick smoke test (~1 min)
make test      # full regression (~5 min), writes verification/results/
python3 scripts/raven_flow.py gls   # gate-level simulation of the synthesised netlist
```
