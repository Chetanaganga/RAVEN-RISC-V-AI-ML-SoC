#!/usr/bin/env bash
# RAVEN SoC - quick smoke simulation (add --vcd for waveforms)
# Usage: scripts/run_simulation.sh   (exit status reflects real success/failure)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PYTHON="${PYTHON:-python3}"
"$PYTHON" scripts/raven_flow.py sim "$@"
