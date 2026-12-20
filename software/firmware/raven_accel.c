/* RAVEN SoC - INT8 accelerator driver + bit-exact CPU software reference */
#include "raven_accel.h"

void acc_start(const acc_op_t *op)
{
  REG32(ACC_A_ADDR)    = (uint32_t)op->a;
  REG32(ACC_B_ADDR)    = (uint32_t)op->b;
  REG32(ACC_C_ADDR)    = (uint32_t)op->c;
  REG32(ACC_BIAS_ADDR) = (uint32_t)op->bias;
  REG32(ACC_DIMS)      = (op->n << 16) | (op->k << 8) | op->m;
  REG32(ACC_QUANT)     = op->shift;
  REG32(ACC_CTRL)      = op->flags | ACC_CTRL_START;
}

uint32_t acc_wait(void)
{
  uint32_t st;
  do {
    st = REG32(ACC_STATUS);
  } while (st & ACC_ST_BUSY);
  return st;
}

/* one post-processed output element, exactly as the hardware computes it */
int32_t sw_ref_elem(const acc_op_t *op, uint32_t i, uint32_t j)
{
  const int8_t *a = (const int8_t *)op->a;
  const int8_t *b = (const int8_t *)op->b;
  int32_t acc = 0;
  for (uint32_t k = 0; k < op->k; k++)
    acc += (int32_t)a[i * 8 + k] * (int32_t)b[k * 8 + j];     /* __mulsi3 on RV32I */
  if (op->flags & ACC_CTRL_BIAS) {
    int32_t bj = op->bias[j];
    int32_t s  = (int32_t)((uint32_t)acc + (uint32_t)bj);
    if (((acc ^ s) & (bj ^ s)) < 0)                            /* saturate on overflow */
      s = (acc < 0) ? (int32_t)0x80000000 : 0x7FFFFFFF;
    acc = s;
  }
  if ((op->flags & ACC_CTRL_RELU) && acc < 0)
    acc = 0;
  if (op->flags & ACC_CTRL_INT8) {
    uint32_t sh = op->shift;
    /* (acc + 2^(sh-1)) >> sh without 64-bit maths: split to avoid overflow */
    int32_t q = acc;
    if (sh) {
      int32_t hi = acc >> sh;                                  /* floor */
      uint32_t rem = (uint32_t)acc & ((1u << sh) - 1u);
      q = hi + (rem >= (1u << (sh - 1)) ? 1 : 0);
    }
    acc = q > 127 ? 127 : (q < -128 ? -128 : q);
  }
  return acc;
}

void sw_matmul(const acc_op_t *op)
{
  for (uint32_t i = 0; i < op->m; i++) {
    for (uint32_t j = 0; j < 8; j++) {
      int32_t v = (j < op->n) ? sw_ref_elem(op, i, j) : 0;
      if (op->flags & ACC_CTRL_INT8) {
        if (j < ((op->n + 3) & ~3u)) ((int8_t *)op->c)[i * 8 + j] = (int8_t)v;
      } else if (j < op->n) {
        ((int32_t *)op->c)[i * 8 + j] = v;
      }
    }
  }
}

uint32_t acc_check(const acc_op_t *op)
{
  uint32_t errors = 0;
  for (uint32_t i = 0; i < op->m; i++)
    for (uint32_t j = 0; j < op->n; j++) {
      int32_t hw = (op->flags & ACC_CTRL_INT8) ? ((const int8_t *)op->c)[i * 8 + j]
                                                : ((const int32_t *)op->c)[i * 8 + j];
      if (hw != sw_ref_elem(op, i, j)) errors++;
    }
  return errors;
}
