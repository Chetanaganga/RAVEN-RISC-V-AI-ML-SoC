#!/usr/bin/env bash
# =============================================================================
# RAVEN SoC - RTL-to-GDSII with OpenROAD-flow-scripts (SKY130 HD)
#
#   scripts/run_physical_design.sh            # uses $FLOW_HOME if set (inside ORFS),
#                                             # otherwise the pinned ORFS docker image
# Outputs (copied back into the repository):
#   physical_design/reports/   ORFS reports, logs, metrics
#   physical_design/results/   final GDSII (gzip), final netlist / SDC
#   images/gdsii_layout.png    KLayout rendering of the final GDSII
# Exit status is non-zero if any flow stage fails or no GDSII is produced.
# =============================================================================
set -euo pipefail
RAVEN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORFS_IMAGE="${ORFS_IMAGE:-openroad/orfs:26Q4-826-g7241f5ae5}"

if [[ -z "${FLOW_HOME:-}" ]]; then
  if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: neither an ORFS environment (FLOW_HOME) nor docker is available." >&2
    echo "Install docker, or run this script inside ${ORFS_IMAGE}." >&2
    exit 1
  fi
  echo "[pnr] running inside ${ORFS_IMAGE}"
  exec docker run --rm -v "${RAVEN_ROOT}:/raven" -w /raven "${ORFS_IMAGE}" \
       bash -c "source /OpenROAD-flow-scripts/env.sh && FLOW_HOME=/OpenROAD-flow-scripts/flow bash scripts/run_physical_design.sh"
fi

export RAVEN_ROOT
CONFIG="${RAVEN_ROOT}/physical_design/config/config.mk"
mkdir -p "${RAVEN_ROOT}/physical_design/reports" "${RAVEN_ROOT}/physical_design/results" "${RAVEN_ROOT}/images"
START=$(date +%s)
echo "[pnr] ORFS flow: $(cd "${FLOW_HOME}" && git describe --always 2>/dev/null || echo unknown)"
echo "[pnr] openroad: $(openroad -version 2>/dev/null || echo unknown)  yosys: $(yosys -V 2>/dev/null || echo unknown)"

set +e
make -C "${FLOW_HOME}" DESIGN_CONFIG="${CONFIG}" 2>&1 | tee "${RAVEN_ROOT}/physical_design/reports/orfs_make.log"
STATUS=${PIPESTATUS[0]}
echo "[pnr] make exit status ${STATUS}, wall time $(( $(date +%s) - START )) s"

# KLayout DRC (SKY130 python deck shipped with ORFS) on the final GDSII.
DRC_STATUS=skipped
if [[ ${STATUS} -eq 0 && "${RAVEN_SKIP_DRC:-0}" != "1" ]]; then
  timeout "${RAVEN_DRC_TIMEOUT:-5400}" make -C "${FLOW_HOME}" DESIGN_CONFIG="${CONFIG}" drc \
    2>&1 | tee "${RAVEN_ROOT}/physical_design/reports/orfs_drc.log"
  DRC_STATUS=$([[ ${PIPESTATUS[0]} -eq 0 ]] && echo completed || echo failed_or_timeout)
fi
# KLayout LVS is optional (long runtime on a flop-based memory design)
LVS_STATUS=skipped
if [[ ${STATUS} -eq 0 && "${RAVEN_RUN_LVS:-0}" == "1" ]]; then
  timeout "${RAVEN_LVS_TIMEOUT:-5400}" make -C "${FLOW_HOME}" DESIGN_CONFIG="${CONFIG}" lvs \
    2>&1 | tee "${RAVEN_ROOT}/physical_design/reports/orfs_lvs.log"
  LVS_STATUS=$([[ ${PIPESTATUS[0]} -eq 0 ]] && echo completed || echo failed_or_timeout)
fi
set -e
printf "flow_status=%s\ndrc_run=%s\nlvs_run=%s\nwall_time_s=%s\n" "${STATUS}" "${DRC_STATUS}" \
  "${LVS_STATUS}" "$(( $(date +%s) - START ))" > "${RAVEN_ROOT}/physical_design/reports/run_status.txt"

bash "${RAVEN_ROOT}/physical_design/scripts/collect_results.sh" || true

if [[ ${STATUS} -ne 0 ]]; then
  echo "[pnr] FAILED (see physical_design/reports/orfs_make.log)" >&2
  exit "${STATUS}"
fi
if [[ ! -f "${RAVEN_ROOT}/physical_design/results/raven_soc_top.gds.gz" ]]; then
  echo "[pnr] FAILED: no GDSII produced" >&2
  exit 2
fi
echo "[pnr] PASS: GDSII at physical_design/results/raven_soc_top.gds.gz"
