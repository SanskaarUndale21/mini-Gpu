# Mini-GPU ISA Reference

## Instruction Format

All instructions are 32 bits wide:

```
[31:26] opcode  (6 bits)
[25:21] rd      (5 bits) -- destination register
[20:16] rs1     (5 bits) -- source register 1
[15:11] rs2     (5 bits) -- source register 2
[10:0]  imm     (11 bits, sign-extended to 32 bits)
```

Register r0 is hardwired to zero. Writes to r0 are discarded.

## Opcode Table

### Integer ALU

| Opcode | Encoding | Operation                        | Notes                     |
|--------|----------|----------------------------------|---------------------------|
| ADD    | 6'h00    | rd = rs1 + rs2                   | wraps on overflow         |
| SUB    | 6'h01    | rd = rs1 - rs2                   |                           |
| MUL    | 6'h02    | rd = rs1 * rs2 [31:0]            | lower 32 bits             |
| AND    | 6'h03    | rd = rs1 & rs2                   |                           |
| OR     | 6'h04    | rd = rs1 \| rs2                  |                           |
| XOR    | 6'h05    | rd = rs1 ^ rs2                   |                           |
| SHL    | 6'h06    | rd = rs1 << rs2[4:0]             | logical shift left        |
| SHR    | 6'h07    | rd = rs1 >> rs2[4:0]             | logical shift right       |
| SAR    | 6'h08    | rd = rs1 >>> rs2[4:0]            | arithmetic shift right    |
| CMP    | 6'h09    | rd = {eq, lt, gt}                | 3-bit compare flags       |
| NOT    | 6'h0A    | rd = ~rs1                        | bitwise NOT               |

### Immediate ALU

| Opcode | Encoding | Operation                        |
|--------|----------|----------------------------------|
| ADDI   | 6'h0B    | rd = rs1 + sign_ext(imm)         |
| ANDI   | 6'h0C    | rd = rs1 & sign_ext(imm)         |
| ORI    | 6'h0D    | rd = rs1 \| sign_ext(imm)        |
| XORI   | 6'h0E    | rd = rs1 ^ sign_ext(imm)         |
| LUI    | 6'h0F    | rd = imm << 16                   |

### Floating-Point

| Opcode | Encoding | Operation                        | Notes                     |
|--------|----------|----------------------------------|---------------------------|
| FADD   | 6'h10    | rd = rs1 + rs2 (fp32)            | 4-cycle latency           |
| FSUB   | 6'h11    | rd = rs1 - rs2 (fp32)            |                           |
| FMUL   | 6'h12    | rd = rs1 * rs2 (fp32)            |                           |
| FSQRT  | 6'h13    | rd = sqrt(rs1) (fp32)            | approximation             |
| FABS   | 6'h14    | rd = \|rs1\| (fp32)              | bit 31 clear              |
| FNEG   | 6'h15    | rd = -rs1 (fp32)                 | bit 31 flip               |
| FCMP   | 6'h16    | rd = {eq, lt, gt} (fp32)         |                           |
| I2F    | 6'h17    | rd = float(rs1)                  | INT32 to fp32             |
| F2I    | 6'h18    | rd = int(rs1)                    | fp32 to INT32, truncate   |

### Memory

| Opcode | Encoding | Operation                        | Notes                     |
|--------|----------|----------------------------------|---------------------------|
| LD     | 6'h19    | rd = mem[rs1 + imm]              | 32-bit load, global mem   |
| ST     | 6'h1A    | mem[rs1 + imm] = rs2             | 32-bit store              |
| LDS    | 6'h1B    | rd = shmem[rs1 + imm]            | shared memory load        |
| STS    | 6'h1C    | shmem[rs1 + imm] = rs2           | shared memory store       |
| LDTEX  | 6'h1D    | rd = tex_sample(rs1, rs2)        | rs1=U, rs2=V (Q16.16)     |

### Control Flow

| Opcode | Encoding | Operation                        | Notes                     |
|--------|----------|----------------------------------|---------------------------|
| BEQ    | 6'h1E    | if rs1==rs2: PC += imm           | branch equal              |
| BNE    | 6'h1F    | if rs1!=rs2: PC += imm           |                           |
| BLT    | 6'h20    | if rs1<rs2:  PC += imm           | signed                    |
| BGE    | 6'h21    | if rs1>=rs2: PC += imm           | signed                    |
| JMP    | 6'h22    | PC = rs1 + imm                   | indirect jump             |
| CALL   | 6'h23    | rd = PC+1; PC = rs1 + imm        | link register convention  |
| RET    | 6'h24    | PC = rs1                         |                           |

### Synchronization

| Opcode | Encoding | Operation                        |
|--------|----------|----------------------------------|
| BARRIER| 6'h25    | warp barrier synchronization     |
| FENCE  | 6'h26    | memory fence                     |

### Vector/SIMD

| Opcode | Encoding | Operation                        | Notes                     |
|--------|----------|----------------------------------|---------------------------|
| VADD   | 6'h27    | rd[lane] = rs1[lane] + rs2[lane] | per-lane (same as ADD with mask) |
| VSUB   | 6'h28    | rd[lane] = rs1[lane] - rs2[lane] |                           |
| VMUL   | 6'h29    | rd[lane] = rs1[lane] * rs2[lane] |                           |
| VDOT   | 6'h2A    | rd = sum(rs1[i]*rs2[i])          | horizontal reduce         |
| VMAX   | 6'h2B    | rd[lane] = max(rs1[lane], rs2[lane]) |                       |
| VMIN   | 6'h2C    | rd[lane] = min(rs1[lane], rs2[lane]) |                       |

### Ray Tracing

| Opcode | Encoding | Operation                        |
|--------|----------|----------------------------------|
| RTINIT | 6'h2D    | initialize ray (origin + dir)    |
| RTTEST | 6'h2E    | test ray vs triangle             |
| RTHIT  | 6'h2F    | rd = 1 if last RTTEST hit        |
| RTT    | 6'h30    | rd = intersection t              |
| RTUVW  | 6'h31    | rd = barycentric coords          |

### Tensor

| Opcode | Encoding | Operation                        |
|--------|----------|----------------------------------|
| TMMA   | 6'h32    | 4x4 INT8 matrix multiply-acc     |
| TLOAD  | 6'h33    | load tile to tensor register     |
| TSTORE | 6'h34    | store tensor result to memory    |

### Special

| Opcode | Encoding | Operation                        |
|--------|----------|----------------------------------|
| NOP    | 6'h3F    | no operation                     |

## Register Conventions

| Register | ABI Name | Purpose                  |
|----------|----------|--------------------------|
| r0       | zero     | hardwired zero           |
| r1       | ra       | return address           |
| r2       | sp       | stack pointer            |
| r3-r7    | a0-a4    | function arguments       |
| r8-r15   | t0-t7    | temporaries              |
| r16-r23  | s0-s7    | saved registers          |
| r24-r31  | v0-v7    | return values / scratch  |

## Thread Mask

Each warp carries a 32-bit `thread_mask`. A lane is active when its bit is set. Divergence is handled by the scheduler splitting the mask and re-running both paths (future extension; current implementation uses static mask from CMD_COMPUTE).

## Command Processor Opcodes

Host-side commands pushed to GPU FIFO (64 entries):

| CMD             | Encoding | Payload                              |
|-----------------|----------|--------------------------------------|
| CMD_NOP         | 4'h0     | --                                   |
| CMD_DRAW        | 4'h1     | vertex buffer addr, index count      |
| CMD_COMPUTE     | 4'h2     | IMEM addr, thread mask, warp count   |
| CMD_DMA         | 4'h3     | src addr, dst addr, length           |
| CMD_SET_STATE   | 4'h4     | state reg index, value               |
| CMD_IRQ         | 4'h5     | IRQ reason code                      |
| CMD_SWAP_BUFFERS| 4'h6     | triggers front/back flip             |

## Fixed-Point Convention

Vertex shader, ray tracing, and perspective math use Q15.16:

```
Representation: [sign][15-bit integer].[16-bit fraction]
1.0  = 32'h0001_0000
-1.0 = 32'hFFFF_0000
0.5  = 32'h0000_8000
Multiply: (a * b) >> 16
Divide:   (a << 16) / b
```
