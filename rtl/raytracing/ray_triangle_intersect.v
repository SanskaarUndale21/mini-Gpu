// Ray-triangle intersection: Moller-Trumbore algorithm
// Q15.16 fixed-point arithmetic, 12-stage pipeline
module ray_triangle_intersect (
  input         clk,
  input         rst_n,
  input         ray_valid,
  input  [31:0] ray_ox, ray_oy, ray_oz,
  input  [31:0] ray_dx, ray_dy, ray_dz,
  input  [31:0] ray_tmin, ray_tmax,
  input  [31:0] v0x, v0y, v0z,
  input  [31:0] v1x, v1y, v1z,
  input  [31:0] v2x, v2y, v2z,
  output reg        hit_valid,
  output reg        hit,
  output reg [31:0] hit_t,
  output reg [31:0] hit_u, hit_v
);

  function [31:0] fpmul;
    input [31:0] a, b;
    reg [63:0] p;
    p = $signed(a) * $signed(b);
    fpmul = p[47:16];
  endfunction

  function [31:0] cross_x;
    input [31:0] ax, ay, az, bx, by, bz;
    cross_x = fpmul(ay,bz) - fpmul(az,by);
  endfunction

  function [31:0] cross_y;
    input [31:0] ax, ay, az, bx, by, bz;
    cross_y = fpmul(az,bx) - fpmul(ax,bz);
  endfunction

  function [31:0] cross_z;
    input [31:0] ax, ay, az, bx, by, bz;
    cross_z = fpmul(ax,by) - fpmul(ay,bx);
  endfunction

  function [31:0] dot3;
    input [31:0] ax, ay, az, bx, by, bz;
    dot3 = fpmul(ax,bx) + fpmul(ay,by) + fpmul(az,bz);
  endfunction

  function [31:0] fp_inv;
    input [31:0] a;
    reg [31:0] r;
    if (a == 32'h0) fp_inv = 32'h7FFFFFFF;
    else begin
      r = 32'h00010000;
      r = fpmul(r, (32'h00020000 - fpmul(a, r)));
      r = fpmul(r, (32'h00020000 - fpmul(a, r)));
      fp_inv = r;
    end
  endfunction

  reg [31:0] p_e1x [0:11], p_e1y [0:11], p_e1z [0:11];
  reg [31:0] p_e2x [0:11], p_e2y [0:11], p_e2z [0:11];
  reg [31:0] p_hx  [0:11], p_hy  [0:11], p_hz  [0:11];
  reg [31:0] p_a   [0:11], p_f   [0:11];
  reg [31:0] p_sx  [0:11], p_sy  [0:11], p_sz  [0:11];
  reg [31:0] p_u   [0:11];
  reg [31:0] p_qx  [0:11], p_qy  [0:11], p_qz  [0:11];
  reg [31:0] p_v   [0:11], p_t   [0:11];
  reg [31:0] p_tmin[0:11], p_tmax[0:11];
  reg        p_miss[0:11];
  reg [12:0] valid_pipe;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_pipe <= 13'h0;
      hit_valid  <= 1'b0;
      hit        <= 1'b0;
    end else begin
      valid_pipe <= {valid_pipe[11:0], ray_valid};

      // Stage 0: compute edges
      p_e1x[0] <= v1x - v0x; p_e1y[0] <= v1y - v0y; p_e1z[0] <= v1z - v0z;
      p_e2x[0] <= v2x - v0x; p_e2y[0] <= v2y - v0y; p_e2z[0] <= v2z - v0z;
      p_tmin[0] <= ray_tmin; p_tmax[0] <= ray_tmax;

      // Stage 1: h = d x e2
      p_e1x[1] <= p_e1x[0]; p_e1y[1] <= p_e1y[0]; p_e1z[1] <= p_e1z[0];
      p_e2x[1] <= p_e2x[0]; p_e2y[1] <= p_e2y[0]; p_e2z[1] <= p_e2z[0];
      p_hx[1] <= cross_x(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_hy[1] <= cross_y(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_hz[1] <= cross_z(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_tmin[1] <= p_tmin[0]; p_tmax[1] <= p_tmax[0];

      // Stage 2: a = dot(e1, h)
      p_a[2]   <= dot3(p_e1x[1],p_e1y[1],p_e1z[1], p_hx[1],p_hy[1],p_hz[1]);
      p_e1x[2] <= p_e1x[1]; p_e1y[2] <= p_e1y[1]; p_e1z[2] <= p_e1z[1];
      p_hx[2]  <= p_hx[1];  p_hy[2]  <= p_hy[1];  p_hz[2]  <= p_hz[1];
      p_miss[2] <= 1'b0;
      p_tmin[2] <= p_tmin[1]; p_tmax[2] <= p_tmax[1];

      // Stage 3: f = 1/a, s = o - v0
      p_f[3]  <= fp_inv(p_a[2]);
      p_sx[3] <= ray_ox - v0x; p_sy[3] <= ray_oy - v0y; p_sz[3] <= ray_oz - v0z;
      p_miss[3]  <= p_miss[2] || (p_a[2] > -32'h00000010 && p_a[2] < 32'h00000010);
      p_hx[3]  <= p_hx[2]; p_hy[3] <= p_hy[2]; p_hz[3] <= p_hz[2];
      p_e1x[3] <= p_e1x[2]; p_e1y[3] <= p_e1y[2]; p_e1z[3] <= p_e1z[2];
      p_tmin[3] <= p_tmin[2]; p_tmax[3] <= p_tmax[2];

      // Stage 4: u = f * dot(s, h)
      p_u[4]   <= fpmul(p_f[3], dot3(p_sx[3],p_sy[3],p_sz[3], p_hx[3],p_hy[3],p_hz[3]));
      p_f[4]   <= p_f[3];
      p_sx[4]  <= p_sx[3]; p_sy[4] <= p_sy[3]; p_sz[4] <= p_sz[3];
      p_e1x[4] <= p_e1x[3]; p_e1y[4] <= p_e1y[3]; p_e1z[4] <= p_e1z[3];
      p_miss[4] <= p_miss[3];
      p_tmin[4] <= p_tmin[3]; p_tmax[4] <= p_tmax[3];

      // Stage 5: q = s x e1; check u range
      p_qx[5] <= cross_x(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_qy[5] <= cross_y(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_qz[5] <= cross_z(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_f[5]  <= p_f[4];
      p_u[5]  <= p_u[4];
      p_miss[5] <= p_miss[4] || (p_u[4] < 32'h0) || (p_u[4] > 32'h00010000);
      p_tmin[5] <= p_tmin[4]; p_tmax[5] <= p_tmax[4];

      // Stage 6: v = f * dot(d, q)
      p_v[6]  <= fpmul(p_f[5], dot3(ray_dx,ray_dy,ray_dz, p_qx[5],p_qy[5],p_qz[5]));
      p_f[6]  <= p_f[5];
      p_u[6]  <= p_u[5];
      p_qx[6] <= p_qx[5]; p_qy[6] <= p_qy[5]; p_qz[6] <= p_qz[5];
      p_miss[6] <= p_miss[5];
      p_tmin[6] <= p_tmin[5]; p_tmax[6] <= p_tmax[5];

      // Stage 7: t = f * dot(e2, q); check v range
      p_t[7]  <= fpmul(p_f[6], dot3(p_e2x[0],p_e2y[0],p_e2z[0], p_qx[6],p_qy[6],p_qz[6]));
      p_miss[7] <= p_miss[6] || (p_v[6] < 32'h0) || ((p_u[5] + p_v[6]) > 32'h00010000);
      p_u[7]  <= p_u[6];
      p_v[7]  <= p_v[6];
      p_tmin[7] <= p_tmin[6]; p_tmax[7] <= p_tmax[6];

      // Stage 8: final hit test
      p_miss[8] <= p_miss[7] || (p_t[7] < p_tmin[7]) || (p_t[7] > p_tmax[7]);
      p_t[8]    <= p_t[7];
      p_u[8]    <= p_u[7];
      p_v[8]    <= p_v[7];

      // Output
      hit_valid <= valid_pipe[11];
      hit       <= !p_miss[8];
      hit_t     <= p_t[8];
      hit_u     <= p_u[8];
      hit_v     <= p_v[8];
    end
  end

endmodule
