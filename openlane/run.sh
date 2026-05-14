#!/usr/bin/env bash
# Run the full OpenLane 2 ASIC flow for gpu_top.
# Requires: Docker, sv2v, and the sky130B PDK at $PDK_ROOT.
#
# First-time setup:
#   export PDK_ROOT=~/pdk
#   pip install openlane          # or use Docker (see below)
#   volare fetch --pdk sky130 --version bdc9412b3e468c102d01b7cf6337be06ec6e9c9a
#
# Usage:
#   bash openlane/run.sh            # full flow
#   bash openlane/run.sh --last-run # resume from checkpoint
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ---- Step 1: SV -> Verilog ----
echo "=== Step 1: Converting SV to Verilog ==="
bash "$ROOT/scripts/sv2v_convert.sh"

# ---- Step 2: OpenLane ----
echo ""
echo "=== Step 2: Running OpenLane 2 ==="

CONFIG="$ROOT/openlane/gpu_top/config.json"

if command -v openlane >/dev/null 2>&1; then
  # Native install
  openlane "$CONFIG" "$@"
else
  # Docker fallback
  echo "openlane CLI not found -- trying Docker"
  PDK_ROOT="${PDK_ROOT:-$HOME/pdk}"
  if [ ! -d "$PDK_ROOT" ]; then
    echo "ERROR: PDK_ROOT=$PDK_ROOT not found."
    echo "Run: volare fetch --pdk sky130 bdc9412b3e468c102d01b7cf6337be06ec6e9c9a"
    exit 1
  fi
  docker run --rm -it \
    -v "$ROOT:/work" \
    -v "$PDK_ROOT:/pdk" \
    -e PDK_ROOT=/pdk \
    -e PDK=sky130B \
    efabless/openlane2:latest \
    python3 -m openlane --pdk-root /pdk /work/openlane/gpu_top/config.json "$@"
fi

echo ""
echo "=== Flow complete ==="
echo "Results in: $ROOT/runs/RUN_*/"
echo "GDS:        $(ls "$ROOT"/runs/RUN_*/final/gds/*.gds 2>/dev/null | tail -1)"
echo "To view GDS: klayout runs/RUN_*/final/gds/gpu_top.gds"
