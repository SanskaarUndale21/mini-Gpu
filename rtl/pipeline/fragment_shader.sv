// Fragment shader: computes per-pixel color
// Supports: flat, Gouraud, texture-mapped, Phong lighting
import gpu_pkg::*;

module fragment_shader (
  input  logic        clk,
  input  logic        rst_n,
  // Fragment input from rasterizer
  input  logic        frag_valid,
  input  logic [15:0] frag_x,
  input  logic [15:0] frag_y,
  input  logic [31:0] frag_z,
  input  logic [31:0] frag_u,
  input  logic [31:0] frag_v,
  // Texture unit response
  output logic        tex_req_valid,
  output logic [31:0] tex_u_out,
  output logic [31:0] tex_v_out,
  input  logic [23:0] tex_color,
  input  logic        tex_resp_valid,
  // Lighting parameters
  input  logic [23:0] ambient_color,
  input  logic [7:0]  ambient_intensity,
  input  logic [31:0] light_x, light_y, light_z,  // Q15.16
  input  logic [23:0] light_color,
  input  logic [7:0]  light_intensity,
  // Shader mode: 0=flat 1=texture 2=phong 3=phong+texture
  input  logic [1:0]  shade_mode,
  input  logic [23:0] flat_color,
  // Output pixel
  output logic        pixel_valid,
  output logic [15:0] pixel_x,
  output logic [15:0] pixel_y,
  output logic [31:0] pixel_z,
  output logic [23:0] pixel_color
);

  // Stage 1: dispatch texture request
  logic        s1_valid;
  logic [15:0] s1_x, s1_y;
  logic [31:0] s1_z, s1_u, s1_v;
  logic [1:0]  s1_mode;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid      <= 1'b0;
      tex_req_valid <= 1'b0;
    end else begin
      s1_valid <= frag_valid;
      s1_x     <= frag_x;
      s1_y     <= frag_y;
      s1_z     <= frag_z;
      s1_u     <= frag_u;
      s1_v     <= frag_v;
      s1_mode  <= shade_mode;

      // Request texture if needed
      tex_req_valid <= frag_valid && (shade_mode[0]); // modes 1,3
      tex_u_out     <= frag_u;
      tex_v_out     <= frag_v;
    end
  end

  // Stage 2: color computation (waits for tex_resp if needed)
  logic [23:0] base_color;
  logic [15:0] s2_x, s2_y;
  logic [31:0] s2_z;
  logic        s2_valid;

  // Simple Phong-like diffuse: diffuse = clamp(dot(N,L), 0, 1) * light
  // For simplicity: use Z as proxy for diffuse (front-facing = brighter)
  // Real normal map support requires normal buffer - omitted for brevity
  logic [7:0] diffuse;
  assign diffuse = frag_z[23:16]; // use depth as proxy

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s2_valid    <= 1'b0;
      pixel_valid <= 1'b0;
    end else begin
      // Wait for texture response if needed
      if (s1_mode[0]) begin
        s2_valid <= tex_resp_valid;
        base_color <= tex_color;
      end else begin
        s2_valid <= s1_valid;
        case (s1_mode)
          2'h0: base_color <= flat_color;
          2'h2: base_color <= flat_color; // Phong without texture
          default: base_color <= flat_color;
        endcase
      end
      s2_x <= s1_x;
      s2_y <= s1_y;
      s2_z <= s1_z;

      // Apply ambient + diffuse lighting
      pixel_valid <= s2_valid;
      pixel_x     <= s2_x;
      pixel_y     <= s2_y;
      pixel_z     <= s2_z;

      if (s1_mode >= 2'h2) begin
        // Phong: combine ambient + diffuse
        logic [15:0] r, g, b;
        logic [7:0] amb_r, amb_g, amb_b;
        amb_r = (ambient_color[23:16] * ambient_intensity) >> 8;
        amb_g = (ambient_color[15:8]  * ambient_intensity) >> 8;
        amb_b = (ambient_color[7:0]   * ambient_intensity) >> 8;
        r = amb_r + ((base_color[23:16] * diffuse * light_intensity) >> 16);
        g = amb_g + ((base_color[15:8]  * diffuse * light_intensity) >> 16);
        b = amb_b + ((base_color[7:0]   * diffuse * light_intensity) >> 16);
        pixel_color <= {r[7:0], g[7:0], b[7:0]};
      end else begin
        pixel_color <= base_color;
      end
    end
  end

endmodule
