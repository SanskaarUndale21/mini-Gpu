// IEEE 754 single-precision FPU - 4-stage pipeline
// ADD/SUB: align -> add -> normalize -> output
// MUL: simplified (uses lower precision mantissa multiply)
import gpu_pkg::*;

module fpu (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  fpu_op_t     op,
  input  logic        valid_in,
  output logic [31:0] result,
  output logic        valid_out,
  output logic        overflow,
  output logic        underflow,
  output logic        nan_flag,
  output logic        zero_flag
);

  // ---- Pipeline registers ----
  // Stage 1 outputs
  logic        s1_valid;
  logic [31:0] s1_a, s1_b;
  fpu_op_t     s1_op;
  // Aligned mantissas and exponent
  logic [23:0] s1_ma, s1_mb;
  logic [7:0]  s1_exp;
  logic        s1_sign_a, s1_sign_b;

  // Stage 2 outputs
  logic        s2_valid;
  logic [24:0] s2_sum;
  logic [7:0]  s2_exp;
  logic        s2_sign;
  fpu_op_t     s2_op;
  logic [31:0] s2_a_pass, s2_b_pass;

  // Stage 3 outputs
  logic        s3_valid;
  logic [31:0] s3_result;

  // ---- Helper: extract fields ----
  function automatic logic [7:0] get_exp(input logic [31:0] x);
    return x[30:23];
  endfunction
  function automatic logic [22:0] get_mant(input logic [31:0] x);
    return x[22:0];
  endfunction

  // ---- Stage 0 -> 1: align mantissas ----
  logic [7:0]  ea, eb;
  logic [23:0] ma, mb;
  logic        sign_b_eff;   // b sign after SUB negation
  logic [8:0]  exp_diff;
  logic [7:0]  exp_large;
  logic [23:0] ma_al, mb_al;

  always_comb begin
    ea        = get_exp(a);
    eb        = get_exp(b);
    ma        = {1'b1, get_mant(a)};
    mb        = {1'b1, get_mant(b)};
    sign_b_eff = (op == FPU_SUB) ? ~b[31] : b[31];

    if (ea >= eb) begin
      exp_large = ea;
      exp_diff  = 9'(ea) - 9'(eb);
      ma_al     = ma;
      mb_al     = mb >> exp_diff[4:0];
    end else begin
      exp_large = eb;
      exp_diff  = 9'(eb) - 9'(ea);
      ma_al     = ma >> exp_diff[4:0];
      mb_al     = mb;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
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
  logic [24:0] mant_sum_comb;
  logic        result_sign_comb;

  always_comb begin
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

  always_ff @(posedge clk or negedge rst_n) begin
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
  logic [22:0] norm_mant;
  logic [7:0]  norm_exp;
  logic [31:0] packed_addresult;

  always_comb begin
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
  logic [47:0] mul_prod;
  logic [31:0] mul_result;
  assign mul_prod  = {1'b1, s2_a_pass[22:0]} * {1'b1, s2_b_pass[22:0]};
  assign mul_result = {s2_a_pass[31] ^ s2_b_pass[31],
                       s2_a_pass[30:23] + s2_b_pass[30:23] - 8'd127,
                       mul_prod[45:23]};

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s3_valid <= 1'b0;
      s3_result <= '0;
    end else begin
      s3_valid <= s2_valid;
      case (s2_op)
        FPU_ADD, FPU_SUB: s3_result <= packed_addresult;
        FPU_MUL:          s3_result <= mul_result;
        FPU_ABS:          s3_result <= {1'b0,      s2_a_pass[30:0]};
        FPU_NEG:          s3_result <= {~s2_a_pass[31], s2_a_pass[30:0]};
        FPU_SQRT: begin
          // Approximate sqrt: exp/2, keep mantissa (rough)
          s3_result <= {1'b0,
                        8'((9'(s2_a_pass[30:23]) + 9'd127) >> 1),
                        s2_a_pass[22:0]};
        end
        FPU_CMP:  s3_result <= (s2_a_pass == s2_b_pass) ? 32'h3F800000 : 32'h0;
        default:  s3_result <= s2_a_pass;
      endcase
    end
  end

  // ---- Stage 3 -> output ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_out <= 1'b0;
      result    <= '0;
      overflow  <= 1'b0;
      underflow <= 1'b0;
      nan_flag  <= 1'b0;
      zero_flag <= 1'b0;
    end else begin
      valid_out <= s3_valid;
      result    <= s3_result;
      overflow  <= &s3_result[30:23] && ~|s3_result[22:0];
      underflow <= ~|s3_result[30:23] && |s3_result[22:0];
      nan_flag  <= &s3_result[30:23] && |s3_result[22:0];
      zero_flag <= ~|s3_result[30:0];
    end
  end

endmodule
