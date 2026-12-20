/* RAVEN directed test: RV32I arithmetic, logical, shift, compare, LUI/AUIPC.
 * Self-checking: writes PASS (1) or 0x100+check# to SYS_TEST_STATUS. */
#include "raven.h"

  .section .text.init, "ax"
  .globl _start
_start:
  TEST_INIT

  /* ---------------- ADD / SUB / ADDI ---------------- */
  li   a0, 0x7FFFFFFF
  li   a1, 1
  add  a2, a0, a1
  CHECK a2, 0x80000000            /* signed overflow wraps */
  sub  a2, a1, a0
  CHECK a2, 0x80000002
  addi a2, zero, -1
  CHECK a2, 0xFFFFFFFF
  addi a2, a0, -2048
  CHECK a2, 0x7FFFF7FF
  sub  a2, zero, a1
  CHECK a2, 0xFFFFFFFF

  /* ---------------- logic ---------------- */
  li   a0, 0xF0F0F0F0
  li   a1, 0x0FF00FF0
  and  a2, a0, a1
  CHECK a2, 0x00F000F0
  or   a2, a0, a1
  CHECK a2, 0xFFF0FFF0
  xor  a2, a0, a1
  CHECK a2, 0xFF00FF00
  andi a2, a0, 0x0FF
  CHECK a2, 0x000000F0
  ori  a2, a0, -1
  CHECK a2, 0xFFFFFFFF
  xori a2, a0, -1                 /* NOT */
  CHECK a2, 0x0F0F0F0F

  /* ---------------- shifts ---------------- */
  li   a0, 0x80000001
  slli a2, a0, 1
  CHECK a2, 0x00000002
  srli a2, a0, 31
  CHECK a2, 0x00000001
  srai a2, a0, 31
  CHECK a2, 0xFFFFFFFF
  li   a1, 36                     /* only shamt[4:0]=4 is used */
  sll  a2, a0, a1
  CHECK a2, 0x00000010
  srl  a2, a0, a1
  CHECK a2, 0x08000000
  sra  a2, a0, a1
  CHECK a2, 0xF8000000
  srai a2, a0, 0
  CHECK a2, 0x80000001

  /* ---------------- compares ---------------- */
  li   a0, -5
  li   a1, 3
  slt  a2, a0, a1
  CHECK a2, 1
  sltu a2, a0, a1                 /* 0xFFFFFFFB > 3 unsigned */
  CHECK a2, 0
  slti a2, a1, -1
  CHECK a2, 0
  sltiu a2, a1, -1                /* imm sign-extends to 0xFFFFFFFF */
  CHECK a2, 1
  sltiu a2, zero, 1               /* seqz idiom */
  CHECK a2, 1
  slt  a2, a1, a1
  CHECK a2, 0

  /* ---------------- LUI / AUIPC ---------------- */
  lui  a2, 0xABCDE
  CHECK a2, 0xABCDE000
1:
  auipc a2, 0x1
  la   a3, 1b
  sub  a2, a2, a3
  CHECK a2, 0x1000

  /* ---------------- x0 is immutable ---------------- */
  addi zero, zero, 5
  mv   a2, zero
  CHECK a2, 0

  j pass
  TEST_EPILOGUE
