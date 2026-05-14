// Framebuffer controller: double-buffered 640x480 RGB888
// Front buffer for scanout, back buffer for rendering
// Z-buffer (16-bit depth per pixel)
module framebuffer #(
  parameter int WIDTH  = 640,
  parameter int HEIGHT = 480
) (
  input  logic        clk,
  input  logic        rst_n,
  // Write port (from fragment shader)
  input  logic        wr_valid,
  input  logic [15:0] wr_x,
  input  logic [15:0] wr_y,
  input  logic [23:0] wr_color,
  input  logic [31:0] wr_z,
  // Buffer swap
  input  logic        swap_buffers,
  output logic        swap_done,
  // Clear command
  input  logic        clear_en,
  input  logic [23:0] clear_color,
  // Scanout read port (display engine)
  input  logic [15:0] scan_x,
  input  logic [15:0] scan_y,
  output logic [23:0] scan_color,
  // Status
  output logic        clear_busy
);

  localparam int PIX_COUNT = WIDTH * HEIGHT; // 307200

  // Dual frame buffers (synthesize to BRAM blocks)
  logic [23:0] fb [0:1][0:PIX_COUNT-1];
  logic [15:0] zb [0:PIX_COUNT-1];        // depth buffer (single, cleared each frame)

  logic        front_buf;  // which buffer is being scanned out
  logic        back_buf;   // which buffer is being rendered to

  assign back_buf  = ~front_buf;

  // Clear state machine
  typedef enum logic [1:0] {
    CLR_IDLE = 2'h0,
    CLR_RUN  = 2'h1,
    CLR_Z    = 2'h2
  } clr_state_t;

  clr_state_t clr_state;
  logic [19:0] clr_ptr;

  // Write address
  logic [19:0] wr_addr;
  assign wr_addr = wr_y * WIDTH + wr_x;

  // Z-test
  logic z_pass;
  assign z_pass = (wr_z[15:0] < zb[wr_addr]); // less depth = closer

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      front_buf  <= 1'b0;
      clr_state  <= CLR_IDLE;
      clr_ptr    <= '0;
      swap_done  <= 1'b0;
      clear_busy <= 1'b0;
    end else begin
      swap_done <= 1'b0;

      // Buffer swap
      if (swap_buffers) begin
        front_buf <= ~front_buf;
        swap_done <= 1'b1;
      end

      // Pixel write with Z-test
      if (wr_valid && wr_x < WIDTH && wr_y < HEIGHT) begin
        if (z_pass) begin
          fb[back_buf][wr_addr] <= wr_color;
          zb[wr_addr]           <= wr_z[15:0];
        end
      end

      // Clear state machine (clears back buffer + z-buffer)
      case (clr_state)
        CLR_IDLE: begin
          clear_busy <= 1'b0;
          if (clear_en) begin
            clr_state  <= CLR_RUN;
            clr_ptr    <= '0;
            clear_busy <= 1'b1;
          end
        end
        CLR_RUN: begin
          fb[back_buf][clr_ptr] <= clear_color;
          clr_ptr <= clr_ptr + 1;
          if (clr_ptr == PIX_COUNT-1) begin
            clr_ptr   <= '0;
            clr_state <= CLR_Z;
          end
        end
        CLR_Z: begin
          zb[clr_ptr] <= 16'hFFFF; // max depth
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

  // Scanout (async read from front buffer)
  logic [19:0] scan_addr;
  assign scan_addr  = scan_y * WIDTH + scan_x;
  assign scan_color = fb[front_buf][scan_addr];

endmodule
