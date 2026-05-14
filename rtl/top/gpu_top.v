// GPU top-level: integrates all subsystems
`include "../core/gpu_defs.vh"

module gpu_top (
  input         clk_core,
  input         clk_pixel,
  input         rst_n,
  input         cpu_cmd_valid,
  output wire   cpu_cmd_ready,
  input  [63:0] cpu_cmd_data,
  output wire   gpu_irq,
  input         irq_clear,
  output wire   vga_hsync,
  output wire   vga_vsync,
  output wire [7:0] vga_r,
  output wire [7:0] vga_g,
  output wire [7:0] vga_b,
  output wire [7:0] debug_status
);

  // ============================================================
  // Command Processor
  // ============================================================
  wire        draw_valid,     draw_ready;
  wire [31:0] draw_base_vertex, draw_vertex_count, draw_instance_count;
  wire [1:0]  draw_topology;
  wire        compute_valid,  compute_ready;
  wire [31:0] compute_grid_x, compute_grid_y;
  wire [19:0] compute_shader_pc;
  wire        dma_valid,      dma_ready;
  wire [19:0] dma_src, dma_dst;
  wire [31:0] dma_size;
  wire        dma_dir;
  wire        state_wr_en;
  wire [7:0]  state_reg_addr;
  wire [31:0] state_reg_data;

  command_processor u_cmdproc (
    .clk                (clk_core),
    .rst_n              (rst_n),
    .cpu_cmd_valid      (cpu_cmd_valid),
    .cpu_cmd_ready      (cpu_cmd_ready),
    .cpu_cmd_data       (cpu_cmd_data),
    .draw_valid         (draw_valid),
    .draw_ready         (draw_ready),
    .draw_base_vertex   (draw_base_vertex),
    .draw_vertex_count  (draw_vertex_count),
    .draw_instance_count(draw_instance_count),
    .draw_topology      (draw_topology),
    .compute_valid      (compute_valid),
    .compute_ready      (compute_ready),
    .compute_grid_x     (compute_grid_x),
    .compute_grid_y     (compute_grid_y),
    .compute_shader_pc  (compute_shader_pc),
    .dma_valid          (dma_valid),
    .dma_ready          (dma_ready),
    .dma_src_addr       (dma_src),
    .dma_dst_addr       (dma_dst),
    .dma_size           (dma_size),
    .dma_dir            (dma_dir),
    .state_wr_en        (state_wr_en),
    .state_reg_addr     (state_reg_addr),
    .state_reg_data     (state_reg_data),
    .gpu_irq            (gpu_irq),
    .irq_clear          (irq_clear)
  );

  // ============================================================
  // State registers
  // ============================================================
  reg [31:0] mvp_matrix [0:15];
  reg [1:0]  shade_mode;
  reg [23:0] ambient_color, light_color, flat_color;
  reg [7:0]  ambient_intensity, light_intensity;
  reg [15:0] viewport_w, viewport_h;
  reg [31:0] light_pos_x, light_pos_y, light_pos_z;

  integer i_st;
  always @(posedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      shade_mode        <= 2'h0;
      ambient_color     <= 24'h202020;
      ambient_intensity <= 8'h80;
      light_color       <= 24'hFFFFFF;
      light_intensity   <= 8'hC0;
      flat_color        <= 24'hFF6600;
      viewport_w        <= 16'd640;
      viewport_h        <= 16'd480;
      light_pos_x       <= 32'h00020000;
      light_pos_y       <= 32'h00020000;
      light_pos_z       <= 32'h00020000;
      for (i_st = 0; i_st < 16; i_st = i_st + 1)
        mvp_matrix[i_st] <= (i_st % 5 == 0) ? 32'h00010000 : 32'h00000000;
    end else if (state_wr_en) begin
      case (state_reg_addr)
        8'h00: shade_mode        <= state_reg_data[1:0];
        8'h01: ambient_color     <= state_reg_data[23:0];
        8'h02: ambient_intensity <= state_reg_data[7:0];
        8'h03: light_color       <= state_reg_data[23:0];
        8'h04: light_intensity   <= state_reg_data[7:0];
        8'h05: flat_color        <= state_reg_data[23:0];
        8'h10, 8'h11, 8'h12, 8'h13,
        8'h14, 8'h15, 8'h16, 8'h17,
        8'h18, 8'h19, 8'h1A, 8'h1B,
        8'h1C, 8'h1D, 8'h1E, 8'h1F:
          mvp_matrix[state_reg_addr - 8'h10] <= state_reg_data;
        default: ;
      endcase
    end
  end

  // ============================================================
  // Global Memory (flattened mem_req ports)
  // ============================================================
  wire        gmem_req_valid;
  wire        gmem_req_wr;
  wire [19:0] gmem_req_addr;
  wire [31:0] gmem_req_data;
  wire [4:0]  gmem_req_warp_id;
  wire [4:0]  gmem_req_reg_dst;
  wire [31:0] gmem_resp_data;
  wire        gmem_resp_valid;
  wire        gmem_resp_stall;

  global_memory u_gmem (
    .clk          (clk_core),
    .rst_n        (rst_n),
    .req_valid    (gmem_req_valid),
    .req_wr       (gmem_req_wr),
    .req_addr     (gmem_req_addr),
    .req_data     (gmem_req_data),
    .req_warp_id  (gmem_req_warp_id),
    .req_reg_dst  (gmem_req_reg_dst),
    .resp_data    (gmem_resp_data),
    .resp_valid   (gmem_resp_valid),
    .resp_stall   (gmem_resp_stall)
  );

  // ============================================================
  // Texture Cache
  // ============================================================
  wire        tex_req_valid;
  wire [31:0] tex_u_req, tex_v_req;
  wire [23:0] tex_color_resp;
  wire        tex_resp_valid;

  texture_cache u_tex (
    .clk         (clk_core),
    .rst_n       (rst_n),
    .req_valid   (tex_req_valid),
    .req_u       (tex_u_req),
    .req_v       (tex_v_req),
    .bilinear    (shade_mode[1]),
    .resp_color  (tex_color_resp),
    .resp_valid  (tex_resp_valid),
    .tex_wr_en   (1'b0),
    .tex_wr_addr (16'h0),
    .tex_wr_data (24'h0)
  );

  // ============================================================
  // Warp Scheduler + Instruction Fetch + SIMD Engine
  // ============================================================
  reg  [7:0]  warp_start;
  reg  [19:0] warp_pc_init   [0:7];
  reg  [31:0] warp_mask_init [0:7];
  wire        exec_done;
  wire [4:0]  exec_warp_id;
  wire [7:0]  warp_stall;
  wire [7:0]  warp_sync;
  wire        branch_taken;
  wire [19:0] branch_target;
  wire [4:0]  sched_warp_id;
  wire [19:0] sched_pc;
  wire [31:0] sched_mask;
  wire        sched_valid;
  wire [7:0]  warp_done;

  warp_scheduler #(.NW(8)) u_sched (
    .clk            (clk_core),
    .rst_n          (rst_n),
    .warp_start     (warp_start),
    .warp_pc_init   (warp_pc_init),
    .warp_mask_init (warp_mask_init),
    .exec_done      (exec_done),
    .exec_warp_id   (exec_warp_id),
    .warp_stall     (warp_stall),
    .warp_sync      (warp_sync),
    .branch_taken   (branch_taken),
    .branch_target  (branch_target),
    .sched_warp_id  (sched_warp_id),
    .sched_pc       (sched_pc),
    .sched_mask     (sched_mask),
    .sched_valid    (sched_valid),
    .pc_advance     (exec_done),
    .warp_done      (warp_done)
  );

  wire        instr_valid;
  wire [31:0] instr_out;
  wire [19:0] instr_pc;

  instruction_fetch u_ifetch (
    .clk           (clk_core),
    .rst_n         (rst_n),
    .fetch_pc      (sched_pc),
    .fetch_valid   (sched_valid),
    .stall         (1'b0),
    .branch_taken  (branch_taken),
    .branch_target (branch_target),
    .instr_valid   (instr_valid),
    .instr_out     (instr_out),
    .instr_pc      (instr_pc),
    .prog_wr_en    (1'b0),
    .prog_wr_addr  (12'h0),
    .prog_wr_data  (32'h0)
  );

  assign branch_taken  = 1'b0;
  assign branch_target = 20'h0;

  // SIMD engine - flattened mem_req ports
  wire        simd_wb_valid;
  wire [4:0]  simd_wb_warp;
  wire [4:0]  simd_wb_thread;
  wire [4:0]  simd_wb_reg;
  wire [31:0] simd_wb_data;
  wire        simd_mem_req_valid;
  wire        simd_mem_req_wr;
  wire [19:0] simd_mem_req_addr;
  wire [31:0] simd_mem_req_data;
  wire [4:0]  simd_mem_req_warp_id;
  wire [4:0]  simd_mem_req_reg_dst;
  wire        simd_tex_req;
  wire [31:0] simd_tex_u, simd_tex_v;
  wire [4:0]  simd_tex_lane;

  simd_engine u_simd (
    .clk              (clk_core),
    .rst_n            (rst_n),
    .dispatch_valid   (instr_valid),
    .instr            (instr_out),
    .thread_mask      (sched_mask),
    .warp_id          (sched_warp_id),
    .wb_valid         (simd_wb_valid),
    .wb_warp          (simd_wb_warp),
    .wb_thread        (simd_wb_thread),
    .wb_reg           (simd_wb_reg),
    .wb_data          (simd_wb_data),
    .mem_req_valid    (simd_mem_req_valid),
    .mem_req_wr       (simd_mem_req_wr),
    .mem_req_addr     (simd_mem_req_addr),
    .mem_req_data     (simd_mem_req_data),
    .mem_req_warp_id  (simd_mem_req_warp_id),
    .mem_req_reg_dst  (simd_mem_req_reg_dst),
    .mem_resp_data    (gmem_resp_data),
    .mem_resp_valid   (gmem_resp_valid),
    .tex_req_valid    (simd_tex_req),
    .tex_u            (simd_tex_u),
    .tex_v            (simd_tex_v),
    .tex_lane         (simd_tex_lane),
    .tex_color        (tex_color_resp),
    .tex_resp_valid   (tex_resp_valid),
    .exec_done        (exec_done)
  );

  assign exec_warp_id      = sched_warp_id;
  assign gmem_req_valid    = simd_mem_req_valid;
  assign gmem_req_wr       = simd_mem_req_wr;
  assign gmem_req_addr     = simd_mem_req_addr;
  assign gmem_req_data     = simd_mem_req_data;
  assign gmem_req_warp_id  = simd_mem_req_warp_id;
  assign gmem_req_reg_dst  = simd_mem_req_reg_dst;
  assign warp_stall        = gmem_resp_stall ? (8'h1 << sched_warp_id) : 8'h0;
  assign warp_sync         = 8'h0;

  // Compute dispatch
  integer i_warp;
  reg compute_ready_r;
  always @(posedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      warp_start     <= 8'h0;
      compute_ready_r<= 1'b0;
      for (i_warp = 0; i_warp < 8; i_warp = i_warp + 1) begin
        warp_pc_init  [i_warp] <= 20'h0;
        warp_mask_init[i_warp] <= 32'hFFFFFFFF;
      end
    end else begin
      warp_start     <= 8'h0;
      compute_ready_r<= 1'b0;
      if (compute_valid) begin
        for (i_warp = 0; i_warp < 8; i_warp = i_warp + 1) begin
          warp_pc_init  [i_warp] <= compute_shader_pc;
          warp_mask_init[i_warp] <= 32'hFFFFFFFF;
        end
        warp_start     <= 8'hFF;
        compute_ready_r<= 1'b1;
      end
    end
  end
  assign compute_ready = compute_ready_r;

  // ============================================================
  // Rendering Pipeline
  // ============================================================
  wire        vs_out_valid;
  wire [15:0] vs_sx, vs_sy;
  wire [31:0] vs_z, vs_w_inv, vs_u, vs_v;

  vertex_shader u_vs (
    .clk         (clk_core),
    .rst_n       (rst_n),
    .vtx_valid   (1'b0),
    .vtx_x       (32'h0),
    .vtx_y       (32'h0),
    .vtx_z       (32'h0),
    .vtx_w       (32'h00010000),
    .vtx_u       (32'h0),
    .vtx_v       (32'h0),
    .mvp         (mvp_matrix),
    .viewport_w  (viewport_w),
    .viewport_h  (viewport_h),
    .out_valid   (vs_out_valid),
    .out_sx      (vs_sx),
    .out_sy      (vs_sy),
    .out_z       (vs_z),
    .out_w_inv   (vs_w_inv),
    .out_u       (vs_u),
    .out_v       (vs_v)
  );

  wire        tri_valid, tri_backface;
  wire [15:0] tri_x0,tri_y0,tri_x1,tri_y1,tri_x2,tri_y2;
  wire [31:0] tri_z0,tri_z1,tri_z2;
  wire [31:0] tri_wi0,tri_wi1,tri_wi2;
  wire [31:0] tri_u0,tri_v0,tri_u1,tri_v1,tri_u2,tri_v2;

  primitive_assembly u_pa (
    .clk        (clk_core),
    .rst_n      (rst_n),
    .vtx_valid  (vs_out_valid),
    .vtx_sx     (vs_sx),
    .vtx_sy     (vs_sy),
    .vtx_z      (vs_z),
    .vtx_w_inv  (vs_w_inv),
    .vtx_u      (vs_u),
    .vtx_v      (vs_v),
    .tri_valid  (tri_valid),
    .tri_x0(tri_x0), .tri_y0(tri_y0),
    .tri_x1(tri_x1), .tri_y1(tri_y1),
    .tri_x2(tri_x2), .tri_y2(tri_y2),
    .tri_z0 (tri_z0),  .tri_z1 (tri_z1),  .tri_z2 (tri_z2),
    .tri_wi0(tri_wi0), .tri_wi1(tri_wi1), .tri_wi2(tri_wi2),
    .tri_u0 (tri_u0),  .tri_u1 (tri_u1),  .tri_u2 (tri_u2),
    .tri_v0 (tri_v0),  .tri_v1 (tri_v1),  .tri_v2 (tri_v2),
    .tri_backface(tri_backface)
  );

  wire        frag_valid;
  wire [15:0] frag_x, frag_y;
  wire [31:0] frag_z, frag_u, frag_v;
  wire        rast_busy;

  rasterizer #(.SCREEN_W(640), .SCREEN_H(480)) u_rast (
    .clk        (clk_core),
    .rst_n      (rst_n),
    .tri_valid  (tri_valid),
    .tri_backface(tri_backface),
    .x0(tri_x0), .y0(tri_y0),
    .x1(tri_x1), .y1(tri_y1),
    .x2(tri_x2), .y2(tri_y2),
    .z0(tri_z0), .z1(tri_z1), .z2(tri_z2),
    .u0(tri_u0), .v0(tri_v0),
    .u1(tri_u1), .v1(tri_v1),
    .u2(tri_u2), .v2(tri_v2),
    .frag_valid(frag_valid),
    .frag_x    (frag_x),
    .frag_y    (frag_y),
    .frag_z    (frag_z),
    .frag_u    (frag_u),
    .frag_v    (frag_v),
    .busy      (rast_busy)
  );

  wire        pixel_valid;
  wire [15:0] pixel_x, pixel_y;
  wire [31:0] pixel_z;
  wire [23:0] pixel_color;
  wire        fs_tex_req;
  wire [31:0] fs_tex_u, fs_tex_v;

  fragment_shader u_fs (
    .clk              (clk_core),
    .rst_n            (rst_n),
    .frag_valid       (frag_valid),
    .frag_x           (frag_x),
    .frag_y           (frag_y),
    .frag_z           (frag_z),
    .frag_u           (frag_u),
    .frag_v           (frag_v),
    .tex_req_valid    (fs_tex_req),
    .tex_u_out        (fs_tex_u),
    .tex_v_out        (fs_tex_v),
    .tex_color        (tex_color_resp),
    .tex_resp_valid   (tex_resp_valid),
    .ambient_color    (ambient_color),
    .ambient_intensity(ambient_intensity),
    .light_x          (light_pos_x),
    .light_y          (light_pos_y),
    .light_z          (light_pos_z),
    .light_color      (light_color),
    .light_intensity  (light_intensity),
    .shade_mode       (shade_mode),
    .flat_color       (flat_color),
    .pixel_valid      (pixel_valid),
    .pixel_x          (pixel_x),
    .pixel_y          (pixel_y),
    .pixel_z          (pixel_z),
    .pixel_color      (pixel_color)
  );

  assign tex_req_valid = simd_tex_req || fs_tex_req;
  assign tex_u_req     = simd_tex_req ? simd_tex_u : fs_tex_u;
  assign tex_v_req     = simd_tex_req ? simd_tex_v : fs_tex_v;

  // ============================================================
  // Framebuffer
  // ============================================================
  wire [9:0]  scan_x_vga, scan_y_vga;
  wire [23:0] scan_color;
  wire        swap_done, clear_busy;

  framebuffer u_fb (
    .clk         (clk_core),
    .rst_n       (rst_n),
    .wr_valid    (pixel_valid),
    .wr_x        (pixel_x),
    .wr_y        (pixel_y),
    .wr_color    (pixel_color),
    .wr_z        (pixel_z),
    .swap_buffers(1'b0),
    .swap_done   (swap_done),
    .clear_en    (1'b0),
    .clear_color (24'h000000),
    .scan_x      ({6'h0, scan_x_vga}),
    .scan_y      ({6'h0, scan_y_vga}),
    .scan_color  (scan_color),
    .clear_busy  (clear_busy)
  );

  // ============================================================
  // VGA Controller
  // ============================================================
  wire [9:0] vga_scan_x, vga_scan_y;
  wire       vga_active;

  vga_controller u_vga (
    .clk_25mhz  (clk_pixel),
    .rst_n      (rst_n),
    .pixel_color(scan_color),
    .vga_hsync  (vga_hsync),
    .vga_vsync  (vga_vsync),
    .vga_r      (vga_r),
    .vga_g      (vga_g),
    .vga_b      (vga_b),
    .scan_x     (vga_scan_x),
    .scan_y     (vga_scan_y),
    .in_active  (vga_active)
  );

  assign scan_x_vga = vga_scan_x;
  assign scan_y_vga = vga_scan_y;
  assign draw_ready = 1'b1;
  assign dma_ready  = 1'b1;

  assign debug_status = {
    rast_busy,
    |warp_done,
    sched_valid,
    instr_valid,
    pixel_valid,
    vga_active,
    exec_done,
    gmem_resp_stall
  };

endmodule
