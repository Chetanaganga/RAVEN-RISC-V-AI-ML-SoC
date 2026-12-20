#!/usr/bin/env bash
# RAVEN SoC - full regression (lint, unit, accelerator vs NumPy, random CPU vs ISS, SoC)
# Usage: scripts/run_regression.sh   (exit status reflects real success/failure)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PYTHON="${PYTHON:-python3}"
"$PYTHON" scripts/raven_flow.py regression --seeds "${SEEDS:-50}"
