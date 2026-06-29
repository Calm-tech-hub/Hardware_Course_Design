//******************************************************************************
// tb_vga_bram_dual.v - Testbench for vga_bram_dual
// Generates clk_sys (100MHz, 10ns period) and rst signals
//******************************************************************************
`timescale 1ns / 1ps

module tb_vga_bram_dual;

reg clk_sys;
reg rst_n;

wire        vga_hsync_n;
wire        vga_vsync_n;
wire [3:0]  vga_r;
wire [3:0]  vga_g;
wire [3:0]  vga_b;

reg         key_up;
reg         key_down;
reg         key_left;
reg         key_right;
reg         key_mid;
reg         sw_reset_look;
reg         sw_look_left;
reg         sw_look_right;
reg         sw_look_up;
reg         sw_look_down;

vga_bram_dual uut (
    .clk_sys      (clk_sys),
    .rst_n        (rst_n),
    .vga_hsync_n  (vga_hsync_n),
    .vga_vsync_n  (vga_vsync_n),
    .vga_r        (vga_r),
    .vga_g        (vga_g),
    .vga_b        (vga_b),
    .key_up       (key_up),
    .key_down     (key_down),
    .key_left     (key_left),
    .key_right    (key_right),
    .key_mid      (key_mid),
    .sw_reset_look(sw_reset_look), 
    .sw_look_left(sw_look_left),
    .sw_look_right(sw_look_right), 
    .sw_look_up(sw_look_up), 
    .sw_look_down(sw_look_down)
);

// 100MHz clock: 10ns period
always #5 clk_sys = ~clk_sys;

initial begin
    clk_sys = 0;
    rst_n     = 0;
    #100 rst_n = 1;   // release reset after 100ns
end

initial begin
    key_up      <= 1'b0;
    key_down    <= 1'b0;
    key_left    <= 1'b0;
    key_right   <= 1'b0;
    key_mid     <= 1'b0;
    sw_reset_look <= 1'b0;
    sw_look_left <= 1'b0;
    sw_look_right <= 1'b0;
    sw_look_up <= 1'b0;
    sw_look_down <= 1'b0;
end

endmodule
