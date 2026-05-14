// Texture unit: UV -> RGB sampling with bilinear filtering
import gpu_pkg::*;

module texture_cache #(
  parameter int TEX_WIDTH  = 256,
  parameter int TEX_HEIGHT = 256
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        req_valid,
  input  logic [31:0] req_u,   // U in 16.16 fixed-point
  input  logic [31:0] req_v,   // V in 16.16 fixed-point
  input  logic        bilinear,
  output logic [23:0] resp_color,
  output logic        resp_valid,
  input  logic        tex_wr_en,
  input  logic [15:0] tex_wr_addr,
  input  logic [23:0] tex_wr_data
);

  logic [23:0] tex_mem [0:TEX_WIDTH*TEX_HEIGHT-1];

  // Texel coordinates
  logic [7:0]  u_int, v_int;
  logic [7:0]  u_frac, v_frac;
  logic [15:0] addr00, addr10, addr01, addr11;

  assign u_int  = req_u[23:16] % TEX_WIDTH;
  assign v_int  = req_v[23:16] % TEX_HEIGHT;
  assign u_frac = req_u[15:8];
  assign v_frac = req_v[15:8];
  assign addr00 = 16'(v_int)            * TEX_WIDTH + u_int;
  assign addr10 = 16'(v_int)            * TEX_WIDTH + ((u_int + 8'h1) % TEX_WIDTH);
  assign addr01 = 16'((v_int + 8'h1) % TEX_HEIGHT) * TEX_WIDTH + u_int;
  assign addr11 = 16'((v_int + 8'h1) % TEX_HEIGHT) * TEX_WIDTH + ((u_int + 8'h1) % TEX_WIDTH);

  // Bilinear weight wires (all at module scope)
  logic [7:0]  uf1, vf1;
  logic [15:0] w00, w10, w01, w11;
  logic [15:0] br, bg, bb;

  assign uf1 = 8'hFF - u_frac;
  assign vf1 = 8'hFF - v_frac;
  // Bilinear weights (normalized to 255*255 = 65025 ~= 2^16)
  assign w00 = 16'(uf1) * 16'(vf1);
  assign w10 = 16'(u_frac) * 16'(vf1);
  assign w01 = 16'(uf1) * 16'(v_frac);
  assign w11 = 16'(u_frac) * 16'(v_frac);

  // Stage 1: fetch 4 neighboring texels
  logic [23:0] s1_c00, s1_c10, s1_c01, s1_c11;
  logic [7:0]  s1_uf, s1_vf;
  logic        s1_bilinear, s1_valid;
  logic [15:0] s1_w00, s1_w10, s1_w01, s1_w11;

  always_ff @(posedge clk) begin
    if (tex_wr_en) tex_mem[tex_wr_addr] <= tex_wr_data;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid <= 1'b0;
    end else begin
      s1_valid    <= req_valid;
      s1_bilinear <= bilinear;
      s1_uf       <= u_frac;
      s1_vf       <= v_frac;
      s1_c00      <= tex_mem[addr00];
      s1_c10      <= tex_mem[addr10];
      s1_c01      <= tex_mem[addr01];
      s1_c11      <= tex_mem[addr11];
      s1_w00      <= w00;
      s1_w10      <= w10;
      s1_w01      <= w01;
      s1_w11      <= w11;
    end
  end

  // Bilinear blend (all wires at module scope)
  logic [23:0] bilinear_color;
  logic [31:0] bl_r, bl_g, bl_b;

  assign bl_r = (32'(s1_c00[23:16]) * s1_w00 + 32'(s1_c10[23:16]) * s1_w10 +
                 32'(s1_c01[23:16]) * s1_w01 + 32'(s1_c11[23:16]) * s1_w11) >> 16;
  assign bl_g = (32'(s1_c00[15:8])  * s1_w00 + 32'(s1_c10[15:8])  * s1_w10 +
                 32'(s1_c01[15:8])  * s1_w01 + 32'(s1_c11[15:8])  * s1_w11) >> 16;
  assign bl_b = (32'(s1_c00[7:0])   * s1_w00 + 32'(s1_c10[7:0])   * s1_w10 +
                 32'(s1_c01[7:0])   * s1_w01 + 32'(s1_c11[7:0])   * s1_w11) >> 16;

  assign bilinear_color = {bl_r[7:0], bl_g[7:0], bl_b[7:0]};

  // Stage 2: output
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      resp_valid <= 1'b0;
      resp_color <= '0;
    end else begin
      resp_valid <= s1_valid;
      resp_color <= s1_bilinear ? bilinear_color : s1_c00;
    end
  end

endmodule
