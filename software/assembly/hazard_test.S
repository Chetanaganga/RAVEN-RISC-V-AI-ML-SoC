/* RAVEN directed test: pipeline hazards.
 * EX/MEM and MEM/WB forwarding, forwarding priority, register-file write-
 * through (WB->ID), load-use interlock (ALU, branch, store data/address,
 * JALR), CSR-use interlock, x0 never forwarded, flush after taken branch. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  li   s0, DMEM_BASE + 0x200

  /* EX/MEM -> EX (distance 1) chain */
  li   a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  add  a0, a0, a0
  CHECK a0, 6
  /* MEM/WB -> EX (distance 2) */
  li   a1, 10
  nop
  addi a2, a1, 5
  CHECK a2, 15
  /* WB -> ID write-through (distance 3) */
  li   a3, 20
  nop
  nop
  addi a4, a3, 1
  CHECK a4, 21
  /* priority: newest producer wins */
  li   a5, 1
  li   a5, 2
  addi a6, a5, 0
  CHECK a6, 2
  /* both operands forwarded from different stages */
  li   t0, 3
  li   t1, 4
  add  t2, t0, t1
  CHECK t2, 7

  /* load-use: ALU consumer */
  li   t0, 0x55
  sw   t0, 0(s0)
  lw   t1, 0(s0)
  addi t2, t1, 1
  CHECK t2, 0x56
  /* load-use: branch consumer */
  lw   t1, 0(s0)
  li   t3, 0x55
  lw   t1, 0(s0)
  bne  t1, t3, fail
  addi gp, gp, 1
  /* load-use: store data */
  lw   t1, 0(s0)
  sw   t1, 4(s0)
  lw   t2, 4(s0)
  CHECK t2, 0x55
  /* load-use: store/load address (pointer chasing) */
  addi t0, s0, 8
  sw   t0, 12(s0)                 /* mem[s0+12] = s0+8 */
  li   t4, 0x99
  lw   t1, 12(s0)
  sw   t4, 0(t1)                  /* uses loaded pointer immediately */
  lw   t1, 12(s0)
  lw   t2, 0(t1)
  CHECK t2, 0x99
  /* load-use: JALR target */
  la   t0, target1
  sw   t0, 16(s0)
  lw   t1, 16(s0)
  jalr ra, 0(t1)
  CHECK a7, 0x77
  /* load followed by consumer at distance 2 (no stall needed) */
  lw   t1, 0(s0)
  nop
  addi t2, t1, 2
  CHECK t2, 0x57

  /* x0 is never forwarded */
  addi zero, zero, 9
  add  t0, zero, zero
  CHECK t0, 0
  lw   zero, 0(s0)
  add  t0, zero, zero
  CHECK t0, 0

  /* CSR result used immediately */
  li   t0, 0x5A5A
  csrw mscratch, t0
  csrr t1, mscratch
  addi t2, t1, 1
  CHECK t2, 0x5A5B
  csrrw t3, mscratch, zero        /* read old, write new in one instruction */
  CHECK t3, 0x5A5A
  csrr t3, mscratch
  CHECK t3, 0

  /* instructions in the shadow of a taken branch are flushed */
  li   t0, 0
  j    1f
  addi t0, t0, 1
  addi t0, t0, 2
1: CHECK t0, 0
  li   t0, 0
  beq  zero, zero, 2f
  addi t0, t0, 4
2: CHECK t0, 0

  /* branch on a value produced by the immediately preceding instruction */
  li   t0, 7
  addi t0, t0, -7
  beqz t0, 3f
  j    fail
3:
  j pass

target1:
  li   a7, 0x77
  ret

  TEST_EPILOGUE
