// Tensor core: 4x4 matrix multiply-accumulate (INT8)
// D = A x B + C, systolic array
module tensor_core #(
  parameter M = 4,
  parameter N = 4,
  parameter K = 4
) (
  input         clk,
  input         rst_n,
  input         valid_in,
  // Flat-packed: mat_a[i][k] = mat_a[(i*K+k)*8 +: 8]
  input  [M*K*8-1:0]  mat_a,
  input  [K*N*8-1:0]  mat_b,
  input  [M*N*32-1:0] mat_c,
  input         use_acc,
  output reg [M*N*32-1:0] mat_d,
  output reg    valid_out
);

  reg [31:0] acc     [0:M*N-1];
  reg [7:0]  a_shift [0:M*K-1];
  reg [7:0]  b_shift [0:K*N-1];
  reg [3:0]  k_cnt;
  reg        running;

  // Sign-extend 8-bit to 32-bit (Verilog 2001: no size-cast operator)
  // Used as function for readability
  function [31:0] sext8;
    input [7:0] x;
    sext8 = {{24{x[7]}}, x};
  endfunction

  integer ri, rj, rk;

  always @(posedge clk or negedge rst_n) begin : tensor_seq
    integer di;
    if (!rst_n) begin
      k_cnt     <= 4'h0;
      running   <= 1'b0;
      valid_out <= 1'b0;
      for (di = 0; di < M*N; di = di + 1) begin
        acc[di]          <= 32'h0;
        mat_d[di*32 +: 32] <= 32'h0;
      end
    end else begin
      valid_out <= 1'b0;

      if (valid_in && !running) begin
        running <= 1'b1;
        k_cnt   <= 4'h0;
        for (ri = 0; ri < M; ri = ri + 1)
          for (rk = 0; rk < K; rk = rk + 1)
            a_shift[ri*K + rk] <= mat_a[(ri*K + rk)*8 +: 8];
        for (rk = 0; rk < K; rk = rk + 1)
          for (rj = 0; rj < N; rj = rj + 1)
            b_shift[rk*N + rj] <= mat_b[(rk*N + rj)*8 +: 8];
        for (ri = 0; ri < M; ri = ri + 1)
          for (rj = 0; rj < N; rj = rj + 1)
            acc[ri*N + rj] <= use_acc ? mat_c[(ri*N + rj)*32 +: 32] : 32'h0;
      end

      if (running) begin
        for (ri = 0; ri < M; ri = ri + 1)
          for (rj = 0; rj < N; rj = rj + 1)
            acc[ri*N + rj] <= acc[ri*N + rj] +
                              sext8(a_shift[ri*K + k_cnt]) *
                              sext8(b_shift[k_cnt*N + rj]);
        k_cnt <= k_cnt + 4'h1;

        if (k_cnt == K-1) begin
          running <= 1'b0;
          for (ri = 0; ri < M; ri = ri + 1)
            for (rj = 0; rj < N; rj = rj + 1)
              mat_d[(ri*N + rj)*32 +: 32] <= acc[ri*N + rj] +
                                             sext8(a_shift[ri*K + k_cnt]) *
                                             sext8(b_shift[k_cnt*N + rj]);
          valid_out <= 1'b1;
        end
      end
    end
  end

endmodule
