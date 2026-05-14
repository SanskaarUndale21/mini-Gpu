// SIMD execution engine: 32 parallel lanes executing one instruction
`include "gpu_defs.vh"

module simd_engine (
  input         clk,
  input         rst_n,
  input         dispatch_valid,
  input  [31:0] instr,
  input  [31:0] thread_mask,
  input  [4:0]  warp_id,
  output reg        wb_valid,
  output reg [4:0]  wb_warp,
  output reg [4:0]  wb_thread,
  output reg [4:0]  wb_reg,
  output reg [31:0] wb_data,
  // mem_req (formerly mem_req_t struct) - flattened
  output reg        mem_req_valid,
  output reg        mem_req_wr,
  output reg [19:0] mem_req_addr,
  output reg [31:0] mem_req_data,
  output reg [4:0]  mem_req_warp_id,
  output reg [4:0]  mem_req_reg_dst,
  input  [31:0] mem_resp_data,
  input         mem_resp_valid,
  output reg        tex_req_valid,
  output reg [31:0] tex_u,
  output reg [31:0] tex_v,
  output reg [4:0]  tex_lane,
  input  [31:0] tex_color,
  input         tex_resp_valid,
  output reg    exec_done
);

  // Extract instruction fields
  wire [4:0] instr_rs1 = instr[20:16];
  wire [4:0] instr_rs2 = instr[15:11];
  wire [10:0] instr_imm = instr[10:0];

  // Per-lane register banks (flattened: 32 lanes * 32 regs = 1024 entries)
  reg [31:0] rf [0:1023];

  // Register read (combinational)
  reg [31:0] rs1_data [0:31];
  reg [31:0] rs2_data [0:31];

  integer ri;
  always @(*) begin
    for (ri = 0; ri < 32; ri = ri + 1) begin
      rs1_data[ri] = (instr_rs1 == 5'b0) ? 32'h0 : rf[ri * 32 + instr_rs1];
      rs2_data[ri] = (instr_rs2 == 5'b0) ? 32'h0 : rf[ri * 32 + instr_rs2];
    end
  end

  // Register write (from writeback)
  always @(posedge clk) begin
    if (wb_valid && wb_reg != 5'b0)
      rf[wb_thread * 32 + wb_reg] <= wb_data;
  end

  // Instantiate 32 lanes
  wire [31:0] lane_result    [0:31];
  wire [4:0]  lane_rd        [0:31];
  wire        lane_valid     [0:31];
  wire        lane_mem_valid [0:31];
  wire        lane_mem_wr    [0:31];
  wire [19:0] lane_mem_addr  [0:31];
  wire [31:0] lane_mem_data  [0:31];
  wire        lane_tex_valid [0:31];
  wire [31:0] lane_tex_u     [0:31];
  wire [31:0] lane_tex_v     [0:31];

  wire [31:0] imm_ext;
  assign imm_ext = {{21{instr[10]}}, instr[10:0]};

  genvar gi;
  generate
    for (gi = 0; gi < 32; gi = gi + 1) begin : gen_lane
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

  // Writeback serializer
  reg [5:0]  wb_lane_ptr;
  reg        wb_active;
  reg [31:0] pending_wb;

  integer wi;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wb_lane_ptr <= 6'h0;
      wb_active   <= 1'b0;
      pending_wb  <= 32'h0;
      wb_valid    <= 1'b0;
      wb_warp     <= 5'h0;
      wb_thread   <= 5'h0;
      wb_reg      <= 5'h0;
      wb_data     <= 32'h0;
      exec_done   <= 1'b0;
    end else begin
      exec_done <= 1'b0;
      wb_valid  <= 1'b0;

      if (dispatch_valid && !wb_active) begin
        for (wi = 0; wi < 32; wi = wi + 1)
          pending_wb[wi] <= thread_mask[wi] & lane_valid[wi];
        wb_active   <= 1'b1;
        wb_lane_ptr <= 6'h0;
        wb_warp     <= warp_id;
      end

      if (wb_active) begin
        if (pending_wb[wb_lane_ptr[4:0]]) begin
          wb_valid  <= 1'b1;
          wb_thread <= wb_lane_ptr[4:0];
          wb_reg    <= lane_rd[wb_lane_ptr[4:0]];
          wb_data   <= lane_result[wb_lane_ptr[4:0]];
        end
        wb_lane_ptr <= wb_lane_ptr + 6'h1;
        if (wb_lane_ptr == 6'd31) begin
          wb_active <= 1'b0;
          exec_done <= 1'b1;
        end
      end
    end
  end

  // Memory arbitration: highest-priority requesting lane
  integer mi;
  always @(*) begin
    mem_req_valid   = 1'b0;
    mem_req_wr      = 1'b0;
    mem_req_addr    = 20'h0;
    mem_req_data    = 32'h0;
    mem_req_warp_id = 5'h0;
    mem_req_reg_dst = 5'h0;
    for (mi = 31; mi >= 0; mi = mi - 1) begin
      if (lane_mem_valid[mi] && thread_mask[mi]) begin
        mem_req_valid   = 1'b1;
        mem_req_wr      = lane_mem_wr[mi];
        mem_req_addr    = lane_mem_addr[mi];
        mem_req_data    = lane_mem_data[mi];
        mem_req_warp_id = warp_id;
        mem_req_reg_dst = lane_rd[mi];
      end
    end
  end

  // Texture request: first requesting lane
  integer ti;
  always @(*) begin
    tex_req_valid = 1'b0;
    tex_u         = 32'h0;
    tex_v         = 32'h0;
    tex_lane      = 5'h0;
    for (ti = 31; ti >= 0; ti = ti - 1) begin
      if (lane_tex_valid[ti] && thread_mask[ti]) begin
        tex_req_valid = 1'b1;
        tex_u         = lane_tex_u[ti];
        tex_v         = lane_tex_v[ti];
        tex_lane      = ti[4:0];
      end
    end
  end

endmodule
