// Global memory: 1MB BRAM + 16KB 4-way L1 cache
`include "../core/gpu_defs.vh"

module global_memory #(
  parameter MEM_WORDS  = 262144,
  parameter CACHE_SIZE = 16384,
  parameter LINE_SIZE  = 16,
  parameter ASSOC      = 4
) (
  input         clk,
  input         rst_n,
  // Flattened mem_req (formerly mem_req_t struct)
  input         req_valid,
  input         req_wr,
  input  [19:0] req_addr,
  input  [31:0] req_data,
  input  [4:0]  req_warp_id,
  input  [4:0]  req_reg_dst,
  output reg [31:0] resp_data,
  output reg        resp_valid,
  output reg        resp_stall
);

  localparam NUM_SETS = CACHE_SIZE / (LINE_SIZE * ASSOC);
  localparam SET_BITS = $clog2(NUM_SETS);
  localparam OFF_BITS = $clog2(LINE_SIZE);
  localparam TAG_BITS = 20 - SET_BITS - OFF_BITS;

  reg [31:0] mem [0:MEM_WORDS-1];

  reg [TAG_BITS-1:0] ctag   [0:NUM_SETS-1][0:ASSOC-1];
  reg [31:0]         cdata  [0:NUM_SETS-1][0:ASSOC-1][0:LINE_SIZE-1];
  reg                cvalid [0:NUM_SETS-1][0:ASSOC-1];
  reg [1:0]          lru    [0:NUM_SETS-1];

  wire [TAG_BITS-1:0] req_tag;
  wire [SET_BITS-1:0] req_set;
  wire [OFF_BITS-1:0] req_off;

  assign req_tag = req_addr[19 : SET_BITS+OFF_BITS];
  assign req_set = req_addr[SET_BITS+OFF_BITS-1 : OFF_BITS];
  assign req_off = req_addr[OFF_BITS-1 : 0];

  reg        cache_hit;
  reg [1:0]  hit_way;
  reg [31:0] hit_data;

  integer w_lkp;
  always @(*) begin
    cache_hit = 1'b0;
    hit_way   = 2'h0;
    hit_data  = 32'h0;
    for (w_lkp = 0; w_lkp < ASSOC; w_lkp = w_lkp + 1) begin
      if (cvalid[req_set][w_lkp] && ctag[req_set][w_lkp] == req_tag) begin
        cache_hit = 1'b1;
        hit_way   = w_lkp[1:0];
        hit_data  = cdata[req_set][w_lkp][req_off];
      end
    end
  end

  localparam S_IDLE = 2'h0;
  localparam S_FILL = 2'h1;
  localparam S_RESP = 2'h2;

  reg [1:0]          state;
  reg [OFF_BITS-1:0] fill_cnt;
  reg [1:0]          fill_way;
  reg [SET_BITS-1:0] fill_set;
  reg [TAG_BITS-1:0] fill_tag;
  reg [OFF_BITS-1:0] fill_off;
  reg [19:0]         fill_base;

  // saved request fields
  reg        saved_wr;
  reg [19:0] saved_addr;
  reg [31:0] saved_data;
  reg [4:0]  saved_warp_id;
  reg [4:0]  saved_reg_dst;

  integer s_init, w_init;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= S_IDLE;
      resp_valid <= 1'b0;
      resp_stall <= 1'b0;
      resp_data  <= 32'h0;
      fill_cnt   <= {OFF_BITS{1'b0}};
      for (s_init = 0; s_init < NUM_SETS; s_init = s_init + 1)
        for (w_init = 0; w_init < ASSOC; w_init = w_init + 1)
          cvalid[s_init][w_init] <= 1'b0;
    end else begin
      resp_valid <= 1'b0;

      case (state)
        S_IDLE: begin
          resp_stall <= 1'b0;
          if (req_valid) begin
            if (req_wr) begin
              if (cache_hit) cdata[req_set][hit_way][req_off] <= req_data;
              mem[req_addr[17:0]] <= req_data;
              resp_valid <= 1'b1;
            end else if (cache_hit) begin
              resp_data  <= hit_data;
              resp_valid <= 1'b1;
              lru[req_set] <= hit_way + 2'h1;
            end else begin
              saved_wr      <= req_wr;
              saved_addr    <= req_addr;
              saved_data    <= req_data;
              saved_warp_id <= req_warp_id;
              saved_reg_dst <= req_reg_dst;
              fill_set   <= req_set;
              fill_tag   <= req_tag;
              fill_off   <= req_off;
              fill_way   <= lru[req_set];
              fill_base  <= {req_addr[19:OFF_BITS], {OFF_BITS{1'b0}}};
              fill_cnt   <= {OFF_BITS{1'b0}};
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
