/* RAVEN SoC - common definitions for assembly tests and C firmware */
#ifndef RAVEN_H
#define RAVEN_H

#define DMEM_BASE        0x00010000

/* accelerator */
#define ACC_BASE         0x40000000
#define ACC_CTRL         (ACC_BASE + 0x00)
#define ACC_STATUS       (ACC_BASE + 0x04)
#define ACC_A_ADDR       (ACC_BASE + 0x08)
#define ACC_B_ADDR       (ACC_BASE + 0x0C)
#define ACC_C_ADDR       (ACC_BASE + 0x10)
#define ACC_BIAS_ADDR    (ACC_BASE + 0x14)
#define ACC_DIMS         (ACC_BASE + 0x18)
#define ACC_QUANT        (ACC_BASE + 0x1C)
#define ACC_IRQ          (ACC_BASE + 0x20)
#define ACC_CYCLES       (ACC_BASE + 0x24)
#define ACC_ID           (ACC_BASE + 0x28)

#define ACC_CTRL_START   0x01
#define ACC_CTRL_RELU    0x02
#define ACC_CTRL_BIAS    0x04
#define ACC_CTRL_INT8    0x08
#define ACC_CTRL_IRQEN   0x10
#define ACC_ST_BUSY      0x01
#define ACC_ST_DONE      0x02
#define ACC_ST_ERR       0x04

/* interrupt controller */
#define INTC_BASE        0x40010000
#define INTC_PENDING     (INTC_BASE + 0x00)
#define INTC_ENABLE      (INTC_BASE + 0x04)
#define INTC_SWI         (INTC_BASE + 0x08)
#define INTC_ACTIVE      (INTC_BASE + 0x0C)
#define IRQ_SRC_ACC      0x1
#define IRQ_SRC_TIMER    0x2
#define IRQ_SRC_SW       0x4

/* system registers */
#define SYS_BASE         0x40020000
#define SYS_CHIP_ID      (SYS_BASE + 0x00)
#define SYS_SCRATCH      (SYS_BASE + 0x04)
#define SYS_GPIO         (SYS_BASE + 0x08)
#define SYS_TIMER_CNT    (SYS_BASE + 0x0C)
#define SYS_TIMER_CMP    (SYS_BASE + 0x10)
#define SYS_TIMER_CTRL   (SYS_BASE + 0x14)
#define SYS_TEST_STATUS  (SYS_BASE + 0x18)
#define SYS_SOC_STATUS   (SYS_BASE + 0x1C)

#define TEST_PASS        1

#ifdef __ASSEMBLER__
/* ---- assembly self-check helpers: gp holds the current check number ---- */
#define TEST_INIT        li gp, 0
/* CHECK reg, expected : fail if reg != expected (uses t6) */
.macro CHECK reg, val
  addi gp, gp, 1
  li   t6, \val
  bne  \reg, t6, fail
.endm
#define TEST_EPILOGUE                                   \
pass:                                                   \
  li   t0, SYS_TEST_STATUS;                             \
  li   t1, TEST_PASS;                                   \
  sw   t1, 0(t0);                                       \
1: j 1b;                                                \
fail:                                                   \
  li   t0, SYS_TEST_STATUS;                             \
  addi t1, gp, 0x100;                                   \
  sw   t1, 0(t0);                                       \
2: j 2b;
#else
#include <stdint.h>
#define REG32(a) (*(volatile uint32_t *)(a))
#endif

#endif
