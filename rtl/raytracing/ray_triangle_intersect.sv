// Ray-triangle intersection: Moller-Trumbore algorithm
// Q15.16 fixed-point arithmetic
// Latency: 12 cycles pipeline
module ray_triangle_intersect (
  input  logic        clk,
  input  logic        rst_n,
  // Ray
  input  logic        ray_valid,
  input  logic [31:0] ray_ox, ray_oy, ray_oz,  // origin
  input  logic [31:0] ray_dx, ray_dy, ray_dz,  // direction (normalized)
  input  logic [31:0] ray_tmin, ray_tmax,       // t range
  // Triangle
  input  logic [31:0] v0x, v0y, v0z,
  input  logic [31:0] v1x, v1y, v1z,
  input  logic [31:0] v2x, v2y, v2z,
  // Result
  output logic        hit_valid,
  output logic        hit,            // 1 if intersection found
  output logic [31:0] hit_t,          // parameter t
  output logic [31:0] hit_u, hit_v   // barycentric coords
);

  // Moller-Trumbore:
  // edge1 = v1 - v0
  // edge2 = v2 - v0
  // h = ray_d x edge2
  // a = edge1 . h
  // if |a| < eps: parallel -> miss
  // f = 1/a
  // s = ray_o - v0
  // u = f * (s . h)
  // if u < 0 or u > 1: miss
  // q = s x edge1
  // v = f * (ray_d . q)
  // if v < 0 or u+v > 1: miss
  // t = f * (edge2 . q)
  // if t < tmin or t > tmax: miss

  // 12-stage pipeline (simplified: one operation per stage)
  logic [31:0] e1x,e1y,e1z;  // edge1
  logic [31:0] e2x,e2y,e2z;  // edge2
  logic [31:0] hx, hy, hz;   // h = d x e2
  logic [31:0] a;             // dot(e1, h)
  logic [31:0] sx, sy, sz;   // s = o - v0
  logic [31:0] u;
  logic [31:0] qx, qy, qz;  // q = s x e1
  logic [31:0] v_val;
  logic [31:0] t_val;
  logic [12:0] valid_pipe;

  // Fixed-point multiply (Q15.16 * Q15.16 -> Q15.16)
  function automatic logic [31:0] fpmul(input logic [31:0] a, b);
    logic [63:0] p;
    p = $signed(a) * $signed(b);
    return p[47:16];
  endfunction

  // Cross product (Q15.16)
  function automatic logic [31:0] cross_x(
    input logic [31:0] ax,ay,az, bx,by,bz);
    return fpmul(ay,bz) - fpmul(az,by);
  endfunction
  function automatic logic [31:0] cross_y(
    input logic [31:0] ax,ay,az, bx,by,bz);
    return fpmul(az,bx) - fpmul(ax,bz);
  endfunction
  function automatic logic [31:0] cross_z(
    input logic [31:0] ax,ay,az, bx,by,bz);
    return fpmul(ax,by) - fpmul(ay,bx);
  endfunction

  // Dot product
  function automatic logic [31:0] dot(
    input logic [31:0] ax,ay,az, bx,by,bz);
    return fpmul(ax,bx) + fpmul(ay,by) + fpmul(az,bz);
  endfunction

  // Approximate reciprocal (Newton-Raphson, 2 iterations)
  // Good enough for fixed-point: 1/a ~= initial guess refined
  function automatic logic [31:0] fp_inv(input logic [31:0] a);
    // Simple table-based: for synthesis use DSP divider
    // Here: shift-based approximation
    logic [31:0] r;
    if (a == 0) return 32'h7FFFFFFF;
    r = 32'h00010000; // 1.0 in Q15.16
    // Two Newton steps: r = r * (2 - a*r)
    r = fpmul(r, (32'h00020000 - fpmul(a, r)));
    r = fpmul(r, (32'h00020000 - fpmul(a, r)));
    return r;
  endfunction

  // Pipeline registers
  logic [31:0] p_e1x[12], p_e1y[12], p_e1z[12];
  logic [31:0] p_e2x[12], p_e2y[12], p_e2z[12];
  logic [31:0] p_hx[12],  p_hy[12],  p_hz[12];
  logic [31:0] p_a[12], p_f[12];
  logic [31:0] p_sx[12], p_sy[12], p_sz[12];
  logic [31:0] p_u[12];
  logic [31:0] p_qx[12], p_qy[12], p_qz[12];
  logic [31:0] p_v[12], p_t[12];
  logic [31:0] p_tmin[12], p_tmax[12];
  logic        p_miss[12];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_pipe <= '0;
      hit_valid  <= 1'b0;
      hit        <= 1'b0;
    end else begin
      valid_pipe <= {valid_pipe[11:0], ray_valid};

      // Stage 0: compute edges and h
      p_e1x[0] <= v1x - v0x; p_e1y[0] <= v1y - v0y; p_e1z[0] <= v1z - v0z;
      p_e2x[0] <= v2x - v0x; p_e2y[0] <= v2y - v0y; p_e2z[0] <= v2z - v0z;
      p_tmin[0] <= ray_tmin;  p_tmax[0] <= ray_tmax;

      // Stage 1: h = d x e2
      p_e1x[1] <= p_e1x[0]; p_e1y[1] <= p_e1y[0]; p_e1z[1] <= p_e1z[0];
      p_e2x[1] <= p_e2x[0]; p_e2y[1] <= p_e2y[0]; p_e2z[1] <= p_e2z[0];
      p_hx[1] <= cross_x(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_hy[1] <= cross_y(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_hz[1] <= cross_z(ray_dx,ray_dy,ray_dz, p_e2x[0],p_e2y[0],p_e2z[0]);
      p_tmin[1] <= p_tmin[0]; p_tmax[1] <= p_tmax[0];

      // Stage 2: a = dot(e1, h)
      p_a[2] <= dot(p_e1x[1],p_e1y[1],p_e1z[1], p_hx[1],p_hy[1],p_hz[1]);
      for (int i = 0; i < 12; i++) begin
        p_e1x[2] <= p_e1x[1]; p_e1y[2] <= p_e1y[1]; p_e1z[2] <= p_e1z[1];
        p_hx[2]  <= p_hx[1];  p_hy[2]  <= p_hy[1];  p_hz[2]  <= p_hz[1];
      end
      p_miss[2] <= (p_a[2] > -32'h00000010 && p_a[2] < 32'h00000010); // near-zero
      p_tmin[2] <= p_tmin[1]; p_tmax[2] <= p_tmax[1];

      // Stage 3: f = 1/a, s = o - v0
      p_f[3] <= fp_inv(p_a[2]);
      p_sx[3] <= ray_ox - v0x; p_sy[3] <= ray_oy - v0y; p_sz[3] <= ray_oz - v0z;
      p_miss[3] <= p_miss[2];
      p_hx[3] <= p_hx[2]; p_hy[3] <= p_hy[2]; p_hz[3] <= p_hz[2];
      p_e1x[3] <= p_e1x[2]; p_e1y[3] <= p_e1y[2]; p_e1z[3] <= p_e1z[2];
      p_tmin[3] <= p_tmin[2]; p_tmax[3] <= p_tmax[2];

      // Stage 4: u = f * dot(s, h)
      p_u[4] <= fpmul(p_f[3], dot(p_sx[3],p_sy[3],p_sz[3], p_hx[3],p_hy[3],p_hz[3]));
      p_miss[4] <= p_miss[3] || (p_u[4] < 0) || (p_u[4] > 32'h00010000);
      for (int i = 0; i < 12; i++) begin
        p_f[4]  <= p_f[3];
        p_sx[4] <= p_sx[3]; p_sy[4] <= p_sy[3]; p_sz[4] <= p_sz[3];
        p_e1x[4]<= p_e1x[3]; p_e1y[4]<= p_e1y[3]; p_e1z[4]<= p_e1z[3];
      end
      p_tmin[4] <= p_tmin[3]; p_tmax[4] <= p_tmax[3];

      // Stage 5: q = s x e1
      p_qx[5] <= cross_x(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_qy[5] <= cross_y(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_qz[5] <= cross_z(p_sx[4],p_sy[4],p_sz[4], p_e1x[4],p_e1y[4],p_e1z[4]);
      p_f[5]  <= p_f[4];
      p_u[5]  <= p_u[4];
      p_miss[5] <= p_miss[4];
      p_tmin[5] <= p_tmin[4]; p_tmax[5] <= p_tmax[4];

      // Stage 6: v = f * dot(d, q)
      p_v[6] <= fpmul(p_f[5], dot(ray_dx,ray_dy,ray_dz, p_qx[5],p_qy[5],p_qz[5]));
      p_miss[6] <= p_miss[5] || (p_v[6] < 0) ||
                   ((p_u[5] + p_v[6]) > 32'h00010000);
      p_f[6]  <= p_f[5];
      p_u[6]  <= p_u[5];
      p_qx[6] <= p_qx[5]; p_qy[6] <= p_qy[5]; p_qz[6] <= p_qz[5];
      p_tmin[6] <= p_tmin[5]; p_tmax[6] <= p_tmax[5];

      // Stage 7: t = f * dot(e2, q)
      p_t[7] <= fpmul(p_f[6], dot(p_e2x[0],p_e2y[0],p_e2z[0],
                                   p_qx[6],p_qy[6],p_qz[6]));
      p_miss[7] <= p_miss[6];
      p_u[7]  <= p_u[6];
      p_v[7]  <= p_v[6];
      p_tmin[7] <= p_tmin[6]; p_tmax[7] <= p_tmax[6];

      // Stage 8: final hit test
      p_miss[8] <= p_miss[7] || (p_t[7] < p_tmin[7]) || (p_t[7] > p_tmax[7]);
      p_t[8] <= p_t[7];
      p_u[8] <= p_u[7];
      p_v[8] <= p_v[7];

      // Output
      hit_valid <= valid_pipe[11];
      hit       <= !p_miss[8];
      hit_t     <= p_t[8];
      hit_u     <= p_u[8];
      hit_v     <= p_v[8];
    end
  end

endmodule
