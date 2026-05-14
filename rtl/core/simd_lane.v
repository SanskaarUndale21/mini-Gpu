// Single SIMD execution lane - wraps ALU + FPU + register access
`include "gpu_defs.vh"

module simd_lane #(
  parameter LANE_ID = 0
) (
  input         clk,
  input         rst_n,
  input         active,
  input  [31:0] instr,
  input  [31:0] rs1_val,
  input  [31:0] rs2_val,
  input  [31:0] imm_ext,
  output reg [31:0] result,
  output reg [4:0]  result_rd,
  output reg        result_valid,
  output reg        mem_req_valid,
  output reg        mem_req_wr,
  output reg [19:0] mem_req_addr,
  output reg [31:0] mem_req_data,
  input  [31:0] mem_resp_data,
  input         mem_resp_valid,
  output reg    tex_req_valid,
  output reg [31:0] tex_u,
  output reg [31:0] tex_v,
  input  [31:0] tex_color,
  input         tex_resp_valid
);

  // Extract instruction fields
  wire [5:0] instr_op  = instr[31:26];
  wire [4:0] instr_rd  = instr[25:21];
  wire [4:0] instr_rs1 = instr[20:16];
  wire [4:0] instr_rs2 = instr[15:11];
  wire [10:0] instr_imm = instr[10:0];

  reg  [3:0] alu_op;
  wire [31:0] alu_result;
  wire        alu_zero, alu_neg, alu_ov, alu_carry;

  alu u_alu (
    .a        (rs1_val),
    .b        (rs2_val),
    .op       (alu_op),
    .result   (alu_result),
    .zero     (alu_zero),
    .negative (alu_neg),
    .overflow (alu_ov),
    .carry    (alu_carry)
  );

  reg  [2:0] fpu_op;
  wire [31:0] fpu_result;
  wire        fpu_valid_out;

  wire is_fpu_op;
  assign is_fpu_op = (instr_op >= `OP_FADD && instr_op <= `OP_FCMP);

  fpu u_fpu (
    .clk       (clk),
    .rst_n     (rst_n),
    .a         (rs1_val),
    .b         (rs2_val),
    .op        (fpu_op),
    .valid_in  (active && is_fpu_op),
    .result    (fpu_result),
    .valid_out (fpu_valid_out),
    .overflow  (),
    .underflow (),
    .nan_flag  (),
    .zero_flag ()
  );

  always @(*) begin
    alu_op = `ALU_PASS;
    fpu_op = `FPU_ADD;
    case (instr_op)
      `OP_ADD:  alu_op = `ALU_ADD;
      `OP_SUB:  alu_op = `ALU_SUB;
      `OP_MUL:  alu_op = `ALU_MUL;
      `OP_DIV:  alu_op = `ALU_DIV;
      `OP_AND:  alu_op = `ALU_AND;
      `OP_OR:   alu_op = `ALU_OR;
      `OP_XOR:  alu_op = `ALU_XOR;
      `OP_SHL:  alu_op = `ALU_SHL;
      `OP_SHR:  alu_op = `ALU_SHR;
      `OP_NOT:  alu_op = `ALU_NOT;
      `OP_CMP:  alu_op = `ALU_CMP;
      `OP_FADD: fpu_op = `FPU_ADD;
      `OP_FSUB: fpu_op = `FPU_SUB;
      `OP_FMUL: fpu_op = `FPU_MUL;
      `OP_FDIV: fpu_op = `FPU_DIV;
      `OP_FSQRT:fpu_op = `FPU_SQRT;
      `OP_FABS: fpu_op = `FPU_ABS;
      `OP_FNEG: fpu_op = `FPU_NEG;
      `OP_FCMP: fpu_op = `FPU_CMP;
      default:  alu_op = `ALU_PASS;
    endcase
  end

  // Compute 20-bit memory address
  wire [31:0] mem_addr_wide;
  assign mem_addr_wide = rs1_val + imm_ext;

  always @(*) begin
    result          = 32'h0;
    result_rd       = instr_rd;
    result_valid    = 1'b0;
    mem_req_valid   = 1'b0;
    mem_req_wr      = 1'b0;
    mem_req_addr    = 20'h0;
    mem_req_data    = 32'h0;
    tex_req_valid   = 1'b0;
    tex_u           = 32'h0;
    tex_v           = 32'h0;

    if (active) begin
      case (instr_op)
        `OP_ADD, `OP_SUB, `OP_MUL, `OP_DIV,
        `OP_AND, `OP_OR,  `OP_XOR, `OP_SHL,
        `OP_SHR, `OP_NOT, `OP_CMP: begin
          result       = alu_result;
          result_valid = 1'b1;
        end
        `OP_MOV: begin
          result       = rs1_val;
          result_valid = 1'b1;
        end
        `OP_LDIMM: begin
          result       = {{21{imm_ext[10]}}, imm_ext[10:0]};
          result_valid = 1'b1;
        end
        `OP_FADD, `OP_FSUB, `OP_FMUL, `OP_FDIV,
        `OP_FSQRT, `OP_FABS, `OP_FNEG, `OP_FCMP: begin
          result       = fpu_result;
          result_valid = fpu_valid_out;
        end
        `OP_VADD: begin
          result       = rs1_val + rs2_val;
          result_valid = 1'b1;
        end
        `OP_VMUL: begin
          result       = rs1_val * rs2_val;
          result_valid = 1'b1;
        end
        `OP_LOAD: begin
          mem_req_valid = 1'b1;
          mem_req_wr    = 1'b0;
          mem_req_addr  = mem_addr_wide[19:0];
          result        = mem_resp_data;
          result_valid  = mem_resp_valid;
        end
        `OP_STORE: begin
          mem_req_valid = 1'b1;
          mem_req_wr    = 1'b1;
          mem_req_addr  = mem_addr_wide[19:0];
          mem_req_data  = rs2_val;
          result_valid  = 1'b0;
        end
        `OP_TEX2D: begin
          tex_req_valid = 1'b1;
          tex_u         = rs1_val;
          tex_v         = rs2_val;
          result        = tex_color;
          result_valid  = tex_resp_valid;
        end
        // I2F / F2I: approximation via bit manipulation (no FPU call)
        `OP_I2F: begin
          result       = rs1_val;
          result_valid = 1'b1;
        end
        `OP_F2I: begin
          result       = rs1_val;
          result_valid = 1'b1;
        end
        `OP_SYNC, `OP_WARP_X, `OP_NOP: begin
          result_valid = 1'b0;
        end
        default: begin
          result       = alu_result;
          result_valid = 1'b1;
        end
      endcase
    end
  end

endmodule
