// Scanline rasterizer with barycentric interpolation
// Processes one triangle at a time, outputs covered fragments
// Uses edge equations for inside-triangle test
module rasterizer #(
  parameter int SCREEN_W = 640,
  parameter int SCREEN_H = 480
) (
  input  logic        clk,
  input  logic        rst_n,
  // Triangle input
  input  logic        tri_valid,
  input  logic        tri_backface,
  input  logic [15:0] x0, y0, x1, y1, x2, y2,
  input  logic [31:0] z0, z1, z2,
  input  logic [31:0] u0, v0, u1, v1, u2, v2,
  // Fragment output
  output logic        frag_valid,
  output logic [15:0] frag_x,
  output logic [15:0] frag_y,
  output logic [31:0] frag_z,      // interpolated depth
  output logic [31:0] frag_u,      // interpolated U
  output logic [31:0] frag_v,      // interpolated V
  // Busy (not ready for new triangle)
  output logic        busy
);

  // Edge function: determines which side of edge a point is on
  // E(p) = (p.x - v0.x)*(v1.y - v0.y) - (p.y - v0.y)*(v1.x - v0.x)
  function automatic logic signed [31:0] edge_func(
    input logic [15:0] px, py,
    input logic [15:0] ax, ay,
    input logic [15:0] bx, by
  );
    return ($signed({16'h0,px}) - $signed({16'h0,ax})) *
           ($signed({16'h0,by}) - $signed({16'h0,ay})) -
           ($signed({16'h0,py}) - $signed({16'h0,ay})) *
           ($signed({16'h0,bx}) - $signed({16'h0,ax}));
  endfunction

  typedef enum logic [1:0] {
    R_IDLE  = 2'h0,
    R_SETUP = 2'h1,
    R_SCAN  = 2'h2
  } rast_state_t;

  rast_state_t state;

  // Bounding box
  logic [15:0] bb_xmin, bb_xmax, bb_ymin, bb_ymax;
  logic [15:0] scan_x, scan_y;

  // Saved triangle
  logic [15:0] sx0,sy0,sx1,sy1,sx2,sy2;
  logic [31:0] sz0,sz1,sz2,su0,sv0,su1,sv1,su2,sv2;

  // Area of triangle (for barycentric normalization)
  logic signed [31:0] area;
  logic signed [31:0] w0, w1, w2;
  logic [31:0]        area_inv;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= R_IDLE;
      busy       <= 1'b0;
      frag_valid <= 1'b0;
    end else begin
      frag_valid <= 1'b0;

      case (state)
        R_IDLE: begin
          busy <= 1'b0;
          if (tri_valid && !tri_backface) begin
            sx0 <= x0; sy0 <= y0;
            sx1 <= x1; sy1 <= y1;
            sx2 <= x2; sy2 <= y2;
            sz0 <= z0; sz1 <= z1; sz2 <= z2;
            su0 <= u0; sv0 <= v0;
            su1 <= u1; sv1 <= v1;
            su2 <= u2; sv2 <= v2;
            state <= R_SETUP;
            busy  <= 1'b1;
          end
        end

        R_SETUP: begin
          // Compute bounding box, clamped to screen
          bb_xmin <= (x0 < x1) ? ((x0 < x2) ? x0 : x2) : ((x1 < x2) ? x1 : x2);
          bb_xmax <= (x0 > x1) ? ((x0 > x2) ? x0 : x2) : ((x1 > x2) ? x1 : x2);
          bb_ymin <= (y0 < y1) ? ((y0 < y2) ? y0 : y2) : ((y1 < y2) ? y1 : y2);
          bb_ymax <= (y0 > y1) ? ((y0 > y2) ? y0 : y2) : ((y1 > y2) ? y1 : y2);
          // Clamp to screen
          if (bb_xmax >= SCREEN_W) bb_xmax <= SCREEN_W - 1;
          if (bb_ymax >= SCREEN_H) bb_ymax <= SCREEN_H - 1;
          // Triangle area
          area <= edge_func(sx0, sy0, sx1, sy1, sx2, sy2);
          scan_x <= bb_xmin;
          scan_y <= bb_ymin;
          state  <= R_SCAN;
        end

        R_SCAN: begin
          // Test pixel (scan_x, scan_y)
          w0 = edge_func(scan_x, scan_y, sx1, sy1, sx2, sy2);
          w1 = edge_func(scan_x, scan_y, sx2, sy2, sx0, sy0);
          w2 = edge_func(scan_x, scan_y, sx0, sy0, sx1, sy1);

          // Support both CW and CCW: all weights must share sign of area
          if (area != 0 &&
              ((area > 0) ? (w0 >= 0 && w1 >= 0 && w2 >= 0) :
                            (w0 <= 0 && w1 <= 0 && w2 <= 0))) begin
            // Inside triangle: emit fragment with interpolated attrs
            frag_valid <= 1'b1;
            frag_x     <= scan_x;
            frag_y     <= scan_y;
            // Barycentric: b0=w0/area, b1=w1/area, b2=w2/area
            // Interpolate z
            frag_z <= (sz0 * w0[15:0] + sz1 * w1[15:0] + sz2 * w2[15:0]) /
                       area[15:0];
            frag_u <= (su0 * w0[15:0] + su1 * w1[15:0] + su2 * w2[15:0]) /
                       area[15:0];
            frag_v <= (sv0 * w0[15:0] + sv1 * w1[15:0] + sv2 * w2[15:0]) /
                       area[15:0];
          end

          // Advance scan position
          if (scan_x < bb_xmax) begin
            scan_x <= scan_x + 1;
          end else begin
            scan_x <= bb_xmin;
            if (scan_y < bb_ymax) begin
              scan_y <= scan_y + 1;
            end else begin
              state <= R_IDLE;
              busy  <= 1'b0;
            end
          end
        end

        default: state <= R_IDLE;
      endcase
    end
  end

endmodule
