// Fragment shader: computes per-pixel color
`include "../core/gpu_defs.vh"

module fragment_shader (
  input         clk,
  input         rst_n,
  input         frag_valid,
  input  [15:0] frag_x, frag_y,
  input  [31:0] frag_z, frag_u, frag_v,
  output reg        tex_req_valid,
  output reg [31:0] tex_u_out, tex_v_out,
  input  [23:0] tex_color,
  input         tex_resp_valid,
  input  [23:0] ambient_color,
  input  [7:0]  ambient_intensity,
  input  [31:0] light_x, light_y, light_z,
  input  [23:0] light_color,
  input  [7:0]  light_intensity,
  input  [1:0]  shade_mode,
  input  [23:0] flat_color,
  output reg        pixel_valid,
  output reg [15:0] pixel_x, pixel_y,
  output reg [31:0] pixel_z,
  output reg [23:0] pixel_color
);

  reg        s1_valid;
  reg [15:0] s1_x, s1_y;
  reg [31:0] s1_z;
  reg [1:0]  s1_mode;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid      <= 1'b0;
      tex_req_valid <= 1'b0;
    end else begin
      s1_valid      <= frag_valid;
      s1_x          <= frag_x;
      s1_y          <= frag_y;
      s1_z          <= frag_z;
      s1_mode       <= shade_mode;
      tex_req_valid <= frag_valid && shade_mode[0];
      tex_u_out     <= frag_u;
      tex_v_out     <= frag_v;
    end
  end

  wire [7:0]  diffuse;
  wire [15:0] diff_r, diff_g, diff_b;
  wire [23:0] base_color;
  wire [7:0]  amb_r, amb_g, amb_b;

  assign diffuse    = s1_z[23:16];
  assign base_color = s1_mode[0] ? tex_color : flat_color;

  assign amb_r = (({8'h0, ambient_color[23:16]} * {8'h0, ambient_intensity}) >> 8);
  assign amb_g = (({8'h0, ambient_color[15:8]}  * {8'h0, ambient_intensity}) >> 8);
  assign amb_b = (({8'h0, ambient_color[7:0]}   * {8'h0, ambient_intensity}) >> 8);

  assign diff_r = ({24'h0, base_color[23:16]} * {24'h0, diffuse} * {24'h0, light_intensity}) >> 16;
  assign diff_g = ({24'h0, base_color[15:8]}  * {24'h0, diffuse} * {24'h0, light_intensity}) >> 16;
  assign diff_b = ({24'h0, base_color[7:0]}   * {24'h0, diffuse} * {24'h0, light_intensity}) >> 16;

  reg [15:0] sum_r, sum_g, sum_b;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pixel_valid <= 1'b0;
    end else begin
      pixel_valid <= s1_mode[0] ? tex_resp_valid : s1_valid;
      pixel_x     <= s1_x;
      pixel_y     <= s1_y;
      pixel_z     <= s1_z;

      sum_r = diff_r + {8'h0, amb_r};
      sum_g = diff_g + {8'h0, amb_g};
      sum_b = diff_b + {8'h0, amb_b};

      if (s1_mode >= 2'h2) begin
        pixel_color <= {
          (sum_r > 16'h00FF) ? 8'hFF : sum_r[7:0],
          (sum_g > 16'h00FF) ? 8'hFF : sum_g[7:0],
          (sum_b > 16'h00FF) ? 8'hFF : sum_b[7:0]
        };
      end else begin
        pixel_color <= base_color;
      end
    end
  end

endmodule
