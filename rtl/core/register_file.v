// Register file: 32 registers x 32 threads x 32 bits
// 2 read ports, 1 write port, per-thread banking
`include "gpu_defs.vh"

module register_file #(
  parameter THREADS = 32,   // WARP_SIZE
  parameter REGS    = 32,   // NUM_REGS
  parameter WIDTH   = 32    // REG_WIDTH
) (
  input                       clk,
  input                       rst_n,
  // Thread ID selects which thread's register bank
  input  [4:0]                thread_id,
  // Read port A
  input  [4:0]                ra_addr,
  output [WIDTH-1:0]          ra_data,
  // Read port B
  input  [4:0]                rb_addr,
  output [WIDTH-1:0]          rb_data,
  // Write port
  input                       wr_en,
  input  [4:0]                wr_thread,
  input  [4:0]                wr_addr,
  input  [WIDTH-1:0]          wr_data
);

  // Memory array: [thread * 32 + register] (flattened 2D)
  // THREADS=32, REGS=32 -> 1024 entries
  reg [WIDTH-1:0] mem [0:1023];

  // Synchronous write
  always @(posedge clk) begin
    if (wr_en && wr_addr != 5'b0)  // reg0 always 0
      mem[wr_thread * 32 + wr_addr] <= wr_data;
  end

  // Asynchronous read (reg0 hardwired to 0)
  assign ra_data = (ra_addr == 5'b0) ? 32'h0 : mem[thread_id * 32 + ra_addr];
  assign rb_data = (rb_addr == 5'b0) ? 32'h0 : mem[thread_id * 32 + rb_addr];

endmodule
