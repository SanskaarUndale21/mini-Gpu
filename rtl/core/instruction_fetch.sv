// Instruction fetch: fetches GPU shader instructions from IMEM
// One instruction per cycle when not stalled
import gpu_pkg::*;

module instruction_fetch #(
  parameter int IMEM_SIZE = 4096  // 4K instruction words
) (
  input  logic        clk,
  input  logic        rst_n,
  // PC from scheduler
  input  logic [19:0] fetch_pc,
  input  logic        fetch_valid,
  // Stall from decode
  input  logic        stall,
  // Branch redirect
  input  logic        branch_taken,
  input  logic [19:0] branch_target,
  // Fetched instruction
  output logic        instr_valid,
  output instr_t      instr_out,
  output logic [19:0] instr_pc,
  // Shader program load port (DMA)
  input  logic        prog_wr_en,
  input  logic [11:0] prog_wr_addr,
  input  logic [31:0] prog_wr_data
);

  // Instruction memory (BRAM)
  logic [31:0] imem [0:IMEM_SIZE-1];

  // Write port (load shader program)
  always_ff @(posedge clk) begin
    if (prog_wr_en)
      imem[prog_wr_addr] <= prog_wr_data;
  end

  // Fetch pipeline (1 cycle latency)
  logic [19:0] fetch_pc_r;
  logic        fetch_valid_r;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instr_valid  <= 1'b0;
      instr_out    <= '0;
      instr_pc     <= '0;
      fetch_pc_r   <= '0;
      fetch_valid_r<= 1'b0;
    end else if (!stall) begin
      if (branch_taken) begin
        instr_valid  <= 1'b0;
        fetch_pc_r   <= branch_target;
        fetch_valid_r<= 1'b1;
      end else begin
        fetch_pc_r    <= fetch_pc;
        fetch_valid_r <= fetch_valid;
        // Read from IMEM (combinational, registered output)
        if (fetch_valid) begin
          logic [31:0] raw;
          raw = imem[fetch_pc[11:0]]; // lower 12 bits index into 4K IMEM
          instr_out.opcode <= raw[31:26];
          instr_out.rd     <= raw[25:21];
          instr_out.rs1    <= raw[20:16];
          instr_out.rs2    <= raw[15:11];
          instr_out.imm    <= raw[10:0];
          instr_pc         <= fetch_pc;
          instr_valid      <= 1'b1;
        end else begin
          instr_valid <= 1'b0;
        end
      end
    end
  end

  // Default NOP program (filled with NOPs on reset)
  initial begin
    for (int i = 0; i < IMEM_SIZE; i++)
      imem[i] = {6'h3F, 26'h0}; // OP_NOP
  end

endmodule
