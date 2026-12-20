/* RAVEN directed test: conditional branches (taken / not taken, signed and
 * unsigned edge cases), JAL / JALR link values and targets. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  li   s0, 0                      /* path accumulator */

  li   a0, -1
  li   a1, 1
  /* BEQ / BNE */
  beq  a0, a0, 1f
  j    fail
1: bne  a0, a1, 1f
  j    fail
1: beq  a0, a1, fail
  bne  a1, a1, fail
  /* BLT / BGE signed: -1 < 1 */
  blt  a0, a1, 1f
  j    fail
1: bge  a1, a0, 1f
  j    fail
1: blt  a1, a0, fail
  bge  a0, a1, fail
  bge  a0, a0, 1f                 /* equal -> taken */
  j    fail
  /* BLTU / BGEU unsigned: 0xFFFFFFFF > 1 */
1: bltu a1, a0, 1f
  j    fail
1: bgeu a0, a1, 1f
  j    fail
1: bltu a0, a1, fail
  bgeu a1, a0, fail
  bgeu a1, a1, 1f
  j    fail
1:
  addi gp, gp, 1                  /* check: branches */

  /* backward loop: sum 1..10 */
  li   t0, 10
  li   t1, 0
2: add  t1, t1, t0
  addi t0, t0, -1
  bnez t0, 2b
  CHECK t1, 55

  /* JAL link value */
3: jal  ra, 4f
  j    fail
4: la   t2, 3b
  addi t2, t2, 4
  bne  ra, t2, fail
  addi gp, gp, 1

  /* JALR: call/return through a register, LSB of target cleared */
  la   t3, func
  ori  t3, t3, 1                  /* jalr must clear bit 0 */
  jalr ra, 0(t3)
  CHECK a5, 0x1234
  /* JALR with offset and rd = rs1 */
  la   t4, func2 - 8
  jalr t4, 8(t4)
5: la   t5, 5b
  bne  t4, t5, fail
  CHECK a6, 0x55

  /* branch not taken must not disturb following instructions */
  li   a2, 0
  beq  zero, a1, fail
  addi a2, a2, 7
  CHECK a2, 7

  j pass

func:
  li   a5, 0x1234
  ret
func2:
  li   a6, 0x55
  jr   t4

  TEST_EPILOGUE
