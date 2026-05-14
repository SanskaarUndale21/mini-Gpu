#!/usr/bin/env bash
# Copy RTL Verilog files to build/verilog/ for OpenLane consumption.
# The codebase is already Verilog 2001 -- no sv2v conversion needed.
# Usage: bash scripts/sv2v_convert.sh
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/verilog"
mkdir -p "$OUT"

RTL="$ROOT/rtl"

modules=(
  "$RTL/core/alu.v"
  "$RTL/core/fpu.v"
  "$RTL/core/register_file.v"
  "$RTL/core/simd_lane.v"
  "$RTL/core/simd_engine.v"
  "$RTL/core/warp_scheduler.v"
  "$RTL/core/instruction_fetch.v"
  "$RTL/core/command_processor.v"
  "$RTL/memory/shared_memory.v"
  "$RTL/memory/global_memory.v"
  "$RTL/memory/texture_cache.v"
  "$RTL/pipeline/vertex_shader.v"
  "$RTL/pipeline/fragment_shader.v"
  "$RTL/rasterizer/primitive_assembly.v"
  "$RTL/rasterizer/rasterizer.v"
  "$RTL/display/framebuffer.v"
  "$RTL/display/vga_controller.v"
  "$RTL/raytracing/ray_triangle_intersect.v"
  "$RTL/tensor/tensor_core.v"
  "$RTL/top/gpu_top.v"
)

echo "=== Copying RTL to $OUT ==="
for src in "${modules[@]}"; do
  base=$(basename "$src")
  echo "  $base"
  cp "$src" "$OUT/$base"
done

# gpu_defs.vh must be present alongside modules that include it
cp "$RTL/core/gpu_defs.vh" "$OUT/gpu_defs.vh"

echo ""
echo "Done. Files written to: $OUT"
echo "File count: $(ls "$OUT"/*.v | wc -l)"
