// VGA controller: 640x480 @ 60Hz
module vga_controller (
  input         clk_25mhz,
  input         rst_n,
  input  [23:0] pixel_color,
  output wire   vga_hsync,
  output wire   vga_vsync,
  output wire [7:0] vga_r,
  output wire [7:0] vga_g,
  output wire [7:0] vga_b,
  output wire [9:0] scan_x,
  output wire [9:0] scan_y,
  output wire       in_active
);

  localparam H_ACTIVE      = 640;
  localparam H_FRONT_PORCH =  16;
  localparam H_SYNC_WIDTH  =  96;
  localparam H_BACK_PORCH  =  48;
  localparam H_TOTAL       = 800;

  localparam V_ACTIVE      = 480;
  localparam V_FRONT_PORCH =  11;
  localparam V_SYNC_WIDTH  =   2;
  localparam V_BACK_PORCH  =  31;
  localparam V_TOTAL       = 525;

  reg [9:0] h_cnt;
  reg [9:0] v_cnt;

  always @(posedge clk_25mhz or negedge rst_n) begin
    if (!rst_n) begin
      h_cnt <= 10'h0;
      v_cnt <= 10'h0;
    end else begin
      if (h_cnt == H_TOTAL - 1) begin
        h_cnt <= 10'h0;
        if (v_cnt == V_TOTAL - 1)
          v_cnt <= 10'h0;
        else
          v_cnt <= v_cnt + 1;
      end else begin
        h_cnt <= h_cnt + 1;
      end
    end
  end

  assign vga_hsync = ~((h_cnt >= H_ACTIVE + H_FRONT_PORCH) &&
                        (h_cnt <  H_ACTIVE + H_FRONT_PORCH + H_SYNC_WIDTH));
  assign vga_vsync = ~((v_cnt >= V_ACTIVE + V_FRONT_PORCH) &&
                        (v_cnt <  V_ACTIVE + V_FRONT_PORCH + V_SYNC_WIDTH));

  assign in_active = (h_cnt < H_ACTIVE) && (v_cnt < V_ACTIVE);
  assign scan_x    = h_cnt;
  assign scan_y    = v_cnt;

  assign vga_r = in_active ? pixel_color[23:16] : 8'h00;
  assign vga_g = in_active ? pixel_color[15:8]  : 8'h00;
  assign vga_b = in_active ? pixel_color[7:0]   : 8'h00;

endmodule
