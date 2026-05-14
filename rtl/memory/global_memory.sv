// Global memory: 1MB BRAM + 16KB 4-way L1 cache
import gpu_pkg::*;

module global_memory #(
  parameter int MEM_WORDS  = 262144, // 1MB / 4B
  parameter int CACHE_SIZE = 16384,
  parameter int LINE_SIZE  = 16,     // 16 words (64B) per line
  parameter int ASSOC      = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  input  mem_req_t    req,
  output logic [31:0] resp_data,
  output logic        resp_valid,
  output logic        resp_stall
);

  localparam int NUM_SETS    = CACHE_SIZE / (LINE_SIZE * ASSOC);   // 256
  localparam int SET_BITS    = $clog2(NUM_SETS);                   // 8
  localparam int OFF_BITS    = $clog2(LINE_SIZE);                  // 4
  localparam int TAG_BITS    = ADDR_WIDTH - SET_BITS - OFF_BITS;   // 8

  // Backing BRAM
  logic [31:0] mem [0:MEM_WORDS-1];

  // L1 cache arrays
  logic [TAG_BITS-1:0] ctag   [0:NUM_SETS-1][0:ASSOC-1];
  logic [31:0]         cdata  [0:NUM_SETS-1][0:ASSOC-1][0:LINE_SIZE-1];
  logic                cvalid [0:NUM_SETS-1][0:ASSOC-1];
  logic [1:0]          lru    [0:NUM_SETS-1];

  // Address decode
  logic [TAG_BITS-1:0]  req_tag;
  logic [SET_BITS-1:0]  req_set;
  logic [OFF_BITS-1:0]  req_off;

  assign req_tag = req.addr[ADDR_WIDTH-1 : SET_BITS+OFF_BITS];
  assign req_set = req.addr[SET_BITS+OFF_BITS-1 : OFF_BITS];
  assign req_off = req.addr[OFF_BITS-1 : 0];

  // Cache lookup
  logic        cache_hit;
  logic [1:0]  hit_way;
  logic [31:0] hit_data;

  always_comb begin
    cache_hit = 1'b0;
    hit_way   = 2'h0;
    hit_data  = 32'h0;
    for (int w = 0; w < ASSOC; w++) begin
      if (cvalid[req_set][w] && ctag[req_set][w] == req_tag) begin
        cache_hit = 1'b1;
        hit_way   = 2'(w);
        hit_data  = cdata[req_set][w][req_off];
      end
    end
  end

  typedef enum logic [1:0] {
    S_IDLE = 2'h0,
    S_FILL = 2'h1,
    S_RESP = 2'h2
  } st_t;

  st_t             state;
  logic [OFF_BITS-1:0] fill_cnt;
  logic [1:0]          fill_way;
  logic [SET_BITS-1:0] fill_set;
  logic [TAG_BITS-1:0] fill_tag;
  logic [OFF_BITS-1:0] fill_off;
  logic [19:0]         fill_base;
  mem_req_t            saved_req;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= S_IDLE;
      resp_valid <= 1'b0;
      resp_stall <= 1'b0;
      resp_data  <= '0;
      fill_cnt   <= '0;
      for (int s = 0; s < NUM_SETS; s++)
        for (int w = 0; w < ASSOC; w++)
          cvalid[s][w] <= 1'b0;
    end else begin
      resp_valid <= 1'b0;

      case (state)
        S_IDLE: begin
          resp_stall <= 1'b0;
          if (req.valid) begin
            if (req.wr) begin
              // Write-through
              if (cache_hit) cdata[req_set][hit_way][req_off] <= req.data;
              mem[req.addr[17:0]] <= req.data;
              resp_valid <= 1'b1;
            end else if (cache_hit) begin
              resp_data  <= hit_data;
              resp_valid <= 1'b1;
              lru[req_set] <= hit_way + 2'h1;
            end else begin
              // Cache miss: fetch line
              saved_req  <= req;
              fill_set   <= req_set;
              fill_tag   <= req_tag;
              fill_off   <= req_off;
              fill_way   <= lru[req_set];
              fill_base  <= {req.addr[ADDR_WIDTH-1:OFF_BITS], {OFF_BITS{1'b0}}};
              fill_cnt   <= '0;
              resp_stall <= 1'b1;
              state      <= S_FILL;
            end
          end
        end

        S_FILL: begin
          cdata[fill_set][fill_way][fill_cnt] <= mem[{fill_base[17:OFF_BITS], fill_cnt}];
          fill_cnt <= fill_cnt + 1;
          if (fill_cnt == LINE_SIZE-1) begin
            ctag  [fill_set][fill_way] <= fill_tag;
            cvalid[fill_set][fill_way] <= 1'b1;
            state <= S_RESP;
          end
        end

        S_RESP: begin
          resp_data  <= cdata[fill_set][fill_way][fill_off];
          resp_valid <= 1'b1;
          resp_stall <= 1'b0;
          state      <= S_IDLE;
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
