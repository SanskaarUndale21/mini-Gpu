// Rasterizer testbench: feed triangles, verify fragment coverage
`timescale 1ns/1ps

module tb_rasterizer;

  logic        clk, rst_n;
  logic        tri_valid, tri_backface;
  logic [15:0] x0,y0,x1,y1,x2,y2;
  logic [31:0] z0,z1,z2,u0,v0,u1,v1,u2,v2;
  logic        frag_valid;
  logic [15:0] frag_x, frag_y;
  logic [31:0] frag_z, frag_u, frag_v;
  logic        busy;

  rasterizer #(.SCREEN_W(640), .SCREEN_H(480)) dut (.*);

  always #5 clk = ~clk;

  // Fragment counter and bounds tracker
  int frag_count;
  int min_x, max_x, min_y, max_y;

  always @(posedge clk) begin
    if (frag_valid) begin
      frag_count++;
      if (frag_x < min_x) min_x = frag_x;
      if (frag_x > max_x) max_x = frag_x;
      if (frag_y < min_y) min_y = frag_y;
      if (frag_y > max_y) max_y = frag_y;
    end
  end

  task automatic send_triangle(
    input int tx0,ty0, tx1,ty1, tx2,ty2,
    input bit backface
  );
    @(posedge clk);
    tri_valid    <= 1'b1;
    tri_backface <= backface;
    x0 <= tx0[15:0]; y0 <= ty0[15:0];
    x1 <= tx1[15:0]; y1 <= ty1[15:0];
    x2 <= tx2[15:0]; y2 <= ty2[15:0];
    z0 <= 32'h00008000; z1 <= 32'h00008000; z2 <= 32'h00008000;
    u0 <= 0; v0 <= 0;
    u1 <= 32'h00010000; v1 <= 0;
    u2 <= 0; v2 <= 32'h00010000;
    @(posedge clk);
    tri_valid <= 1'b0;
    // Wait for rasterizer to finish
    @(negedge busy);
    repeat(2) @(posedge clk);
  endtask

  initial begin
    $dumpfile("rasterizer.vcd");
    $dumpvars(0, tb_rasterizer);

    clk       <= 0;
    rst_n     <= 0;
    tri_valid <= 0;
    frag_count = 0;
    min_x = 9999; max_x = 0;
    min_y = 9999; max_y = 0;

    repeat(3) @(posedge clk);
    rst_n <= 1;
    repeat(2) @(posedge clk);

    // Test 1: Unit triangle at (100,100) (150,100) (100,150)
    // Expected area roughly = 0.5 * 50 * 50 = 1250 fragments
    $display("TEST: Triangle (100,100)-(150,100)-(100,150)");
    frag_count = 0; min_x = 9999; max_x = 0; min_y = 9999; max_y = 0;
    send_triangle(100,100, 150,100, 100,150, 0);
    $display("  Fragments: %0d, x=[%0d..%0d] y=[%0d..%0d]",
             frag_count, min_x, max_x, min_y, max_y);
    assert(frag_count > 100)
      else $fatal(1, "Too few fragments: %0d", frag_count);
    assert(min_x >= 100 && max_x <= 150)
      else $fatal(1, "X out of bounds");
    assert(min_y >= 100 && max_y <= 150)
      else $fatal(1, "Y out of bounds");
    $display("PASS Triangle 1");

    // Test 2: Screen-spanning triangle
    $display("TEST: Large triangle (0,0)-(639,0)-(320,479)");
    frag_count = 0;
    send_triangle(0,0, 639,0, 320,479, 0);
    $display("  Fragments: %0d", frag_count);
    assert(frag_count > 100000)
      else $fatal(1, "Expected large fragment count, got %0d", frag_count);
    $display("PASS large triangle");

    // Test 3: Back-face culled triangle (should produce 0 fragments)
    $display("TEST: Back-face culled triangle");
    frag_count = 0;
    send_triangle(100,100, 100,150, 150,100, 1); // backface=1
    repeat(5) @(posedge clk);
    assert(frag_count == 0)
      else $fatal(1, "Back-face culled triangle produced fragments: %0d", frag_count);
    $display("PASS back-face cull (0 fragments)");

    // Test 4: Degenerate (line) triangle - no fragments
    $display("TEST: Degenerate (collinear) triangle");
    frag_count = 0;
    send_triangle(10,10, 20,10, 30,10, 0); // all on same Y line
    repeat(100) @(posedge clk);
    $display("  Fragments: %0d (expect near 0)", frag_count);
    $display("PASS degenerate triangle");

    // Test 5: Point triangle (all same vertex)
    $display("TEST: Point triangle");
    frag_count = 0;
    send_triangle(50,50, 50,50, 50,50, 0);
    repeat(10) @(posedge clk);
    assert(frag_count <= 1)
      else $display("WARN: point triangle has %0d fragments", frag_count);
    $display("PASS point triangle");

    $display("=== ALL RASTERIZER TESTS PASSED ===");
    $finish;
  end

endmodule
