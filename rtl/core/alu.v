// Integer ALU - single-cycle combinational
// Supports: ADD SUB MUL AND OR XOR SHL SHR NOT CMP
`include "gpu_defs.vh"

module alu (
  input  [31:0] a,
  input  [31:0] b,
  input  [3:0]  op,
  output reg [31:0] result,
  output        zero,
  output        negative,
  output reg    overflow,
  output reg    carry
);

  reg [32:0] wide;  // extra bit for carry/borrow

  always @(*) begin
    wide     = 33'h0;
    result   = 32'h0;
    overflow = 1'b0;
    carry    = 1'b0;

    case (op)
      `ALU_ADD: begin
        wide   = {1'b0, a} + {1'b0, b};
        result = wide[31:0];
        carry  = wide[32];
        overflow = (~a[31] & ~b[31] & result[31]) |
                   ( a[31] &  b[31] & ~result[31]);
      end
      `ALU_SUB: begin
        wide   = {1'b0, a} - {1'b0, b};
        result = wide[31:0];
        carry  = wide[32];
        overflow = (~a[31] &  b[31] & result[31]) |
                   ( a[31] & ~b[31] & ~result[31]);
      end
      `ALU_MUL: result = a[15:0] * b[15:0];  // lower 32 of 32x32
      `ALU_DIV: result = (b != 32'h0) ? (a / b) : 32'hFFFFFFFF;
      `ALU_AND: result = a & b;
      `ALU_OR:  result = a | b;
      `ALU_XOR: result = a ^ b;
      `ALU_SHL: result = a << b[4:0];
      `ALU_SHR: result = a >> b[4:0];
      `ALU_NOT: result = ~a;
      `ALU_CMP: begin
        // result: bit0 = eq, bit1 = lt, bit2 = gt
        result = {29'h0,
                  ($signed(a) > $signed(b)),
                  ($signed(a) < $signed(b)),
                  (a == b)};
      end
      `ALU_PASS: result = a;
      default:   result = 32'h0;
    endcase
  end

  assign zero     = (result == 32'h0);
  assign negative = result[31];

endmodule
