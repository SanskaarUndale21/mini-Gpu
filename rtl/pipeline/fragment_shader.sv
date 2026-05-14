// Fragment shader: computes per-pixel color
import gpu_pkg::*;

module fragment_shader (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        frag_valid,
  input  logic [15:0] frag_x, frag_y,
  input  logic [31:0] frag_z, frag_u, frag_v,
  output logic        tex_req_valid,
  output logic [31:0] tex_u_out, tex_v_out,
  input  logic [23:0] tex_color,
  input  logic        tex_resp_valid,
  input  logic [23:0] ambient_color,
  input  logic [7:0]  ambient_intensity,
  input  logic [31:0] light_x, light_y, light_z,
  input  logic [23:0] light_color,
  input  logic [7:0]  light_intensity,
  input  logic [1:0]  shade_mode,
  input  logic [23:0] flat_color,
  output logic        pixel_valid,
  output logic [15:0] pixel_x, pixel_y,
  output logic [31:0] pixel_z,
  output logic [23:0] pixel_color
);

  // Stage 1: dispatch texture req
  logic        s1_valid;
  logic [15:0] s1_x, s1_y;
  logic [31:0] s1_z;
  logic [1:0]  s1_mode;

  always_ff @(posedge clk or negedge rst_n) begin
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

  // Stage 2: color computation
  // Diffuse proxy: use z-depth as intensity (brighter = closer to camera)
  logic [7:0]  diffuse;
  logic [15:0] s2_r, s2_g, s2_b;
  logic [23:0] base_color;
  logic [7:0]  amb_r, amb_g, amb_b;
  logic [15:0] diff_r, diff_g, diff_b;

  assign diffuse  = s1_z[23:16];
  assign base_color = s1_mode[0] ? tex_color : flat_color;

  assign amb_r  = 8'((16'(ambient_color[23:16]) * 16'(ambient_intensity)) >> 8);
  assign amb_g  = 8'((16'(ambient_color[15:8])  * 16'(ambient_intensity)) >> 8);
  assign amb_b  = 8'((16'(ambient_color[7:0])   * 16'(ambient_intensity)) >> 8);

  assign diff_r = (32'(base_color[23:16]) * 32'(diffuse) * 32'(light_intensity)) >> 16;
  assign diff_g = (32'(base_color[15:8])  * 32'(diffuse) * 32'(light_intensity)) >> 16;
  assign diff_b = (32'(base_color[7:0])   * 32'(diffuse) * 32'(light_intensity)) >> 16;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pixel_valid <= 1'b0;
    end else begin
      // Wait for texture if mode needs it
      pixel_valid <= s1_mode[0] ? tex_resp_valid : s1_valid;
      pixel_x     <= s1_x;
      pixel_y     <= s1_y;
      pixel_z     <= s1_z;

      if (s1_mode >= 2'h2) begin
        // Phong-style: ambient + diffuse
        pixel_color <= {
          (diff_r + amb_r) > 8'hFF ? 8'hFF : 8'(diff_r + amb_r),
          (diff_g + amb_g) > 8'hFF ? 8'hFF : 8'(diff_g + amb_g),
          (diff_b + amb_b) > 8'hFF ? 8'hFF : 8'(diff_b + amb_b)
        };
      end else begin
        pixel_color <= base_color;
      end
    end
  end

endmodule
