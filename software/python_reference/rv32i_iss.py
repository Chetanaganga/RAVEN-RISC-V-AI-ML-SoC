"""Minimal RV32I instruction-set simulator used as the CPU golden model.

Scope: the RV32I base integer instructions used by the random test generator
(no CSRs / traps - those are covered by directed self-checking tests).
Produces a retirement trace of (pc, instr, rd, rd_value) and a list of
memory writes (word_addr, byte_enable, data) for comparison with the RTL.
"""
from __future__ import annotations

MASK = 0xFFFFFFFF


def sext(v: int, bits: int) -> int:
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def s32(v: int) -> int:
    return sext(v, 32)


class RV32I:
    def __init__(self, imem: list[int], dmem_base: int = 0x10000, dmem_words: int = 256):
        self.imem = imem
        self.dmem_base = dmem_base
        self.dmem = [0] * dmem_words
        self.x = [0] * 32
        self.pc = 0
        self.trace: list[tuple[int, int, int, int]] = []   # pc, instr, rd(0 = none), value
        self.stores: list[tuple[int, int, int]] = []       # byte addr (aligned), be, data

    # ------------------------------------------------------------------ memory
    def _widx(self, addr: int) -> int:
        idx = (addr - self.dmem_base) >> 2
        if not 0 <= idx < len(self.dmem):
            raise RuntimeError(f"data access out of range: {addr:#x}")
        return idx

    def load(self, addr: int, f3: int) -> int:
        word = self.dmem[self._widx(addr & ~3)]
        off = addr & 3
        if f3 == 0:
            return sext(word >> (8 * off), 8) & MASK
        if f3 == 1:
            return sext(word >> (8 * off), 16) & MASK
        if f3 == 2:
            return word
        if f3 == 4:
            return (word >> (8 * off)) & 0xFF
        if f3 == 5:
            return (word >> (8 * off)) & 0xFFFF
        raise RuntimeError("bad load")

    def store(self, addr: int, f3: int, val: int) -> None:
        idx = self._widx(addr & ~3)
        off = addr & 3
        if f3 == 0:
            be, data = 1 << off, (val & 0xFF) * 0x01010101
        elif f3 == 1:
            be, data = (0b0011 << off), (val & 0xFFFF) * 0x00010001
        else:
            be, data = 0b1111, val & MASK
        word = self.dmem[idx]
        for b in range(4):
            if be >> b & 1:
                word = (word & ~(0xFF << 8 * b)) | (data & (0xFF << 8 * b))
        self.dmem[idx] = word & MASK
        self.stores.append((addr & ~3, be, data & MASK))

    # ------------------------------------------------------------------ execute
    def step(self) -> bool:
        """Execute one instruction. Returns False when the halt loop (jal x0,0) retires."""
        pc = self.pc
        ins = self.imem[pc >> 2]
        op, rd, f3 = ins & 0x7F, (ins >> 7) & 31, (ins >> 12) & 7
        rs1, rs2, f7 = (ins >> 15) & 31, (ins >> 20) & 31, ins >> 25
        a, b = self.x[rs1], self.x[rs2]
        imm_i = sext(ins >> 20, 12)
        imm_s = sext(((ins >> 25) << 5) | ((ins >> 7) & 31), 12)
        imm_b = sext((((ins >> 31) & 1) << 12) | (((ins >> 7) & 1) << 11)
                     | (((ins >> 25) & 0x3F) << 5) | (((ins >> 8) & 0xF) << 1), 13)
        imm_u = ins & 0xFFFFF000
        imm_j = sext((((ins >> 31) & 1) << 20) | (((ins >> 12) & 0xFF) << 12)
                     | (((ins >> 20) & 1) << 11) | (((ins >> 21) & 0x3FF) << 1), 21)
        npc = (pc + 4) & MASK
        wb = None
        if op == 0x37:
            wb = imm_u
        elif op == 0x17:
            wb = (pc + imm_u) & MASK
        elif op == 0x6F:
            wb, npc = (pc + 4) & MASK, (pc + imm_j) & MASK
        elif op == 0x67:
            wb, npc = (pc + 4) & MASK, ((a + imm_i) & ~1) & MASK
        elif op == 0x63:
            cond = {0: a == b, 1: a != b, 4: s32(a) < s32(b), 5: s32(a) >= s32(b),
                    6: a < b, 7: a >= b}[f3]
            if cond:
                npc = (pc + imm_b) & MASK
        elif op == 0x03:
            wb = self.load((a + imm_i) & MASK, f3)
        elif op == 0x23:
            self.store((a + imm_s) & MASK, f3, b)
        elif op in (0x13, 0x33):
            y = imm_i & MASK if op == 0x13 else b
            sh = y & 31
            alt = (f7 == 0x20)
            if f3 == 0:
                wb = (a - y) if (op == 0x33 and alt) else (a + y)
            elif f3 == 1:
                wb = a << sh
            elif f3 == 2:
                wb = int(s32(a) < s32(y))
            elif f3 == 3:
                wb = int(a < (y & MASK))
            elif f3 == 4:
                wb = a ^ y
            elif f3 == 5:
                wb = (s32(a) >> sh) if alt else (a >> sh)
            elif f3 == 6:
                wb = a | y
            else:
                wb = a & y
            wb &= MASK
        elif op == 0x0F:
            pass
        else:
            raise RuntimeError(f"ISS: unsupported instruction {ins:#010x} at {pc:#x}")

        if wb is not None and rd != 0:
            self.x[rd] = wb & MASK
            self.trace.append((pc, ins, rd, wb & MASK))
        else:
            self.trace.append((pc, ins, 0, 0))
        self.pc = npc
        return not (ins == 0x0000006F)

    def run(self, max_steps: int = 100000) -> None:
        for _ in range(max_steps):
            if not self.step():
                return
        raise RuntimeError("ISS did not reach the halt loop")
