// Global memory controller: single-port BRAM + L1 cache
// 1MB addressable space, 4-way set-associative 16KB L1 cache
import gpu_pkg::*;

module global_memory #(
  parameter int MEM_SIZE   = 1048576, // 1MB
  parameter int CACHE_SIZE = 16384,   // 16KB L1
  parameter int LINE_SIZE  = 64,      // 64B cache line
  parameter int ASSOC      = 4        // 4-way
) (
  input  logic        clk,
  input  logic        rst_n,
  // Request port
  input  mem_req_t    req,
  // Response
  output logic [31:0] resp_data,
  output logic        resp_valid,
  output logic        resp_stall
);

  localparam int NUM_SETS   = CACHE_SIZE / (LINE_SIZE * ASSOC);
  localparam int SET_BITS   = $clog2(NUM_SETS);
  localparam int OFFSET_BITS= $clog2(LINE_SIZE/4); // word offset
  localparam int TAG_BITS   = ADDR_WIDTH - SET_BITS - OFFSET_BITS;

  // Backing memory (synthesizes to BRAM)
  logic [31:0] mem [0:MEM_SIZE/4-1];

  // Cache structures
  logic [TAG_BITS-1:0] cache_tag  [0:NUM_SETS-1][0:ASSOC-1];
  logic [31:0]         cache_data [0:NUM_SETS-1][0:ASSOC-1][0:LINE_SIZE/4-1];
  logic                cache_valid[0:NUM_SETS-1][0:ASSOC-1];
  logic [1:0]          lru        [0:NUM_SETS-1]; // LRU counter (2 bit for 4-way)

  // Address decode
  logic [TAG_BITS-1:0]    req_tag;
  logic [SET_BITS-1:0]    req_set;
  logic [OFFSET_BITS-1:0] req_off;

  assign req_tag = req.addr[ADDR_WIDTH-1 : SET_BITS+OFFSET_BITS];
  assign req_set = req.addr[SET_BITS+OFFSET_BITS-1 : OFFSET_BITS];
  assign req_off = req.addr[OFFSET_BITS-1:0];

  // Cache lookup
  logic        cache_hit;
  logic [1:0]  hit_way;
  logic [31:0] hit_data;

  always_comb begin
    cache_hit = 1'b0;
    hit_way   = '0;
    hit_data  = '0;
    for (int w = 0; w < ASSOC; w++) begin
      if (cache_valid[req_set][w] && cache_tag[req_set][w] == req_tag) begin
        cache_hit = 1'b1;
        hit_way   = w[1:0];
        hit_data  = cache_data[req_set][w][req_off];
      end
    end
  end

  // State machine for cache miss handling
  typedef enum logic [1:0] {
    S_IDLE  = 2'h0,
    S_MISS  = 2'h1,
    S_FILL  = 2'h2,
    S_RESP  = 2'h3
  } cache_state_t;

  cache_state_t state;
  logic [OFFSET_BITS-1:0] fill_cnt;
  logic [1:0]             fill_way;
  mem_req_t               saved_req;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= S_IDLE;
      resp_valid <= 1'b0;
      resp_stall <= 1'b0;
      resp_data  <= '0;
      fill_cnt   <= '0;
      for (int s = 0; s < NUM_SETS; s++)
        for (int w = 0; w < ASSOC; w++)
          cache_valid[s][w] <= 1'b0;
    end else begin
      resp_valid <= 1'b0;

      case (state)
        S_IDLE: begin
          resp_stall <= 1'b0;
          if (req.valid) begin
            if (cache_hit && !req.wr) begin
              resp_data  <= hit_data;
              resp_valid <= 1'b1;
              // Update LRU
              lru[req_set] <= hit_way + 1;
            end else if (req.wr) begin
              // Write-through: update cache if hit, always write mem
              if (cache_hit)
                cache_data[req_set][hit_way][req_off] <= req.data;
              mem[req.addr] <= req.data;
              resp_valid <= 1'b1;
            end else begin
              // Cache miss: fetch line
              state      <= S_FILL;
              resp_stall <= 1'b1;
              saved_req  <= req;
              fill_cnt   <= '0;
              fill_way   <= lru[req_set]; // evict LRU
            end
          end
        end

        S_FILL: begin
          // Fill one word per cycle from backing memory
          logic [ADDR_WIDTH-1:0] fill_addr;
          fill_addr = {saved_req.addr[ADDR_WIDTH-1:OFFSET_BITS], fill_cnt};
          cache_data[saved_req.addr[SET_BITS+OFFSET_BITS-1:OFFSET_BITS]][fill_way][fill_cnt]
            <= mem[fill_addr];
          fill_cnt <= fill_cnt + 1;
          if (fill_cnt == LINE_SIZE/4 - 1) begin
            cache_tag  [saved_req.addr[SET_BITS+OFFSET_BITS-1:OFFSET_BITS]][fill_way]
              <= saved_req.addr[ADDR_WIDTH-1:SET_BITS+OFFSET_BITS];
            cache_valid[saved_req.addr[SET_BITS+OFFSET_BITS-1:OFFSET_BITS]][fill_way]
              <= 1'b1;
            state <= S_RESP;
          end
        end

        S_RESP: begin
          resp_data  <= cache_data[saved_req.addr[SET_BITS+OFFSET_BITS-1:OFFSET_BITS]]
                                  [fill_way][saved_req.addr[OFFSET_BITS-1:0]];
          resp_valid <= 1'b1;
          resp_stall <= 1'b0;
          state      <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

  // Preload function (simulation only) - accessible from testbench
  task automatic preload(input logic [ADDR_WIDTH-1:0] addr, input logic [31:0] data);
    mem[addr] = data;
  endtask

endmodule
