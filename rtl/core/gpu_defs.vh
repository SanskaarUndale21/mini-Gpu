`ifndef GPU_DEFS_VH
`define GPU_DEFS_VH

// Architecture parameters
`define WARP_SIZE    32
`define NUM_WARPS    8
`define NUM_REGS     32
`define REG_WIDTH    32
`define ADDR_WIDTH   20
`define FB_WIDTH     640
`define FB_HEIGHT    480
`define COLOR_BITS   24

// Opcodes (6-bit)
`define OP_ADD       6'h00
`define OP_SUB       6'h01
`define OP_MUL       6'h02
`define OP_DIV       6'h03
`define OP_AND       6'h04
`define OP_OR        6'h05
`define OP_XOR       6'h06
`define OP_SHL       6'h07
`define OP_SHR       6'h08
`define OP_NOT       6'h09
`define OP_FADD      6'h0A
`define OP_FSUB      6'h0B
`define OP_FMUL      6'h0C
`define OP_FDIV      6'h0D
`define OP_FABS      6'h0E
`define OP_FNEG      6'h0F
`define OP_FSQRT     6'h10
`define OP_VADD      6'h11
`define OP_VMUL      6'h12
`define OP_VDOT      6'h13
`define OP_VCROSS    6'h14
`define OP_VNORM     6'h15
`define OP_LOAD      6'h16
`define OP_STORE     6'h17
`define OP_LSHR      6'h18
`define OP_SSHR      6'h19
`define OP_TEX2D     6'h1A
`define OP_TEXF      6'h1B
`define OP_JMP       6'h1C
`define OP_BEQ       6'h1D
`define OP_BNE       6'h1E
`define OP_BLT       6'h1F
`define OP_BGT       6'h20
`define OP_CALL      6'h21
`define OP_RET       6'h22
`define OP_SYNC      6'h23
`define OP_WARP_X    6'h24
`define OP_LDIMM     6'h25
`define OP_MOV       6'h26
`define OP_RAY_ISECT 6'h27
`define OP_BVH_TRAV  6'h28
`define OP_MATMUL    6'h29
`define OP_TMAC      6'h2A
`define OP_CMP       6'h2B
`define OP_FCMP      6'h2C
`define OP_I2F       6'h2D
`define OP_F2I       6'h2E
`define OP_NOP       6'h3F

// ALU op select (4-bit)
`define ALU_ADD   4'h0
`define ALU_SUB   4'h1
`define ALU_MUL   4'h2
`define ALU_DIV   4'h3
`define ALU_AND   4'h4
`define ALU_OR    4'h5
`define ALU_XOR   4'h6
`define ALU_SHL   4'h7
`define ALU_SHR   4'h8
`define ALU_NOT   4'h9
`define ALU_CMP   4'hA
`define ALU_PASS  4'hB

// FPU op select (3-bit)
`define FPU_ADD   3'h0
`define FPU_SUB   3'h1
`define FPU_MUL   3'h2
`define FPU_DIV   3'h3
`define FPU_SQRT  3'h4
`define FPU_ABS   3'h5
`define FPU_NEG   3'h6
`define FPU_CMP   3'h7

// Warp state (2-bit)
`define WARP_IDLE    2'h0
`define WARP_READY   2'h1
`define WARP_RUNNING 2'h2
`define WARP_STALLED 2'h3

// Instruction field extraction macros
// Format: [31:26]=opcode [25:21]=rd [20:16]=rs1 [15:11]=rs2 [10:0]=imm
`define INSTR_OP(i)  i[31:26]
`define INSTR_RD(i)  i[25:21]
`define INSTR_RS1(i) i[20:16]
`define INSTR_RS2(i) i[15:11]
`define INSTR_IMM(i) i[10:0]

`endif
