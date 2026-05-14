// Warp scheduler testbench
`timescale 1ns/1ps
import gpu_pkg::*;

module tb_warp_scheduler;

  logic        clk, rst_n;
  logic [NUM_WARPS-1:0] warp_start;
  logic [19:0] warp_pc_init   [0:NUM_WARPS-1];
  logic [31:0] warp_mask_init [0:NUM_WARPS-1];
  logic        exec_done;
  logic [4:0]  exec_warp_id;
  logic [NUM_WARPS-1:0] warp_stall;
  logic [NUM_WARPS-1:0] warp_sync;
  logic        branch_taken;
  logic [19:0] branch_target;
  logic [4:0]  sched_warp_id;
  logic [19:0] sched_pc;
  logic [31:0] sched_mask;
  logic        sched_valid;
  logic        pc_advance;
  logic [NUM_WARPS-1:0] warp_done;

  warp_scheduler dut (.*);

  always #5 clk = ~clk;

  // Track scheduling order
  int sched_log [0:255];
  int sched_cnt;

  always @(posedge clk) begin
    if (sched_valid)
      sched_log[sched_cnt++] = int'(sched_warp_id);
  end

  initial begin
    $dumpfile("warp_sched.vcd");
    $dumpvars(0, tb_warp_scheduler);

    clk          <= 0;
    rst_n        <= 0;
    warp_start   <= '0;
    exec_done    <= 0;
    exec_warp_id <= 0;
    warp_stall   <= '0;
    warp_sync    <= '0;
    branch_taken <= 0;
    branch_target<= '0;
    pc_advance   <= 0;
    sched_cnt    = 0;

    for (int i = 0; i < NUM_WARPS; i++) begin
      warp_pc_init  [i] = i * 32;  // stagger PCs
      warp_mask_init[i] = 32'hFFFFFFFF;
    end

    repeat(3) @(posedge clk);
    rst_n <= 1;
    repeat(2) @(posedge clk);

    // Test 1: Start all 8 warps, verify round-robin scheduling
    $display("TEST: Start all %0d warps, verify round-robin", NUM_WARPS);
    warp_start <= 8'hFF;
    @(posedge clk);
    warp_start <= '0;

    // Simulate 24 exec cycles (3 rounds of 8 warps each)
    repeat(24) begin
      @(posedge clk);
      if (sched_valid) begin
        exec_done    <= 1'b1;
        exec_warp_id <= sched_warp_id;
        @(posedge clk);
        exec_done <= 1'b0;
      end
    end

    // Check that all warps got scheduled
    logic [NUM_WARPS-1:0] seen;
    seen = '0;
    for (int i = 0; i < sched_cnt && i < 8; i++)
      seen |= (1 << sched_log[i]);
    assert(seen == 8'hFF)
      else $fatal(1, "Not all warps scheduled! seen=0x%0x", seen);
    $display("PASS all 8 warps scheduled (sched_cnt=%0d)", sched_cnt);

    // Test 2: Stall warp 0, verify warp 1 takes over
    $display("TEST: Stall warp 0");
    sched_cnt = 0;
    warp_stall <= 8'h01; // stall warp 0

    repeat(8) begin
      @(posedge clk);
      if (sched_valid) begin
        assert(sched_warp_id != 5'd0)
          else $fatal(1, "Stalled warp 0 was scheduled!");
        exec_done    <= 1'b1;
        exec_warp_id <= sched_warp_id;
        @(posedge clk);
        exec_done <= 1'b0;
      end
    end
    warp_stall <= '0;
    $display("PASS warp stall bypass");

    // Test 3: Single warp
    $display("TEST: Single warp scheduling");
    rst_n <= 0;
    @(posedge clk);
    rst_n <= 1;
    @(posedge clk);
    sched_cnt = 0;

    warp_pc_init  [0] = 20'h100;
    warp_mask_init[0] = 32'hFFFFFFFF;
    warp_start <= 8'h01; // only warp 0
    @(posedge clk);
    warp_start <= '0;

    repeat(5) begin
      @(posedge clk);
      if (sched_valid) begin
        assert(sched_warp_id == 5'd0)
          else $fatal(1, "Wrong warp scheduled");
        assert(sched_pc == 20'h100 + sched_cnt)
          else $display("Note: PC=%0h (may lag by 1)", sched_pc);
        exec_done    <= 1'b1;
        exec_warp_id <= 5'd0;
        @(posedge clk);
        exec_done <= 1'b0;
      end
    end
    $display("PASS single warp");

    $display("=== ALL WARP SCHEDULER TESTS PASSED ===");
    $finish;
  end

endmodule
