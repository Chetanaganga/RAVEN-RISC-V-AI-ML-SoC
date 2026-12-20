# RAVEN Address Map and Memory Organisation

All addresses are byte addresses. The CPU data port and the accelerator DMA
share the **RAVEN Simple Bus (RSB)** decoded in `rtl/interconnect/memory_bus.sv`.

## 1. Address map

| Region | Base | Size (implemented) | Window decoded | Masters | Notes |
|---|---|---|---|---|---|
| IMEM | `0x0000_0000` | 2 KiB (512 × 32 bit) | 2 KiB | CPU **fetch only** | Not reachable from the data port (load/store → access fault, mcause 5/7). Written via the program-load pins. |
| DMEM | `0x0001_0000` | 1 KiB (256 × 32 bit) | 1 KiB | CPU data, accelerator DMA | Byte-enable writes. Also written via the program-load pins (.data / .rodata image). |
| Accelerator CSRs | `0x4000_0000` | 11 registers | 256 B | CPU | see [register_map.md](register_map.md#accelerator-0x4000_0000) |
| Interrupt controller | `0x4001_0000` | 4 registers | 256 B | CPU | see [register_map.md](register_map.md#interrupt-controller-0x4001_0000) |
| System / debug registers | `0x4002_0000` | 8 registers | 256 B | CPU | see [register_map.md](register_map.md#system--debug-registers-0x4002_0000) |
| everything else | – | – | – | – | data access → **access fault** (mcause 5 load / 7 store); fetch outside IMEM → **instruction access fault** (mcause 1) |

Unused offsets inside a 256-byte peripheral window read as 0 and ignore writes.

```mermaid
flowchart TB
  A["0x0000_0000 IMEM 2 KiB (fetch only)"] --> B["0x0001_0000 DMEM 1 KiB (CPU + DMA)"]
  B --> C["0x4000_0000 Accelerator CSRs"]
  C --> D["0x4001_0000 Interrupt controller"]
  D --> E["0x4002_0000 System / debug registers"]
```

## 2. Memory architecture

```mermaid
flowchart LR
  PL[program-load pins] -->|prog_sel=0| IMEM[(IMEM 512x32 flops<br/>async read)]
  PL -->|prog_sel=1| DMEM[(DMEM 256x32 flops<br/>async read, byte enables)]
  CPUF[CPU IF stage] --> IMEM
  CPUD[CPU MEM stage] --> ARB{DMEM arbiter<br/>DMA > CPU}
  DMA[Accelerator DMA] --> ARB
  ARB --> DMEM
  DMA --> ABUF[(activation buffer<br/>8x8 INT8)]
  DMA --> WBUF[(weight buffer 8x8 INT8<br/>+ bias bank 8x INT32)]
  ABUF --> SA[8x8 systolic array<br/>64 x 20-bit accumulators]
  WBUF --> SA
  SA --> PP[8 post-processing lanes]
  PP --> RBUF[(result buffer<br/>1 row, 8 x 32)]
  RBUF --> DMA
```

| Storage | Organisation | Bits | Implementation |
|---|---|---|---|
| IMEM | 512 × 32 | 16 384 | standard-cell flip-flops, 512:1 read mux |
| DMEM | 256 × 32, byte enables | 8 192 | standard-cell flip-flops |
| Register file | 31 × 32 (x0 hard-wired) | 992 | flip-flops with reset, write-through bypass |
| Activation buffer (A) | 8 × 8 × INT8 | 512 | flip-flops, word-write |
| Weight buffer (B) | 8 × 8 × INT8 | 512 | flip-flops, word-write |
| Bias bank | 8 × INT32 | 256 | flip-flops, cleared on START |
| PE accumulators | 64 × 20 bit | 1 280 | inside processing elements |
| PE pass-through registers | 64 × (8 + 8) | 1 024 | inside processing elements |
| Result buffer | 8 × 32 | 256 | flip-flops |

## 3. Software memory layout (linker script `software/common/link.ld`)

| Section | Location |
|---|---|
| `.text` (code, incl. `.text.init` entry) | IMEM from `0x0000_0000` |
| `.rodata`, `.data` | DMEM from `0x0001_0000` (loaded through the program-load port, VMA = LMA) |
| `.bss` | DMEM after `.data` (cleared by `crt0.S`) |
| stack | grows down from `0x0001_0400` (top of DMEM) |

The SoC testbench checks that no stack-pointer-relative access falls below the
firmware's `__bss_end` symbol (stack-overflow monitor), which caught a real
overflow during development of the MLP demo.

## 4. Accelerator operand layout in DMEM

| Operand | Layout | Size for 8×8 |
|---|---|---|
| A (M×K, INT8) | row-major, **row pitch 8 bytes**: `A[i][k]` at `A_ADDR + 8i + k` | 16 words |
| B (K×N, INT8) | row-major, **row pitch 8 bytes**: `B[k][j]` at `B_ADDR + 8k + j` | 16 words |
| bias (N, INT32) | `bias[j]` at `BIAS_ADDR + 4j` | 8 words |
| C, INT32 mode | row pitch 32 bytes: `C[i][j]` at `C_ADDR + 32i + 4j` | 64 words |
| C, INT8 mode | row pitch 8 bytes: `C[i][j]` at `C_ADDR + 8i + j`; bytes `j ≥ N` of the last written word are zero | 16 words |

All four base addresses must be word aligned and every accessed word must lie
inside DMEM; otherwise the operation aborts with `STATUS.ERR`.
