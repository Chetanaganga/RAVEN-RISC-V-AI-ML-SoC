"""Check the MLP demo's DMEM dump against the NumPy golden model.

usage: compare_mlp.py <firmware.elf> <dmem_dump.hex> [--report out.md]
Symbol addresses are taken from the ELF via <prefix>nm.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np

from mlp_model import golden, make_data

DMEM_BASE = 0x10000


def nm_symbols(elf: Path) -> dict[str, int]:
    prefix = os.environ.get("RISCV_PREFIX")
    if not prefix:
        prefix = next(p for p in ("riscv-none-elf-", "riscv32-unknown-elf-", "riscv64-unknown-elf-")
                      if shutil.which(p + "nm"))
    out = subprocess.run([prefix + "nm", str(elf)], capture_output=True, text=True, check=True).stdout
    syms = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 3:
            syms[parts[2]] = int(parts[0], 16)
    return syms


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("elf", type=Path)
    ap.add_argument("dump", type=Path)
    ap.add_argument("--report", type=Path)
    args = ap.parse_args()

    words = [int(l, 16) for l in args.dump.read_text().split()]
    mem = b"".join(w.to_bytes(4, "little") for w in words)
    syms = nm_symbols(args.elf)

    def read(sym: str, count: int, dtype) -> np.ndarray:
        off = syms[sym] - DMEM_BASE
        return np.frombuffer(mem[off: off + count * np.dtype(dtype).itemsize], dtype=dtype).astype(np.int64)

    h_rtl = read("mlp_hidden", 64, np.int8).reshape(8, 8)
    y_rtl = read("mlp_logits", 64, np.int32).reshape(8, 8)
    c_rtl = read("mlp_class", 8, np.uint8)
    res = read("mlp_results", 6, np.uint32)

    h_ref, y_ref, c_ref = golden(make_data())
    ok = True
    for name, got, exp in (("hidden(INT8)", h_rtl, h_ref), ("logits(INT32)", y_rtl, y_ref),
                           ("classes", c_rtl, c_ref)):
        match = np.array_equal(got, exp)
        ok &= match
        print(f"[mlp] {name:14s}: {'MATCH' if match else 'MISMATCH'}")
        if not match:
            print("  rtl :", got.tolist())
            print("  gold:", exp.tolist())
    if res[0] != 0x4D4C5031:
        ok = False
        print("[mlp] results block magic missing")
    hw, sw, mism, l1, l2 = int(res[1]), int(res[2]), int(res[3]), int(res[4]), int(res[5])
    ok &= (mism == 0)
    speedup = sw / hw if hw else 0.0
    print(f"[mlp] firmware self-check mismatches = {mism}")
    print(f"[mlp] accelerated inference : {hw} cycles (accelerator busy: layer1 {l1}, layer2 {l2})")
    print(f"[mlp] software-only (RV32I) : {sw} cycles")
    print(f"[mlp] end-to-end speed-up   : {speedup:.1f}x")
    print(f"[mlp] predicted classes     : {c_rtl.tolist()}")
    if args.report:
        args.report.write_text(
            "| Metric | Value |\n|---|---|\n"
            f"| Hidden layer (INT8) vs NumPy golden | {'match' if np.array_equal(h_rtl, h_ref) else 'MISMATCH'} |\n"
            f"| Logits (INT32) vs NumPy golden | {'match' if np.array_equal(y_rtl, y_ref) else 'MISMATCH'} |\n"
            f"| Classes vs NumPy golden | {'match' if np.array_equal(c_rtl, c_ref) else 'MISMATCH'} |\n"
            f"| Accelerated inference (CPU + accelerator) | {hw} cycles |\n"
            f"| Accelerator busy, layer 1 / layer 2 | {l1} / {l2} cycles |\n"
            f"| Software-only inference on RV32I | {sw} cycles |\n"
            f"| Speed-up | {speedup:.1f}x |\n"
            f"| Predicted classes | {c_rtl.tolist()} |\n")
    print("[mlp] RESULT", "PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
