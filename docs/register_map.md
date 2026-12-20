# RAVEN Register Map

All registers are 32 bits wide and accessed with `lw`/`sw` (byte enables are
honoured where noted). Reset values apply after `rst_n` de-assertion.
Access types: **RW** read/write, **RO** read-only, **W1** write-1 action,
**W1C** write-1-to-clear.

## Accelerator (`0x4000_0000`)

Source: `rtl/interconnect/register_interface.sv`, `rtl/accelerator/accelerator_controller.sv`.

| Offset | Name | Bits | Access | Reset | Description |
|---|---|---|---|---|---|
| 0x00 | CTRL | [0] START | W1 | 0 | Write 1 to start an operation (ignored while BUSY). Reads 0. |
| | | [1] RELU_EN | RW | 0 | Apply ReLU after bias addition |
| | | [2] BIAS_EN | RW | 0 | Load the bias vector and add it (saturating, INT32) |
| | | [3] OUT_INT8 | RW | 0 | Requantise to INT8 (shift / round-half-up / saturate) and write packed bytes |
| | | [4] IRQ_EN | RW | 0 | Assert the accelerator interrupt line when IRQ.DONE is pending |
| 0x04 | STATUS | [0] BUSY | RO | 0 | Operation in progress |
| | | [1] DONE | W1C | 0 | Last operation finished (cleared by START or by writing 1) |
| | | [2] ERR | W1C | 0 | Last operation aborted: invalid dimension, misaligned address or DMA outside DMEM |
| 0x08 | A_ADDR | [31:0] | RW | 0 | Byte address of A (word aligned) |
| 0x0C | B_ADDR | [31:0] | RW | 0 | Byte address of B (word aligned) |
| 0x10 | C_ADDR | [31:0] | RW | 0 | Byte address of C (word aligned) |
| 0x14 | BIAS_ADDR | [31:0] | RW | 0 | Byte address of the bias vector (word aligned, used if BIAS_EN) |
| 0x18 | DIMS | [3:0] M, [11:8] K, [19:16] N | RW | 8,8,8 | Matrix dimensions, each 1..8 |
| 0x1C | QUANT | [4:0] SHIFT | RW | 0 | Requantisation right shift (0..31) |
| 0x20 | IRQ | [0] DONE_PENDING | W1C | 0 | Set at the end of every operation; IRQ line = pending & IRQ_EN |
| 0x24 | CYCLES | [31:0] | RO | 0 | Clock cycles taken by the last operation (START to DONE) |
| 0x28 | ID | [31:0] | RO | `0x5241_4E41` | "RANA" – RAVEN Neural Accelerator |

Notes
* The mode bits written together with START are the ones used by that operation
  (a single `sw` of `mode | START` is sufficient). All configuration is latched
  at START, so registers may be reprogrammed while BUSY for the next operation.
* Output element computation: `y = sat32(acc + bias)`, `y = max(0, y)` if ReLU,
  INT8 mode: `q = sat8((y + 2^(s-1)) >> s)` (s > 0, arithmetic shift) or `sat8(y)` (s = 0).

## Interrupt controller (`0x4001_0000`)

Source: `rtl/soc/interrupt_controller.sv`. Output drives `mip.MEIP` of the CPU.

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x00 | PENDING | RO | – | Raw level of sources: [0] accelerator, [1] system timer, [2] software |
| 0x04 | ENABLE | RW | 0 | Per-source enable mask |
| 0x08 | SWI | RW | 0 | [0] software interrupt request (source 2) |
| 0x0C | ACTIVE | RO | – | PENDING & ENABLE (CPU external interrupt = OR of ACTIVE) |

Sources are level sensitive; firmware clears them at the source
(accelerator `IRQ` W1C, timer disable / compare update, `SWI = 0`).

## System / debug registers (`0x4002_0000`)

Source: `rtl/soc/sys_regs.sv`.

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x00 | CHIP_ID | RO | `0x5241_564E` | "RAVN" |
| 0x04 | SCRATCH | RW (byte enables) | 0 | General purpose |
| 0x08 | GPIO_OUT | RW [7:0] | 0 | Drives the `gpio_o[7:0]` pins |
| 0x0C | TIMER_CNT | RW | 0 | Increments every cycle while enabled; writable |
| 0x10 | TIMER_CMP | RW | `0xFFFF_FFFF` | Timer interrupt (source 1) while TIMER_CNT ≥ TIMER_CMP and enabled |
| 0x14 | TIMER_CTRL | RW [0] | 0 | Timer enable |
| 0x18 | TEST_STATUS | RW | 0 | Non-zero → `test_done_o = 1`; value 1 → `test_pass_o = 1` (used by all tests) |
| 0x1C | SOC_STATUS | RO | – | [0] accelerator busy, [1] CPU external-interrupt line |

## CPU control and status registers (Zicsr, machine mode)

Source: `rtl/cpu/csr_unit.sv`. Unimplemented CSR addresses and writes to
read-only CSRs raise an illegal-instruction exception.

| Address | Name | Access | Implementation |
|---|---|---|---|
| 0x300 | mstatus | RW | MIE [3], MPIE [7]; MPP [12:11] reads 3 (M-mode only) |
| 0x301 | misa | RO (writes ignored) | `0x4000_0100` (RV32I) |
| 0x304 | mie | RW | MEIE [11] |
| 0x305 | mtvec | RW | direct mode only, bits [1:0] = 0 |
| 0x340 | mscratch | RW | 32 bit |
| 0x341 | mepc | RW | bits [1:0] = 0 |
| 0x342 | mcause | RW | see trap table below |
| 0x343 | mtval | RW | faulting address / instruction / PC |
| 0x344 | mip | RO | MEIP [11] |
| 0xB00 / 0xB80 | mcycle / mcycleh | RW | 64-bit cycle counter |
| 0xB02 / 0xB82 | minstret / minstreth | RW | 64-bit retired-instruction counter |
| 0xC00/0xC80, 0xC02/0xC82 | cycle(h), instret(h) | RO | user-level aliases |
| 0xF11–0xF14 | mvendorid, marchid, mimpid, mhartid | RO | 0 |

| mcause | Event | mtval |
|---|---|---|
| 0 | instruction address misaligned (jump/branch target bit 1 set) | target |
| 1 | instruction access fault (fetch outside IMEM) | PC |
| 2 | illegal instruction (incl. bad CSR) | instruction |
| 3 | breakpoint (EBREAK) | PC |
| 4 / 6 | load / store address misaligned | address |
| 5 / 7 | load / store access fault (unmapped, or IMEM via data port) | address |
| 11 | environment call (ECALL, M-mode) | 0 |
| 0x8000_000B | machine external interrupt (from INTC) | 0 |
