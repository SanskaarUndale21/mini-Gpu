// Vertex shader: transforms 3D vertices to screen space
// 4x4 matrix multiply engine + perspective divide (Q15.16 fixed-point)
// 4-stage pipeline: partial products -> accumulate -> divide -> viewport
module vertex_shader (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        vtx_valid,
  input  logic [31:0] vtx_x, vtx_y, vtx_z, vtx_w,
  input  logic [31:0] vtx_u, vtx_v,
  input  logic [31:0] mvp [0:15],
  input  logic [15:0] viewport_w, viewport_h,
  output logic        out_valid,
  output logic [15:0] out_sx, out_sy,
  output logic [31:0] out_z, out_w_inv,
  output logic [31:0] out_u, out_v
);

  // Stage 1: latch inputs
  logic        s1_valid;
  logic [31:0] s1_x, s1_y, s1_z, s1_w, s1_u, s1_v;
  logic [31:0] s1_mvp [0:15];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid <= 1'b0;
    end else begin
      s1_valid <= vtx_valid;
      s1_x <= vtx_x; s1_y <= vtx_y;
      s1_z <= vtx_z; s1_w <= vtx_w;
      s1_u <= vtx_u; s1_v <= vtx_v;
      for (int i = 0; i < 16; i++) s1_mvp[i] <= mvp[i];
    end
  end

  // Stage 2: first two terms of each row
  logic        s2_valid;
  logic [63:0] s2_cx, s2_cy, s2_cz, s2_cw;
  logic [31:0] s2_x, s2_y, s2_z, s2_w, s2_u, s2_v;
  logic [31:0] s2_mvp [0:15];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s2_valid <= 1'b0;
    end else begin
      s2_valid <= s1_valid;
      s2_cx <= ($signed(s1_mvp[0]) * $signed(s1_x)) +
               ($signed(s1_mvp[1]) * $signed(s1_y));
      s2_cy <= ($signed(s1_mvp[4]) * $signed(s1_x)) +
               ($signed(s1_mvp[5]) * $signed(s1_y));
      s2_cz <= ($signed(s1_mvp[8]) * $signed(s1_x)) +
               ($signed(s1_mvp[9]) * $signed(s1_y));
      s2_cw <= ($signed(s1_mvp[12]) * $signed(s1_x)) +
               ($signed(s1_mvp[13]) * $signed(s1_y));
      s2_x <= s1_x; s2_y <= s1_y; s2_z <= s1_z; s2_w <= s1_w;
      s2_u <= s1_u; s2_v <= s1_v;
      for (int i = 0; i < 16; i++) s2_mvp[i] <= s1_mvp[i];
    end
  end

  // Stage 3: add remaining two terms
  logic        s3_valid;
  logic [31:0] s3_cx, s3_cy, s3_cz, s3_cw;
  logic [31:0] s3_u, s3_v;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s3_valid <= 1'b0;
    end else begin
      s3_valid <= s2_valid;
      // Shift back by 16 for Q15.16 product
      begin
        logic [63:0] tmp_cx, tmp_cy, tmp_cz, tmp_cw;
        tmp_cx = s2_cx + ($signed(s2_mvp[2]) * $signed(s2_z)) +
                         ($signed(s2_mvp[3]) * $signed(s2_w));
        tmp_cy = s2_cy + ($signed(s2_mvp[6])  * $signed(s2_z)) +
                         ($signed(s2_mvp[7])  * $signed(s2_w));
        tmp_cz = s2_cz + ($signed(s2_mvp[10]) * $signed(s2_z)) +
                         ($signed(s2_mvp[11]) * $signed(s2_w));
        tmp_cw = s2_cw + ($signed(s2_mvp[14]) * $signed(s2_z)) +
                         ($signed(s2_mvp[15]) * $signed(s2_w));
        s3_cx <= tmp_cx[47:16];
        s3_cy <= tmp_cy[47:16];
        s3_cz <= tmp_cz[47:16];
        s3_cw <= tmp_cw[47:16];
      end
      s3_u <= s2_u; s3_v <= s2_v;
    end
  end

  // Stage 4: perspective divide + viewport transform
  // x_ndc = cx/cw, sx = (x_ndc+1)*0.5*W  (all in Q15.16)
  logic [31:0] x_ndc, y_ndc;
  logic [31:0] cw_safe;

  assign cw_safe = (s3_cw == '0) ? 32'h00010000 : s3_cw; // avoid div/0

  // Q15.16 division: result = (num << 16) / den
  assign x_ndc = ($signed(s3_cx) <<< 16) / $signed(cw_safe);
  assign y_ndc = ($signed(s3_cy) <<< 16) / $signed(cw_safe);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_sx <= '0; out_sy <= '0;
      out_z  <= '0; out_w_inv <= '0;
      out_u  <= '0; out_v    <= '0;
    end else begin
      out_valid <= s3_valid;
      if (s3_valid) begin
        // sx = (x_ndc + 1.0) / 2 * viewport_w
        out_sx    <= 16'(((x_ndc + 32'h00010000) >>> 1) * $signed({16'h0, viewport_w}) >>> 16);
        // sy flipped: sy = (1.0 - y_ndc) / 2 * viewport_h
        out_sy    <= 16'(((32'h00010000 - y_ndc) >>> 1) * $signed({16'h0, viewport_h}) >>> 16);
        out_z     <= ($signed(s3_cz) <<< 16) / $signed(cw_safe);
        out_w_inv <= 32'h00010000 / $signed(cw_safe);
        out_u     <= s3_u;
        out_v     <= s3_v;
      end
    end
  end

endmodule
