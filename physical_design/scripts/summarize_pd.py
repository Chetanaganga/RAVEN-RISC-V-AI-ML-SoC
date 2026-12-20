"""Summarise ORFS metrics (JSON) into physical_design/reports/pd_summary.md.

usage: summarize_pd.py <reports_dir> <results_dir>
Only values present in the ORFS metric files are reported - nothing is
estimated or filled in by this script.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

INTERESTING = re.compile(
    r"(timing__setup__(ws|tns)|timing__hold__(ws|tns)|design__instance__(area|count|utilization)"
    r"(__stdcell)?$|power__(total|internal|switching|leakage)|route__(drc_errors|wirelength)"
    r"|clock__skew|design__die__bbox|design__core__bbox|design__io|flow__warnings__count"
    r"|antenna__violating__(nets|pins)|timing__drv__)", re.I)


def flatten(d, prefix=""):
    for k, v in d.items():
        key = f"{prefix}{k}"
        if isinstance(v, dict):
            yield from flatten(v, key + "__")
        else:
            yield key, v


def main() -> None:
    rep, res = Path(sys.argv[1]), Path(sys.argv[2])
    metrics: dict[str, object] = {}
    for j in sorted((rep / "orfs_reports").glob("*.json")) + sorted((rep / "orfs_logs").glob("*.json")):
        try:
            data = json.loads(j.read_text())
        except Exception:
            continue
        if isinstance(data, dict):
            for k, v in flatten(data):
                if INTERESTING.search(k) and not isinstance(v, (list, dict)):
                    metrics[k] = v
    gds = res / "raven_soc_top.gds.gz"
    lines = ["# RAVEN physical design summary (auto-generated from ORFS metrics)\n",
             f"Final GDSII present: **{'yes' if gds.exists() else 'NO'}**"
             + (f" ({gds.stat().st_size / 1e6:.1f} MB gzip)" if gds.exists() else "") + "\n",
             "| Metric (ORFS key) | Value |", "|---|---|"]
    for k in sorted(metrics):
        lines.append(f"| `{k}` | {metrics[k]} |")
    (rep / "pd_summary.md").write_text("\n".join(lines) + "\n")
    (rep / "pd_summary.json").write_text(json.dumps(metrics, indent=1, sort_keys=True))
    print("\n".join(lines[:60]))


if __name__ == "__main__":
    main()
