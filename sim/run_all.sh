#!/usr/bin/env bash
# Run all testbenches with Verilator
# Usage: ./sim/run_all.sh [test_name]
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RTL="$ROOT/rtl"
TB="$ROOT/tb"
OUT="$ROOT/sim/out"
mkdir -p "$OUT"

PKG="$RTL/core/gpu_pkg.sv"

run_tb() {
  local name="$1"
  local top="$2"
  local srcs="${@:3}"
  local build="$OUT/$name"
  mkdir -p "$build"
  echo "=== Building $name ==="
  verilator --binary --timing -sv \
    +incdir+"$RTL/core" \
    -Wno-MULTIDRIVEN -Wno-LATCH -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
    --top "$top" \
    --Mdir "$build" \
    -o "$name" \
    $srcs 2>&1 | tail -20
  echo "=== Running $name ==="
  "$build/$name" 2>&1 | tee "$build/results.txt"
  echo ""
}

# ---- Core tests ----
run_tb tb_alu tb_alu \
  "$PKG" \
  "$RTL/core/alu.sv" \
  "$TB/core/tb_alu.sv"

run_tb tb_simd_engine tb_simd_engine \
  "$PKG" \
  "$RTL/core/alu.sv" \
  "$RTL/core/fpu.sv" \
  "$RTL/core/register_file.sv" \
  "$RTL/core/simd_lane.sv" \
  "$RTL/core/simd_engine.sv" \
  "$TB/core/tb_simd_engine.sv"

run_tb tb_warp_scheduler tb_warp_scheduler \
  "$PKG" \
  "$RTL/core/warp_scheduler.sv" \
  "$TB/core/tb_warp_scheduler.sv"

# ---- Pipeline tests ----
run_tb tb_rasterizer tb_rasterizer \
  "$RTL/rasterizer/rasterizer.sv" \
  "$TB/pipeline/tb_rasterizer.sv"

# ---- System test ----
run_tb tb_gpu_top tb_gpu_top \
  "$PKG" \
  "$RTL/core/alu.sv" \
  "$RTL/core/fpu.sv" \
  "$RTL/core/register_file.sv" \
  "$RTL/core/simd_lane.sv" \
  "$RTL/core/simd_engine.sv" \
  "$RTL/core/warp_scheduler.sv" \
  "$RTL/core/instruction_fetch.sv" \
  "$RTL/core/command_processor.sv" \
  "$RTL/memory/shared_memory.sv" \
  "$RTL/memory/global_memory.sv" \
  "$RTL/memory/texture_cache.sv" \
  "$RTL/pipeline/vertex_shader.sv" \
  "$RTL/rasterizer/primitive_assembly.sv" \
  "$RTL/rasterizer/rasterizer.sv" \
  "$RTL/pipeline/fragment_shader.sv" \
  "$RTL/display/framebuffer.sv" \
  "$RTL/display/vga_controller.sv" \
  "$RTL/top/gpu_top.sv" \
  "$TB/system/tb_gpu_top.sv"

echo "=== ALL TESTS COMPLETE ==="
