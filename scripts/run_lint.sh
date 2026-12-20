#!/usr/bin/env bash
# RAVEN SoC - Verilator -Wall lint of the complete RTL
# Usage: scripts/run_lint.sh   (exit status reflects real success/failure)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PYTHON="${PYTHON:-python3}"
"$PYTHON" scripts/raven_flow.py lint
