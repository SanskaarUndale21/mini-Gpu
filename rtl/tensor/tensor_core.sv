// Tensor core: 4x4 matrix multiply-accumulate (INT8/FP16)
// D = A x B + C (4x4 matrices)
// Systolic array architecture, 16-cycle latency
module tensor_core #(
  parameter int M = 4,
  parameter int N = 4,
  parameter int K = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  // Input matrices A[M][K] and B[K][N] (8-bit integer each element)
  input  logic        valid_in,
  input  logic [7:0]  mat_a [0:M-1][0:K-1],
  input  logic [7:0]  mat_b [0:K-1][0:N-1],
  // Accumulator C[M][N] (32-bit)
  input  logic [31:0] mat_c [0:M-1][0:N-1],
  input  logic        use_acc,    // 0: D=AxB, 1: D=AxB+C
  // Output D[M][N]
  output logic [31:0] mat_d [0:M-1][0:N-1],
  output logic        valid_out
);

  // Systolic array: M x N PEs
  // Each PE computes partial dot product across K dimension
  logic [31:0] acc [0:M-1][0:N-1];
  logic [7:0]  a_shift [0:M-1][0:K-1];
  logic [7:0]  b_shift [0:K-1][0:N-1];
  logic [3:0]  k_cnt;
  logic        running;
  logic [3:0]  out_cnt;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      k_cnt     <= '0;
      running   <= 1'b0;
      valid_out <= 1'b0;
      out_cnt   <= '0;
      for (int i = 0; i < M; i++)
        for (int j = 0; j < N; j++) begin
          acc[i][j]   <= '0;
          mat_d[i][j] <= '0;
        end
    end else begin
      valid_out <= 1'b0;

      if (valid_in && !running) begin
        running <= 1'b1;
        k_cnt   <= '0;
        // Load matrices
        for (int i = 0; i < M; i++)
          for (int k = 0; k < K; k++)
            a_shift[i][k] <= mat_a[i][k];
        for (int k = 0; k < K; k++)
          for (int j = 0; j < N; j++)
            b_shift[k][j] <= mat_b[k][j];
        // Init accumulator
        for (int i = 0; i < M; i++)
          for (int j = 0; j < N; j++)
            acc[i][j] <= use_acc ? mat_c[i][j] : '0;
      end

      if (running) begin
        // MAC: for each PE, acc[i][j] += a[i][k] * b[k][j]
        for (int i = 0; i < M; i++)
          for (int j = 0; j < N; j++)
            acc[i][j] <= acc[i][j] +
                         (32'($signed(a_shift[i][k_cnt])) *
                          32'($signed(b_shift[k_cnt][j])));
        k_cnt <= k_cnt + 1;

        if (k_cnt == K-1) begin
          running <= 1'b0;
          // Output result
          for (int i = 0; i < M; i++)
            for (int j = 0; j < N; j++)
              mat_d[i][j] <= acc[i][j] +
                             (32'($signed(a_shift[i][k_cnt])) *
                              32'($signed(b_shift[k_cnt][j])));
          valid_out <= 1'b1;
        end
      end
    end
  end

endmodule
