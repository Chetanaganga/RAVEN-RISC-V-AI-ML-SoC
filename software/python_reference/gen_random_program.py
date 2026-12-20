"""Constrained-random RV32I program generator + golden trace (via rv32i_iss).

Each generated program:
  * initialises x1..x29 with random values, x31 = DMEM base (memory base pointer)
  * emits a random mix of ALU/shift/LUI/AUIPC/load/store/branch/JAL/JALR
    instructions, with source registers biased towards recently written
    destinations to exercise forwarding, load-use interlocks and flushes
  * only uses forward control flow (always terminates) and in-range, aligned
    memory accesses (traps are covered by directed tests)
  * ends with the halt loop `jal x0, 0`

Outputs (in --outdir):  prog.hex  expected_trace.txt  expected_stores.txt
"""
from __future__ import annotations

import argparse
import random
from pathlib import Path

from rv32i_iss import RV32I

DMEM_BASE = 0x10000


# ------------------------------------------------------------------ encoders
def r_type(f7, rs2, rs1, f3, rd, op=0x33):
    return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def i_type(imm, rs1, f3, rd, op=0x13):
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def s_type(imm, rs2, rs1, f3):
    imm &= 0xFFF
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 31) << 7) | 0x23


def b_type(imm, rs2, rs1, f3):
    imm &= 0x1FFF
    return ((((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15)
            | (f3 << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | 0x63)


def u_type(imm20, rd, op):
    return ((imm20 & 0xFFFFF) << 12) | (rd << 7) | op


def j_type(imm, rd):
    imm &= 0x1FFFFF
    return ((((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 1) << 20)
            | (((imm >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F)


NOP = 0x00000013
HALT = 0x0000006F


class Gen:
    def __init__(self, seed: int, length: int):
        self.rng = random.Random(seed)
        self.length = length
        self.prog: list[int] = []
        self.recent: list[int] = []

    def rd(self) -> int:
        r = 0 if self.rng.random() < 0.03 else self.rng.randint(1, 29)
        if r:
            self.recent = (self.recent + [r])[-4:]
        return r

    def rs(self) -> int:
        if self.recent and self.rng.random() < 0.6:
            return self.rng.choice(self.recent)
        return self.rng.randint(0, 29)

    def emit(self, w: int) -> None:
        self.prog.append(w & 0xFFFFFFFF)

    def prologue(self) -> None:
        self.emit(u_type(DMEM_BASE >> 12, 31, 0x37))                 # lui x31, DMEM_BASE
        for r in range(1, 30):
            v = self.rng.getrandbits(32)
            hi = ((v + 0x800) >> 12) & 0xFFFFF
            self.emit(u_type(hi, r, 0x37))
            self.emit(i_type(v & 0xFFF, r, 0, r))

    def one(self, budget: int) -> None:
        g = self.rng
        kind = g.choices(
            ["alu_r", "alu_i", "shift_i", "lui", "auipc", "load", "store", "branch", "jal", "jalr"],
            weights=[20, 15, 6, 3, 2, 14, 10, 14, 4, 3])[0]
        if kind == "alu_r":
            f3 = g.randint(0, 7)
            f7 = 0x20 if f3 in (0, 5) and g.random() < 0.4 else 0
            self.emit(r_type(f7, self.rs(), self.rs(), f3, self.rd()))
        elif kind == "alu_i":
            f3 = g.choice([0, 2, 3, 4, 6, 7])
            self.emit(i_type(g.randint(-2048, 2047), self.rs(), f3, self.rd()))
        elif kind == "shift_i":
            f3 = g.choice([1, 5])
            f7 = 0x20 if f3 == 5 and g.random() < 0.5 else 0
            self.emit(i_type((f7 << 5) | g.randint(0, 31), self.rs(), f3, self.rd()))
        elif kind == "lui":
            self.emit(u_type(g.getrandbits(20), self.rd(), 0x37))
        elif kind == "auipc":
            self.emit(u_type(g.getrandbits(20), self.rd(), 0x17))
        elif kind == "load":
            f3 = g.choice([0, 1, 2, 4, 5])
            size = {0: 1, 4: 1, 1: 2, 5: 2, 2: 4}[f3]
            off = g.randrange(0, 1024, size)
            self.emit(i_type(off, 31, f3, self.rd(), op=0x03))
        elif kind == "store":
            f3 = g.choice([0, 1, 2])
            size = 1 << f3
            off = g.randrange(0, 1024, size)
            self.emit(s_type(off, self.rs(), 31, f3))
        elif kind in ("branch", "jal") and budget > 4:
            skip = g.randint(0, min(3, budget - 2))
            if kind == "branch":
                f3 = g.choice([0, 1, 4, 5, 6, 7])
                self.emit(b_type(4 * (skip + 1), self.rs(), self.rs(), f3))
            else:
                self.emit(j_type(4 * (skip + 1), self.rd()))
            for _ in range(skip):
                self.one(0)
        elif kind == "jalr" and budget > 5:
            skip = g.randint(0, 2)
            self.emit(u_type(0, 30, 0x17))                           # auipc x30, 0
            self.emit(i_type(8 + 4 * skip, 30, 0, self.rd(), op=0x67))
            for _ in range(skip):
                self.one(0)
        else:
            self.emit(i_type(g.randint(-2048, 2047), self.rs(), 0, self.rd()))

    def build(self) -> list[int]:
        self.prologue()
        while len(self.prog) < self.length:
            self.one(self.length - len(self.prog))
        self.prog += [NOP, NOP, NOP, NOP, HALT]
        return self.prog


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--seed", type=int, required=True)
    ap.add_argument("--length", type=int, default=600)
    ap.add_argument("--outdir", type=Path, required=True)
    args = ap.parse_args()

    prog = Gen(args.seed, args.length).build()
    iss = RV32I(prog + [NOP] * 8, dmem_base=DMEM_BASE)
    iss.run()

    args.outdir.mkdir(parents=True, exist_ok=True)
    (args.outdir / "prog.hex").write_text("\n".join(f"{w:08x}" for w in prog) + "\n")
    with open(args.outdir / "expected_trace.txt", "w") as f:
        for pc, ins, rd, val in iss.trace:
            f.write(f"{pc:08x} {ins:08x} {rd:02d} {val:08x}\n")
    with open(args.outdir / "expected_stores.txt", "w") as f:
        for addr, be, data in iss.stores:
            f.write(f"{addr:08x} {be:x} {data:08x}\n")
    print(f"seed={args.seed} instrs={len(prog)} retired={len(iss.trace)} stores={len(iss.stores)}")


if __name__ == "__main__":
    main()
