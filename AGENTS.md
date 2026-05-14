# AI Agent Guidelines for Mini-GPU

Guidelines for AI agents (automated coding assistants, LLM-based tools) working on this repository.

## Repository overview

Mini-GPU is a complete GPU architecture implemented in SystemVerilog. It targets FPGAs and academic study of GPU internals. The design covers compute, rasterization, texturing, display output, ray tracing, and tensor acceleration in roughly 5000 lines of RTL.

Key directories:
```
rtl/core/          - ALU, FPU, register file, SIMD engine (32 lanes), warp scheduler
rtl/pipeline/      - Vertex shader, fragment shader
rtl/rasterizer/    - Primitive assembly, scanline rasterizer
rtl/memory/        - Shared memory, global memory (L1 cache), texture cache
rtl/display/       - Framebuffer, VGA controller
rtl/raytracing/    - Moller-Trumbore ray-triangle intersection
rtl/tensor/        - 4x4 INT8 systolic tensor core
rtl/top/           - gpu_top.sv integrates everything
tb/                - Verilator testbenches (one per subsystem)
sim/               - functional_sim.py (136-test Python suite), run scripts
docs/              - Architecture and ISA reference
```

## Non-negotiable rules

- **Never break synthesis**: all RTL must be synthesizable. No `#delay` in RTL, no `initial` in RTL modules, no dynamic arrays, no string types.
- **Verilator clean**: run `verilator --lint-only -Wall` before proposing any RTL change. Fix all new warnings.
- **Preserve the ISA**: opcodes in `gpu_pkg.sv` are the architectural contract. Do not renumber or remove opcodes; only append.
- **No breaking changes to module ports** without updating every instantiation site and the corresponding testbench.
- **No magic numbers**: use the package parameters (`WARP_SIZE`, `NUM_WARPS`, `NUM_REGS`, `FB_WIDTH`, `FB_HEIGHT`, `ADDR_WIDTH`).

## Fixed-point arithmetic

All vertex and ray math uses Q15.16 fixed-point (1 sign bit, 15 integer bits, 16 fractional bits). A value of `1.0` is represented as `32'h00010000`. Division is implemented as `(num <<< 16) / den`. Agents must not introduce floating-point in RTL.

## State machine conventions

Every FSM uses `typedef enum logic [N:0]` with named states. The reset state must be `*_IDLE`. Do not use integer-encoded states without `typedef enum`.

## Testing requirements

Any change must be verified by:
1. `bash sim/run_all.sh` (Verilator compile + simulate, zero failures)
2. `python3 sim/functional_sim.py` (136 tests, all pass)

If a test fails after your change, fix the root cause. Do not disable or skip tests.

## What agents should NOT do

- Do not modify `gpu_pkg.sv` opcode encodings without a corresponding ISA_REFERENCE.md update
- Do not add third-party IP or vendored HDL without explicit approval
- Do not commit generated files (`obj_dir/`, `*.vcd`, `*.log`)
- Do not introduce per-lane memory interfaces to global memory (only the SIMD engine arbitrates)
- Do not add `$display` or `$monitor` calls to synthesizable RTL modules

## Suggested workflow for agents

1. Read `rtl/core/gpu_pkg.sv` first to understand shared types and parameters.
2. Understand the subsystem you are modifying by reading both the RTL and its testbench.
3. Make the minimal change needed.
4. Run lint and simulation.
5. Update `CHANGELOG.md` under `[Unreleased]`.
6. Commit with a clear message describing what changed.
