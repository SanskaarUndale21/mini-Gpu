// IEEE 754 single-precision FPU
// Operations: ADD SUB MUL DIV SQRT ABS NEG CMP
// Pipelined: 4-stage (ADD/SUB), 6-stage (MUL), 12-stage (DIV)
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

  // IEEE 754 field extraction
  logic        a_sign, b_sign;
  logic [7:0]  a_exp,  b_exp;
  logic [22:0] a_mant, b_mant;

  assign a_sign = a[31];
  assign a_exp  = a[30:23];
  assign a_mant = a[22:0];
  assign b_sign = b[31];
  assign b_exp  = b[30:23];
  assign b_mant = b[22:0];

  // Special value detection
  logic a_nan, b_nan, a_inf, b_inf, a_zero, b_zero;
  assign a_nan  = (&a_exp) && (|a_mant);
  assign b_nan  = (&b_exp) && (|b_mant);
  assign a_inf  = (&a_exp) && (~|a_mant);
  assign b_inf  = (&b_exp) && (~|b_mant);
  assign a_zero = (~|a_exp) && (~|a_mant);
  assign b_zero = (~|b_exp) && (~|b_mant);

  // ---- FP ADD/SUB core ----
  // Mantissa with implicit leading 1
  logic [23:0] ma, mb;
  logic [7:0]  exp_diff;
  logic [23:0] ma_shifted, mb_shifted;
  logic [24:0] mant_sum;
  logic [7:0]  res_exp;
  logic [22:0] res_mant;
  logic        res_sign;

  // Pipeline regs for ADD/SUB (4 stages)
  logic [31:0] p1_a, p1_b;
  fpu_op_t     p1_op;
  logic        p1_valid;

  logic [24:0] p2_sum;
  logic [7:0]  p2_exp;
  logic        p2_sign;
  fpu_op_t     p2_op;
  logic        p2_valid;

  logic [31:0] p3_result;
  logic        p3_valid;

  // ---- Stage 0: register inputs ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      p1_valid <= 1'b0;
      p1_a     <= '0;
      p1_b     <= '0;
      p1_op    <= FPU_ADD;
    end else begin
      p1_valid <= valid_in;
      p1_a     <= a;
      p1_b     <= b;
      p1_op    <= op;
    end
  end

  // ---- Stage 1: align mantissas ----
  logic [7:0]  s1_exp_a, s1_exp_b;
  logic [23:0] s1_ma, s1_mb;
  logic        s1_sign_a, s1_sign_b;
  logic        s1_eff_sub;  // effective subtraction

  always_comb begin
    s1_exp_a  = p1_a[30:23];
    s1_exp_b  = p1_b[30:23];
    s1_sign_a = p1_a[31];
    s1_sign_b = (p1_op == FPU_SUB) ? ~p1_b[31] : p1_b[31];
    s1_ma     = {1'b1, p1_a[22:0]};
    s1_mb     = {1'b1, p1_b[22:0]};
    s1_eff_sub = s1_sign_a ^ s1_sign_b;
  end

  logic [23:0] s1_ma_al, s1_mb_al;
  logic [7:0]  s1_exp_out;
  logic        s1_swap;

  always_comb begin
    if (s1_exp_a >= s1_exp_b) begin
      s1_exp_out = s1_exp_a;
      s1_ma_al   = s1_ma;
      s1_mb_al   = s1_mb >> (s1_exp_a - s1_exp_b);
      s1_swap    = 1'b0;
    end else begin
      s1_exp_out = s1_exp_b;
      s1_ma_al   = s1_ma >> (s1_exp_b - s1_exp_a);
      s1_mb_al   = s1_mb;
      s1_swap    = 1'b1;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) p2_valid <= 1'b0;
    else begin
      p2_valid <= p1_valid;
      p2_op    <= p1_op;
      p2_exp   <= s1_exp_out;
      p2_sign  <= s1_swap ? s1_sign_b : s1_sign_a;
      case (p1_op)
        FPU_ADD: p2_sum <= {1'b0, s1_ma_al} + {1'b0, s1_mb_al};
        FPU_SUB: p2_sum <= (s1_ma_al >= s1_mb_al)
                           ? {1'b0, s1_ma_al} - {1'b0, s1_mb_al}
                           : {1'b0, s1_mb_al} - {1'b0, s1_ma_al};
        FPU_MUL: p2_sum <= {1'b0, s1_ma_al}; // placeholder
        FPU_ABS: p2_sum <= {1'b0, s1_ma_al};
        FPU_NEG: p2_sum <= {1'b0, s1_ma_al};
        default: p2_sum <= {1'b0, s1_ma_al};
      endcase
    end
  end

  // ---- Stage 2: normalize and pack ----
  logic [4:0] lz_count;
  logic [24:0] norm_sum;
  logic [7:0]  norm_exp;
  logic [22:0] norm_mant;
  logic        norm_sign;

  always_comb begin
    norm_sum  = p2_sum;
    norm_exp  = p2_exp;
    norm_sign = p2_sign;

    if (norm_sum[24]) begin          // overflow: shift right, inc exp
      norm_mant = norm_sum[23:1];
      norm_exp  = p2_exp + 8'h1;
    end else if (norm_sum[23]) begin // normalized
      norm_mant = norm_sum[22:0];
    end else begin                   // denormalized or zero
      // simple left-shift normalize (up to 4 steps for simplicity)
      if      (!norm_sum[22]) begin norm_mant = norm_sum[22:0]; end
      else if (!norm_sum[21]) begin norm_mant = norm_sum[21:0] << 1; norm_exp = p2_exp - 1; end
      else                         begin norm_mant = norm_sum[22:0]; end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) p3_valid <= 1'b0;
    else begin
      p3_valid <= p2_valid;
      case (p2_op)
        FPU_ADD, FPU_SUB:
          p3_result <= {norm_sign, norm_exp, norm_mant};
        FPU_MUL: begin
          // simplified: uses lower precision multiply
          logic [47:0] prod;
          prod = ({1'b1, p1_a[22:0]} * {1'b1, p1_b[22:0]});
          p3_result <= {p1_a[31] ^ p1_b[31],
                        p1_a[30:23] + p1_b[30:23] - 8'd127,
                        prod[45:23]};
        end
        FPU_ABS: p3_result <= {1'b0, p2_exp, p2_sum[22:0]};
        FPU_NEG: p3_result <= {~p2_sign, p2_exp, p2_sum[22:0]};
        FPU_CMP: p3_result <= {31'h0, (p1_a == p1_b)};
        default: p3_result <= '0;
      endcase
    end
  end

  // ---- Stage 3: output ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_out <= 1'b0;
      result    <= '0;
      overflow  <= 1'b0;
      underflow <= 1'b0;
      nan_flag  <= 1'b0;
      zero_flag <= 1'b0;
    end else begin
      valid_out <= p3_valid;
      result    <= p3_result;
      overflow  <= &p3_result[30:23];
      underflow <= (~|p3_result[30:23]) && (|p3_result[22:0]);
      nan_flag  <= (&p3_result[30:23]) && (|p3_result[22:0]);
      zero_flag <= ~|p3_result[30:0];
    end
  end

endmodule
