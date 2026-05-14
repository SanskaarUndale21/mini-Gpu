// Single SIMD execution lane - wraps ALU + FPU + register access
import gpu_pkg::*;

module simd_lane #(
  parameter int LANE_ID = 0
) (
  input  logic        clk,
  input  logic        rst_n,
  // Instruction dispatch
  input  logic        active,       // lane active this cycle (thread mask)
  input  instr_t      instr,
  input  logic [31:0] rs1_val,
  input  logic [31:0] rs2_val,
  input  logic [31:0] imm_ext,     // sign-extended immediate
  // Result
  output logic [31:0] result,
  output logic [4:0]  result_rd,
  output logic        result_valid,
  // Memory interface
  output logic        mem_req_valid,
  output logic        mem_req_wr,
  output logic [19:0] mem_req_addr,
  output logic [31:0] mem_req_data,
  input  logic [31:0] mem_resp_data,
  input  logic        mem_resp_valid,
  // Texture interface
  output logic        tex_req_valid,
  output logic [31:0] tex_u,
  output logic [31:0] tex_v,
  input  logic [31:0] tex_color,
  input  logic        tex_resp_valid
);

  // ALU
  alu_op_t  alu_op;
  logic [31:0] alu_result;
  logic        alu_zero, alu_neg, alu_ov, alu_carry;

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

  // FPU
  fpu_op_t  fpu_op;
  logic [31:0] fpu_result;
  logic        fpu_valid_out;

  fpu u_fpu (
    .clk       (clk),
    .rst_n     (rst_n),
    .a         (rs1_val),
    .b         (rs2_val),
    .op        (fpu_op),
    .valid_in  (active && (instr.opcode >= OP_FADD && instr.opcode <= OP_FCMP)),
    .result    (fpu_result),
    .valid_out (fpu_valid_out),
    .overflow  (),
    .underflow (),
    .nan_flag  (),
    .zero_flag ()
  );

  // Opcode -> ALU/FPU mapping
  always_comb begin
    alu_op = ALU_PASS;
    fpu_op = FPU_ADD;
    case (instr.opcode)
      OP_ADD:  alu_op = ALU_ADD;
      OP_SUB:  alu_op = ALU_SUB;
      OP_MUL:  alu_op = ALU_MUL;
      OP_DIV:  alu_op = ALU_DIV;
      OP_AND:  alu_op = ALU_AND;
      OP_OR:   alu_op = ALU_OR;
      OP_XOR:  alu_op = ALU_XOR;
      OP_SHL:  alu_op = ALU_SHL;
      OP_SHR:  alu_op = ALU_SHR;
      OP_NOT:  alu_op = ALU_NOT;
      OP_CMP:  alu_op = ALU_CMP;
      OP_MOV:  alu_op = ALU_PASS;
      OP_LDIMM:alu_op = ALU_PASS;
      OP_FADD: fpu_op = FPU_ADD;
      OP_FSUB: fpu_op = FPU_SUB;
      OP_FMUL: fpu_op = FPU_MUL;
      OP_FDIV: fpu_op = FPU_DIV;
      OP_FSQRT:fpu_op = FPU_SQRT;
      OP_FABS: fpu_op = FPU_ABS;
      OP_FNEG: fpu_op = FPU_NEG;
      OP_FCMP: fpu_op = FPU_CMP;
      default: alu_op = ALU_PASS;
    endcase
  end

  // Result mux + memory/texture control
  always_comb begin
    result          = '0;
    result_rd       = instr.rd;
    result_valid    = active;
    mem_req_valid   = 1'b0;
    mem_req_wr      = 1'b0;
    mem_req_addr    = '0;
    mem_req_data    = '0;
    tex_req_valid   = 1'b0;
    tex_u           = '0;
    tex_v           = '0;

    if (!active) begin
      result_valid = 1'b0;
    end else begin
      case (instr.opcode)
        OP_ADD, OP_SUB, OP_MUL, OP_DIV,
        OP_AND, OP_OR,  OP_XOR, OP_SHL,
        OP_SHR, OP_NOT, OP_CMP: begin
          result       = alu_result;
          result_valid = 1'b1;
        end
        OP_MOV: begin
          result       = rs1_val;
          result_valid = 1'b1;
        end
        OP_LDIMM: begin
          result       = {{21{imm_ext[10]}}, imm_ext[10:0]};
          result_valid = 1'b1;
        end
        OP_FADD, OP_FSUB, OP_FMUL, OP_FDIV,
        OP_FSQRT, OP_FABS, OP_FNEG, OP_FCMP: begin
          result       = fpu_result;
          result_valid = fpu_valid_out;
        end
        OP_VADD: begin
          result       = rs1_val + rs2_val; // simplified scalar fallback
          result_valid = 1'b1;
        end
        OP_VMUL: begin
          result       = rs1_val * rs2_val;
          result_valid = 1'b1;
        end
        OP_LOAD: begin
          mem_req_valid = 1'b1;
          mem_req_wr    = 1'b0;
          mem_req_addr  = (rs1_val + imm_ext)[19:0];
          result        = mem_resp_data;
          result_valid  = mem_resp_valid;
        end
        OP_STORE: begin
          mem_req_valid = 1'b1;
          mem_req_wr    = 1'b1;
          mem_req_addr  = (rs1_val + imm_ext)[19:0];
          mem_req_data  = rs2_val;
          result_valid  = 1'b0;
        end
        OP_TEX2D: begin
          tex_req_valid = 1'b1;
          tex_u         = rs1_val;
          tex_v         = rs2_val;
          result        = tex_color;
          result_valid  = tex_resp_valid;
        end
        OP_I2F: begin
          // Simplified int->float: cast
          result       = $bitstobits(real'($signed(rs1_val)));
          result_valid = 1'b1;
        end
        OP_F2I: begin
          result       = 32'($rtoi($bitstoreal(rs1_val)));
          result_valid = 1'b1;
        end
        OP_SYNC, OP_WARP_X, OP_NOP: begin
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
