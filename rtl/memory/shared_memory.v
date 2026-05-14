// Shared memory: 32KB banked SRAM, 32 banks x 1K x 32-bit
`include "../core/gpu_defs.vh"

module shared_memory #(
  parameter BANKS      = 32,
  parameter BANK_DEPTH = 1024,
  parameter WIDTH      = 32,
  parameter WARP_SZ    = 32
) (
  input                          clk,
  input                          rst_n,
  // Flat-packed per-thread ports (WARP_SZ threads)
  input  [WARP_SZ*20-1:0]        addr,       // addr[t] = addr[t*20 +: 20]
  input  [WARP_SZ*WIDTH-1:0]     wr_data,    // wr_data[t] = wr_data[t*WIDTH +: WIDTH]
  input  [WARP_SZ-1:0]           wr_en,
  input  [WARP_SZ-1:0]           rd_en,
  output reg [WARP_SZ*WIDTH-1:0] rd_data,
  output reg [WARP_SZ-1:0]       rd_valid,
  output wire                    bank_conflict
);

  // Bank memory (flattened 2D: [BANKS][BANK_DEPTH])
  reg [WIDTH-1:0] bank_mem [0:BANKS*BANK_DEPTH-1];

  // Per-thread bank and offset
  reg [$clog2(BANKS)-1:0]      thread_bank [0:WARP_SZ-1];
  reg [$clog2(BANK_DEPTH)-1:0] thread_off  [0:WARP_SZ-1];

  // Bank usage tracking (one bit per thread per bank)
  reg [WARP_SZ-1:0] bank_used [0:BANKS-1];
  reg               has_conflict;

  integer b, t;

  always @(*) begin
    has_conflict = 1'b0;
    for (b = 0; b < BANKS; b = b + 1)
      bank_used[b] = {WARP_SZ{1'b0}};

    for (t = 0; t < WARP_SZ; t = t + 1) begin
      thread_bank[t] = addr[t*20 +: $clog2(BANKS)];
      thread_off[t]  = addr[t*20+$clog2(BANKS) +: $clog2(BANK_DEPTH)];

      if (rd_en[t] || wr_en[t]) begin
        if (bank_used[thread_bank[t]] != {WARP_SZ{1'b0}})
          has_conflict = 1'b1;
        bank_used[thread_bank[t]] = bank_used[thread_bank[t]] | ({{(WARP_SZ-1){1'b0}}, 1'b1} << t);
      end
    end
  end

  assign bank_conflict = has_conflict;

  integer t2;
  always @(posedge clk) begin
    for (t2 = 0; t2 < WARP_SZ; t2 = t2 + 1) begin
      rd_valid[t2] <= 1'b0;
      if (wr_en[t2] && !bank_conflict)
        bank_mem[thread_bank[t2] * BANK_DEPTH + thread_off[t2]] <= wr_data[t2*WIDTH +: WIDTH];
      if (rd_en[t2] && !bank_conflict) begin
        rd_data[t2*WIDTH +: WIDTH] <= bank_mem[thread_bank[t2] * BANK_DEPTH + thread_off[t2]];
        rd_valid[t2]               <= 1'b1;
      end
    end
  end

endmodule
