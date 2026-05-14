#!/usr/bin/env bash
# Run all testbenches with Verilator
# Usage: ./sim/run_all.sh [test_name]
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RTL="$ROOT/rtl"
TB="$ROOT/tb"
OUT="$ROOT/sim/out"
mkdir -p "$OUT"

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
  "$RTL/core/alu.v" \
  "$TB/core/tb_alu.sv"

run_tb tb_simd_engine tb_simd_engine \
  "$RTL/core/alu.v" \
  "$RTL/core/fpu.v" \
  "$RTL/core/register_file.v" \
  "$RTL/core/simd_lane.v" \
  "$RTL/core/simd_engine.v" \
  "$TB/core/tb_simd_engine.sv"

run_tb tb_warp_scheduler tb_warp_scheduler \
  "$RTL/core/warp_scheduler.v" \
  "$TB/core/tb_warp_scheduler.sv"

# ---- Pipeline tests ----
run_tb tb_rasterizer tb_rasterizer \
  "$RTL/rasterizer/rasterizer.v" \
  "$TB/pipeline/tb_rasterizer.sv"

# ---- System test ----
run_tb tb_gpu_top tb_gpu_top \
  "$RTL/core/alu.v" \
  "$RTL/core/fpu.v" \
  "$RTL/core/register_file.v" \
  "$RTL/core/simd_lane.v" \
  "$RTL/core/simd_engine.v" \
  "$RTL/core/warp_scheduler.v" \
  "$RTL/core/instruction_fetch.v" \
  "$RTL/core/command_processor.v" \
  "$RTL/memory/shared_memory.v" \
  "$RTL/memory/global_memory.v" \
  "$RTL/memory/texture_cache.v" \
  "$RTL/pipeline/vertex_shader.v" \
  "$RTL/rasterizer/primitive_assembly.v" \
  "$RTL/rasterizer/rasterizer.v" \
  "$RTL/pipeline/fragment_shader.v" \
  "$RTL/display/framebuffer.v" \
  "$RTL/display/vga_controller.v" \
  "$RTL/top/gpu_top.v" \
  "$TB/system/tb_gpu_top.sv"

echo "=== ALL TESTS COMPLETE ==="
