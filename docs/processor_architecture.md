# RAVEN Processor Architecture (`rtl/cpu/`)

A 32-bit, in-order, single-issue **RV32I** core with the **Zicsr** extension,
machine mode only, implemented as a classic 5-stage pipeline.

| Feature | Implementation |
|---|---|
| ISA | RV32I base (all 37 user instructions + FENCE/FENCE.I as no-ops, ECALL, EBREAK), Zicsr (6 instructions), MRET, WFI (no-op) |
| Pipeline | IF → ID → EX → MEM → WB |
| Registers | 32 × 32 bit (x0 hard-wired), 2 async read ports, write-through |
| Branches | resolved in EX, static not-taken; taken branch / jump = 2 bubbles |
| Hazards | full forwarding EX/MEM→EX and MEM/WB→EX, WB→ID write-through, 1-cycle load-use / CSR-use interlock |
| Traps | precise, committed in MEM; see [register_map.md](register_map.md#cpu-control-and-status-registers-zicsr-machine-mode) |
| Interrupts | machine external interrupt (MEIP) from the INTC |
| Bus | single-cycle request/grant data port; the whole pipeline freezes while a request is not granted |
| Counters | 64-bit mcycle, minstret (architecturally exact) |

## 1. Datapath

```mermaid
flowchart LR
  subgraph IF
    PC[PC register] --> IMEMP[IMEM port]
    PC --> P4[+4]
  end
  subgraph ID
    DEC[instruction_decoder<br/>+ control_unit<br/>+ immediate gen]
    RF[(register_file<br/>32x32)]
    HZ[hazard_unit]
  end
  subgraph EX
    FW[forwarding_unit]
    MUXA[op A mux<br/>rs1/PC/0] --> ALU[alu]
    MUXB[op B mux<br/>rs2/imm] --> ALU
    BR[branch compare<br/>+ target adder]
  end
  subgraph MEM
    LSU[load/store align<br/>byte enables]
    CSR[csr_unit<br/>traps / MRET / counters]
    TRAP[trap & interrupt<br/>select]
  end
  subgraph WB
    WBM[write-back mux]
  end
  IMEMP --> IFID[[IF/ID]] --> DEC
  DEC --> RF
  RF --> IDEX[[ID/EX]]
  DEC --> IDEX
  IDEX --> FW --> MUXA & MUXB & BR
  ALU --> EXMEM[[EX/MEM]]
  BR -- redirect --> PC
  EXMEM --> LSU --> DBUS[(data bus)]
  EXMEM --> CSR
  CSR --> TRAP -- mtvec / mepc --> PC
  LSU --> MEMWB[[MEM/WB]]
  CSR --> MEMWB
  MEMWB --> WBM --> RF
  EXMEM -. fwd .-> FW
  MEMWB -. fwd .-> FW
  HZ -. stall .-> IFID
```

| Module | File | Role |
|---|---|---|
| `riscv_core` | riscv_core.sv | Stage logic, PC, flush/stall/freeze control, LSU, trap selection, retirement trace |
| `instruction_decoder` | instruction_decoder.sv | Register specifiers, I/S/B/U/J immediates |
| `control_unit` | control_unit.sv | Control signals, illegal-instruction detection |
| `register_file` | register_file.sv | 31 × 32 flops, x0 = 0, write-through bypass |
| `alu` | alu.sv | ADD/SUB/SLL/SLT/SLTU/XOR/SRL/SRA/OR/AND |
| `hazard_unit` | hazard_unit.sv | Load/CSR-use interlock |
| `forwarding_unit` | forwarding_unit.sv | Operand bypass selection (EX/MEM priority) |
| `csr_unit` | csr_unit.sv | M-mode CSRs, trap entry, MRET, counters |
| `if_id_reg` … `mem_wb_reg` | pipeline_registers.sv | Stage boundaries with hold / flush |

## 2. Pipeline control

| Condition | PC | IF/ID | ID/EX | EX/MEM | MEM/WB |
|---|---|---|---|---|---|
| bus freeze (`dbus_req && !dbus_gnt`) | hold | hold | hold | hold | hold (retirement counted once via `fresh`) |
| trap / MRET in MEM | mtvec / mepc | flush | flush | flush | trapping instr. dropped; MRET retires |
| taken branch / jump in EX | target | flush | flush | – | – |
| load-use / CSR-use | hold | hold | bubble | – | – |

Priorities: trap/MRET > freeze > EX redirect > load-use. A trap and a freeze can
never coincide (an instruction that traps never issues a bus request), which is
also checked by an assertion.

## 3. Traps and interrupts

* Exceptions detected in ID (fetch fault, illegal, ECALL, EBREAK) and EX
  (misaligned jump target) travel with the instruction and are taken in MEM;
  MEM itself adds misaligned / faulting loads and stores and illegal CSR accesses.
* Interrupts are taken on the valid instruction in MEM *before* it executes
  (`mepc` = its PC), only when `mstatus.MIE && mie.MEIE && mip.MEIP`.
* On entry: `mepc ← pc`, `mcause`, `mtval`, `MPIE ← MIE`, `MIE ← 0`, PC ← `mtvec`.
  MRET: `MIE ← MPIE`, `MPIE ← 1`, PC ← `mepc`.

## 4. Measured behaviour (from the regression)

| Program | CPI | Notes |
|---|---|---|
| alu_test | 1.036 | straight-line code with forwarding |
| hazard_test | 1.175 | 7 load-use stalls, 7 redirects |
| branch_test | 1.521 | branch-heavy (24 taken redirects) |
| accel_soc_test (C, -Os) | 1.392 | typical compiled code |

Values are copied from [verification/results/regression_report.md](../verification/results/regression_report.md).
