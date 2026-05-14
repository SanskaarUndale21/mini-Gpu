// Warp scheduler: manages NUM_WARPS warps, hides memory latency
// Policy: round-robin with stall bypass (switches to ready warp on stall)
import gpu_pkg::*;

module warp_scheduler #(
  parameter int NW = NUM_WARPS  // 8
) (
  input  logic        clk,
  input  logic        rst_n,
  // Warp control
  input  logic [NW-1:0] warp_start,    // pulse to activate warps
  input  logic [19:0]   warp_pc_init [0:NW-1],
  input  logic [31:0]   warp_mask_init[0:NW-1],
  // Execution done from SIMD engine
  input  logic          exec_done,
  input  logic [4:0]    exec_warp_id,
  // Stall/sync signals
  input  logic [NW-1:0] warp_stall,   // memory stall per warp
  input  logic [NW-1:0] warp_sync,    // barrier sync request
  // Branch info
  input  logic          branch_taken,
  input  logic [19:0]   branch_target,
  // Scheduled warp output
  output logic [4:0]    sched_warp_id,
  output logic [19:0]   sched_pc,
  output logic [31:0]   sched_mask,
  output logic          sched_valid,
  // PC update (after fetch)
  input  logic          pc_advance,
  // Warp done
  output logic [NW-1:0] warp_done
);

  // Per-warp context
  warp_ctx_t ctx [0:NW-1];

  // Sync barrier tracking
  logic [NW-1:0] sync_pending;
  logic [NW-1:0] sync_arrived;

  // Round-robin pointer
  logic [$clog2(NW)-1:0] rr_ptr;

  // Find next ready warp (round-robin)
  logic [$clog2(NW)-1:0] next_warp;
  logic                   any_ready;

  always_comb begin
    next_warp = rr_ptr;
    any_ready = 1'b0;
    for (int i = 0; i < NW; i++) begin
      logic [$clog2(NW)-1:0] idx;
      idx = (rr_ptr + i[$clog2(NW)-1:0]);
      if (ctx[idx].state == WARP_READY && !warp_stall[idx] && !sync_pending[idx]) begin
        next_warp = idx;
        any_ready = 1'b1;
        break;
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
      rr_ptr      <= '0;
      sched_valid <= 1'b0;
      sched_warp_id <= '0;
      sched_pc    <= '0;
      sched_mask  <= '0;
      warp_done   <= '0;
      sync_pending <= '0;
      sync_arrived <= '0;
    end else begin
      // Activate new warps
      for (int i = 0; i < NW; i++) begin
        if (warp_start[i] && ctx[i].state == WARP_IDLE) begin
          ctx[i].state       <= WARP_READY;
          ctx[i].pc          <= warp_pc_init[i];
          ctx[i].active_mask <= warp_mask_init[i];
          ctx[i].needs_sync  <= 1'b0;
        end
      end

      // Handle barrier sync
      for (int i = 0; i < NW; i++) begin
        if (warp_sync[i]) begin
          sync_arrived[i] <= 1'b1;
          sync_pending[i] <= 1'b1;
        end
      end
      // Release barrier when all warps arrive
      if (&sync_arrived) begin
        sync_pending <= '0;
        sync_arrived <= '0;
      end

      // Handle stalls
      for (int i = 0; i < NW; i++) begin
        if (warp_stall[i] && ctx[i].state == WARP_RUNNING)
          ctx[i].state <= WARP_STALLED;
        if (!warp_stall[i] && ctx[i].state == WARP_STALLED)
          ctx[i].state <= WARP_READY;
      end

      // Exec done: mark warp ready again, advance PC
      if (exec_done) begin
        if (ctx[exec_warp_id].state == WARP_RUNNING) begin
          // Check for warp exit
          ctx[exec_warp_id].state <= WARP_READY;
          if (!warp_stall[exec_warp_id])
            ctx[exec_warp_id].pc <= ctx[exec_warp_id].pc + 20'h1;
        end
      end

      // Branch: redirect PC
      if (branch_taken && sched_valid) begin
        ctx[sched_warp_id].pc <= branch_target;
      end

      // Schedule next warp
      if (any_ready && (!sched_valid || exec_done)) begin
        ctx[next_warp].state <= WARP_RUNNING;
        sched_warp_id        <= {1'b0, next_warp};
        sched_pc             <= ctx[next_warp].pc;
        sched_mask           <= ctx[next_warp].active_mask;
        sched_valid          <= 1'b1;
        rr_ptr               <= next_warp + 1;
      end else if (!any_ready) begin
        sched_valid <= 1'b0;
      end

      // Warp done detection (mask goes to zero)
      for (int i = 0; i < NW; i++) begin
        if (ctx[i].active_mask == '0 && ctx[i].state != WARP_IDLE) begin
          ctx[i].state <= WARP_IDLE;
          warp_done[i] <= 1'b1;
        end else begin
          warp_done[i] <= 1'b0;
        end
      end
    end
  end

endmodule
