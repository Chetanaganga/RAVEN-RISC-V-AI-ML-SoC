#!/usr/bin/env bash
# Copy ORFS outputs for the raven design back into the repository.
# Expects FLOW_HOME and RAVEN_ROOT to be set.
set -uo pipefail
P=sky130hd/raven/base
REP="${RAVEN_ROOT}/physical_design/reports"
RES="${RAVEN_ROOT}/physical_design/results"
mkdir -p "${REP}/orfs_reports" "${REP}/orfs_logs" "${RES}" "${RAVEN_ROOT}/images"

cp -f "${FLOW_HOME}/reports/${P}/"*            "${REP}/orfs_reports/" 2>/dev/null
cp -f "${FLOW_HOME}/logs/${P}/"*               "${REP}/orfs_logs/"    2>/dev/null
# ORFS run metadata / metrics (JSON)
find "${FLOW_HOME}/reports/${P}" "${FLOW_HOME}/logs/${P}" -name "*.json" -exec cp -f {} "${REP}/orfs_reports/" \; 2>/dev/null
# image files (webp/png) produced by ORFS, if any
find "${FLOW_HOME}/reports/${P}" -name "*.webp" -o -name "*.png" 2>/dev/null | while read -r f; do cp -f "$f" "${REP}/orfs_reports/"; done

GDS="${FLOW_HOME}/results/${P}/6_final.gds"
if [[ -f "${GDS}" ]]; then
  gzip -9 -c "${GDS}" > "${RES}/raven_soc_top.gds.gz"
  cp -f "${FLOW_HOME}/results/${P}/6_final.v"   "${RES}/raven_soc_top_final.v"   2>/dev/null
  cp -f "${FLOW_HOME}/results/${P}/6_final.sdc" "${RES}/raven_soc_top_final.sdc" 2>/dev/null
  if command -v klayout >/dev/null 2>&1; then
    LYP=$(ls "${FLOW_HOME}/platforms/sky130hd/"*.lyp 2>/dev/null | head -n1)
    klayout -zz -r "${RAVEN_ROOT}/physical_design/scripts/render_gds.py" \
      -rd gds="${GDS}" -rd lyp="${LYP}" \
      -rd out="${RAVEN_ROOT}/images/gdsii_layout.png" \
      -rd out_zoom="${RAVEN_ROOT}/images/gdsii_layout_zoom.png" || echo "[collect] GDS render failed"
  else
    echo "[collect] klayout not available - GDS image not rendered"
  fi
  sha256sum "${GDS}" | sed "s#${FLOW_HOME}/##" > "${RES}/raven_soc_top.gds.sha256"
fi
python3 "${RAVEN_ROOT}/physical_design/scripts/summarize_pd.py" "${REP}" "${RES}" || true
