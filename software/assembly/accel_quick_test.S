/* RAVEN directed test: short end-to-end accelerator check (also used for
 * gate-level simulation, so it is kept to ~1k cycles).
 *  op 1: A = 3 (8x8), B = -2 (8x8), bias = 5, INT32  -> every C = 8*3*(-2)+5 = -43
 *  op 2: same operands, ReLU + INT8 (shift 0)        -> every C byte = 0
 *  op 3: A = -3, B = -2, bias = -1, ReLU + INT8, shift 2 -> 47 -> (47+2)>>2 = 12
 * Checks DONE status, every output word, the CYCLES counter and the ID. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  li   s0, ACC_BASE
  li   s1, DMEM_BASE            /* A @ +0x000 (16 words) */
  addi s2, s1, 0x40             /* B @ +0x040 (16 words) */
  addi s3, s1, 0x80             /* bias @ +0x080 (8 words) */
  addi s4, s1, 0x100            /* C @ +0x100 (64 words) */

  lw   t0, 0x28(s0)
  CHECK t0, 0x52414E41

  /* fill operands */
  li   t1, 0x03030303
  li   t2, 0xFEFEFEFE           /* -2 in every byte */
  li   t3, 5
  li   t4, 16
  mv   t5, s1
  mv   t6, s2
1: sw   t1, 0(t5)
  sw   t2, 0(t6)
  addi t5, t5, 4
  addi t6, t6, 4
  addi t4, t4, -1
  bnez t4, 1b
  li   t4, 8
  mv   t5, s3
2: sw   t3, 0(t5)
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 2b

  /* common configuration */
  sw   s1, 0x08(s0)
  sw   s2, 0x0C(s0)
  sw   s4, 0x10(s0)
  sw   s3, 0x14(s0)
  li   t0, 0x00080808           /* N=8 K=8 M=8 */
  sw   t0, 0x18(s0)
  sw   zero, 0x1C(s0)

  /* ---- op 1: INT32 + bias ---- */
  li   t0, ACC_CTRL_BIAS | ACC_CTRL_START
  sw   t0, 0x00(s0)
  call wait_done
  li   t4, 64
  mv   t5, s4
3: lw   a0, 0(t5)
  li   t6, -43
  bne  a0, t6, fail
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 3b
  addi gp, gp, 1
  lw   t0, 0x24(s0)             /* 2+16+16+8+22+8*9 = 136 cycles */
  CHECK t0, 136

  /* ---- op 2: ReLU + INT8 -> all zero (16 words) ---- */
  li   t0, ACC_CTRL_BIAS | ACC_CTRL_RELU | ACC_CTRL_INT8 | ACC_CTRL_START
  sw   t0, 0x00(s0)
  call wait_done
  li   t4, 16
  mv   t5, s4
4: lw   a0, 0(t5)
  bnez a0, fail
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 4b
  addi gp, gp, 1

  /* ---- op 3: A = -3, bias = -1, shift 2 -> 12 in every byte ---- */
  li   t1, 0xFDFDFDFD
  li   t4, 16
  mv   t5, s1
5: sw   t1, 0(t5)
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 5b
  li   t3, -1
  li   t4, 8
  mv   t5, s3
6: sw   t3, 0(t5)
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 6b
  li   t0, 2
  sw   t0, 0x1C(s0)
  li   t0, ACC_CTRL_BIAS | ACC_CTRL_RELU | ACC_CTRL_INT8 | ACC_CTRL_START
  sw   t0, 0x00(s0)
  call wait_done
  li   t4, 16
  mv   t5, s4
  li   t6, 0x0C0C0C0C
7: lw   a0, 0(t5)
  bne  a0, t6, fail
  addi t5, t5, 4
  addi t4, t4, -1
  bnez t4, 7b
  addi gp, gp, 1
  j pass

/* poll STATUS until !BUSY, require DONE without ERR */
wait_done:
  lw   t0, 0x04(s0)
  andi t1, t0, ACC_ST_BUSY
  bnez t1, wait_done
  li   t1, ACC_ST_DONE
  bne  t0, t1, fail
  ret

  TEST_EPILOGUE
