// GPU top-level: integrates all subsystems
// Full rendering pipeline + compute + display output
import gpu_pkg::*;

module gpu_top (
  input  logic        clk_core,    // 100 MHz core clock
  input  logic        clk_pixel,   // 25 MHz VGA pixel clock
  input  logic        rst_n,
  // CPU interface (simple bus)
  input  logic        cpu_cmd_valid,
  output logic        cpu_cmd_ready,
  input  logic [63:0] cpu_cmd_data,
  output logic        gpu_irq,
  input  logic        irq_clear,
  // VGA output
  output logic        vga_hsync,
  output logic        vga_vsync,
  output logic [7:0]  vga_r,
  output logic [7:0]  vga_g,
  output logic [7:0]  vga_b,
  // Debug
  output logic [7:0]  debug_status
);

  // ============================================================
  // Command Processor
  // ============================================================
  logic        draw_valid,     draw_ready;
  logic [31:0] draw_base_vertex, draw_vertex_count, draw_instance_count;
  logic [1:0]  draw_topology;
  logic        compute_valid,  compute_ready;
  logic [31:0] compute_grid_x, compute_grid_y;
  logic [19:0] compute_shader_pc;
  logic        dma_valid,      dma_ready;
  logic [19:0] dma_src, dma_dst;
  logic [31:0] dma_size;
  logic        dma_dir;
  logic        state_wr_en;
  logic [7:0]  state_reg_addr;
  logic [31:0] state_reg_data;

  command_processor u_cmdproc (
    .clk               (clk_core),
    .rst_n             (rst_n),
    .cpu_cmd_valid     (cpu_cmd_valid),
    .cpu_cmd_ready     (cpu_cmd_ready),
    .cpu_cmd_data      (cpu_cmd_data),
    .draw_valid        (draw_valid),
    .draw_ready        (draw_ready),
    .draw_base_vertex  (draw_base_vertex),
    .draw_vertex_count (draw_vertex_count),
    .draw_instance_count(draw_instance_count),
    .draw_topology     (draw_topology),
    .compute_valid     (compute_valid),
    .compute_ready     (compute_ready),
    .compute_grid_x    (compute_grid_x),
    .compute_grid_y    (compute_grid_y),
    .compute_shader_pc (compute_shader_pc),
    .dma_valid         (dma_valid),
    .dma_ready         (dma_ready),
    .dma_src_addr      (dma_src),
    .dma_dst_addr      (dma_dst),
    .dma_size          (dma_size),
    .dma_dir           (dma_dir),
    .state_wr_en       (state_wr_en),
    .state_reg_addr    (state_reg_addr),
    .state_reg_data    (state_reg_data),
    .gpu_irq           (gpu_irq),
    .irq_clear         (irq_clear)
  );

  // ============================================================
  // State registers (shader mode, MVP matrix, etc.)
  // ============================================================
  logic [31:0] mvp_matrix [0:15];
  logic [1:0]  shade_mode;
  logic [23:0] ambient_color, light_color, flat_color;
  logic [7:0]  ambient_intensity, light_intensity;
  logic [15:0] viewport_w, viewport_h;
  logic [31:0] light_pos_x, light_pos_y, light_pos_z;

  always_ff @(posedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      shade_mode        <= 2'h0;
      ambient_color     <= 24'h202020;
      ambient_intensity <= 8'h80;
      light_color       <= 24'hFFFFFF;
      light_intensity   <= 8'hC0;
      flat_color        <= 24'hFF6600;
      viewport_w        <= 16'd640;
      viewport_h        <= 16'd480;
      light_pos_x       <= 32'h00020000; // 2.0
      light_pos_y       <= 32'h00020000;
      light_pos_z       <= 32'h00020000;
      // Identity MVP matrix (Q15.16)
      for (int i = 0; i < 16; i++)
        mvp_matrix[i] <= (i % 5 == 0) ? 32'h00010000 : 32'h00000000;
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
  // Global Memory
  // ============================================================
  mem_req_t  gmem_req;
  logic [31:0] gmem_resp_data;
  logic        gmem_resp_valid;
  logic        gmem_resp_stall;

  global_memory u_gmem (
    .clk        (clk_core),
    .rst_n      (rst_n),
    .req        (gmem_req),
    .resp_data  (gmem_resp_data),
    .resp_valid (gmem_resp_valid),
    .resp_stall (gmem_resp_stall)
  );

  // ============================================================
  // Texture Cache
  // ============================================================
  logic        tex_req_valid;
  logic [31:0] tex_u_req, tex_v_req;
  logic [23:0] tex_color_resp;
  logic        tex_resp_valid;
  logic        tex_wr_en;
  logic [15:0] tex_wr_addr;
  logic [23:0] tex_wr_data;

  texture_cache u_tex (
    .clk          (clk_core),
    .rst_n        (rst_n),
    .req_valid    (tex_req_valid),
    .req_u        (tex_u_req),
    .req_v        (tex_v_req),
    .bilinear     (shade_mode[1]),
    .resp_color   (tex_color_resp),
    .resp_valid   (tex_resp_valid),
    .tex_wr_en    (tex_wr_en),
    .tex_wr_addr  (tex_wr_addr),
    .tex_wr_data  (tex_wr_data)
  );
  assign tex_wr_en   = 1'b0; // DMA-loaded in future extension
  assign tex_wr_addr = '0;
  assign tex_wr_data = '0;

  // ============================================================
  // Warp Scheduler + Instruction Fetch + SIMD Engine
  // ============================================================
  logic [NUM_WARPS-1:0] warp_start;
  logic [19:0]          warp_pc_init  [0:NUM_WARPS-1];
  logic [31:0]          warp_mask_init[0:NUM_WARPS-1];
  logic                 exec_done;
  logic [4:0]           exec_warp_id;
  logic [NUM_WARPS-1:0] warp_stall;
  logic [NUM_WARPS-1:0] warp_sync;
  logic                 branch_taken;
  logic [19:0]          branch_target;
  logic [4:0]           sched_warp_id;
  logic [19:0]          sched_pc;
  logic [31:0]          sched_mask;
  logic                 sched_valid;
  logic [NUM_WARPS-1:0] warp_done;

  warp_scheduler u_sched (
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

  // Instruction fetch
  logic        instr_valid;
  instr_t      instr_out;
  logic [19:0] instr_pc;
  logic        if_stall;
  logic        prog_wr_en;
  logic [11:0] prog_wr_addr;
  logic [31:0] prog_wr_data;

  assign if_stall    = 1'b0;
  assign prog_wr_en  = 1'b0;
  assign prog_wr_addr= '0;
  assign prog_wr_data= '0;

  instruction_fetch u_ifetch (
    .clk           (clk_core),
    .rst_n         (rst_n),
    .fetch_pc      (sched_pc),
    .fetch_valid   (sched_valid),
    .stall         (if_stall),
    .branch_taken  (branch_taken),
    .branch_target (branch_target),
    .instr_valid   (instr_valid),
    .instr_out     (instr_out),
    .instr_pc      (instr_pc),
    .prog_wr_en    (prog_wr_en),
    .prog_wr_addr  (prog_wr_addr),
    .prog_wr_data  (prog_wr_data)
  );

  assign branch_taken  = 1'b0;
  assign branch_target = '0;

  // SIMD execution engine
  logic        simd_wb_valid;
  logic [4:0]  simd_wb_warp;
  logic [4:0]  simd_wb_thread;
  logic [4:0]  simd_wb_reg;
  logic [31:0] simd_wb_data;
  mem_req_t    simd_mem_req;
  logic        simd_tex_req;
  logic [31:0] simd_tex_u, simd_tex_v;
  logic [4:0]  simd_tex_lane;

  simd_engine u_simd (
    .clk            (clk_core),
    .rst_n          (rst_n),
    .dispatch_valid (instr_valid),
    .instr          (instr_out),
    .thread_mask    (sched_mask),
    .warp_id        (sched_warp_id),
    .wb_valid       (simd_wb_valid),
    .wb_warp        (simd_wb_warp),
    .wb_thread      (simd_wb_thread),
    .wb_reg         (simd_wb_reg),
    .wb_data        (simd_wb_data),
    .mem_req        (simd_mem_req),
    .mem_resp_data  (gmem_resp_data),
    .mem_resp_valid (gmem_resp_valid),
    .tex_req_valid  (simd_tex_req),
    .tex_u          (simd_tex_u),
    .tex_v          (simd_tex_v),
    .tex_lane       (simd_tex_lane),
    .tex_color      (tex_color_resp),
    .tex_resp_valid (tex_resp_valid),
    .exec_done      (exec_done)
  );

  assign exec_warp_id = sched_warp_id;
  assign gmem_req     = simd_mem_req;
  assign warp_stall   = gmem_resp_stall ? (1 << sched_warp_id) : '0;
  assign warp_sync    = '0; // handled by SYNC instruction decode (future)

  // Compute dispatch: start 8 warps when compute_valid
  always_ff @(posedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      warp_start <= '0;
      for (int i = 0; i < NUM_WARPS; i++) begin
        warp_pc_init  [i] <= '0;
        warp_mask_init[i] <= 32'hFFFFFFFF;
      end
      compute_ready <= 1'b0;
    end else begin
      warp_start    <= '0;
      compute_ready <= 1'b0;
      if (compute_valid) begin
        for (int i = 0; i < NUM_WARPS; i++) begin
          warp_pc_init  [i] <= compute_shader_pc;
          warp_mask_init[i] <= 32'hFFFFFFFF;
        end
        warp_start    <= 8'hFF;
        compute_ready <= 1'b1;
      end
    end
  end

  // ============================================================
  // Rendering Pipeline
  // ============================================================
  // Vertex shader -> primitive assembly -> rasterizer -> fragment shader

  logic        vtx_valid_in;
  logic [31:0] vtx_x_in, vtx_y_in, vtx_z_in, vtx_w_in;
  logic [31:0] vtx_u_in, vtx_v_in;

  logic        vs_out_valid;
  logic [15:0] vs_sx, vs_sy;
  logic [31:0] vs_z, vs_w_inv, vs_u, vs_v;

  vertex_shader u_vs (
    .clk          (clk_core),
    .rst_n        (rst_n),
    .vtx_valid    (vtx_valid_in),
    .vtx_x        (vtx_x_in),
    .vtx_y        (vtx_y_in),
    .vtx_z        (vtx_z_in),
    .vtx_w        (vtx_w_in),
    .vtx_u        (vtx_u_in),
    .vtx_v        (vtx_v_in),
    .mvp          (mvp_matrix),
    .viewport_w   (viewport_w),
    .viewport_h   (viewport_h),
    .out_valid    (vs_out_valid),
    .out_sx       (vs_sx),
    .out_sy       (vs_sy),
    .out_z        (vs_z),
    .out_w_inv    (vs_w_inv),
    .out_u        (vs_u),
    .out_v        (vs_v)
  );

  // Default: no vertex input (driven by CPU DMA in full impl)
  assign vtx_valid_in = 1'b0;
  assign vtx_x_in = '0; assign vtx_y_in = '0;
  assign vtx_z_in = '0; assign vtx_w_in = 32'h00010000; // w=1.0
  assign vtx_u_in = '0; assign vtx_v_in = '0;

  logic        tri_valid, tri_backface;
  logic [15:0] tri_x0,tri_y0,tri_x1,tri_y1,tri_x2,tri_y2;
  logic [31:0] tri_z0,tri_z1,tri_z2;
  logic [31:0] tri_wi0,tri_wi1,tri_wi2;
  logic [31:0] tri_u0,tri_v0,tri_u1,tri_v1,tri_u2,tri_v2;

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
    .tri_x0 (tri_x0), .tri_y0 (tri_y0),
    .tri_x1 (tri_x1), .tri_y1 (tri_y1),
    .tri_x2 (tri_x2), .tri_y2 (tri_y2),
    .tri_z0 (tri_z0), .tri_z1 (tri_z1), .tri_z2 (tri_z2),
    .tri_wi0(tri_wi0),.tri_wi1(tri_wi1),.tri_wi2(tri_wi2),
    .tri_u0 (tri_u0), .tri_u1 (tri_u1), .tri_u2 (tri_u2),
    .tri_v0 (tri_v0), .tri_v1 (tri_v1), .tri_v2 (tri_v2),
    .tri_backface(tri_backface)
  );

  logic        frag_valid;
  logic [15:0] frag_x, frag_y;
  logic [31:0] frag_z, frag_u, frag_v;
  logic        rast_busy;

  rasterizer #(.SCREEN_W(640), .SCREEN_H(480)) u_rast (
    .clk        (clk_core),
    .rst_n      (rst_n),
    .tri_valid  (tri_valid),
    .tri_backface(tri_backface),
    .x0(tri_x0),.y0(tri_y0),
    .x1(tri_x1),.y1(tri_y1),
    .x2(tri_x2),.y2(tri_y2),
    .z0(tri_z0),.z1(tri_z1),.z2(tri_z2),
    .u0(tri_u0),.v0(tri_v0),
    .u1(tri_u1),.v1(tri_v1),
    .u2(tri_u2),.v2(tri_v2),
    .frag_valid (frag_valid),
    .frag_x     (frag_x),
    .frag_y     (frag_y),
    .frag_z     (frag_z),
    .frag_u     (frag_u),
    .frag_v     (frag_v),
    .busy       (rast_busy)
  );

  logic        pixel_valid;
  logic [15:0] pixel_x, pixel_y;
  logic [31:0] pixel_z;
  logic [23:0] pixel_color;
  logic        fs_tex_req;
  logic [31:0] fs_tex_u, fs_tex_v;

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

  // Texture mux: SIMD engine or fragment shader
  assign tex_req_valid = simd_tex_req || fs_tex_req;
  assign tex_u_req     = simd_tex_req ? simd_tex_u : fs_tex_u;
  assign tex_v_req     = simd_tex_req ? simd_tex_v : fs_tex_v;

  // ============================================================
  // Framebuffer
  // ============================================================
  logic        swap_buffers, swap_done, clear_en, clear_busy;
  logic [9:0]  scan_x_vga, scan_y_vga;
  logic [23:0] scan_color;

  assign swap_buffers = 1'b0; // driven by command processor in future
  assign clear_en     = 1'b0;

  framebuffer u_fb (
    .clk          (clk_core),
    .rst_n        (rst_n),
    .wr_valid     (pixel_valid),
    .wr_x         (pixel_x),
    .wr_y         (pixel_y),
    .wr_color     (pixel_color),
    .wr_z         (pixel_z),
    .swap_buffers (swap_buffers),
    .swap_done    (swap_done),
    .clear_en     (clear_en),
    .clear_color  (24'h000000),
    .scan_x       ({6'h0, scan_x_vga}),
    .scan_y       ({6'h0, scan_y_vga}),
    .scan_color   (scan_color),
    .clear_busy   (clear_busy)
  );

  // ============================================================
  // VGA Controller
  // ============================================================
  logic [9:0] vga_scan_x, vga_scan_y;
  logic       vga_active;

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

  // Debug status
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
