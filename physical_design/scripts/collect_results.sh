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
# the KLayout DRC database can be very large; keep only a compressed copy
if [[ -f "${REP}/orfs_reports/6_drc.lyrdb" ]]; then
  gzip -9 -f "${REP}/orfs_reports/6_drc.lyrdb"
fi

GDS="${FLOW_HOME}/results/${P}/6_final.gds"
if [[ -f "${GDS}" ]]; then
  gzip -9 -c "${GDS}" > "${RES}/raven_soc_top.gds.gz"
  gzip -9 -c "${FLOW_HOME}/results/${P}/6_final.v" > "${RES}/raven_soc_top_final.v.gz" 2>/dev/null
  cp -f "${FLOW_HOME}/results/${P}/6_final.sdc" "${RES}/raven_soc_top_final.sdc" 2>/dev/null
  sha256sum "${GDS}" | sed "s#${FLOW_HOME}/##" > "${RES}/raven_soc_top.gds.sha256"

  # Render the GDSII: KLayout application if present, otherwise the KLayout
  # Python module shipped with the ORFS python environment (used by its DRC).
  LYP=$(ls "${FLOW_HOME}/platforms/sky130hd/"*.lyp 2>/dev/null | head -n1)
  RENDER="${RAVEN_ROOT}/physical_design/scripts/render_gds.py"
  if command -v klayout >/dev/null 2>&1; then
    klayout -zz -r "${RENDER}" -rd gds="${GDS}" -rd lyp="${LYP}" \
      -rd out="${RAVEN_ROOT}/images/gdsii_layout.png" \
      -rd out_zoom="${RAVEN_ROOT}/images/gdsii_layout_zoom.png" || echo "[collect] GDS render failed"
  else
    PYK=python3
    [[ -x /opt/orfs-python/bin/python3 ]] && PYK=/opt/orfs-python/bin/python3
    "${PYK}" "${RENDER}" --gds "${GDS}" --lyp "${LYP}" \
      --out "${RAVEN_ROOT}/images/gdsii_layout.png" \
      --out-zoom "${RAVEN_ROOT}/images/gdsii_layout_zoom.png" || echo "[collect] GDS render failed"
  fi
fi
python3 "${RAVEN_ROOT}/physical_design/scripts/summarize_pd.py" "${REP}" "${RES}" || true
