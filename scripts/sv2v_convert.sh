#!/usr/bin/env bash
# Convert all SystemVerilog RTL to Verilog 2005 using sv2v.
# Output goes to build/verilog/ -- consumed by OpenLane.
# Usage: bash scripts/sv2v_convert.sh
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/verilog"
mkdir -p "$OUT"

command -v sv2v >/dev/null 2>&1 || {
  echo "sv2v not found. Install with:"
  echo "  sudo apt-get install sv2v"
  echo "  or: https://github.com/zachjs/sv2v/releases"
  exit 1
}

PKG="$ROOT/rtl/core/gpu_pkg.sv"

# Modules that import gpu_pkg -- package must come first in the sv2v call
pkg_modules=(
  "$ROOT/rtl/core/alu.sv"
  "$ROOT/rtl/core/fpu.sv"
  "$ROOT/rtl/core/register_file.sv"
  "$ROOT/rtl/core/simd_lane.sv"
  "$ROOT/rtl/core/simd_engine.sv"
  "$ROOT/rtl/core/warp_scheduler.sv"
  "$ROOT/rtl/core/instruction_fetch.sv"
  "$ROOT/rtl/core/command_processor.sv"
  "$ROOT/rtl/memory/shared_memory.sv"
  "$ROOT/rtl/memory/global_memory.sv"
  "$ROOT/rtl/memory/texture_cache.sv"
  "$ROOT/rtl/pipeline/fragment_shader.sv"
  "$ROOT/rtl/display/framebuffer.sv"
  "$ROOT/rtl/raytracing/ray_triangle_intersect.sv"
  "$ROOT/rtl/tensor/tensor_core.sv"
  "$ROOT/rtl/top/gpu_top.sv"
)

# Modules with no gpu_pkg import
standalone_modules=(
  "$ROOT/rtl/pipeline/vertex_shader.sv"
  "$ROOT/rtl/rasterizer/primitive_assembly.sv"
  "$ROOT/rtl/rasterizer/rasterizer.sv"
  "$ROOT/rtl/display/vga_controller.sv"
)

echo "=== Converting pkg-dependent modules ==="
for src in "${pkg_modules[@]}"; do
  base=$(basename "$src" .sv)
  echo "  $base"
  sv2v "$PKG" "$src" -w "$OUT/${base}.v"
done

echo "=== Converting standalone modules ==="
for src in "${standalone_modules[@]}"; do
  base=$(basename "$src" .sv)
  echo "  $base"
  sv2v "$src" -w "$OUT/${base}.v"
done

# gpu_pkg itself (converted standalone, used as reference)
echo "  gpu_pkg"
sv2v "$PKG" -w "$OUT/gpu_pkg.v"

echo ""
echo "Done. Verilog files written to: $OUT"
echo "File count: $(ls "$OUT"/*.v | wc -l)"
