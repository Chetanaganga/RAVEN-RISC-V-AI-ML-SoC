#!/usr/bin/env bash
# RAVEN SoC - consolidate synthesis / verification / PD results into results/
# Usage: scripts/generate_reports.sh   (exit status reflects real success/failure)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PYTHON="${PYTHON:-python3}"
"$PYTHON" scripts/raven_flow.py reports
