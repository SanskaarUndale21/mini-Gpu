// Primitive assembler: collects 3 vertices -> triangle, back-face cull
module primitive_assembly (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        vtx_valid,
  input  logic [15:0] vtx_sx, vtx_sy,
  input  logic [31:0] vtx_z, vtx_w_inv, vtx_u, vtx_v,
  output logic        tri_valid,
  output logic [15:0] tri_x0, tri_y0, tri_x1, tri_y1, tri_x2, tri_y2,
  output logic [31:0] tri_z0,  tri_z1,  tri_z2,
  output logic [31:0] tri_wi0, tri_wi1, tri_wi2,
  output logic [31:0] tri_u0,  tri_u1,  tri_u2,
  output logic [31:0] tri_v0,  tri_v1,  tri_v2,
  output logic        tri_backface
);

  logic [1:0]  vtx_cnt;
  logic [15:0] sx_buf [0:2];
  logic [15:0] sy_buf [0:2];
  logic [31:0] z_buf  [0:2];
  logic [31:0] wi_buf [0:2];
  logic [31:0] u_buf  [0:2];
  logic [31:0] v_buf  [0:2];

  // Cross product z for back-face: declared at module scope
  logic signed [31:0] cross_z;

  always_comb begin
    cross_z = ($signed({16'h0, sx_buf[1]}) - $signed({16'h0, sx_buf[0]})) *
              ($signed({16'h0, vtx_sy})    - $signed({16'h0, sy_buf[0]})) -
              ($signed({16'h0, sy_buf[1]}) - $signed({16'h0, sy_buf[0]})) *
              ($signed({16'h0, vtx_sx})    - $signed({16'h0, sx_buf[0]}));
  end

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

        if (vtx_cnt == 2'h2) begin
          vtx_cnt   <= '0;
          tri_valid <= 1'b1;
          tri_x0 <= sx_buf[0]; tri_y0 <= sy_buf[0];
          tri_x1 <= sx_buf[1]; tri_y1 <= sy_buf[1];
          tri_x2 <= vtx_sx;   tri_y2 <= vtx_sy;
          tri_z0  <= z_buf[0];  tri_z1  <= z_buf[1];  tri_z2  <= vtx_z;
          tri_wi0 <= wi_buf[0]; tri_wi1 <= wi_buf[1]; tri_wi2 <= vtx_w_inv;
          tri_u0  <= u_buf[0];  tri_u1  <= u_buf[1];  tri_u2  <= vtx_u;
          tri_v0  <= v_buf[0];  tri_v1  <= v_buf[1];  tri_v2  <= vtx_v;
          tri_backface <= cross_z[31];
        end else begin
          vtx_cnt <= vtx_cnt + 2'h1;
        end
      end
    end
  end

endmodule
