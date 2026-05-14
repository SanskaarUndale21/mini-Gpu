// Shared memory: 32KB banked SRAM, 32 banks x 1K x 32-bit
// Supports 32 simultaneous accesses (one per thread) with bank conflict detection
import gpu_pkg::*;

module shared_memory #(
  parameter int BANKS      = 32,    // number of banks
  parameter int BANK_DEPTH = 1024,  // words per bank
  parameter int WIDTH      = 32
) (
  input  logic                      clk,
  input  logic                      rst_n,
  // 32 thread access ports (address per thread)
  input  logic [19:0]               addr    [0:WARP_SIZE-1],
  input  logic [WIDTH-1:0]          wr_data [0:WARP_SIZE-1],
  input  logic                      wr_en   [0:WARP_SIZE-1],
  input  logic                      rd_en   [0:WARP_SIZE-1],
  output logic [WIDTH-1:0]          rd_data [0:WARP_SIZE-1],
  output logic                      rd_valid[0:WARP_SIZE-1],
  // Bank conflict indicator (stall signal)
  output logic                      bank_conflict
);

  // Bank memory array
  logic [WIDTH-1:0] bank_mem [0:BANKS-1][0:BANK_DEPTH-1];

  // Determine bank and offset from address
  // Address layout: [19:10] = offset within bank, [4:0] = bank select
  logic [$clog2(BANKS)-1:0]     thread_bank [0:WARP_SIZE-1];
  logic [$clog2(BANK_DEPTH)-1:0] thread_off  [0:WARP_SIZE-1];

  // Bank access tracking for conflict detection
  logic [WARP_SIZE-1:0] bank_used [0:BANKS-1];
  logic                 has_conflict;

  always_comb begin
    has_conflict = 1'b0;
    for (int b = 0; b < BANKS; b++)
      bank_used[b] = '0;

    for (int t = 0; t < WARP_SIZE; t++) begin
      thread_bank[t] = addr[t][$clog2(BANKS)-1:0];
      thread_off[t]  = addr[t][$clog2(BANK_DEPTH)+$clog2(BANKS)-1:$clog2(BANKS)];

      if (rd_en[t] || wr_en[t]) begin
        if (bank_used[thread_bank[t]] != '0)
          has_conflict = 1'b1;
        bank_used[thread_bank[t]] |= 1 << t;
      end
    end
  end

  assign bank_conflict = has_conflict;

  // Synchronous read/write (1 cycle latency)
  always_ff @(posedge clk) begin
    for (int t = 0; t < WARP_SIZE; t++) begin
      rd_valid[t] <= 1'b0;
      if (wr_en[t] && !bank_conflict)
        bank_mem[thread_bank[t]][thread_off[t]] <= wr_data[t];
      if (rd_en[t] && !bank_conflict) begin
        rd_data[t]  <= bank_mem[thread_bank[t]][thread_off[t]];
        rd_valid[t] <= 1'b1;
      end
    end
  end

endmodule
