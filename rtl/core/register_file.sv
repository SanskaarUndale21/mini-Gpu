// Register file: 32 registers x 32 threads x 32 bits
// 2 read ports, 1 write port, per-thread banking
import gpu_pkg::*;

module register_file #(
  parameter int THREADS = WARP_SIZE,  // 32
  parameter int REGS    = NUM_REGS,   // 32
  parameter int WIDTH   = REG_WIDTH   // 32
) (
  input  logic                        clk,
  input  logic                        rst_n,
  // Thread ID selects which thread's register bank
  input  logic [$clog2(THREADS)-1:0]  thread_id,
  // Read port A
  input  logic [$clog2(REGS)-1:0]    ra_addr,
  output logic [WIDTH-1:0]            ra_data,
  // Read port B
  input  logic [$clog2(REGS)-1:0]    rb_addr,
  output logic [WIDTH-1:0]            rb_data,
  // Write port
  input  logic                        wr_en,
  input  logic [$clog2(THREADS)-1:0]  wr_thread,
  input  logic [$clog2(REGS)-1:0]    wr_addr,
  input  logic [WIDTH-1:0]            wr_data
);

  // Memory array: [thread][register]
  logic [WIDTH-1:0] mem [0:THREADS-1][0:REGS-1];

  // Synchronous write
  always_ff @(posedge clk) begin
    if (wr_en && wr_addr != '0)  // reg0 always 0
      mem[wr_thread][wr_addr] <= wr_data;
  end

  // Asynchronous read (reg0 hardwired to 0)
  assign ra_data = (ra_addr == '0) ? '0 : mem[thread_id][ra_addr];
  assign rb_data = (rb_addr == '0) ? '0 : mem[thread_id][rb_addr];

endmodule
