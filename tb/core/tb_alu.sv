// ALU testbench
`timescale 1ns/1ps
import gpu_pkg::*;

module tb_alu;

  logic [31:0] a, b, result;
  alu_op_t     op;
  logic        zero, negative, overflow, carry;

  alu dut (.*);

  // Test task
  task automatic test(
    input logic [31:0] ta, tb,
    input alu_op_t     top,
    input logic [31:0] exp_result,
    input string       name
  );
    a = ta; b = tb; op = top;
    #1;
    if (result !== exp_result) begin
      $display("FAIL %s: got %0h expected %0h", name, result, exp_result);
      $fatal(1);
    end else begin
      $display("PASS %s: %0h", name, result);
    end
  endtask

  initial begin
    $dumpfile("alu.vcd");
    $dumpvars(0, tb_alu);

    // ADD
    test(32'd10, 32'd20, ALU_ADD, 32'd30,      "ADD basic");
    test(32'hFFFFFFFF, 32'h1, ALU_ADD, 32'h0, "ADD overflow wrap");

    // SUB
    test(32'd100, 32'd55, ALU_SUB, 32'd45,     "SUB basic");
    test(32'd0, 32'd1, ALU_SUB, 32'hFFFFFFFF,  "SUB underflow");

    // MUL (lower 32 bits)
    test(32'd6, 32'd7, ALU_MUL, 32'd42,        "MUL basic");
    test(32'd0, 32'd999, ALU_MUL, 32'd0,       "MUL zero");

    // DIV
    test(32'd100, 32'd4, ALU_DIV, 32'd25,      "DIV basic");
    test(32'd7, 32'd2, ALU_DIV, 32'd3,         "DIV truncate");
    test(32'd5, 32'd0, ALU_DIV, 32'hFFFFFFFF,  "DIV by zero");

    // AND OR XOR
    test(32'hFF00FF00, 32'h00FF00FF, ALU_AND, 32'h00000000, "AND");
    test(32'hFF000000, 32'h00FF0000, ALU_OR,  32'hFFFF0000, "OR");
    test(32'hAAAAAAAA, 32'h55555555, ALU_XOR, 32'hFFFFFFFF, "XOR");

    // Shift
    test(32'h00000001, 32'd4, ALU_SHL, 32'h00000010, "SHL");
    test(32'h00000100, 32'd4, ALU_SHR, 32'h00000010, "SHR");

    // NOT
    test(32'h00000000, 32'd0, ALU_NOT, 32'hFFFFFFFF, "NOT all zeros");
    test(32'hFFFFFFFF, 32'd0, ALU_NOT, 32'h00000000, "NOT all ones");

    // CMP
    a = 32'd5; b = 32'd5; op = ALU_CMP; #1;
    assert(result[0] == 1) else $fatal(1, "CMP eq fail");
    assert(result[1] == 0) else $fatal(1, "CMP lt fail");
    assert(result[2] == 0) else $fatal(1, "CMP gt fail");
    $display("PASS CMP equal");

    a = 32'd3; b = 32'd7; op = ALU_CMP; #1;
    assert(result[0] == 0) else $fatal(1, "CMP neq fail");
    assert(result[1] == 1) else $fatal(1, "CMP lt fail");
    $display("PASS CMP less-than");

    // Zero flag
    a = 32'd0; b = 32'd0; op = ALU_ADD; #1;
    assert(zero == 1'b1) else $fatal(1, "zero flag fail");
    $display("PASS zero flag");

    // Negative flag
    a = 32'hFFFFFFFF; b = 32'd0; op = ALU_ADD; #1;
    assert(negative == 1'b1) else $fatal(1, "negative flag fail");
    $display("PASS negative flag");

    $display("=== ALL ALU TESTS PASSED ===");
    $finish;
  end

endmodule
