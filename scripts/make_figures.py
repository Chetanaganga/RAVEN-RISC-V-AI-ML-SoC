#!/usr/bin/env python3
"""Generate the PNG figures in images/ (reproducible, matplotlib only).

  architecture_diagram.png, processor_block_diagram.png,
  accelerator_block_diagram.png      - drawn block diagrams
  simulation_waveform.png             - rendered from a REAL VCD produced by
                                        tb_ai_accelerator (--vcd <file>)
  synthesis_visualization.png         - from synthesis/reports/*/ (real stats)

usage: python3 scripts/make_figures.py [--vcd build/sim/accel_wave.vcd]
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
IMG = ROOT / "images"

C_CPU, C_MEM, C_ACC, C_BUS, C_PER, C_IO = "#cfe2ff", "#d1e7dd", "#ffe5d0", "#e2d9f3", "#fff3cd", "#e9ecef"


def box(ax, x, y, w, h, text, color, fs=10, bold=False):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.08",
                                fc=color, ec="#333", lw=1.2))
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=fs,
            fontweight="bold" if bold else "normal", wrap=True)


def arrow(ax, x1, y1, x2, y2, text="", both=False, fs=8, color="#333"):
    ax.add_patch(FancyArrowPatch((x1, y1), (x2, y2), arrowstyle="<|-|>" if both else "-|>",
                                 mutation_scale=12, lw=1.3, color=color))
    if text:
        ax.text((x1 + x2) / 2, (y1 + y2) / 2 + 0.12, text, ha="center", fontsize=fs, color="#222")


def canvas(w, h):
    fig, ax = plt.subplots(figsize=(w, h), dpi=150)
    ax.set_xlim(0, w)
    ax.set_ylim(0, h)
    ax.axis("off")
    return fig, ax


# --------------------------------------------------------------------------- diagrams
def architecture():
    fig, ax = canvas(14, 8)
    ax.text(7, 7.6, "RAVEN SoC - RISC-V + INT8 Systolic Neural Accelerator", ha="center",
            fontsize=15, fontweight="bold")
    box(ax, 0.3, 5.6, 2.4, 1.4, "Program-load port\nprog_we/sel/addr/wdata\n(boot pins)", C_IO, 9)
    box(ax, 0.3, 3.0, 2.4, 1.4, "reset_controller\n2-FF sync\nfetch_en hold", C_IO, 9)
    box(ax, 3.4, 5.6, 2.6, 1.4, "IMEM\n2 KiB (512x32)\nflip-flops", C_MEM, 10, True)
    box(ax, 3.4, 2.6, 2.6, 2.3, "RV32I + Zicsr CPU\n5-stage pipeline\nIF ID EX MEM WB\nforwarding, hazards,\nprecise traps", C_CPU, 10, True)
    box(ax, 6.8, 2.6, 2.4, 2.3, "memory_bus (RSB)\naddress decode\nDMEM arbiter\nDMA > CPU", C_BUS, 10, True)
    box(ax, 10.0, 5.6, 3.6, 1.4, "DMEM 1 KiB (256x32)\nbyte enables, flip-flops", C_MEM, 10, True)
    box(ax, 10.0, 2.4, 3.6, 2.7, "AI accelerator (RANA)\n8x8 INT8 systolic array\n64 MACs, 20-bit acc\nbias / ReLU / requant\nDMA master + CSRs", C_ACC, 10, True)
    box(ax, 6.8, 0.4, 2.4, 1.3, "interrupt_controller\naccel / timer / SW", C_PER, 9)
    box(ax, 10.0, 0.4, 3.6, 1.3, "sys_regs: chip ID, scratch,\nGPIO, timer, test status", C_PER, 9)
    arrow(ax, 2.7, 6.3, 3.4, 6.3, "load")
    ax.plot([1.5, 1.5, 11.8], [7.0, 7.25, 7.25], color="#333", lw=1.3)
    arrow(ax, 11.8, 7.25, 11.8, 7.0)
    ax.text(6.9, 7.3, "load (.rodata/.data)", fontsize=8, ha="center")
    arrow(ax, 2.7, 3.7, 3.4, 3.7, "core_rst_n")
    arrow(ax, 4.7, 4.9, 4.7, 5.6, "fetch", both=True)
    arrow(ax, 6.0, 3.75, 6.8, 3.75, "M0 data", both=True)
    arrow(ax, 9.2, 4.4, 10.0, 6.0, "DMEM", both=True)
    arrow(ax, 9.2, 3.3, 10.0, 3.3, "CSR", both=True)
    arrow(ax, 10.0, 4.6, 9.2, 4.6, "M1 DMA")
    arrow(ax, 8.0, 2.6, 8.0, 1.7, "CSR", both=True)
    arrow(ax, 9.0, 2.6, 10.6, 1.7, "CSR", both=True)
    arrow(ax, 11.8, 2.4, 9.2, 1.4, "done irq")
    arrow(ax, 6.8, 1.0, 5.0, 2.6, "MEIP")
    ax.text(0.3, 0.2, "Single clock domain - custom single-cycle request/grant bus (not AXI/AHB)",
            fontsize=8, color="#555")
    fig.savefig(IMG / "architecture_diagram.png", bbox_inches="tight")
    plt.close(fig)


def processor():
    fig, ax = canvas(14, 5.5)
    ax.text(7, 5.15, "RV32I 5-stage pipeline (riscv_core)", ha="center", fontsize=14, fontweight="bold")
    stages = [("IF", "PC, +4\nIMEM fetch\nfetch fault"),
              ("ID", "decoder + control\nimmediates\nregister file\nhazard unit"),
              ("EX", "forwarding muxes\nALU\nbranch compare\ntarget adder"),
              ("MEM", "load/store align\nbyte enables\nCSR unit\ntrap / MRET / IRQ"),
              ("WB", "write-back mux\nretirement\n(minstret)")]
    for i, (n, t) in enumerate(stages):
        x = 0.4 + i * 2.75
        box(ax, x, 1.6, 2.1, 2.6, f"{n}\n\n{t}", [C_IO, C_CPU, C_ACC, C_MEM, C_PER][i], 9.5)
        if i < 4:
            ax.add_patch(plt.Rectangle((x + 2.2, 1.6), 0.2, 2.6, fc="#666"))
            ax.text(x + 2.3, 4.35, ["IF/ID", "ID/EX", "EX/MEM", "MEM/WB"][i], ha="center", fontsize=8)
    arrow(ax, 6.0, 1.5, 3.5, 1.5, "")
    ax.text(4.7, 1.15, "branch / jump redirect (EX)", fontsize=8, ha="center")
    arrow(ax, 9.0, 0.9, 1.4, 0.9, "")
    ax.text(5.2, 0.55, "trap -> mtvec,  MRET -> mepc (MEM)", fontsize=8, ha="center")
    arrow(ax, 9.2, 4.6, 6.6, 4.6, "")
    arrow(ax, 12.0, 4.85, 6.4, 4.85, "")
    ax.text(9.4, 4.95, "forwarding: EX/MEM -> EX, MEM/WB -> EX", fontsize=8, ha="center")
    fig.savefig(IMG / "processor_block_diagram.png", bbox_inches="tight")
    plt.close(fig)


def accelerator():
    fig, ax = canvas(13, 9)
    ax.text(5.0, 8.6, "INT8 8x8 output-stationary systolic array (RANA)", ha="center",
            fontsize=14, fontweight="bold")
    x0, y0, s = 2.6, 0.9, 0.78
    for i in range(8):
        for j in range(8):
            box(ax, x0 + j * s, y0 + (7 - i) * s, s * 0.8, s * 0.8, f"PE\n{i},{j}", C_ACC, 6)
        ax.text(x0 - 0.15, y0 + (7 - i) * s + s * 0.4, f"A[{i}][t-{i}] ->", ha="right", va="center", fontsize=7)
    for j in range(8):
        ax.text(x0 + j * s + s * 0.4, y0 + 8 * s + 0.1, f"B[t-{j}][{j}]\nv", ha="center", fontsize=6)
    box(ax, 0.1, 7.3, 2.0, 1.0, "activation\nbuffer A 8x8", C_MEM, 8)
    box(ax, 4.6, 7.65, 2.6, 0.8, "weight buffer B 8x8\n+ bias 8xINT32", C_MEM, 8)
    box(ax, 9.3, 5.4, 3.5, 2.6, "accelerator_controller\nIDLE > LOAD_A > LOAD_B\n> LOAD_BIAS > CLEAR\n> COMPUTE (M+N+K-2)\n> POST/WRITE per row\n> DONE", C_BUS, 8)
    box(ax, 9.3, 2.6, 3.5, 2.2, "8 post-processing lanes\nsat32(acc + bias)\nReLU\n(y + 2^(s-1)) >> s, sat8", C_PER, 8)
    box(ax, 9.3, 0.9, 3.5, 1.2, "result buffer (1 row)\n-> DMA writes to DMEM", C_MEM, 8)
    box(ax, 9.3, 8.1, 3.5, 0.5, "CSRs + DMA master (RSB)", C_CPU, 8)
    arrow(ax, 8.9, 3.7, 9.3, 3.7, "")
    ax.text(9.1, 4.0, "row i", fontsize=7, ha="center")
    arrow(ax, 11.05, 2.6, 11.05, 2.1, "")
    ax.text(0.2, 0.2, "PE(i,j): acc += a*b with k = t-i-j;  a -> right, b -> down; 20-bit accumulators "
            "(exact for K <= 8)", fontsize=8, color="#444")
    fig.savefig(IMG / "accelerator_block_diagram.png", bbox_inches="tight")
    plt.close(fig)


# --------------------------------------------------------------------------- waveform from VCD
def parse_vcd(path: Path, wanted: dict[str, str], t_end: int | None = None):
    """Minimal VCD reader. wanted maps display name -> full hierarchical signal name."""
    ids, scope, changes = {}, [], {k: [] for k in wanted}
    full2disp = {v: k for k, v in wanted.items()}
    t = 0
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line.startswith("$scope"):
                scope.append(line.split()[2])
            elif line.startswith("$upscope"):
                scope.pop()
            elif line.startswith("$var"):
                p = line.split()
                code, name = p[3], p[4]
                full = ".".join(scope + [name])
                if full in full2disp:
                    ids.setdefault(code, []).append(full2disp[full])
            elif line.startswith("#"):
                t = int(line[1:])
                if t_end is not None and t > t_end:
                    break
            elif line and line[0] in "01xz" and line[1:] in ids:
                for d in ids[line[1:]]:
                    changes[d].append((t, line[0]))
            elif line and line[0] == "b":
                val, code = line[1:].split()
                for d in ids.get(code, []):
                    changes[d].append((t, val))
    return changes


def waveform(vcd: Path):
    tb = "tb_ai_accelerator"
    sig = {
        "clk": f"{tb}.clk",
        "s_req (CSR access)": f"{tb}.s_req",
        "start": f"{tb}.dut.start",
        "busy": f"{tb}.busy",
        "state": f"{tb}.dut.u_ctrl.state",
        "m_req (DMA)": f"{tb}.m_req",
        "m_we (DMA write)": f"{tb}.m_we",
        "sa_en (array compute)": f"{tb}.dut.sa_en",
        "step": f"{tb}.dut.u_ctrl.step",
        "irq": f"{tb}.irq",
    }
    ch = parse_vcd(vcd, sig)
    starts = [t for t, v in ch["start"] if v == "1"]
    if not starts:
        raise SystemExit("no accelerator START found in VCD")
    t0 = starts[0] - 150_000
    busy_fall = [t for t, v in ch["busy"] if v == "0" and t > starts[0]]
    t1 = (busy_fall[0] if busy_fall else starts[0] + 1_500_000) + 120_000
    names = ["IDLE", "LOAD_A", "LOAD_B", "LOAD_BIAS", "CLEAR", "COMPUTE", "POST", "WRITE", "DONE"]
    fig, ax = plt.subplots(figsize=(15, 6.5), dpi=150)
    rows = list(sig.keys())
    for r, name in enumerate(rows):
        y = len(rows) - r
        ev = [(t, v) for t, v in ch[name]]
        last = None
        pts = []
        for t, v in ev:
            if t <= t0:
                last = v
            elif t <= t1:
                pts.append((t, v))
        seq = [(t0, last)] + pts + [(t1, None)]
        bus = name in ("state", "step")
        prev = None
        for (ta, va), (tb_, _) in zip(seq, seq[1:]):
            if va is None:
                continue
            xa, xb = (ta - t0) / 1000, (tb_ - t0) / 1000
            if bus:
                ax.add_patch(plt.Polygon([[xa, y], [xa + 3, y + 0.3], [xb - 3, y + 0.3], [xb, y],
                                          [xb - 3, y - 0.3], [xa + 3, y - 0.3]], fc="#cfe2ff", ec="#1f4e79", lw=0.8))
                try:
                    iv = int(va, 2)
                    label = names[iv] if name == "state" and iv < len(names) else str(iv)
                except ValueError:
                    label = va
                if xb - xa > (25 if name == "state" else 9):
                    ax.text((xa + xb) / 2, y, label, ha="center", va="center", fontsize=6.5)
            else:
                lv = 0.3 if va == "1" else -0.3
                ax.plot([xa, xb], [y + lv, y + lv], color="#1f4e79", lw=1)
                if prev is not None and prev != va:
                    ax.plot([xa, xa], [y - 0.3, y + 0.3], color="#1f4e79", lw=0.6)
                prev = va
        ax.text(-8, y, name, ha="right", va="center", fontsize=9)
    ax.set_xlim(0, (t1 - t0) / 1000)
    ax.set_ylim(0.3, len(rows) + 0.8)
    ax.set_yticks([])
    ax.set_xlabel("time since window start (ns), 10 ns clock")
    ax.set_title("tb_ai_accelerator (Icarus Verilog VCD): one 8x8x8 INT8 operation with bias + ReLU "
                 "- CSR start, DMA loads, skewed compute, row write-back, IRQ", fontsize=10)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    fig.savefig(IMG / "simulation_waveform.png", bbox_inches="tight")
    plt.close(fig)


# --------------------------------------------------------------------------- synthesis charts
def synthesis():
    pj = ROOT / "results" / "area" / "ppa_comparison.json"
    hs = ROOT / "synthesis" / "reports" / "final" / "hierarchy_generic_stat.txt"
    if not pj.exists():
        print("synthesis reports missing - skipping synthesis_visualization.png")
        return
    data = json.loads(pj.read_text())
    fin = data["final"]["cell_types"]
    cats = {"Flip-flops": r"__(df|edf|sdf|dl)", "Multiplexers": r"__mux", "XOR/XNOR (arith.)": r"__x(n)?or",
            "Adders/maj.": r"__(fa|ha|maj)", "Buffers/inverters": r"__(buf|inv|clkbuf)",
            "Other logic (NAND/NOR/AOI/OAI...)": r"."}
    counts = {k: 0 for k in cats}
    for cell, n in fin.items():
        if "conb" in cell:
            continue
        for k, pat in cats.items():
            if re.search(pat, cell):
                counts[k] += n
                break
    bd = {k: v for k, v in data.get("area_breakdown", {}).items() if k != "__total__"}
    fig, axs = plt.subplots(1, 3, figsize=(18, 5.5), dpi=150)
    wedges, _, _ = axs[0].pie(list(counts.values()), autopct="%1.0f%%", textprops={"fontsize": 8},
                              pctdistance=0.75)
    axs[0].legend(wedges, [f"{k}: {v}" for k, v in counts.items()], fontsize=7, loc="lower left",
                  bbox_to_anchor=(-0.15, -0.12))
    axs[0].set_title("Final flat netlist: SKY130 HD cell mix (cell count)", fontsize=10)
    if bd:
        items = sorted(bd.items(), key=lambda kv: kv[1])
        axs[1].barh([k for k, _ in items], [v / 1e6 for _, v in items], color="#5b9bd5")
        tot = sum(bd.values())
        for i, (_, v) in enumerate(items):
            axs[1].text(v / 1e6, i, f" {v / tot * 100:.1f}%", va="center", fontsize=7)
        axs[1].set_xlabel("mm^2")
        axs[1].set_title("Area by block (hierarchical synthesis)", fontsize=10)
        axs[1].tick_params(labelsize=7)
    b, f = data["baseline"], data["final"]
    labels = ["Area (um^2)", "Cells", "Flip-flops"]
    bv = [b["area_um2"], b["cells"], b["flops"]]
    fv = [f["area_um2"], f["cells"], f["flops"]]
    rel = [fv[i] / bv[i] * 100 for i in range(3)]
    axs[2].bar([0, 1, 2], [100] * 3, width=0.38, label="baseline ACC_W=32", color="#bbb")
    axs[2].bar([0.4, 1.4, 2.4], rel, width=0.38, label="optimised ACC_W=20", color="#ed7d31")
    for i in range(3):
        axs[2].text(i + 0.4, rel[i] + 1, f"{rel[i]:.1f}%", ha="center", fontsize=8)
    axs[2].set_xticks([0.2, 1.2, 2.2], labels)
    axs[2].set_ylabel("% of baseline")
    axs[2].set_ylim(0, 115)
    axs[2].legend(fontsize=8)
    axs[2].set_title("PPA optimisation (Yosys, SKY130 HD)", fontsize=10)
    fig.suptitle(f"RAVEN synthesis: {f['cells']} cells, {f['area_um2']:.0f} um^2 standard-cell area "
                 f"(final), ABC critical path estimate {f['abc_delay_ps'] / 1000:.1f} ns", fontsize=11)
    fig.savefig(IMG / "synthesis_visualization.png", bbox_inches="tight")
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vcd", type=Path)
    a = ap.parse_args()
    IMG.mkdir(exist_ok=True)
    architecture()
    processor()
    accelerator()
    if a.vcd:
        waveform(a.vcd)
    synthesis()
    print("figures written to images/")


if __name__ == "__main__":
    main()
