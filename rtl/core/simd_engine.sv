// SIMD execution engine: 32 parallel lanes executing one instruction
// Implements SIMT model - each lane has independent register file
import gpu_pkg::*;

module simd_engine (
  input  logic        clk,
  input  logic        rst_n,
  // Instruction broadcast to all lanes
  input  logic        dispatch_valid,
  input  instr_t      instr,
  input  logic [31:0] thread_mask,   // active lanes bitmask
  input  logic [4:0]  warp_id,
  // Writeback port (serialized, one lane per cycle)
  output logic        wb_valid,
  output logic [4:0]  wb_warp,
  output logic [4:0]  wb_thread,     // which thread (lane index)
  output logic [4:0]  wb_reg,
  output logic [31:0] wb_data,
  // Memory bus (arbitrated, one request per cycle)
  output mem_req_t    mem_req,
  input  logic [31:0] mem_resp_data,
  input  logic        mem_resp_valid,
  // Texture unit
  output logic        tex_req_valid,
  output logic [31:0] tex_u,
  output logic [31:0] tex_v,
  output logic [4:0]  tex_lane,
  input  logic [31:0] tex_color,
  input  logic        tex_resp_valid,
  // Done signal
  output logic        exec_done
);

  // Register file (shared across all lanes/threads of this warp)
  // rd port per lane, single wr port (serialized writeback)
  logic [31:0] rs1_data [0:WARP_SIZE-1];
  logic [31:0] rs2_data [0:WARP_SIZE-1];

  // One register file per lane (SIMT model)
  logic [$clog2(WARP_SIZE)-1:0] rf_thread [0:WARP_SIZE-1];
  logic                         rf_wr_en  [0:WARP_SIZE-1];

  genvar gi;
  generate
    for (gi = 0; gi < WARP_SIZE; gi++) begin : gen_rf
      register_file #(
        .THREADS (WARP_SIZE),
        .REGS    (NUM_REGS),
        .WIDTH   (REG_WIDTH)
      ) u_rf (
        .clk       (clk),
        .rst_n     (rst_n),
        .thread_id (gi[$clog2(WARP_SIZE)-1:0]),
        .ra_addr   (instr.rs1),
        .ra_data   (rs1_data[gi]),
        .rb_addr   (instr.rs2),
        .rb_data   (rs2_data[gi]),
        .wr_en     (rf_wr_en[gi]),
        .wr_thread (gi[$clog2(WARP_SIZE)-1:0]),
        .wr_addr   (wb_reg),
        .wr_data   (wb_data)
      );
      assign rf_thread[gi] = gi[$clog2(WARP_SIZE)-1:0];
    end
  endgenerate

  // SIMD lane results
  logic [31:0] lane_result    [0:WARP_SIZE-1];
  logic [4:0]  lane_rd        [0:WARP_SIZE-1];
  logic        lane_valid     [0:WARP_SIZE-1];
  logic        lane_mem_valid [0:WARP_SIZE-1];
  logic        lane_mem_wr    [0:WARP_SIZE-1];
  logic [19:0] lane_mem_addr  [0:WARP_SIZE-1];
  logic [31:0] lane_mem_data  [0:WARP_SIZE-1];
  logic        lane_tex_valid [0:WARP_SIZE-1];
  logic [31:0] lane_tex_u     [0:WARP_SIZE-1];
  logic [31:0] lane_tex_v     [0:WARP_SIZE-1];

  logic [31:0] imm_ext;
  assign imm_ext = {{21{instr.imm[10]}}, instr.imm};

  generate
    for (gi = 0; gi < WARP_SIZE; gi++) begin : gen_lane
      simd_lane #(.LANE_ID(gi)) u_lane (
        .clk            (clk),
        .rst_n          (rst_n),
        .active         (dispatch_valid && thread_mask[gi]),
        .instr          (instr),
        .rs1_val        (rs1_data[gi]),
        .rs2_val        (rs2_data[gi]),
        .imm_ext        (imm_ext),
        .result         (lane_result[gi]),
        .result_rd      (lane_rd[gi]),
        .result_valid   (lane_valid[gi]),
        .mem_req_valid  (lane_mem_valid[gi]),
        .mem_req_wr     (lane_mem_wr[gi]),
        .mem_req_addr   (lane_mem_addr[gi]),
        .mem_req_data   (lane_mem_data[gi]),
        .mem_resp_data  (mem_resp_data),
        .mem_resp_valid (mem_resp_valid),
        .tex_req_valid  (lane_tex_valid[gi]),
        .tex_u          (lane_tex_u[gi]),
        .tex_v          (lane_tex_v[gi]),
        .tex_color      (tex_color),
        .tex_resp_valid (tex_resp_valid)
      );
    end
  endgenerate

  // Writeback serializer: round-robin through lanes
  logic [5:0] wb_lane_ptr;
  logic       wb_active;

  // Track which lanes produced valid results this dispatch
  logic [31:0] pending_wb;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wb_lane_ptr <= '0;
      wb_active   <= 1'b0;
      pending_wb  <= '0;
      wb_valid    <= 1'b0;
      wb_warp     <= '0;
      wb_thread   <= '0;
      wb_reg      <= '0;
      wb_data     <= '0;
      exec_done   <= 1'b0;
    end else begin
      exec_done <= 1'b0;
      wb_valid  <= 1'b0;

      // Latch new dispatch
      if (dispatch_valid && !wb_active) begin
        pending_wb <= '0;
        for (int i = 0; i < WARP_SIZE; i++)
          pending_wb[i] <= thread_mask[i] && lane_valid[i];
        wb_active   <= 1'b1;
        wb_lane_ptr <= '0;
        wb_warp     <= warp_id;
      end

      // Serialize writebacks
      if (wb_active) begin
        if (pending_wb[wb_lane_ptr]) begin
          wb_valid  <= 1'b1;
          wb_thread <= wb_lane_ptr[4:0];
          wb_reg    <= lane_rd[wb_lane_ptr];
          wb_data   <= lane_result[wb_lane_ptr];
          // Enable RF write for this lane
        end
        wb_lane_ptr <= wb_lane_ptr + 1;
        if (wb_lane_ptr == WARP_SIZE-1) begin
          wb_active <= 1'b0;
          exec_done <= 1'b1;
        end
      end
    end
  end

  // RF write enable decode
  always_comb begin
    for (int i = 0; i < WARP_SIZE; i++)
      rf_wr_en[i] = wb_valid && (wb_thread == i[4:0]) && (wb_reg != '0);
  end

  // Memory arbitration: priority encode first requesting lane
  logic [5:0] mem_arb_lane;
  always_comb begin
    mem_arb_lane = '0;
    mem_req      = '0;
    for (int i = WARP_SIZE-1; i >= 0; i--) begin
      if (lane_mem_valid[i] && thread_mask[i]) begin
        mem_arb_lane      = i[5:0];
        mem_req.valid     = 1'b1;
        mem_req.wr        = lane_mem_wr[i];
        mem_req.addr      = lane_mem_addr[i];
        mem_req.data      = lane_mem_data[i];
        mem_req.warp_id   = warp_id;
        mem_req.reg_dst   = lane_rd[i];
      end
    end
  end

  // Texture request: first requesting lane
  always_comb begin
    tex_req_valid = 1'b0;
    tex_u         = '0;
    tex_v         = '0;
    tex_lane      = '0;
    for (int i = WARP_SIZE-1; i >= 0; i--) begin
      if (lane_tex_valid[i] && thread_mask[i]) begin
        tex_req_valid = 1'b1;
        tex_u         = lane_tex_u[i];
        tex_v         = lane_tex_v[i];
        tex_lane      = i[4:0];
      end
    end
  end

endmodule
