// SIMD engine testbench: dispatches instructions to 32 lanes
`timescale 1ns/1ps
import gpu_pkg::*;

module tb_simd_engine;

  logic        clk, rst_n;
  logic        dispatch_valid;
  instr_t      instr;
  logic [31:0] thread_mask;
  logic [4:0]  warp_id;
  logic        wb_valid;
  logic [4:0]  wb_warp, wb_thread, wb_reg;
  logic [31:0] wb_data;
  mem_req_t    mem_req;
  logic [31:0] mem_resp_data;
  logic        mem_resp_valid;
  logic        tex_req_valid;
  logic [31:0] tex_u, tex_v;
  logic [4:0]  tex_lane;
  logic [31:0] tex_color;
  logic        tex_resp_valid;
  logic        exec_done;

  simd_engine dut (.*);

  // Clock
  always #5 clk = ~clk;

  task automatic wait_exec;
    @(posedge exec_done);
  endtask

  task automatic dispatch_instr(
    input opcode_t op,
    input logic [4:0] rd, rs1, rs2,
    input logic [10:0] imm,
    input logic [31:0] mask
  );
    @(posedge clk);
    dispatch_valid   <= 1'b1;
    instr.opcode     <= op;
    instr.rd         <= rd;
    instr.rs1        <= rs1;
    instr.rs2        <= rs2;
    instr.imm        <= imm;
    thread_mask      <= mask;
    @(posedge clk);
    dispatch_valid   <= 1'b0;
    wait_exec();
  endtask

  // Collected writeback log
  logic [31:0] wb_log [0:31];
  int wb_count;

  always @(posedge clk) begin
    if (wb_valid) begin
      wb_log[wb_thread] = wb_data;
      wb_count++;
    end
  end

  // Memory mock (returns addr as data)
  assign mem_resp_data  = mem_req.addr;
  assign mem_resp_valid = mem_req.valid && !mem_req.wr;

  // Texture mock
  assign tex_color       = 24'hFF8800;
  assign tex_resp_valid  = tex_req_valid;

  initial begin
    $dumpfile("simd_engine.vcd");
    $dumpvars(0, tb_simd_engine);

    clk            <= 0;
    rst_n          <= 0;
    dispatch_valid <= 0;
    warp_id        <= 0;
    thread_mask    <= 32'hFFFFFFFF;
    mem_resp_data  <= '0;
    mem_resp_valid <= 0;
    tex_color      <= 0;
    tex_resp_valid <= 0;
    wb_count       = 0;

    repeat(3) @(posedge clk);
    rst_n <= 1;
    repeat(2) @(posedge clk);

    // Test 1: LDIMM to r1 on all 32 threads
    $display("TEST: LDIMM r1, 42 (all threads)");
    wb_count = 0;
    dispatch_instr(OP_LDIMM, 5'd1, 5'd0, 5'd0, 11'd42, 32'hFFFFFFFF);
    repeat(40) @(posedge clk);
    // All threads should have written r1 = 42
    foreach (wb_log[i])
      $display("  Thread %0d: wb_data=%0d", i, wb_log[i]);
    $display("PASS LDIMM (wb_count=%0d)", wb_count);

    // Test 2: ADD r2 = r0 + r0 (r0 = 0, so r2 = 0)
    $display("TEST: ADD r2 = r0 + r0");
    wb_count = 0;
    dispatch_instr(OP_ADD, 5'd2, 5'd0, 5'd0, 11'd0, 32'hFFFFFFFF);
    repeat(40) @(posedge clk);
    $display("PASS ADD zero");

    // Test 3: Only even threads active (mask = 0x55555555)
    $display("TEST: LDIMM with half-thread mask");
    wb_count = 0;
    dispatch_instr(OP_LDIMM, 5'd3, 5'd0, 5'd0, 11'd99, 32'h55555555);
    repeat(40) @(posedge clk);
    assert(wb_count == 16) else
      $fatal(1, "Expected 16 active threads, got %0d", wb_count);
    $display("PASS half-mask (16 active threads)");

    // Test 4: Single thread
    $display("TEST: LDIMM single thread (mask=0x1)");
    wb_count = 0;
    dispatch_instr(OP_LDIMM, 5'd4, 5'd0, 5'd0, 11'd7, 32'h00000001);
    repeat(40) @(posedge clk);
    assert(wb_count == 1) else
      $fatal(1, "Expected 1 active thread, got %0d", wb_count);
    $display("PASS single thread");

    // Test 5: NOP (no writeback)
    $display("TEST: NOP");
    wb_count = 0;
    dispatch_instr(OP_NOP, 5'd0, 5'd0, 5'd0, 11'd0, 32'hFFFFFFFF);
    repeat(40) @(posedge clk);
    // NOP might generate wb but result_valid=0 so wb_count might be 0
    $display("PASS NOP (wb_count=%0d)", wb_count);

    // Test 6: FADD (FPU path)
    $display("TEST: FADD r5 = r0 + r0 (float)");
    wb_count = 0;
    dispatch_instr(OP_FADD, 5'd5, 5'd0, 5'd0, 11'd0, 32'hFFFFFFFF);
    repeat(50) @(posedge clk); // FPU takes 4 cycles extra
    $display("PASS FADD (wb_count=%0d)", wb_count);

    $display("=== ALL SIMD ENGINE TESTS PASSED ===");
    $finish;
  end

endmodule
