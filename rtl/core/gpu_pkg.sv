// GPU global package - types, opcodes, parameters
package gpu_pkg;

  // ---- Architecture parameters ----
  parameter int WARP_SIZE      = 32;   // threads per warp
  parameter int NUM_WARPS      = 8;    // concurrent warps
  parameter int NUM_REGS       = 32;   // registers per thread
  parameter int REG_WIDTH      = 32;   // register width bits
  parameter int ADDR_WIDTH     = 20;   // GPU address bus width
  parameter int NUM_SMs        = 4;    // streaming multiprocessors
  parameter int SHARED_MEM_KB  = 32;   // shared mem per SM (KB)

  // ---- Display parameters ----
  parameter int FB_WIDTH       = 640;
  parameter int FB_HEIGHT      = 480;
  parameter int COLOR_BITS     = 24;   // RGB888

  // ---- ISA opcodes [5:0] ----
  typedef enum logic [5:0] {
    // Integer arithmetic
    OP_ADD     = 6'h00,
    OP_SUB     = 6'h01,
    OP_MUL     = 6'h02,
    OP_DIV     = 6'h03,
    OP_AND     = 6'h04,
    OP_OR      = 6'h05,
    OP_XOR     = 6'h06,
    OP_SHL     = 6'h07,
    OP_SHR     = 6'h08,
    OP_NOT     = 6'h09,
    // Floating-point arithmetic
    OP_FADD    = 6'h0A,
    OP_FSUB    = 6'h0B,
    OP_FMUL    = 6'h0C,
    OP_FDIV    = 6'h0D,
    OP_FABS    = 6'h0E,
    OP_FNEG    = 6'h0F,
    OP_FSQRT   = 6'h10,
    // Vector ops (4-component SIMD)
    OP_VADD    = 6'h11,
    OP_VMUL    = 6'h12,
    OP_VDOT    = 6'h13,
    OP_VCROSS  = 6'h14,
    OP_VNORM   = 6'h15,
    // Memory ops
    OP_LOAD    = 6'h16,
    OP_STORE   = 6'h17,
    OP_LSHR    = 6'h18,  // shared mem load
    OP_SSHR    = 6'h19,  // shared mem store
    // Texture ops
    OP_TEX2D   = 6'h1A,
    OP_TEXF    = 6'h1B,  // texture fetch with filter
    // Control flow
    OP_JMP     = 6'h1C,
    OP_BEQ     = 6'h1D,
    OP_BNE     = 6'h1E,
    OP_BLT     = 6'h1F,
    OP_BGT     = 6'h20,
    OP_CALL    = 6'h21,
    OP_RET     = 6'h22,
    // GPU-specific
    OP_SYNC    = 6'h23,  // barrier sync
    OP_WARP_X  = 6'h24,  // warp exit
    OP_LDIMM   = 6'h25,  // load immediate
    OP_MOV     = 6'h26,
    // Ray tracing
    OP_RAY_ISECT = 6'h27,
    OP_BVH_TRAV  = 6'h28,
    // Tensor/AI
    OP_MATMUL  = 6'h29,
    OP_TMAC    = 6'h2A,  // tensor MAC
    // Comparison
    OP_CMP     = 6'h2B,
    OP_FCMP    = 6'h2C,
    // Convert
    OP_I2F     = 6'h2D,  // int to float
    OP_F2I     = 6'h2E,  // float to int
    OP_NOP     = 6'h3F
  } opcode_t;

  // ---- Instruction format (32-bit) ----
  // [31:26] opcode
  // [25:21] rd   (dest register)
  // [20:16] rs1  (src register 1)
  // [15:11] rs2  (src register 2)
  // [10: 0] imm11 (immediate / offset)
  typedef struct packed {
    logic [5:0]  opcode;
    logic [4:0]  rd;
    logic [4:0]  rs1;
    logic [4:0]  rs2;
    logic [10:0] imm;
  } instr_t;

  // ---- Warp state ----
  typedef enum logic [1:0] {
    WARP_IDLE    = 2'h0,
    WARP_READY   = 2'h1,
    WARP_RUNNING = 2'h2,
    WARP_STALLED = 2'h3
  } warp_state_t;

  // ---- Pipeline stage enums ----
  typedef enum logic [2:0] {
    STAGE_FETCH   = 3'h0,
    STAGE_DECODE  = 3'h1,
    STAGE_ISSUE   = 3'h2,
    STAGE_EXEC    = 3'h3,
    STAGE_MEM     = 3'h4,
    STAGE_WB      = 3'h5
  } pipe_stage_t;

  // ---- ALU operation select ----
  typedef enum logic [3:0] {
    ALU_ADD  = 4'h0,
    ALU_SUB  = 4'h1,
    ALU_MUL  = 4'h2,
    ALU_DIV  = 4'h3,
    ALU_AND  = 4'h4,
    ALU_OR   = 4'h5,
    ALU_XOR  = 4'h6,
    ALU_SHL  = 4'h7,
    ALU_SHR  = 4'h8,
    ALU_NOT  = 4'h9,
    ALU_CMP  = 4'hA,
    ALU_PASS = 4'hB
  } alu_op_t;

  // ---- FPU operation select ----
  typedef enum logic [2:0] {
    FPU_ADD  = 3'h0,
    FPU_SUB  = 3'h1,
    FPU_MUL  = 3'h2,
    FPU_DIV  = 3'h3,
    FPU_SQRT = 3'h4,
    FPU_ABS  = 3'h5,
    FPU_NEG  = 3'h6,
    FPU_CMP  = 3'h7
  } fpu_op_t;

  // ---- Thread context ----
  typedef struct packed {
    logic [19:0] pc;
    logic [31:0] active_mask;  // active thread lanes
    warp_state_t state;
    logic        needs_sync;
  } warp_ctx_t;

  // ---- Memory request ----
  typedef struct packed {
    logic        valid;
    logic        wr;           // 1=write 0=read
    logic [19:0] addr;
    logic [31:0] data;
    logic [4:0]  warp_id;
    logic [4:0]  reg_dst;
  } mem_req_t;

endpackage
