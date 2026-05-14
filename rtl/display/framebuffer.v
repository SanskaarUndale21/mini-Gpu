// Framebuffer controller: double-buffered 640x480 RGB888 with Z-buffer
module framebuffer #(
  parameter WIDTH  = 640,
  parameter HEIGHT = 480
) (
  input         clk,
  input         rst_n,
  input         wr_valid,
  input  [15:0] wr_x,
  input  [15:0] wr_y,
  input  [23:0] wr_color,
  input  [31:0] wr_z,
  input         swap_buffers,
  output reg    swap_done,
  input         clear_en,
  input  [23:0] clear_color,
  input  [15:0] scan_x,
  input  [15:0] scan_y,
  output [23:0] scan_color,
  output reg    clear_busy
);

  localparam PIX_COUNT = WIDTH * HEIGHT;

  reg [23:0] fb [0:1][0:PIX_COUNT-1];
  reg [15:0] zb [0:PIX_COUNT-1];

  reg front_buf;
  wire back_buf;
  assign back_buf = ~front_buf;

  localparam CLR_IDLE = 2'h0;
  localparam CLR_RUN  = 2'h1;
  localparam CLR_Z    = 2'h2;

  reg [1:0]  clr_state;
  reg [19:0] clr_ptr;

  wire [19:0] wr_addr;
  assign wr_addr = wr_y * WIDTH + wr_x;

  wire z_pass;
  assign z_pass = (wr_z[15:0] < zb[wr_addr]);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      front_buf  <= 1'b0;
      clr_state  <= CLR_IDLE;
      clr_ptr    <= 20'h0;
      swap_done  <= 1'b0;
      clear_busy <= 1'b0;
    end else begin
      swap_done <= 1'b0;

      if (swap_buffers) begin
        front_buf <= ~front_buf;
        swap_done <= 1'b1;
      end

      if (wr_valid && wr_x < WIDTH && wr_y < HEIGHT) begin
        if (z_pass) begin
          fb[back_buf][wr_addr] <= wr_color;
          zb[wr_addr]           <= wr_z[15:0];
        end
      end

      case (clr_state)
        CLR_IDLE: begin
          clear_busy <= 1'b0;
          if (clear_en) begin
            clr_state  <= CLR_RUN;
            clr_ptr    <= 20'h0;
            clear_busy <= 1'b1;
          end
        end
        CLR_RUN: begin
          fb[back_buf][clr_ptr] <= clear_color;
          clr_ptr <= clr_ptr + 1;
          if (clr_ptr == PIX_COUNT-1) begin
            clr_ptr   <= 20'h0;
            clr_state <= CLR_Z;
          end
        end
        CLR_Z: begin
          zb[clr_ptr] <= 16'hFFFF;
          clr_ptr     <= clr_ptr + 1;
          if (clr_ptr == PIX_COUNT-1) begin
            clr_state  <= CLR_IDLE;
            clear_busy <= 1'b0;
          end
        end
        default: clr_state <= CLR_IDLE;
      endcase
    end
  end

  wire [19:0] scan_addr;
  assign scan_addr  = scan_y * WIDTH + scan_x;
  assign scan_color = fb[front_buf][scan_addr];

endmodule
