# Mini-GPU Project Context

Custom GPU architecture in SystemVerilog. ~5000 lines RTL, 32-wide SIMD, 8 warps, rasterization pipeline, VGA output, ray tracing, tensor core.

## Repo layout

```
rtl/core/          gpu_pkg.sv, alu, fpu, register_file, simd_lane, simd_engine, warp_scheduler, instruction_fetch, command_processor
rtl/pipeline/      vertex_shader, fragment_shader
rtl/rasterizer/    primitive_assembly, rasterizer
rtl/memory/        shared_memory, global_memory, texture_cache
rtl/display/       framebuffer, vga_controller
rtl/raytracing/    ray_triangle_intersect
rtl/tensor/        tensor_core
rtl/top/           gpu_top
tb/                Verilator testbenches
sim/               functional_sim.py (Python), run_all.sh, run_all.ps1
docs/              Architecture and ISA docs
```

## Key parameters (gpu_pkg.sv)

| Parameter   | Value |
|-------------|-------|
| WARP_SIZE   | 32    |
| NUM_WARPS   | 8     |
| NUM_REGS    | 32    |
| FB_WIDTH    | 640   |
| FB_HEIGHT   | 480   |
| ADDR_WIDTH  | 20    |

## Fixed-point format

Q15.16 throughout vertex math and ray tracing. `1.0 = 32'h00010000`. Division: `(num <<< 16) / den`.

## Simulation commands

```bash
# Full Verilator RTL sim (WSL/Linux)
bash sim/run_all.sh

# Python functional sim
python3 sim/functional_sim.py

# Windows PowerShell
pwsh sim/run_all.ps1
```

## RTL coding rules

- Synthesizable only: no `#delay`, no `initial` in RTL, no dynamic arrays
- Verilator -Wall clean: no new warnings
- All local variables declared at module scope (not inside always blocks)
- FSM: `typedef enum logic` with named states, reset state is `*_IDLE`
- No magic numbers: use package parameters
- Signal width always explicit

## Common pitfalls

- `inside` is a reserved SV keyword: use `pix_inside` or similar
- Expression part-selects illegal: assign to temp wire first, then slice
- `break` not allowed in `always_comb` for loops
- `$bitstobits`, `$rtoi` do not exist in SV
- Non-blocking `<=` in `initial` blocks triggers Verilator INITIALDLY

## ISA

64 opcodes in `opcode_t` enum. Instruction format: `{opcode[5:0], rd[4:0], rs1[4:0], rs2[4:0], imm[10:0]}`. Do not renumber existing opcodes; only append.

## Commit conventions

- No "co-authored by" footers
- Message format: `<verb> <what>` (e.g., `add tensor core INT8 accumulator`, `fix rasterizer backface sign check`)
- Never commit `obj_dir/`, `*.vcd`, `*.log`, `.claude/`
