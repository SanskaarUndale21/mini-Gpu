// IEEE 754 single-precision FPU - 4-stage pipeline
// ADD/SUB: align -> add -> normalize -> output
// MUL: simplified (uses lower precision mantissa multiply)
`include "gpu_defs.vh"

module fpu (
  input         clk,
  input         rst_n,
  input  [31:0] a,
  input  [31:0] b,
  input  [2:0]  op,
  input         valid_in,
  output reg [31:0] result,
  output reg        valid_out,
  output reg        overflow,
  output reg        underflow,
  output reg        nan_flag,
  output reg        zero_flag
);

  // ---- Helper functions ----
  function [7:0] get_exp;
    input [31:0] x;
    get_exp = x[30:23];
  endfunction

  function [22:0] get_mant;
    input [31:0] x;
    get_mant = x[22:0];
  endfunction

  // ---- Pipeline registers ----
  // Stage 1 outputs
  reg        s1_valid;
  reg [31:0] s1_a, s1_b;
  reg [2:0]  s1_op;
  reg [23:0] s1_ma, s1_mb;
  reg [7:0]  s1_exp;
  reg        s1_sign_a, s1_sign_b;

  // Stage 2 outputs
  reg        s2_valid;
  reg [24:0] s2_sum;
  reg [7:0]  s2_exp;
  reg        s2_sign;
  reg [2:0]  s2_op;
  reg [31:0] s2_a_pass, s2_b_pass;

  // Stage 3 outputs
  reg        s3_valid;
  reg [31:0] s3_result;

  // ---- Stage 0 -> 1: align mantissas ----
  reg [7:0]  ea, eb;
  reg [23:0] ma, mb;
  reg        sign_b_eff;
  reg [8:0]  exp_diff;
  reg [7:0]  exp_large;
  reg [23:0] ma_al, mb_al;

  always @(*) begin
    ea        = get_exp(a);
    eb        = get_exp(b);
    ma        = {1'b1, get_mant(a)};
    mb        = {1'b1, get_mant(b)};
    sign_b_eff = (op == `FPU_SUB) ? ~b[31] : b[31];

    if (ea >= eb) begin
      exp_large = ea;
      exp_diff  = {1'b0, ea} - {1'b0, eb};
      ma_al     = ma;
      mb_al     = mb >> exp_diff[4:0];
    end else begin
      exp_large = eb;
      exp_diff  = {1'b0, eb} - {1'b0, ea};
      ma_al     = ma >> exp_diff[4:0];
      mb_al     = mb;
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid <= 1'b0;
    end else begin
      s1_valid  <= valid_in;
      s1_op     <= op;
      s1_a      <= a;
      s1_b      <= b;
      s1_ma     <= ma_al;
      s1_mb     <= mb_al;
      s1_exp    <= exp_large;
      s1_sign_a <= a[31];
      s1_sign_b <= sign_b_eff;
    end
  end

  // ---- Stage 1 -> 2: add/sub mantissas ----
  reg [24:0] mant_sum_comb;
  reg        result_sign_comb;

  always @(*) begin
    if (s1_sign_a == s1_sign_b) begin
      // Same sign: add mantissas
      mant_sum_comb    = {1'b0, s1_ma} + {1'b0, s1_mb};
      result_sign_comb = s1_sign_a;
    end else begin
      // Different sign: subtract smaller from larger
      if (s1_ma >= s1_mb) begin
        mant_sum_comb    = {1'b0, s1_ma} - {1'b0, s1_mb};
        result_sign_comb = s1_sign_a;
      end else begin
        mant_sum_comb    = {1'b0, s1_mb} - {1'b0, s1_ma};
        result_sign_comb = s1_sign_b;
      end
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s2_valid <= 1'b0;
    end else begin
      s2_valid   <= s1_valid;
      s2_op      <= s1_op;
      s2_exp     <= s1_exp;
      s2_sign    <= result_sign_comb;
      s2_sum     <= mant_sum_comb;
      s2_a_pass  <= s1_a;
      s2_b_pass  <= s1_b;
    end
  end

  // ---- Stage 2 -> 3: normalize and pack ----
  reg [22:0] norm_mant;
  reg [7:0]  norm_exp;
  reg [31:0] packed_addresult;

  always @(*) begin
    if (s2_sum[24]) begin
      // Overflow: shift right, bump exponent
      norm_mant = s2_sum[23:1];
      norm_exp  = s2_exp + 8'h1;
    end else if (s2_sum[23]) begin
      norm_mant = s2_sum[22:0];
      norm_exp  = s2_exp;
    end else if (s2_sum[22]) begin
      norm_mant = {s2_sum[21:0], 1'b0};
      norm_exp  = s2_exp - 8'h1;
    end else if (s2_sum[21]) begin
      norm_mant = {s2_sum[20:0], 2'b0};
      norm_exp  = s2_exp - 8'h2;
    end else begin
      norm_mant = s2_sum[22:0];
      norm_exp  = s2_exp;
    end
    packed_addresult = {s2_sign, norm_exp, norm_mant};
  end

  // MUL: (1.mantA) * (1.mantB) -> product, exp = expA + expB - 127
  wire [47:0] mul_prod;
  wire [31:0] mul_result;
  assign mul_prod  = {1'b1, s2_a_pass[22:0]} * {1'b1, s2_b_pass[22:0]};
  assign mul_result = {s2_a_pass[31] ^ s2_b_pass[31],
                       s2_a_pass[30:23] + s2_b_pass[30:23] - 8'd127,
                       mul_prod[45:23]};

  // Approximate sqrt: exp/2, keep mantissa (rough)
  wire [8:0]  sqrt_exp_wide;
  wire [7:0]  sqrt_exp;
  assign sqrt_exp_wide = ({1'b0, s2_a_pass[30:23]} + 9'd127) >> 1;
  assign sqrt_exp      = sqrt_exp_wide[7:0];

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s3_valid  <= 1'b0;
      s3_result <= 32'h0;
    end else begin
      s3_valid <= s2_valid;
      case (s2_op)
        `FPU_ADD,
        `FPU_SUB: s3_result <= packed_addresult;
        `FPU_MUL: s3_result <= mul_result;
        `FPU_ABS: s3_result <= {1'b0,       s2_a_pass[30:0]};
        `FPU_NEG: s3_result <= {~s2_a_pass[31], s2_a_pass[30:0]};
        `FPU_SQRT: begin
          s3_result <= {1'b0, sqrt_exp, s2_a_pass[22:0]};
        end
        `FPU_CMP:  s3_result <= (s2_a_pass == s2_b_pass) ? 32'h3F800000 : 32'h0;
        default:   s3_result <= s2_a_pass;
      endcase
    end
  end

  // ---- Stage 3 -> output ----
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_out <= 1'b0;
      result    <= 32'h0;
      overflow  <= 1'b0;
      underflow <= 1'b0;
      nan_flag  <= 1'b0;
      zero_flag <= 1'b0;
    end else begin
      valid_out <= s3_valid;
      result    <= s3_result;
      overflow  <= (&s3_result[30:23]) && (~|s3_result[22:0]);
      underflow <= (~|s3_result[30:23]) && (|s3_result[22:0]);
      nan_flag  <= (&s3_result[30:23]) && (|s3_result[22:0]);
      zero_flag <= ~|s3_result[30:0];
    end
  end

endmodule
