// Texture unit: UV -> RGB sampling with bilinear filtering
// Texture stored in dedicated BRAM region
import gpu_pkg::*;

module texture_cache #(
  parameter int TEX_WIDTH  = 256,
  parameter int TEX_HEIGHT = 256,
  parameter int CACHE_LINES = 64   // 64 cache lines
) (
  input  logic        clk,
  input  logic        rst_n,
  // Texture fetch request (UV in 16.16 fixed point)
  input  logic        req_valid,
  input  logic [31:0] req_u,    // U coordinate [15:0] integer [31:16] frac
  input  logic [31:0] req_v,    // V coordinate
  input  logic        bilinear, // enable bilinear filtering
  // Response
  output logic [23:0] resp_color, // RGB888
  output logic        resp_valid,
  // Texture memory load port (from DMA)
  input  logic        tex_wr_en,
  input  logic [15:0] tex_wr_addr,
  input  logic [23:0] tex_wr_data
);

  // Texture BRAM: TEX_WIDTH x TEX_HEIGHT x 24-bit RGB
  logic [23:0] tex_mem [0:TEX_WIDTH*TEX_HEIGHT-1];

  // Simple cache: direct-mapped, 64 lines
  localparam int LINE_WORDS = 8; // 8 texels per cache line
  logic [23:0]  tcache_data  [0:CACHE_LINES-1][0:LINE_WORDS-1];
  logic [15:0]  tcache_tag   [0:CACHE_LINES-1];
  logic         tcache_valid [0:CACHE_LINES-1];

  // Texture memory write
  always_ff @(posedge clk) begin
    if (tex_wr_en)
      tex_mem[tex_wr_addr] <= tex_wr_data;
  end

  // UV to texel coordinate
  logic [7:0]  u_int, v_int;
  logic [7:0]  u_frac, v_frac;
  logic [15:0] texel_addr;
  logic [15:0] texel_addr_u1, texel_addr_v1, texel_addr_uv1;

  assign u_int  = req_u[23:16] % TEX_WIDTH;
  assign v_int  = req_v[23:16] % TEX_HEIGHT;
  assign u_frac = req_u[15:8];
  assign v_frac = req_v[15:8];
  assign texel_addr    = v_int * TEX_WIDTH + u_int;
  assign texel_addr_u1 = v_int * TEX_WIDTH + ((u_int + 1) % TEX_WIDTH);
  assign texel_addr_v1 = ((v_int + 1) % TEX_HEIGHT) * TEX_WIDTH + u_int;
  assign texel_addr_uv1= ((v_int + 1) % TEX_HEIGHT) * TEX_WIDTH + ((u_int + 1) % TEX_WIDTH);

  // Pipeline: 2 cycles
  logic [23:0] s1_c00, s1_c10, s1_c01, s1_c11;
  logic [7:0]  s1_uf, s1_vf;
  logic        s1_bilinear;
  logic        s1_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_valid    <= 1'b0;
      resp_valid  <= 1'b0;
      resp_color  <= '0;
    end else begin
      s1_valid    <= req_valid;
      s1_bilinear <= bilinear;
      s1_uf       <= u_frac;
      s1_vf       <= v_frac;
      // Direct texture fetch (no cache miss on BRAM)
      s1_c00 <= tex_mem[texel_addr];
      s1_c10 <= tex_mem[texel_addr_u1];
      s1_c01 <= tex_mem[texel_addr_v1];
      s1_c11 <= tex_mem[texel_addr_uv1];

      // Bilinear interpolation stage
      resp_valid <= s1_valid;
      if (s1_bilinear) begin
        // Bilinear: lerp(lerp(c00,c10,uf), lerp(c01,c11,uf), vf)
        logic [15:0] r, g, b;
        logic [7:0] uf1, vf1;
        uf1 = 8'hFF - s1_uf;
        vf1 = 8'hFF - s1_vf;
        r = (s1_c00[23:16] * uf1 * vf1 +
             s1_c10[23:16] * s1_uf * vf1 +
             s1_c01[23:16] * uf1  * s1_vf +
             s1_c11[23:16] * s1_uf * s1_vf) >> 16;
        g = (s1_c00[15:8] * uf1 * vf1 +
             s1_c10[15:8] * s1_uf * vf1 +
             s1_c01[15:8] * uf1  * s1_vf +
             s1_c11[15:8] * s1_uf * s1_vf) >> 16;
        b = (s1_c00[7:0] * uf1 * vf1 +
             s1_c10[7:0] * s1_uf * vf1 +
             s1_c01[7:0] * uf1  * s1_vf +
             s1_c11[7:0] * s1_uf * s1_vf) >> 16;
        resp_color <= {r[7:0], g[7:0], b[7:0]};
      end else begin
        resp_color <= s1_c00;
      end
    end
  end

endmodule
