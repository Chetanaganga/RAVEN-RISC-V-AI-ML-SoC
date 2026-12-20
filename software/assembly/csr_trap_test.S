/* RAVEN directed test: Zicsr instructions and synchronous exceptions.
 * Each exception is provoked, the handler records mcause/mepc/mtval and
 * returns to mepc+4. Covers: illegal instruction (bad opcode, bad CSR,
 * write to read-only CSR), ECALL, EBREAK, load/store misaligned, load/store
 * access fault, instruction-address-misaligned (JALR), instruction access
 * fault (fetch from unmapped space), counters and MRET. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  la   t0, handler
  csrw mtvec, t0
  li   s1, 0                       /* trap counter */

  /* ---- CSR read/modify/write ---- */
  csrr a0, misa
  CHECK a0, 0x40000100
  csrr a0, mtvec
  la   t0, handler
  bne  a0, t0, fail
  li   t0, 0xF0
  csrw mscratch, t0
  csrrsi a0, mscratch, 0x0F         /* old value returned, bits set */
  CHECK a0, 0xF0
  csrr a0, mscratch
  CHECK a0, 0xFF
  csrrci a0, mscratch, 0x3
  csrr a0, mscratch
  CHECK a0, 0xFC
  li   t0, 0xC
  csrrc a0, mscratch, t0
  csrr a0, mscratch
  CHECK a0, 0xF0
  csrr a0, mhartid
  CHECK a0, 0
  /* mcycle advances; minstret counts retired instructions */
  csrr a1, mcycle
  csrr a2, mcycle
  sub  a3, a2, a1
  beqz a3, fail
  csrr a1, minstret
  nop
  nop
  csrr a2, minstret
  sub  a3, a2, a1
  CHECK a3, 3

  /* ---- illegal instruction: undefined opcode ---- */
  la   s2, ill1
ill1: .word 0x0000007F
  CHECK s3, 2                       /* mcause */
  bne  s4, s2, fail                 /* mepc */
  CHECK s5, 0x0000007F              /* mtval = instruction */

  /* ---- illegal: unimplemented CSR ---- */
  la   s2, ill2
ill2: csrr a0, 0x7C0
  CHECK s3, 2
  bne  s4, s2, fail
  /* ---- illegal: write to read-only CSR (cycle) ---- */
  la   s2, ill3
ill3: csrw cycle, zero
  CHECK s3, 2
  /* read-only CSR read with csrrs x0 source is legal */
  csrr a0, cycle

  /* ---- ECALL / EBREAK ---- */
  la   s2, ec1
ec1: ecall
  CHECK s3, 11
  bne  s4, s2, fail
  la   s2, eb1
eb1: ebreak
  CHECK s3, 3

  /* ---- misaligned load / store ---- */
  li   t0, DMEM_BASE + 0x101
  la   s2, ml1
ml1: lw   a0, 0(t0)
  CHECK s3, 4
  bne  s5, t0, fail                 /* mtval = address */
  la   s2, ml2
ml2: lh   a0, 2(t0)                  /* 0x...103: odd half address */
  CHECK s3, 4
  la   s2, ms1
ms1: sw   a0, 1(t0)
  CHECK s3, 6
  la   s2, ms2
ms2: sh   a0, 0(t0)
  CHECK s3, 6
  /* misaligned store must not modify memory */
  li   t1, DMEM_BASE + 0x100
  li   t2, 0x12345678
  sw   t2, 0(t1)
  sh   zero, 1(t1)
  lw   a0, 0(t1)
  CHECK a0, 0x12345678

  /* ---- access faults (unmapped data address) ---- */
  li   t0, 0x20000000
  la   s2, af1
af1: lw   a0, 0(t0)
  CHECK s3, 5
  bne  s5, t0, fail
  la   s2, af2
af2: sw   a0, 0(t0)
  CHECK s3, 7
  /* IMEM is not readable through the data port (Harvard) */
  la   s2, af3
af3: lw   a0, 0(zero)
  CHECK s3, 5

  /* ---- instruction address misaligned via JALR (bit 1 set) ---- */
  la   t0, after_jalr
  addi t0, t0, 2
  la   s2, jm1
jm1: jalr ra, 0(t0)
  CHECK s3, 0
  /* (handler resumed at jm1+4) */

  /* ---- instruction access fault: jump outside IMEM ---- */
  li   s6, 1                         /* tell handler to return to s7 */
  la   s7, ifault_ret
  li   t0, 0x00008000
  jr   t0
ifault_ret:
  li   s6, 0
  CHECK s3, 1
  CHECK s4, 0x00008000

  /* ---- mstatus.MPIE/MIE behaviour across trap and MRET ---- */
  csrr a0, mstatus
  andi a0, a0, 0x88
  CHECK a0, 0x80                     /* MPIE=1 after mret, MIE=0 */

  CHECK s1, 15                       /* total traps taken */
  j pass

after_jalr:
  j fail

/* --------------------------------------------------------------------------
 * trap handler: s3=mcause s4=mepc s5=mtval, s1++ ; return to mepc+4
 * (or to s7 when s6 != 0, used for the fetch-fault case)
 * ------------------------------------------------------------------------ */
  .align 2
handler:
  csrr s3, mcause
  csrr s4, mepc
  csrr s5, mtval
  addi s1, s1, 1
  bnez s6, 1f
  addi t5, s4, 4
  csrw mepc, t5
  mret
1:
  csrw mepc, s7
  mret

  TEST_EPILOGUE
