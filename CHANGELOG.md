# Changelog

All notable changes to this project are documented here.

## [1.0.0] - 2026-05-14

### Added
- ALU: 11 operations, full flag output (zero, negative, overflow, carry)
- FPU: IEEE 754 single-precision, 4-stage pipeline (ADD, SUB, MUL, SQRT, ABS, NEG, CMP)
- Register file: 32 regs x 32 threads x 32-bit, async read, sync write
- SIMD engine: 32-wide warp execution, writeback serializer, mem/tex arbitration
- SIMD lane: per-lane ALU/FPU dispatch, memory and texture request generation
- Warp scheduler: 8-warp round-robin, IDLE/READY/RUNNING/STALLED states
- Instruction fetch: 4K IMEM, branch redirect, NOP default
- Command processor: 64-deep FIFO, DRAW/COMPUTE/DMA/SET_STATE/IRQ/SWAP opcodes
- Shared memory: 32KB, 32 banks, bank conflict detection
- Global memory: 1MB BRAM + 16KB 4-way set-associative L1 cache, write-through
- Texture cache: 256x256 RGB888, bilinear filtering, 2-stage pipeline
- Vertex shader: 4x4 MVP matrix multiply (Q15.16), perspective divide, viewport transform
- Primitive assembly: backface culling via cross-product Z
- Rasterizer: scanline traversal, barycentric weights, attribute interpolation
- Fragment shader: Phong lighting (ambient + diffuse), texture modulation
- Framebuffer: 640x480, double-buffered, Z-test, clear state machine
- VGA controller: 640x480@60Hz timing, sync pulse generation
- Ray-triangle intersect: Moller-Trumbore, Q15.16, 12-stage pipeline
- Tensor core: 4x4 INT8 systolic array, D = A x B + C
- GPU top: full integration of all subsystems
- Python functional sim: 136-test suite covering all modules
- Verilator RTL sim: tb_alu (20/20), tb_warp_scheduler (3/3), tb_gpu_top (8/8)
