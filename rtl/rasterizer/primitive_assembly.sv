// Primitive assembler: collects 3 vertices -> triangle, clips to frustum
module primitive_assembly (
  input  logic        clk,
  input  logic        rst_n,
  // Vertex stream from vertex shader
  input  logic        vtx_valid,
  input  logic [15:0] vtx_sx,
  input  logic [15:0] vtx_sy,
  input  logic [31:0] vtx_z,
  input  logic [31:0] vtx_w_inv,
  input  logic [31:0] vtx_u,
  input  logic [31:0] vtx_v,
  // Assembled triangle output
  output logic        tri_valid,
  output logic [15:0] tri_x0, tri_y0,
  output logic [15:0] tri_x1, tri_y1,
  output logic [15:0] tri_x2, tri_y2,
  output logic [31:0] tri_z0,  tri_z1,  tri_z2,
  output logic [31:0] tri_wi0, tri_wi1, tri_wi2,
  output logic [31:0] tri_u0,  tri_u1,  tri_u2,
  output logic [31:0] tri_v0,  tri_v1,  tri_v2,
  // Back-face cull result
  output logic        tri_backface
);

  // Collect 3 vertices
  logic [1:0] vtx_cnt;
  logic [15:0] sx_buf [0:2];
  logic [15:0] sy_buf [0:2];
  logic [31:0] z_buf  [0:2];
  logic [31:0] wi_buf [0:2];
  logic [31:0] u_buf  [0:2];
  logic [31:0] v_buf  [0:2];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vtx_cnt   <= '0;
      tri_valid <= 1'b0;
    end else begin
      tri_valid <= 1'b0;
      if (vtx_valid) begin
        sx_buf[vtx_cnt] <= vtx_sx;
        sy_buf[vtx_cnt] <= vtx_sy;
        z_buf [vtx_cnt] <= vtx_z;
        wi_buf[vtx_cnt] <= vtx_w_inv;
        u_buf [vtx_cnt] <= vtx_u;
        v_buf [vtx_cnt] <= vtx_v;
        vtx_cnt <= vtx_cnt + 1;

        if (vtx_cnt == 2) begin
          vtx_cnt   <= '0;
          tri_valid <= 1'b1;
          tri_x0 <= sx_buf[0]; tri_y0 <= sy_buf[0];
          tri_x1 <= sx_buf[1]; tri_y1 <= sy_buf[1];
          tri_x2 <= vtx_sx;   tri_y2 <= vtx_sy;
          tri_z0  <= z_buf[0];  tri_z1  <= z_buf[1];  tri_z2  <= vtx_z;
          tri_wi0 <= wi_buf[0]; tri_wi1 <= wi_buf[1]; tri_wi2 <= vtx_w_inv;
          tri_u0  <= u_buf[0];  tri_u1  <= u_buf[1];  tri_u2  <= vtx_u;
          tri_v0  <= v_buf[0];  tri_v1  <= v_buf[1];  tri_v2  <= vtx_v;

          // Back-face culling: cross product Z sign
          // (x1-x0)*(y2-y0) - (y1-y0)*(x2-x0)
          logic signed [31:0] cross_z;
          cross_z = ($signed({16'h0, sx_buf[1]}) - $signed({16'h0, sx_buf[0]})) *
                    ($signed({16'h0, vtx_sy})   - $signed({16'h0, sy_buf[0]})) -
                    ($signed({16'h0, sy_buf[1]}) - $signed({16'h0, sy_buf[0]})) *
                    ($signed({16'h0, vtx_sx})   - $signed({16'h0, sx_buf[0]}));
          tri_backface <= cross_z[31]; // negative = back-facing
        end
      end
    end
  end

endmodule
