// Warp scheduler: manages NUM_WARPS warps, hides memory latency
// Policy: round-robin with stall bypass
`include "gpu_defs.vh"

module warp_scheduler #(
  parameter NW = 8    // NUM_WARPS
) (
  input             clk,
  input             rst_n,
  input  [NW-1:0]  warp_start,
  input  [19:0]    warp_pc_init   [0:NW-1],
  input  [31:0]    warp_mask_init [0:NW-1],
  input             exec_done,
  input  [4:0]      exec_warp_id,
  input  [NW-1:0]  warp_stall,
  input  [NW-1:0]  warp_sync,
  input             branch_taken,
  input  [19:0]    branch_target,
  output reg [4:0]  sched_warp_id,
  output reg [19:0] sched_pc,
  output reg [31:0] sched_mask,
  output reg        sched_valid,
  input             pc_advance,
  output reg [NW-1:0] warp_done
);

  // Warp context arrays (flattened from warp_ctx_t struct)
  reg [19:0] ctx_pc        [0:NW-1];
  reg [31:0] ctx_mask      [0:NW-1];
  reg [1:0]  ctx_state     [0:NW-1];
  reg        ctx_needs_sync[0:NW-1];

  reg [NW-1:0] sync_pending;
  reg [NW-1:0] sync_arrived;
  reg [2:0]    rr_ptr;   // $clog2(8)=3

  // Next-warp combinational search
  reg [2:0] next_warp;
  reg       any_ready;
  reg [2:0] scan_idx [0:NW-1];

  integer si;
  always @(*) begin
    next_warp = rr_ptr;
    any_ready = 1'b0;
    for (si = 0; si < NW; si = si + 1)
      scan_idx[si] = rr_ptr + si[2:0];

    for (si = 0; si < NW; si = si + 1) begin
      if (!any_ready &&
          ctx_state[scan_idx[si]] == `WARP_READY &&
          !warp_stall[scan_idx[si]] &&
          !sync_pending[scan_idx[si]]) begin
        next_warp = scan_idx[si];
        any_ready = 1'b1;
      end
    end
  end

  integer i;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (i = 0; i < NW; i = i + 1) begin
        ctx_state[i]      <= `WARP_IDLE;
        ctx_pc[i]         <= 20'h0;
        ctx_mask[i]       <= 32'h0;
        ctx_needs_sync[i] <= 1'b0;
      end
      rr_ptr        <= 3'h0;
      sched_valid   <= 1'b0;
      sched_warp_id <= 5'h0;
      sched_pc      <= 20'h0;
      sched_mask    <= 32'h0;
      warp_done     <= {NW{1'b0}};
      sync_pending  <= {NW{1'b0}};
      sync_arrived  <= {NW{1'b0}};
    end else begin
      warp_done <= {NW{1'b0}};

      // Activate new warps
      for (i = 0; i < NW; i = i + 1) begin
        if (warp_start[i] && ctx_state[i] == `WARP_IDLE) begin
          ctx_state[i]      <= `WARP_READY;
          ctx_pc[i]         <= warp_pc_init[i];
          ctx_mask[i]       <= warp_mask_init[i];
          ctx_needs_sync[i] <= 1'b0;
        end
      end

      // Barrier sync accumulation
      for (i = 0; i < NW; i = i + 1) begin
        if (warp_sync[i]) begin
          sync_arrived[i] <= 1'b1;
          sync_pending[i] <= 1'b1;
        end
      end
      if (&sync_arrived) begin
        sync_pending <= {NW{1'b0}};
        sync_arrived <= {NW{1'b0}};
      end

      // Stall management
      for (i = 0; i < NW; i = i + 1) begin
        if (warp_stall[i] && ctx_state[i] == `WARP_RUNNING)
          ctx_state[i] <= `WARP_STALLED;
        if (!warp_stall[i] && ctx_state[i] == `WARP_STALLED)
          ctx_state[i] <= `WARP_READY;
      end

      // Exec done: advance PC, mark ready
      if (exec_done && ctx_state[exec_warp_id] == `WARP_RUNNING) begin
        ctx_state[exec_warp_id] <= `WARP_READY;
        if (!warp_stall[exec_warp_id])
          ctx_pc[exec_warp_id] <= ctx_pc[exec_warp_id] + 20'h1;
      end

      // Branch redirect
      if (branch_taken && sched_valid)
        ctx_pc[sched_warp_id] <= branch_target;

      // Schedule next warp
      if (any_ready && (!sched_valid || exec_done)) begin
        ctx_state[next_warp] <= `WARP_RUNNING;
        sched_warp_id        <= {2'b0, next_warp};
        sched_pc             <= ctx_pc[next_warp];
        sched_mask           <= ctx_mask[next_warp];
        sched_valid          <= 1'b1;
        rr_ptr               <= next_warp + 3'h1;
      end else if (!any_ready) begin
        sched_valid <= 1'b0;
      end

      // Warp exit: mask collapses to zero
      for (i = 0; i < NW; i = i + 1) begin
        if (ctx_mask[i] == 32'h0 && ctx_state[i] != `WARP_IDLE) begin
          ctx_state[i] <= `WARP_IDLE;
          warp_done[i] <= 1'b1;
        end
      end
    end
  end

endmodule
