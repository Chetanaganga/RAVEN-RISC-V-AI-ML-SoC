/* RAVEN directed test: loads and stores of every width at every legal
 * alignment, sign/zero extension, byte-enable merging. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT
  li   s0, DMEM_BASE + 0x100

  li   t0, 0x80FF7F01
  sw   t0, 0(s0)
  lw   a0, 0(s0)
  CHECK a0, 0x80FF7F01
  /* LB / LBU on each byte */
  lb   a0, 0(s0)
  CHECK a0, 0x00000001
  lb   a0, 1(s0)
  CHECK a0, 0x0000007F
  lb   a0, 2(s0)
  CHECK a0, 0xFFFFFFFF
  lb   a0, 3(s0)
  CHECK a0, 0xFFFFFF80
  lbu  a0, 2(s0)
  CHECK a0, 0x000000FF
  lbu  a0, 3(s0)
  CHECK a0, 0x00000080
  /* LH / LHU on both halves */
  lh   a0, 0(s0)
  CHECK a0, 0x00007F01
  lh   a0, 2(s0)
  CHECK a0, 0xFFFF80FF
  lhu  a0, 2(s0)
  CHECK a0, 0x000080FF

  /* SB into each byte lane */
  sw   zero, 4(s0)
  li   t1, 0xAA
  sb   t1, 4(s0)
  li   t1, 0xBB
  sb   t1, 5(s0)
  li   t1, 0x1CC                  /* only low byte stored */
  sb   t1, 6(s0)
  li   t1, 0xDD
  sb   t1, 7(s0)
  lw   a0, 4(s0)
  CHECK a0, 0xDDCCBBAA
  /* SH into both halves */
  li   t1, 0x12345678
  sh   t1, 8(s0)
  li   t1, 0x9ABC
  sh   t1, 10(s0)
  lw   a0, 8(s0)
  CHECK a0, 0x9ABC5678

  /* negative offsets and store->load forwarding through memory */
  addi s1, s0, 16
  li   t2, 0xCAFEBABE
  sw   t2, -4(s1)
  lw   a0, 12(s0)
  CHECK a0, 0xCAFEBABE

  /* first and last word of DMEM */
  li   s2, DMEM_BASE
  li   t3, 0x11111111
  sw   t3, 0(s2)
  li   t3, 0x22222222
  sw   t3, 1020(s2)
  lw   a0, 0(s2)
  CHECK a0, 0x11111111
  lw   a0, 1020(s2)
  CHECK a0, 0x22222222

  /* peripheral access: chip id and scratch register */
  li   s3, SYS_BASE
  lw   a0, 0(s3)
  CHECK a0, 0x5241564E
  li   t4, 0xA5A5F00F
  sw   t4, 4(s3)
  lw   a0, 4(s3)
  CHECK a0, 0xA5A5F00F
  li   t4, 0x77
  sb   t4, 5(s3)                  /* byte-enable on peripheral register */
  lw   a0, 4(s3)
  CHECK a0, 0xA5A577 * 0x100 + 0x0F

  j pass
  TEST_EPILOGUE
