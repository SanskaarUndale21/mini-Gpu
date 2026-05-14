# Mini-GPU Architecture

## Overview

Mini-GPU is a 32-wide SIMD GPU implementing a full graphics and compute pipeline in synthesizable SystemVerilog. It covers vertex processing, rasterization, fragment shading, display output, ray tracing, and INT8 tensor operations.

```
                    +------------------+
  Host commands --> | Command Processor | (64-deep FIFO)
                    +--------+---------+
                             |
          +------------------+------------------+
          |                  |                  |
   +------+------+   +-------+------+   +-------+------+
   | Instruction |   | Warp         |   | Vertex       |
   | Fetch       |   | Scheduler    |   | Shader       |
   | (4K IMEM)   |   | (8 warps)    |   | (MVP + persp)|
   +------+------+   +-------+------+   +-------+------+
          |                  |                  |
   +------+------------------+------+   +-------+------+
   |         SIMD Engine (32 lanes)  |   | Primitive    |
   |  [ALU] [FPU] [RF] [Lanes 0-31] |   | Assembly     |
   +------+------------------+------+   +-------+------+
          |                  |                  |
   +------+------+   +-------+------+   +-------+------+
   | Shared Mem  |   | Global Mem   |   | Rasterizer   |
   | 32KB / 32   |   | 1MB BRAM +   |   | (scanline,   |
   | banks       |   | 16KB L1      |   | barycentric) |
   +-------------+   +--------------+   +-------+------+
                                                |
                                       +--------+------+
                                       | Texture Cache |
                                       | 256x256 RGB   |
                                       | bilinear      |
                                       +--------+------+
                                                |
                                       +--------+------+
                                       | Fragment      |
                                       | Shader (Phong)|
                                       +--------+------+
                                                |
                                       +--------+------+
                                       | Framebuffer   |
                                       | 640x480 dbl   |
                                       | buffered, Z   |
                                       +--------+------+
                                                |
                                       +--------+------+
                                       | VGA Controller|
                                       | 640x480 @60Hz |
                                       +---------------+

   Separate acceleration units:
   +-------------------+   +------------------+
   | Ray-Triangle      |   | Tensor Core      |
   | Intersect         |   | 4x4 INT8 systolic|
   | Moller-Trumbore   |   | D = AxB + C      |
   | 12-stage pipeline |   |                  |
   +-------------------+   +------------------+
```

## Compute Subsystem

### Warp Model

- 8 warps, 32 threads per warp (256 total threads)
- SIMT execution: all active threads in a warp execute the same instruction
- Thread mask (32-bit) controls which lanes are active (predication / divergence)
- Round-robin warp selection with stall bypass

### SIMD Engine

The engine dispatches one instruction per cycle to all 32 lanes simultaneously.

- Register file: 32 registers x 32 threads x 32-bit per lane
- ALU: 11 integer ops (ADD, SUB, MUL, AND, OR, XOR, SHL, SHR, SAR, CMP, NOT)
- FPU: 6 floating-point ops (FADD, FSUB, FMUL, FSQRT, FABS, FNEG), 4-stage pipeline
- Writeback: serialized through 32-cycle arbitration (one lane per cycle)

### Memory Hierarchy

| Level       | Size     | Latency    | Notes                          |
|-------------|----------|------------|--------------------------------|
| Registers   | 32x32x4B | 0 cycles   | Per-lane RF                    |
| Shared mem  | 32KB     | 1 cycle    | 32 banks, conflict detection   |
| L1 cache    | 16KB     | 1 cycle hit| 4-way set-assoc, 256 sets      |
| Global mem  | 1MB      | 16+ cycles | BRAM, cache-line fill on miss  |

Cache line: 16 words (64 bytes). Write-through policy. LRU replacement (pseudo-LRU counter).

## Graphics Pipeline

### Vertex Shader

4-stage fixed-function pipeline:
1. Input latch
2. Partial MVP multiply (first 2 terms of each row)
3. Complete MVP multiply + Q15.16 shift
4. Perspective divide + viewport transform

Matrix layout: row-major, `mvp[row*4 + col]`. Output: screen-space `(sx, sy)` as 16-bit integers, plus `z` and `w_inv` in Q15.16.

### Primitive Assembly

Accepts 3 vertices from vertex shader. Computes backface flag via cross-product Z component:

```
cross_z = (x1-x0)*(y2-y0) - (y1-y0)*(x2-x0)
backface = cross_z <= 0  (right-hand screen space)
```

### Rasterizer

Scanline traversal over axis-aligned bounding box of triangle. Pixel inclusion tested via three edge functions (barycentric weights w0, w1, w2):

```
E(p, a, b) = (px-ax)*(by-ay) - (py-ay)*(bx-ax)
```

Accepts both CW and CCW winding by checking sign of `area`. Attributes (z, u, v) are perspective-correct interpolated:

```
attr = (a0*w0 + a1*w1 + a2*w2) / area
```

State machine: R_IDLE -> R_SETUP (1 cycle) -> R_SCAN (one cycle per pixel in BB).

### Texture Cache

- 256x256 texels, RGB888 (24-bit)
- UV in Q16.16 fixed-point (integer part = texel index, fractional = sub-texel)
- Bilinear filtering: 2x2 neighborhood fetch in stage 1, weighted blend in stage 2
- Wrapping: modulo TEX_WIDTH / TEX_HEIGHT
- CPU can write texels via `tex_wr_en / tex_wr_addr / tex_wr_data`

### Fragment Shader

Phong lighting model (simplified, per-fragment):

```
diffuse = max(0, dot(N, L))   -- N = (0,0,1) simplified
color   = ambient + diffuse * light_color
output  = clamp(color * tex_color, 0, 255)
```

Inputs: interpolated UV, Z; outputs 24-bit RGB.

### Framebuffer

- 640x480 pixels, RGB888 + 32-bit Z
- Double-buffered: back buffer receives writes, front buffer drives VGA scanout
- Z-test: write only if incoming Z < stored Z
- Clear: state machine fills all pixels with background color + max Z in O(WxH) cycles
- Buffer swap triggered by CMD_SWAP_BUFFERS

### VGA Controller

- 640x480 @ 60Hz, 25 MHz pixel clock
- Horizontal: 640 active + 16 FP + 96 sync + 48 BP = 800 total
- Vertical: 480 active + 10 FP + 2 sync + 33 BP = 525 total
- Active pixel reads directly from framebuffer front buffer

## Ray Tracing Unit

Moller-Trumbore algorithm in Q15.16 fixed-point, fully pipelined 12 stages:

1. Edge vectors E1, E2
2. h = ray_dir x E2
3. det = dot(E1, h)
4. f = 1/det
5. s = ray_orig - v0
6. u = dot(s, h) * f
7. q = s x E1
8. v = dot(ray_dir, q) * f
9. t = dot(E2, q) * f
10. Range checks (u, v, u+v in [0,1], t > 0)
11-12. Output latch and valid propagation

Throughput: 1 ray-triangle test per cycle (after 12-cycle latency).

## Tensor Core

4x4 systolic array for INT8 matrix multiply-accumulate: `D = A x B + C`.

- A, B: 4x4 INT8 matrices (streamed row by column)
- C: 4x4 INT32 accumulator bias
- D: 4x4 INT32 result
- K-dimension loop: 4 cycles (one per column of A / row of B)
- Output valid after K cycles from last input

## Clock Domains

All RTL uses a single clock (`clk`) and active-low reset (`rst_n`). VGA pixel clock is assumed to be derived externally (25 MHz) and is out of scope for this design; the VGA controller is driven at system clock and expects the appropriate timing parameters.

## FPGA Resource Estimates

Targeting Xilinx Artix-7 (xc7a100t):

| Module          | LUTs (est.) | FFs (est.) | BRAM (est.) |
|-----------------|-------------|------------|-------------|
| SIMD Engine x8  | ~12,000     | ~8,000     | 0           |
| Global Memory   | ~500        | ~200       | 8 (1MB)     |
| Shared Memory   | ~200        | ~100       | 4 (32KB)    |
| Texture Cache   | ~300        | ~150       | 2 (192KB)   |
| Framebuffer     | ~200        | ~100       | 16 (614KB)  |
| Rasterizer      | ~800        | ~400       | 0           |
| Vertex Shader   | ~600        | ~300       | 0           |
| Ray Intersect   | ~2,000      | ~1,500     | 0           |
| Tensor Core     | ~400        | ~300       | 0           |
| **Total est.**  | **~17,000** | **~11,000**| **~30**     |

Artix-7 xc7a100t has 63,400 LUTs, 126,800 FFs, 135 BRAMs -- fits with margin.
