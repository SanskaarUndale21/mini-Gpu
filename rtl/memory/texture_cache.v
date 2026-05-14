// Texture unit: UV -> RGB sampling with bilinear filtering
`include "../core/gpu_defs.vh"

module texture_cache #(
  parameter TEX_WIDTH  = 256,
  parameter TEX_HEIGHT = 256
) (
  input         clk,
  input         rst_n,
  input         req_valid,
  input  [31:0] req_u,
  input  [31:0] req_v,
  input         bilinear,
  output reg [23:0] resp_color,
  output reg        resp_valid,
  input         tex_wr_en,
  input  [15:0] tex_wr_addr,
  input  [23:0] tex_wr_data
);

  reg [23:0] tex_mem [0:TEX_WIDTH*TEX_HEIGHT-1];

  wire [7:0]  u_int, v_int;
  wire [7:0]  u_frac, v_frac;
  wire [15:0] addr00, addr10, addr01, addr11;

  assign u_int  = req_u[23:16] % TEX_WIDTH;
  assign v_int  = req_v[23:16] % TEX_HEIGHT;
  assign u_frac = req_u[15:8];
  assign v_frac = req_v[15:8];
  assign addr00 = {8'h0, v_int}            * TEX_WIDTH + {8'h0, u_int};
  assign addr10 = {8'h0, v_int}            * TEX_WIDTH + {8'h0, (u_int + 8'h1) % TEX_WIDTH};
  assign addr01 = {8'h0, (v_int + 8'h1) % TEX_HEIGHT} * TEX_WIDTH + {8'h0, u_int};
  assign addr11 = {8'h0, (v_int + 8'h1) % TEX_HEIGHT} * TEX_WIDTH + {8'h0, (u_int + 8'h1) % TEX_WIDTH};

  wire [7:0]  uf1, vf1;
  wire [15:0] w00, w10, w01, w11;

  assign uf1 = 8'hFF - u_frac;
  assign vf1 = 8'hFF - v_frac;
  assign w00 = {8'h0, uf1} * {8'h0, vf1};
  assign w10 = {8'h0, u_frac} * {8'h0, vf1};
  assign w01 = {8'h0, uf1} * {8'h0, v_frac};
  assign w11 = {8'h0, u_frac} * {8'h0, v_frac};

  reg [23:0] s1_c00, s1_c10, s1_c01, s1_c11;
  reg [7:0]  s1_uf, s1_vf;
  reg        s1_bilinear, s1_valid;
  reg [15:0] s1_w00, s1_w10, s1_w01, s1_w11;

  always @(posedge clk) begin
    if (tex_wr_en) tex_mem[tex_wr_addr] <= tex_wr_data;
  end

  always @(posedge clk or negedge rst_n) begin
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

  wire [23:0] bilinear_color;
  wire [31:0] bl_r, bl_g, bl_b;

  assign bl_r = ({16'h0, s1_c00[23:16]} * {16'h0, s1_w00} +
                 {16'h0, s1_c10[23:16]} * {16'h0, s1_w10} +
                 {16'h0, s1_c01[23:16]} * {16'h0, s1_w01} +
                 {16'h0, s1_c11[23:16]} * {16'h0, s1_w11}) >> 16;
  assign bl_g = ({16'h0, s1_c00[15:8]}  * {16'h0, s1_w00} +
                 {16'h0, s1_c10[15:8]}  * {16'h0, s1_w10} +
                 {16'h0, s1_c01[15:8]}  * {16'h0, s1_w01} +
                 {16'h0, s1_c11[15:8]}  * {16'h0, s1_w11}) >> 16;
  assign bl_b = ({16'h0, s1_c00[7:0]}   * {16'h0, s1_w00} +
                 {16'h0, s1_c10[7:0]}   * {16'h0, s1_w10} +
                 {16'h0, s1_c01[7:0]}   * {16'h0, s1_w01} +
                 {16'h0, s1_c11[7:0]}   * {16'h0, s1_w11}) >> 16;

  assign bilinear_color = {bl_r[7:0], bl_g[7:0], bl_b[7:0]};

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      resp_valid <= 1'b0;
      resp_color <= 24'h0;
    end else begin
      resp_valid <= s1_valid;
      resp_color <= s1_bilinear ? bilinear_color : s1_c00;
    end
  end

endmodule
