// Warp scheduler: manages NUM_WARPS warps, hides memory latency
// Policy: round-robin with stall bypass
import gpu_pkg::*;

module warp_scheduler #(
  parameter int NW = NUM_WARPS
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [NW-1:0] warp_start,
  input  logic [19:0]   warp_pc_init [0:NW-1],
  input  logic [31:0]   warp_mask_init[0:NW-1],
  input  logic          exec_done,
  input  logic [4:0]    exec_warp_id,
  input  logic [NW-1:0] warp_stall,
  input  logic [NW-1:0] warp_sync,
  input  logic          branch_taken,
  input  logic [19:0]   branch_target,
  output logic [4:0]    sched_warp_id,
  output logic [19:0]   sched_pc,
  output logic [31:0]   sched_mask,
  output logic          sched_valid,
  input  logic          pc_advance,
  output logic [NW-1:0] warp_done
);

  warp_ctx_t ctx [0:NW-1];

  logic [NW-1:0] sync_pending;
  logic [NW-1:0] sync_arrived;
  logic [$clog2(NW)-1:0] rr_ptr;

  // Next-warp combinational search (move idx to module scope)
  logic [$clog2(NW)-1:0] next_warp;
  logic                   any_ready;
  logic [$clog2(NW)-1:0] scan_idx [0:NW-1];

  always_comb begin
    next_warp = rr_ptr;
    any_ready = 1'b0;
    for (int i = 0; i < NW; i++)
      scan_idx[i] = rr_ptr + $bits(rr_ptr)'(i);

    for (int i = 0; i < NW; i++) begin
      if (!any_ready &&
          ctx[scan_idx[i]].state == WARP_READY &&
          !warp_stall[scan_idx[i]] &&
          !sync_pending[scan_idx[i]]) begin
        next_warp = scan_idx[i];
        any_ready = 1'b1;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < NW; i++) begin
        ctx[i].state       <= WARP_IDLE;
        ctx[i].pc          <= '0;
        ctx[i].active_mask <= '0;
        ctx[i].needs_sync  <= 1'b0;
      end
      rr_ptr        <= '0;
      sched_valid   <= 1'b0;
      sched_warp_id <= '0;
      sched_pc      <= '0;
      sched_mask    <= '0;
      warp_done     <= '0;
      sync_pending  <= '0;
      sync_arrived  <= '0;
    end else begin
      warp_done <= '0;

      // Activate new warps
      for (int i = 0; i < NW; i++) begin
        if (warp_start[i] && ctx[i].state == WARP_IDLE) begin
          ctx[i].state       <= WARP_READY;
          ctx[i].pc          <= warp_pc_init[i];
          ctx[i].active_mask <= warp_mask_init[i];
          ctx[i].needs_sync  <= 1'b0;
        end
      end

      // Barrier sync accumulation
      for (int i = 0; i < NW; i++) begin
        if (warp_sync[i]) begin
          sync_arrived[i] <= 1'b1;
          sync_pending[i] <= 1'b1;
        end
      end
      if (&sync_arrived) begin
        sync_pending <= '0;
        sync_arrived <= '0;
      end

      // Stall management
      for (int i = 0; i < NW; i++) begin
        if (warp_stall[i] && ctx[i].state == WARP_RUNNING)
          ctx[i].state <= WARP_STALLED;
        if (!warp_stall[i] && ctx[i].state == WARP_STALLED)
          ctx[i].state <= WARP_READY;
      end

      // Exec done: advance PC, mark ready
      if (exec_done && ctx[exec_warp_id].state == WARP_RUNNING) begin
        ctx[exec_warp_id].state <= WARP_READY;
        if (!warp_stall[exec_warp_id])
          ctx[exec_warp_id].pc <= ctx[exec_warp_id].pc + 20'h1;
      end

      // Branch redirect
      if (branch_taken && sched_valid)
        ctx[sched_warp_id].pc <= branch_target;

      // Schedule next warp
      if (any_ready && (!sched_valid || exec_done)) begin
        ctx[next_warp].state <= WARP_RUNNING;
        sched_warp_id        <= 5'(next_warp);
        sched_pc             <= ctx[next_warp].pc;
        sched_mask           <= ctx[next_warp].active_mask;
        sched_valid          <= 1'b1;
        rr_ptr               <= next_warp + 1;
      end else if (!any_ready) begin
        sched_valid <= 1'b0;
      end

      // Warp exit: mask collapses to zero
      for (int i = 0; i < NW; i++) begin
        if (ctx[i].active_mask == '0 && ctx[i].state != WARP_IDLE) begin
          ctx[i].state <= WARP_IDLE;
          warp_done[i] <= 1'b1;
        end
      end
    end
  end

endmodule
