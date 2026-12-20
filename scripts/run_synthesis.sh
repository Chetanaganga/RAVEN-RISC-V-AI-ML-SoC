#!/usr/bin/env bash
# RAVEN SoC - Yosys synthesis to SKY130 HD (final = optimised, baseline = 32-bit accumulators)
# Usage: scripts/run_synthesis.sh   (exit status reflects real success/failure)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PYTHON="${PYTHON:-python3}"
"$PYTHON" scripts/raven_flow.py synth --variant "${1:-final}"
