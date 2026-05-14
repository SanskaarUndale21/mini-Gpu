// Instruction fetch: fetches GPU shader instructions from IMEM
`include "gpu_defs.vh"

module instruction_fetch #(
  parameter IMEM_SIZE = 4096
) (
  input         clk,
  input         rst_n,
  input  [19:0] fetch_pc,
  input         fetch_valid,
  input         stall,
  input         branch_taken,
  input  [19:0] branch_target,
  output reg        instr_valid,
  output reg [31:0] instr_out,
  output reg [19:0] instr_pc,
  input         prog_wr_en,
  input  [11:0] prog_wr_addr,
  input  [31:0] prog_wr_data
);

  reg [31:0] imem [0:IMEM_SIZE-1];

  always @(posedge clk) begin
    if (prog_wr_en)
      imem[prog_wr_addr] <= prog_wr_data;
  end

  reg [19:0] fetch_pc_r;
  reg        fetch_valid_r;
  reg [31:0] raw;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instr_valid   <= 1'b0;
      instr_out     <= 32'h0;
      instr_pc      <= 20'h0;
      fetch_pc_r    <= 20'h0;
      fetch_valid_r <= 1'b0;
    end else if (!stall) begin
      if (branch_taken) begin
        instr_valid   <= 1'b0;
        fetch_pc_r    <= branch_target;
        fetch_valid_r <= 1'b1;
      end else begin
        fetch_pc_r    <= fetch_pc;
        fetch_valid_r <= fetch_valid;
        if (fetch_valid) begin
          raw = imem[fetch_pc[11:0]];
          instr_out   <= raw;
          instr_pc    <= fetch_pc;
          instr_valid <= 1'b1;
        end else begin
          instr_valid <= 1'b0;
        end
      end
    end
  end

  integer i_init;
  initial begin
    for (i_init = 0; i_init < IMEM_SIZE; i_init = i_init + 1)
      imem[i_init] = {6'h3F, 26'h0};
  end

endmodule
