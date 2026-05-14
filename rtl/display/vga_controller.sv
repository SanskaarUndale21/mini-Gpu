// VGA controller: 640x480 @ 60Hz
// Pixel clock: 25.175 MHz (use 25 MHz approximation)
// H: 800 total (640 active + 160 blanking)
// V: 525 total (480 active + 45 blanking)
module vga_controller (
  input  logic        clk_25mhz,    // 25 MHz pixel clock
  input  logic        rst_n,
  // Pixel data from framebuffer
  input  logic [23:0] pixel_color,  // RGB888
  // VGA outputs
  output logic        vga_hsync,
  output logic        vga_vsync,
  output logic [7:0]  vga_r,
  output logic [7:0]  vga_g,
  output logic [7:0]  vga_b,
  // Current pixel position (for framebuffer fetch)
  output logic [9:0]  scan_x,
  output logic [9:0]  scan_y,
  output logic        in_active     // 1 when in active display area
);

  // VGA 640x480@60 timing constants
  localparam int H_ACTIVE     = 640;
  localparam int H_FRONT_PORCH =  16;
  localparam int H_SYNC_WIDTH  =  96;
  localparam int H_BACK_PORCH  =  48;
  localparam int H_TOTAL       = 800;

  localparam int V_ACTIVE     = 480;
  localparam int V_FRONT_PORCH =  11;
  localparam int V_SYNC_WIDTH  =   2;
  localparam int V_BACK_PORCH  =  31;
  localparam int V_TOTAL       = 525;

  // Counters
  logic [9:0] h_cnt;
  logic [9:0] v_cnt;

  always_ff @(posedge clk_25mhz or negedge rst_n) begin
    if (!rst_n) begin
      h_cnt <= '0;
      v_cnt <= '0;
    end else begin
      if (h_cnt == H_TOTAL - 1) begin
        h_cnt <= '0;
        if (v_cnt == V_TOTAL - 1)
          v_cnt <= '0;
        else
          v_cnt <= v_cnt + 1;
      end else begin
        h_cnt <= h_cnt + 1;
      end
    end
  end

  // Sync pulses (active low for standard VGA)
  assign vga_hsync = ~((h_cnt >= H_ACTIVE + H_FRONT_PORCH) &&
                        (h_cnt <  H_ACTIVE + H_FRONT_PORCH + H_SYNC_WIDTH));
  assign vga_vsync = ~((v_cnt >= V_ACTIVE + V_FRONT_PORCH) &&
                        (v_cnt <  V_ACTIVE + V_FRONT_PORCH + V_SYNC_WIDTH));

  // Active region
  assign in_active = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);

  // Pixel position
  assign scan_x = h_cnt[9:0];
  assign scan_y = v_cnt[9:0];

  // Output (blank outside active area)
  assign vga_r = in_active ? pixel_color[23:16] : 8'h00;
  assign vga_g = in_active ? pixel_color[15:8]  : 8'h00;
  assign vga_b = in_active ? pixel_color[7:0]   : 8'h00;

endmodule
