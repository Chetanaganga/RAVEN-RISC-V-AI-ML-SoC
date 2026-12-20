/* RAVEN SoC - INT8 accelerator driver (bare metal) */
#ifndef RAVEN_ACCEL_H
#define RAVEN_ACCEL_H

#include <stdint.h>
#include "raven.h"

typedef struct {
  const void *a;       /* M x K INT8, row pitch 8 bytes */
  const void *b;       /* K x N INT8, row pitch 8 bytes */
  const int32_t *bias; /* N x INT32 (or 0)               */
  void *c;             /* INT32: pitch 32 B, INT8: pitch 8 B */
  uint32_t m, k, n;
  uint32_t flags;      /* ACC_CTRL_RELU | ACC_CTRL_BIAS | ACC_CTRL_INT8 | ACC_CTRL_IRQEN */
  uint32_t shift;      /* requantisation shift (INT8 mode) */
} acc_op_t;

/* program all registers and start the operation (non-blocking) */
void acc_start(const acc_op_t *op);
/* busy-wait for completion; returns the STATUS register (DONE/ERR bits) */
uint32_t acc_wait(void);
/* cycles spent by the last operation (hardware counter) */
static inline uint32_t acc_cycles(void) { return REG32(ACC_CYCLES); }

/* bit-exact software reference (runs on the CPU, RV32I software multiply) */
int32_t  sw_ref_elem(const acc_op_t *op, uint32_t i, uint32_t j);
void     sw_matmul(const acc_op_t *op);          /* full op in software          */
uint32_t acc_check(const acc_op_t *op);          /* #mismatches hw vs software   */

#endif
