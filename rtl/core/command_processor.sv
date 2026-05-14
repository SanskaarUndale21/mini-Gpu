// Command processor: GPU front-end, accepts commands from CPU
// FIFO-based command queue, dispatches draw/compute/transfer commands
import gpu_pkg::*;

module command_processor #(
  parameter int FIFO_DEPTH = 64
) (
  input  logic        clk,
  input  logic        rst_n,
  // CPU write port (AXI-like simple handshake)
  input  logic        cpu_cmd_valid,
  output logic        cpu_cmd_ready,
  input  logic [63:0] cpu_cmd_data,  // [63:32]=arg, [31:0]=opcode+flags
  // Draw command outputs
  output logic        draw_valid,
  input  logic        draw_ready,
  output logic [31:0] draw_base_vertex,
  output logic [31:0] draw_vertex_count,
  output logic [31:0] draw_instance_count,
  output logic [1:0]  draw_topology,    // 0=tri 1=tristrip 2=line 3=point
  // Compute dispatch
  output logic        compute_valid,
  input  logic        compute_ready,
  output logic [31:0] compute_grid_x,
  output logic [31:0] compute_grid_y,
  output logic [19:0] compute_shader_pc,
  // Memory transfer
  output logic        dma_valid,
  input  logic        dma_ready,
  output logic [19:0] dma_src_addr,
  output logic [19:0] dma_dst_addr,
  output logic [31:0] dma_size,
  output logic        dma_dir,   // 0=read 1=write
  // State register writes
  output logic        state_wr_en,
  output logic [7:0]  state_reg_addr,
  output logic [31:0] state_reg_data,
  // Interrupt to CPU
  output logic        gpu_irq,
  input  logic        irq_clear
);

  // Command opcodes (lower 8 bits of cpu_cmd_data[7:0])
  localparam logic [7:0]
    CMD_DRAW         = 8'h01,
    CMD_DRAW_INDEXED = 8'h02,
    CMD_COMPUTE      = 8'h03,
    CMD_DMA_READ     = 8'h04,
    CMD_DMA_WRITE    = 8'h05,
    CMD_SET_STATE    = 8'h06,
    CMD_SYNC         = 8'h07,
    CMD_CLEAR        = 8'h08,
    CMD_SWAP_BUFFERS = 8'h09,
    CMD_IRQ          = 8'h0A;

  // Command FIFO
  logic [63:0] fifo [0:FIFO_DEPTH-1];
  logic [$clog2(FIFO_DEPTH):0] fifo_wr_ptr, fifo_rd_ptr;
  logic fifo_full, fifo_empty;

  assign fifo_full  = (fifo_wr_ptr - fifo_rd_ptr) == FIFO_DEPTH;
  assign fifo_empty = (fifo_wr_ptr == fifo_rd_ptr);
  assign cpu_cmd_ready = !fifo_full;

  // FIFO push
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fifo_wr_ptr <= '0;
    end else if (cpu_cmd_valid && !fifo_full) begin
      fifo[fifo_wr_ptr[$clog2(FIFO_DEPTH)-1:0]] <= cpu_cmd_data;
      fifo_wr_ptr <= fifo_wr_ptr + 1;
    end
  end

  // State machine
  typedef enum logic [2:0] {
    CP_IDLE    = 3'h0,
    CP_FETCH   = 3'h1,
    CP_DECODE  = 3'h2,
    CP_ISSUE   = 3'h3,
    CP_WAIT    = 3'h4
  } cp_state_t;

  cp_state_t cp_state;
  logic [63:0] cur_cmd;
  logic [7:0]  cur_opcode;
  logic [31:0] cur_arg;
  logic [31:0] cur_flags;

  assign cur_opcode = cur_cmd[7:0];
  assign cur_flags  = cur_cmd[31:8];
  assign cur_arg    = cur_cmd[63:32];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cp_state     <= CP_IDLE;
      fifo_rd_ptr  <= '0;
      draw_valid   <= 1'b0;
      compute_valid<= 1'b0;
      dma_valid    <= 1'b0;
      state_wr_en  <= 1'b0;
      gpu_irq      <= 1'b0;
    end else begin
      draw_valid    <= 1'b0;
      compute_valid <= 1'b0;
      dma_valid     <= 1'b0;
      state_wr_en   <= 1'b0;

      if (irq_clear) gpu_irq <= 1'b0;

      case (cp_state)
        CP_IDLE: begin
          if (!fifo_empty) begin
            cur_cmd     <= fifo[fifo_rd_ptr[$clog2(FIFO_DEPTH)-1:0]];
            fifo_rd_ptr <= fifo_rd_ptr + 1;
            cp_state    <= CP_DECODE;
          end
        end

        CP_DECODE: begin
          cp_state <= CP_ISSUE;
        end

        CP_ISSUE: begin
          case (cur_opcode)
            CMD_DRAW: begin
              draw_valid         <= 1'b1;
              draw_base_vertex   <= '0;
              draw_vertex_count  <= cur_arg;
              draw_instance_count<= 1;
              draw_topology      <= cur_flags[1:0];
              cp_state           <= CP_WAIT;
            end
            CMD_COMPUTE: begin
              compute_valid     <= 1'b1;
              compute_grid_x    <= cur_arg[15:0];
              compute_grid_y    <= cur_arg[31:16];
              compute_shader_pc <= cur_flags[19:0];
              cp_state          <= CP_WAIT;
            end
            CMD_DMA_READ: begin
              dma_valid    <= 1'b1;
              dma_src_addr <= cur_flags[19:0];
              dma_dst_addr <= cur_arg[19:0];
              dma_size     <= cur_arg[31:20];
              dma_dir      <= 1'b0;
              cp_state     <= CP_WAIT;
            end
            CMD_DMA_WRITE: begin
              dma_valid    <= 1'b1;
              dma_src_addr <= cur_flags[19:0];
              dma_dst_addr <= cur_arg[19:0];
              dma_size     <= cur_arg[31:20];
              dma_dir      <= 1'b1;
              cp_state     <= CP_WAIT;
            end
            CMD_SET_STATE: begin
              state_wr_en   <= 1'b1;
              state_reg_addr<= cur_flags[7:0];
              state_reg_data<= cur_arg;
              cp_state      <= CP_IDLE;
            end
            CMD_IRQ: begin
              gpu_irq  <= 1'b1;
              cp_state <= CP_IDLE;
            end
            default: cp_state <= CP_IDLE;
          endcase
        end

        CP_WAIT: begin
          // Wait for downstream to accept
          if ((draw_valid   && draw_ready)    ||
              (compute_valid && compute_ready) ||
              (dma_valid    && dma_ready))
            cp_state <= CP_IDLE;
        end

        default: cp_state <= CP_IDLE;
      endcase
    end
  end

endmodule
