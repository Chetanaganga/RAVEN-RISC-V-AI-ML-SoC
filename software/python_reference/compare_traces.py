"""Compare an RTL trace file against the golden (ISS) trace file line by line."""
from __future__ import annotations

import sys
from pathlib import Path


def compare(expected: Path, actual: Path, label: str) -> bool:
    exp = expected.read_text().split("\n")
    act = actual.read_text().split("\n")
    exp = [l.strip() for l in exp if l.strip()]
    act = [l.strip() for l in act if l.strip()]
    for i, (e, a) in enumerate(zip(exp, act)):
        if e != a:
            print(f"[{label}] MISMATCH at entry {i}:\n  expected: {e}\n  actual  : {a}")
            return False
    if len(exp) != len(act):
        print(f"[{label}] LENGTH MISMATCH expected={len(exp)} actual={len(act)}")
        return False
    print(f"[{label}] OK ({len(exp)} entries match)")
    return True


if __name__ == "__main__":
    ok = True
    for i in range(1, len(sys.argv), 3):
        ok &= compare(Path(sys.argv[i]), Path(sys.argv[i + 1]), sys.argv[i + 2])
    sys.exit(0 if ok else 1)
