// Scanline rasterizer with barycentric interpolation
module rasterizer #(
  parameter int SCREEN_W = 640,
  parameter int SCREEN_H = 480
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        tri_valid,
  input  logic        tri_backface,
  input  logic [15:0] x0, y0, x1, y1, x2, y2,
  input  logic [31:0] z0, z1, z2,
  input  logic [31:0] u0, v0, u1, v1, u2, v2,
  output logic        frag_valid,
  output logic [15:0] frag_x, frag_y,
  output logic [31:0] frag_z, frag_u, frag_v,
  output logic        busy
);

  // Edge function: E(p,a,b) = (px-ax)*(by-ay) - (py-ay)*(bx-ax)
  function automatic logic signed [31:0] edge_func(
    input logic [15:0] px, py, ax, ay, bx, by
  );
    return ($signed({16'h0, px}) - $signed({16'h0, ax})) *
           ($signed({16'h0, by}) - $signed({16'h0, ay})) -
           ($signed({16'h0, py}) - $signed({16'h0, ay})) *
           ($signed({16'h0, bx}) - $signed({16'h0, ax}));
  endfunction

  typedef enum logic [1:0] {
    R_IDLE  = 2'h0,
    R_SETUP = 2'h1,
    R_SCAN  = 2'h2
  } rast_state_t;

  rast_state_t state;

  logic [15:0] bb_xmin, bb_xmax, bb_ymin, bb_ymax;
  logic [15:0] scan_x,  scan_y;
  logic [15:0] sx0, sy0, sx1, sy1, sx2, sy2;
  logic [31:0] sz0, sz1, sz2, su0, sv0, su1, sv1, su2, sv2;
  logic signed [31:0] area;

  // Edge weights (computed combinationally from scan position)
  logic signed [31:0] w0, w1, w2;
  logic               pix_inside;
  logic               same_sign;

  always_comb begin
    w0 = edge_func(scan_x, scan_y, sx1, sy1, sx2, sy2);
    w1 = edge_func(scan_x, scan_y, sx2, sy2, sx0, sy0);
    w2 = edge_func(scan_x, scan_y, sx0, sy0, sx1, sy1);
    // Accept both CW and CCW
    if (area > 0)
      same_sign = (w0 >= 0) && (w1 >= 0) && (w2 >= 0);
    else
      same_sign = (w0 <= 0) && (w1 <= 0) && (w2 <= 0);
    pix_inside = same_sign && (area != 0);
  end

  // Bounding box helpers
  function automatic logic [15:0] min3(
    input logic [15:0] a, b, c);
    return (a < b) ? ((a < c) ? a : c) : ((b < c) ? b : c);
  endfunction
  function automatic logic [15:0] max3(
    input logic [15:0] a, b, c);
    return (a > b) ? ((a > c) ? a : c) : ((b > c) ? b : c);
  endfunction

  // Interpolation: val = (v0*w0 + v1*w1 + v2*w2) / area
  // Use 32-bit arithmetic; area is signed 32-bit, w0/w1/w2 also signed 32-bit
  function automatic logic [31:0] interp(
    input logic [31:0]        v0i, v1i, v2i,
    input logic signed [31:0] iw0, iw1, iw2, iarea
  );
    logic [63:0] num;
    num = ($signed({32'h0, v0i}) * iw0) +
          ($signed({32'h0, v1i}) * iw1) +
          ($signed({32'h0, v2i}) * iw2);
    if (iarea == 0) return v0i;
    return 32'(num / iarea);
  endfunction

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
            sx0 <= x0; sy0 <= y0; sx1 <= x1; sy1 <= y1; sx2 <= x2; sy2 <= y2;
            sz0 <= z0; sz1 <= z1; sz2 <= z2;
            su0 <= u0; sv0 <= v0; su1 <= u1; sv1 <= v1; su2 <= u2; sv2 <= v2;
            busy  <= 1'b1;
            state <= R_SETUP;
          end
        end

        R_SETUP: begin
          bb_xmin <= min3(x0, x1, x2) > 16'h0 ? min3(x0, x1, x2) : 16'h0;
          bb_xmax <= max3(x0, x1, x2) < SCREEN_W ? max3(x0, x1, x2) : SCREEN_W[15:0]-16'h1;
          bb_ymin <= min3(y0, y1, y2) > 16'h0 ? min3(y0, y1, y2) : 16'h0;
          bb_ymax <= max3(y0, y1, y2) < SCREEN_H ? max3(y0, y1, y2) : SCREEN_H[15:0]-16'h1;
          area    <= edge_func(x0, y0, x1, y1, x2, y2);
          scan_x  <= min3(x0, x1, x2);
          scan_y  <= min3(y0, y1, y2);
          state   <= R_SCAN;
        end

        R_SCAN: begin
          if (pix_inside) begin
            frag_valid <= 1'b1;
            frag_x     <= scan_x;
            frag_y     <= scan_y;
            frag_z     <= interp(sz0, sz1, sz2, w0, w1, w2, area);
            frag_u     <= interp(su0, su1, su2, w0, w1, w2, area);
            frag_v     <= interp(sv0, sv1, sv2, w0, w1, w2, area);
          end

          if (scan_x < bb_xmax) begin
            scan_x <= scan_x + 16'h1;
          end else begin
            scan_x <= bb_xmin;
            if (scan_y < bb_ymax) begin
              scan_y <= scan_y + 16'h1;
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
