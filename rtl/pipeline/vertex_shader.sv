// Vertex shader pipeline: transforms 3D vertices to screen space
// 4x4 matrix multiply engine + perspective divide
// Processes one vertex every 16 cycles (matrix mul latency)
module vertex_shader (
  input  logic        clk,
  input  logic        rst_n,
  // Vertex input (XYZ + W, Q15.16 fixed-point)
  input  logic        vtx_valid,
  input  logic [31:0] vtx_x,
  input  logic [31:0] vtx_y,
  input  logic [31:0] vtx_z,
  input  logic [31:0] vtx_w,
  input  logic [31:0] vtx_u,   // texture coord
  input  logic [31:0] vtx_v,
  // MVP matrix (4x4 = 16 elements, row-major, Q15.16)
  input  logic [31:0] mvp [0:15],
  // Screen viewport
  input  logic [15:0] viewport_w,   // screen width
  input  logic [15:0] viewport_h,   // screen height
  // Transformed output (screen space integer coords)
  output logic        out_valid,
  output logic [15:0] out_sx,       // screen x [0..viewport_w)
  output logic [15:0] out_sy,       // screen y [0..viewport_h)
  output logic [31:0] out_z,        // depth (for z-buffer)
  output logic [31:0] out_w_inv,    // 1/w for perspective correct interp
  output logic [31:0] out_u,
  output logic [31:0] out_v
);

  // Pipeline: 4 stages (one dot-product per row per stage)
  // Stage 1-4: compute clip-space [cx,cy,cz,cw]
  // Stage 5: perspective divide, viewport map

  logic [63:0] cx_acc, cy_acc, cz_acc, cw_acc;

  // 4-stage MAC for matrix-vector multiply
  // cx = mvp[0]*x + mvp[1]*y + mvp[2]*z + mvp[3]*w
  logic [31:0] p_x, p_y, p_z, p_w, p_u, p_v;
  logic [3:0]  stage_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      stage_valid <= '0;
      out_valid   <= 1'b0;
    end else begin
      // Stage 0 -> 1: latch inputs, start partial products
      stage_valid[0] <= vtx_valid;
      p_x <= vtx_x; p_y <= vtx_y; p_z <= vtx_z; p_w <= vtx_w;
      p_u <= vtx_u; p_v <= vtx_v;

      // Stage 1 -> 2: first two terms
      stage_valid[1] <= stage_valid[0];
      cx_acc <= ($signed(mvp[0]) * $signed(p_x)) + ($signed(mvp[1]) * $signed(p_y));
      cy_acc <= ($signed(mvp[4]) * $signed(p_x)) + ($signed(mvp[5]) * $signed(p_y));
      cz_acc <= ($signed(mvp[8]) * $signed(p_x)) + ($signed(mvp[9]) * $signed(p_y));
      cw_acc <= ($signed(mvp[12])* $signed(p_x)) + ($signed(mvp[13])* $signed(p_y));

      // Stage 2 -> 3: add last two terms
      stage_valid[2] <= stage_valid[1];
      cx_acc <= cx_acc + ($signed(mvp[2]) * $signed(p_z)) + ($signed(mvp[3]) * $signed(p_w));
      cy_acc <= cy_acc + ($signed(mvp[6]) * $signed(p_z)) + ($signed(mvp[7]) * $signed(p_w));
      cz_acc <= cz_acc + ($signed(mvp[10])* $signed(p_z)) + ($signed(mvp[11])* $signed(p_w));
      cw_acc <= cw_acc + ($signed(mvp[14])* $signed(p_z)) + ($signed(mvp[15])* $signed(p_w));

      // Stage 3 -> 4: perspective divide + viewport transform
      stage_valid[3] <= stage_valid[2];
      if (stage_valid[2]) begin
        logic [31:0] cx, cy, cz, cw;
        // Q15.16: shift back by 16 after multiply
        cx = cx_acc[47:16];
        cy = cy_acc[47:16];
        cz = cz_acc[47:16];
        cw = cw_acc[47:16];

        // Perspective divide: NDC coords
        if (cw != 0) begin
          logic [31:0] x_ndc, y_ndc;
          // NDC = clip_xy / clip_w in Q15.16
          x_ndc = (cx << 16) / cw;  // -1..+1 in Q15.16
          y_ndc = (cy << 16) / cw;
          out_z     <= (cz << 16) / cw;
          out_w_inv <= (32'h00010000 << 16) / cw; // 1/w Q15.16

          // Viewport: map NDC [-1,1] to [0, viewport_w/h]
          // sx = (x_ndc + 1.0) * 0.5 * viewport_w
          out_sx <= ((x_ndc + 32'h00010000) >> 1) * viewport_w >> 16;
          out_sy <= ((32'h00010000 - y_ndc) >> 1) * viewport_h >> 16; // flip Y
        end
        out_u     <= p_u;
        out_v     <= p_v;
        out_valid <= stage_valid[2];
      end else begin
        out_valid <= 1'b0;
      end
    end
  end

endmodule
