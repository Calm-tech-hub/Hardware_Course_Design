//******************************************************************************
// vga_bram_dual.v - Dual BRAM VGA with DDA Voxel Raycaster
//
// Renders a 16x16x16 Minecraft-style world to a 640x480 VGA display.
// Camera: fixed at (6,6,6) looking +y (xz view plane, +z = sky).
// No rotation, no textures - pure block colors via palette LUT.
//
// Architecture:
//   clk_sys (100MHz)  MMCM  clk_vga (25MHz) + clk_ppl (100MHz)
//   clk_vga domain: VGA timing + read from active disp_bram
//   clk_ppl domain: DDA raycasting + write to inactive disp_bram
//   disp_bram_0 / disp_bram_1: ping-pong 76800x12bit frame buffers
//   map_ram: 4096x4bit world data ROM (initialized via map_ram.coe)
//
// DDA Raycasting (Amanatides & Woo, integer variant):
//   For each screen pixel (px,py), cast a ray from camera into +y.
//   y = primary marching axis. Track x/z crossings with error accumulators.
//   On first non-air hit  palette[block_type]  RGB444.
//   On grid exit  sky color.
//******************************************************************************

module vga_bram_dual (
    input  wire         clk_sys, rst_n,
    output wire         vga_hsync_n, vga_vsync_n,
    output wire [3:0]   vga_r, vga_g, vga_b,
    output wire [7:0]   anodes_n, segs_n, 
    output wire [15:0]  leds,
    input wire key_up, key_down, key_left, key_right, 
    input wire sw_mov_up, sw_mov_down,
    input wire sw_reset_look, sw_look_left, sw_look_right, sw_look_up, sw_look_down,
    input wire sw_prev_item, sw_next_item,
    input wire key_mid, sw_sel_des_put_blk
);

wire rst = ~rst_n;
//==========================================================================
// Clock Generator (MMCM)
//==========================================================================
wire clk_vga, clk_ppl, clk_locked;
clk_wiz_0 u_clk (
    .clk_in1 (clk_sys),
    .reset   (rst),
    .clk_out1(clk_vga),
    .clk_out2(clk_ppl),
    .locked  (clk_locked)
);

// key_buntun
wire key_up_pos, key_up_valid;
wire key_down_pos, key_down_valid;
wire key_left_pos, key_left_valid;
wire key_right_pos, key_right_valid;
wire key_mid_pos, key_mid_valid;

key key_up_ins( .clk(clk_ppl), .rst(rst), .key_in(key_up), .key_pos(key_up_pos), .key_out(key_up_valid) );
key key_down_ins( .clk(clk_ppl), .rst(rst), .key_in(key_down), .key_pos(key_down_pos), .key_out(key_down_valid) );
key key_left_ins( .clk(clk_ppl), .rst(rst), .key_in(key_left), .key_pos(key_left_pos), .key_out(key_left_valid) );
key key_right_ins( .clk(clk_ppl), .rst(rst), .key_in(key_right), .key_pos(key_right_pos), .key_out(key_right_valid) );
key key_mid_ins( .clk(clk_ppl), .rst(rst), .key_in(key_mid), .key_pos(key_mid_pos), .key_out(key_mid_valid) );

// switch_buntun
wire sw_mov_up_pos, sw_mov_up_sta;
wire sw_mov_down_pos, sw_mov_down_sta;

wire sw_look_reset_pos, sw_look_reset_sta;
wire sw_look_up_pos, sw_look_up_sta;
wire sw_look_down_pos, sw_look_down_sta;
wire sw_look_left_pos, sw_look_left_sta;
wire sw_look_right_pos, sw_look_right_sta;

wire sw_prev_item_pos, sw_prev_item_sta;
wire sw_next_item_pos, sw_next_item_sta;

wire sw_sel_des_put_blk_pos, sw_sel_des_put_blk_sta; //? 0 -> put / 1 -> destrory

sw sw_mov_up_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_mov_up), .sw_pos(sw_mov_up_pos),   .sw_sta(sw_mov_up_sta) );
sw sw_mov_down_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_mov_down), .sw_pos(sw_mov_down_pos),   .sw_sta(sw_mov_down_sta) );

sw sw_look_reset_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_reset_look), .sw_pos(sw_look_reset_pos),   .sw_sta(sw_look_reset_sta) );
sw sw_look_up_ins   ( .clk(clk_ppl), .rst(rst), .sw_in(sw_look_up),    .sw_pos(sw_look_up_pos),     .sw_sta(sw_look_up_sta) );
sw sw_look_down_ins ( .clk(clk_ppl), .rst(rst), .sw_in(sw_look_down),  .sw_pos(sw_look_down_pos),   .sw_sta(sw_look_down_sta) );
sw sw_look_left_ins ( .clk(clk_ppl), .rst(rst), .sw_in(sw_look_left),  .sw_pos(sw_look_left_pos),   .sw_sta(sw_look_left_sta) );
sw sw_look_right_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_look_right), .sw_pos(sw_look_right_pos),  .sw_sta(sw_look_right_sta) );

sw sw_prev_item_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_prev_item), .sw_pos(sw_prev_item_pos),   .sw_sta(sw_prev_item_sta) );
sw sw_next_item_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_next_item), .sw_pos(sw_next_item_pos),   .sw_sta(sw_next_item_sta) );

sw sw_sel_des_put_blk_ins( .clk(clk_ppl), .rst(rst), .sw_in(sw_sel_des_put_blk), .sw_pos(sw_sel_des_put_blk_pos),   .sw_sta(sw_sel_des_put_blk_sta) );


// clk
reg pulse_clk_look; 
reg [23 : 0] cnt_clk_pusle_sw;
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        cnt_clk_pusle_sw <= 'd0;
        pulse_clk_look <= 1'b0;
    end else begin
        if (cnt_clk_pusle_sw == 'd5000000 - 'd1) begin // 20hz
            cnt_clk_pusle_sw <= 'd0;
            pulse_clk_look <= 1'b1;
        end else begin
            cnt_clk_pusle_sw <= cnt_clk_pusle_sw + 'd1;
            pulse_clk_look <= 1'b0;
        end
    end 
end

// clk
reg pulse_clk_move; 
reg [23 : 0] cnt_clk_pusle_key;
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        cnt_clk_pusle_key <= 'd0;
        pulse_clk_move <= 1'b0;
    end else begin
        if (cnt_clk_pusle_key == 'd5000000 - 'd1) begin // 20hz
            cnt_clk_pusle_key <= 'd0;
            pulse_clk_move <= 1'b1;
        end else begin
            cnt_clk_pusle_key <= cnt_clk_pusle_key + 'd1;
            pulse_clk_move <= 1'b0;
        end
    end 
end

//==========================================================================
// VGA Timing: 640x480 @ 25MHz
//==========================================================================
localparam HT = 800, HS = 96, HB = 48, HA = 640, HF = 16;
localparam VT = 525, VS = 2,  VB = 33, VA = 480, VF = 10;

reg  [9:0] hc, vc;
wire       ha, va;
wire [9:0] dw_px, dw_py;

assign vga_hsync_n = (hc < HS) ? 1'b0 : 1'b1;
assign vga_vsync_n = (vc < VS) ? 1'b0 : 1'b1;
assign ha = (hc >= (HS+HB)) && (hc < (HS+HB+HA));
assign va = (vc >= (VS+VB)) && (vc < (VS+VB+VA));
assign dw_px = (hc >= (HS+HB-1)) ? hc - (HS+HB-1) : 0;
assign dw_py = (vc >= (VS+VB)) ? vc - (VS+VB) : 0;

always @(posedge clk_vga or posedge rst) begin
    if (rst) begin hc <= 0; vc <= 0; end
    else begin
        if (hc == HT-1) begin hc <= 0; vc <= (vc == VT-1) ? 0 : vc + 1; end
        else hc <= hc + 1;
    end
end

//==========================================================================
// Frame sync: clk_vga  clk_ppl
//==========================================================================
reg read_finish;
always @(posedge clk_vga or posedge rst) begin
    if (rst) read_finish <= 0;
    else     read_finish <= (hc == HT-1 && vc == VT-1);
end

reg read_finish_sync_ppl, read_finish_pre;
wire read_frame_done;
always @(posedge clk_ppl or posedge rst) begin
    if (rst) {read_finish_sync_ppl, read_finish_pre} <= 2'b0;
    else     {read_finish_sync_ppl, read_finish_pre} <= {read_finish_pre, read_finish};
end
assign read_frame_done = ~read_finish_sync_ppl & read_finish_pre;

wire w_frame_done;
wire r_frame_idie;

wire w_frame_idle;

//==========================================================================
// BRAM Write Controller + DDA Renderer (clk_ppl domain)
//==========================================================================

// ---- Write address & enable ----
reg        write_sel_bram;
reg [16:0] wa_r_bram;
reg        we_r_bram;
localparam [11:0] SKY_COLOR = 12'h4AF;
reg [11:0] dw_color_raw;

wire [8:0] wa_r_h = wa_r_bram % 320;
wire [8:0] wa_r_v = wa_r_bram / 320;

//==========================================================================
// Forward wire declarations (BMG outputs, used throughout)
//==========================================================================
wire [11:0] rd0_bram, rd1_bram;


//==========================================================================
// Read select toggle (clk_vga domain)
//==========================================================================
reg read_sel;
reg [5 : 0] r_frame_done_cnt;
reg [5 : 0] actual_frame_cnt;
reg [5 : 0] actual_frame;
wire [3 : 0] actual_frame_w1 = actual_frame / 10;
wire [3 : 0] actual_frame_w0 = actual_frame % 10;
always @(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        read_sel <= 1'b1;
    end else if (read_frame_done & w_frame_idle) begin
        read_sel <= ~write_sel_bram;
    end else begin
        read_sel <= read_sel;
    end
end

always @(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        r_frame_done_cnt <= 6'd0;
    end else if (read_frame_done) begin
        if (r_frame_done_cnt == 6'd59) begin
            r_frame_done_cnt <= 6'd0;
        end else begin
            r_frame_done_cnt <= r_frame_done_cnt + 6'd1;
        end
    end else begin
        r_frame_done_cnt <= r_frame_done_cnt;
    end
end

always @(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        actual_frame_cnt <= 6'd0;
        actual_frame <= 6'd0;
    end else if (read_frame_done) begin
        if (actual_frame_cnt == 6'd59) begin
            actual_frame_cnt <= 6'd0;
            if (w_frame_idle)
                actual_frame <= actual_frame_cnt + 6'd1;
            else
                actual_frame <= actual_frame_cnt;
        end else begin
            if (w_frame_idle) 
                actual_frame_cnt <= actual_frame_cnt + 6'd1;
            else
                actual_frame_cnt <= actual_frame_cnt;
        end
    end else begin
        actual_frame_cnt <= actual_frame_cnt;
    end
end

reg read_sel_sync_ppl, read_sel_pre;
always @(posedge clk_ppl or posedge rst) begin
    if (rst) {read_sel_sync_ppl, read_sel_pre} <= 2'b0;
    else     {read_sel_sync_ppl, read_sel_pre} <= {read_sel_pre, read_sel};
end

// ---- DDA sub-states ----
localparam [2:0]
    DDA0_IDLE     = 3'd0,
    DDA1_INIT     = 3'd1,
    DDA2_MARCH    = 3'd2,
    DDA3_CHECK    = 3'd3,
    DDA4_HIT      = 3'd4,
    DDA5_FILL     = 3'd5;

reg [2:0] dda_state;

// --- Camera Pos X Y Z
localparam [13 : 0]
    INIT_CAM_X      = 6'd7 * 256 + 14'd128,
    INIT_CAM_Y      = 6'd1 * 256 + 14'd128,
    INIT_CAM_Z      = 6'd7 * 256 + 14'd128;
reg [13 : 0] cam_x, cam_y, cam_z; 
reg [13 : 0] cam_x_r, cam_y_r, cam_z_r; 

//==========================================================================
// map_ram read address (combinational)
// Address = {z[3:0], y[3:0], x[3:0]}
//==========================================================================
reg [17:0]  addr_wirte_map;
reg [3 : 0] blk_write_map;
reg         en_wirte_map;
wire [17:0] addr_read_map;
wire [3:0]  dout_read_map;

//? 旋转
reg [7 : 0] theta_xy, theta_z;
reg [7 : 0] theta_xy_r, theta_z_r;
wire signed [9 : 0] sin_xy, cos_xy; 
wire signed [9 : 0] sin_z, cos_z; 

`define XMAX                    'd64
`define YMAX                    'd64
`define ZMAX                    'd32
`define MOV_BORDER_RESTRICT     'd40
`define MOV_SPEED               8'sd32
// wire signed [17 : 0] mov_forward_mult_sx = (`MOV_SPEED * sin_xy) >>> 8;
// wire signed [17 : 0] mov_forward_mult_sy = (`MOV_SPEED * cos_xy) >>> 8;
wire signed [6 : 0] mov_forward_mult_sx = sin_xy >>> 3;
wire signed [6 : 0] mov_forward_mult_sy = cos_xy >>> 3;
wire signed [6 : 0] mov_forward_sx_abs = (mov_forward_mult_sx >= 'sd0) ? (mov_forward_mult_sx) : (-mov_forward_mult_sx);
wire signed [6 : 0] mov_forward_sy_abs = (mov_forward_mult_sy >= 'sd0) ? (mov_forward_mult_sy) : (-mov_forward_mult_sy);
wire [5 : 0] mov_forward_x_abs = mov_forward_sx_abs;
wire [5 : 0] mov_forward_y_abs = mov_forward_sy_abs;

wire signed [9 : 0] lookat_x, lookat_y, lookat_z;
wire signed [19 : 0] mult_cos_z_sin_xy  = cos_z * sin_xy;
wire signed [19 : 0] mult_cos_z_cos_xy  = cos_z * cos_xy;
wire signed [19 : 0] mult_sin_z_256     = sin_z <<< 8;
assign lookat_x = mult_cos_z_sin_xy >>> 8;
assign lookat_y = mult_cos_z_cos_xy >>> 8;
assign lookat_z = mult_sin_z_256 >>> 8;


//? 映射视角变换
wire signed [9 : 0] wa_r_h_s;
wire signed [9 : 0] wa_r_v_s;
wire signed [9 : 0] pixel_u;
wire signed [9 : 0] pixel_v;
assign wa_r_h_s = wa_r_h;
assign wa_r_v_s = wa_r_v;
assign pixel_u = wa_r_h_s - 10'sd160;
assign pixel_v = 10'sd120 - wa_r_v_s;
wire [9 : 0] dir_x;
wire [9 : 0] dir_y;
wire [9 : 0] dir_z;
wire         dir_x_sign;
wire         dir_y_sign;
wire         dir_z_sign;
wire [15 : 0] dir_delta_x;
wire [15 : 0] dir_delta_y;
wire [15 : 0] dir_delta_z;

reg [16 : 0] dda_tmax_x, dda_tmax_y, dda_tmax_z;
reg [16 : 0] cur_time;
wire [16 : 0] dda_tmax_init_x, dda_tmax_init_y, dda_tmax_init_z;
wire [8 : 0] first_step_x = (dir_x_sign) ? (9'd256 - cam_x[7 : 0]) : (cam_x[7 : 0] + 9'd1);
wire [8 : 0] first_step_y = (dir_y_sign) ? (9'd256 - cam_y[7 : 0]) : (cam_y[7 : 0] + 9'd1);
wire [8 : 0] first_step_z = (dir_z_sign) ? (9'd256 - cam_z[7 : 0]) : (cam_z[7 : 0] + 9'd1);
wire [24 : 0] dda_tmax_init_x_q1 = (dir_delta_x * first_step_x);
wire [24 : 0] dda_tmax_init_y_q1 = (dir_delta_y * first_step_y);
wire [24 : 0] dda_tmax_init_z_q1 = (dir_delta_z * first_step_z);
assign dda_tmax_init_x = dda_tmax_init_x_q1[7] ? (dda_tmax_init_x_q1 >> 8) + 'd1 : (dda_tmax_init_x_q1 >> 8); 
assign dda_tmax_init_y = dda_tmax_init_y_q1[7] ? (dda_tmax_init_y_q1 >> 8) + 'd1 : (dda_tmax_init_y_q1 >> 8); 
assign dda_tmax_init_z = dda_tmax_init_z_q1[7] ? (dda_tmax_init_z_q1 >> 8) + 'd1 : (dda_tmax_init_z_q1 >> 8); 
reg [13 : 0] dda_x, dda_y, dda_z;

wire [5 : 0] dda_x_blk = dda_x[13 : 8];
wire [5 : 0] dda_y_blk = dda_y[13 : 8];
wire [5 : 0] dda_z_blk = dda_z[13 : 8];
wire [5 : 0] cam_x_blk = cam_x[13 : 8];
wire [5 : 0] cam_y_blk = cam_y[13 : 8];
wire [5 : 0] cam_z_blk = cam_z[13 : 8];
wire [5 : 0] dx_dda_x_cam_abs = (dda_x_blk > cam_x_blk) ? (dda_x_blk - cam_x_blk) : (cam_x_blk - dda_x_blk);
wire [5 : 0] dy_dda_y_cam_abs = (dda_y_blk > cam_y_blk) ? (dda_y_blk - cam_y_blk) : (cam_y_blk - dda_y_blk);
wire [5 : 0] dz_dda_z_cam_abs = (dda_z_blk > cam_z_blk) ? (dda_z_blk - cam_z_blk) : (cam_z_blk - dda_z_blk);
wire [13 : 0] dist_dda_pos_cam = (dx_dda_x_cam_abs * dx_dda_x_cam_abs) + (dy_dda_y_cam_abs * dy_dda_y_cam_abs) + (dz_dda_z_cam_abs * dz_dda_z_cam_abs);
`define TRACE_DIST_RAD_SQUARED 'd400
wire within_dist = (dist_dda_pos_cam <= `TRACE_DIST_RAD_SQUARED);


// 纹理命中信息
wire [13 : 0] ray_forward_x,  ray_forward_y, ray_forward_z;
wire [13 : 0] cur_pos_x, cur_pos_y, cur_pos_z;
wire [26 : 0] ray_forward_x_q1 = (cur_time * dir_x);
wire [26 : 0] ray_forward_y_q1 = (cur_time * dir_y);
wire [26 : 0] ray_forward_z_q1 = (cur_time * dir_z);
assign ray_forward_x = ray_forward_x_q1[7] ? (ray_forward_x_q1 >> 8) + 'd1 : (ray_forward_x_q1 >> 8); 
assign ray_forward_y = ray_forward_y_q1[7] ? (ray_forward_y_q1 >> 8) + 'd1 : (ray_forward_y_q1 >> 8); 
assign ray_forward_z = ray_forward_z_q1[7] ? (ray_forward_z_q1 >> 8) + 'd1 : (ray_forward_z_q1 >> 8); 
assign cur_pos_x = (dir_x_sign) ? (cam_x + ray_forward_x) : (cam_x - ray_forward_x);
assign cur_pos_y = (dir_y_sign) ? (cam_y + ray_forward_y) : (cam_y - ray_forward_y);
assign cur_pos_z = (dir_z_sign) ? (cam_z + ray_forward_z) : (cam_z - ray_forward_z);
wire [15 : 0] q16_div_dx, q16_div_dy, q16_div_dz;


// ---- Surface
`define SURFACE_XN          3'd0
`define SURFACE_XP          3'd1
`define SURFACE_YN          3'd2
`define SURFACE_YP          3'd3
`define SURFACE_ZN          3'd4
`define SURFACE_ZP          3'd5
reg [3 : 0] hit_surface;

assign addr_read_map = {dda_z_blk, dda_y_blk, dda_x_blk};

reg [4 : 0] remapped_blk_type;
reg [3 : 0] texture_pixel_x, texture_pixel_y;
wire [12 : 0] addr_texture = {remapped_blk_type, texture_pixel_y, texture_pixel_x};
wire [11 : 0] texture_color_out;
wire [3 : 0] brightened_texture_r = (texture_color_out[11 : 8] > 4'd13) ? 4'd15 : (texture_color_out[11 : 8] + 4'd2);
wire [3 : 0] brightened_texture_g = (texture_color_out[7 : 4] > 4'd13) ? 4'd15 : (texture_color_out[7 : 4] + 4'd2);
wire [3 : 0] brightened_texture_b = (texture_color_out[3 : 0] > 4'd13) ? 4'd15 : (texture_color_out[3 : 0] + 4'd2);
wire [11 : 0] brightened_texture_color = {brightened_texture_r, brightened_texture_g, brightened_texture_b};

//==========================================================================
// Combinational: next DDA values (for DDA3_CHECK)
//==========================================================================

// Out-of-bounds detection
wire x_oob = (( dir_x_sign && dda_x > 62 * 256) || (~dir_x_sign && dda_x < 1 * 256));
wire y_oob = (( dir_y_sign && dda_y > 62 * 256) || (~dir_y_sign && dda_y < 1 * 256));
wire z_oob = (( dir_z_sign && dda_z > 30 * 256) || (~dir_z_sign && dda_z < 1 * 256));
wire dda_oob = x_oob | z_oob | y_oob;

// ---- Crosshair ----
wire crosshair = ((wa_r_h >= 158 && wa_r_h <= 162 && wa_r_v == 120) ||
                  (wa_r_v >= 118 && wa_r_v <= 122 && wa_r_h == 160));
reg [5 : 0] crosshair_hit_blk_x, crosshair_hit_blk_y, crosshair_hit_blk_z;
reg [2 : 0] crosshair_hit_surface;
wire [17 : 0] hit_blk_addr = {crosshair_hit_blk_z, crosshair_hit_blk_y, crosshair_hit_blk_x};
reg [17 : 0] put_blk_addr;
always@(posedge clk_ppl) begin
    case(crosshair_hit_surface)
        `SURFACE_XN: put_blk_addr <= {crosshair_hit_blk_z, crosshair_hit_blk_y, crosshair_hit_blk_x - 6'd1};
        `SURFACE_XP: put_blk_addr <= {crosshair_hit_blk_z, crosshair_hit_blk_y, crosshair_hit_blk_x + 6'd1};
        `SURFACE_YN: put_blk_addr <= {crosshair_hit_blk_z, crosshair_hit_blk_y - 6'd1, crosshair_hit_blk_x};
        `SURFACE_YP: put_blk_addr <= {crosshair_hit_blk_z, crosshair_hit_blk_y + 6'd1, crosshair_hit_blk_x};
        `SURFACE_ZN: put_blk_addr <= {crosshair_hit_blk_z - 6'd1, crosshair_hit_blk_y, crosshair_hit_blk_x};
        `SURFACE_ZP: put_blk_addr <= {crosshair_hit_blk_z + 6'd1, crosshair_hit_blk_y, crosshair_hit_blk_x};
        default:     put_blk_addr <= {crosshair_hit_blk_z, crosshair_hit_blk_y, crosshair_hit_blk_x};
    endcase
end
wire flag_cur_blk_cross_hit;
assign  flag_cur_blk_cross_hit = (dda_x_blk == crosshair_hit_blk_x && dda_y_blk == crosshair_hit_blk_y && dda_z_blk == crosshair_hit_blk_z);

reg [3 : 0] put_blk_sel;

//==========================================================================
// Main BRAM write state machine
//==========================================================================
localparam [2:0]
    BRAMW_S0_IDLE   = 3'd0,
    BRAMW_S1_PRE    = 3'd1,
    BRAMW_S2_WAIT   = 3'd2,
    BRAMW_S3_RENDER = 3'd3,
    BRAMW_S4_FIN    = 3'd4;

reg [2:0] state_bram_wr;

reg flag_first_write; // 
assign w_frame_idle = (state_bram_wr == BRAMW_S0_IDLE);
always@(posedge clk_ppl or posedge rst) begin
    if (rst)
        flag_first_write <= 1'b0;
    else
        if (state_bram_wr == BRAMW_S1_PRE) 
            flag_first_write <= 1'b1;
        else 
            flag_first_write <= flag_first_write;
end

always @(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        state_bram_wr  <= BRAMW_S0_IDLE;
        write_sel_bram <= 1'b0;
        we_r_bram      <= 1'b0;
        dw_color_raw   <= SKY_COLOR;
        dda_state      <= DDA0_IDLE;

        dda_x <= 12'd0; dda_y <= 12'd0; dda_z <= 12'd0;
        dda_tmax_x <= 0; dda_tmax_y <= 0; dda_tmax_z <= 0;
        cur_time <= 0;
        hit_surface <= 3'd0;

        crosshair_hit_blk_x <= 0; crosshair_hit_blk_y <= 0; crosshair_hit_blk_z <= 0;
    end else begin
        case (state_bram_wr)

            BRAMW_S0_IDLE: begin
                we_r_bram <= 1'b0;
                if ((read_frame_done & w_frame_idle) | ~flag_first_write)
                    state_bram_wr <= BRAMW_S1_PRE;
            end

            BRAMW_S1_PRE: begin
                state_bram_wr  <= BRAMW_S2_WAIT;
            end

            BRAMW_S2_WAIT: begin
                dda_state     <= DDA0_IDLE;
                state_bram_wr <= BRAMW_S3_RENDER;
            end

            BRAMW_S3_RENDER: begin
                we_r_bram <= 1'b0;

                case (dda_state)

                    DDA0_IDLE: begin // new pixel
                        we_r_bram <= 1'b0;

                        dda_state <= DDA1_INIT;
                    end

                    DDA1_INIT: begin
                        we_r_bram <= 1'b0;

                        dda_x <= cam_x;
                        dda_y <= cam_y;
                        dda_z <= cam_z;

                        dda_tmax_x <= dda_tmax_init_x;
                        dda_tmax_y <= dda_tmax_init_y;
                        dda_tmax_z <= dda_tmax_init_z;
                        cur_time <= 0;
                        hit_surface <= 3'd0;

                        dda_state <= DDA2_MARCH;
                    end

                    DDA2_MARCH: begin
                        we_r_bram <= 1'b0;

                        dda_state <= DDA3_CHECK;
                    end

                    DDA3_CHECK: begin
                        if (dout_read_map != 4'd0) begin // hit block of not air
                            dda_state <= DDA4_HIT;
                        end else if (dda_oob | ~within_dist) begin
                            we_r_bram <= 1'b1;
                            dw_color_raw <= SKY_COLOR;

                            if (crosshair) begin
                                crosshair_hit_blk_x <= 'd0;
                                crosshair_hit_blk_y <= 'd0;
                                crosshair_hit_blk_z <= 'd0;
                                crosshair_hit_surface <= 'd0;
                            end

                            if (wa_r_bram == 17'd76799)
                                state_bram_wr <= BRAMW_S4_FIN;
                            else begin
                                dda_state <= DDA0_IDLE;
                            end
                        end else begin
                            if (dda_tmax_x <= dda_tmax_y && dda_tmax_x <= dda_tmax_z) begin
                                cur_time <= dda_tmax_x;
                                dda_tmax_x <= dda_tmax_x + dir_delta_x;      
                                if (dir_x_sign) begin
                                    dda_x <= dda_x + 12'd256;
                                    hit_surface <= `SURFACE_XN;
                                end else begin
                                    dda_x <= dda_x - 12'd256;
                                    hit_surface <= `SURFACE_XP;
                                end
                            end else if (dda_tmax_y <= dda_tmax_x && dda_tmax_y <= dda_tmax_z) begin
                                cur_time <= dda_tmax_y;
                                dda_tmax_y <= dda_tmax_y + dir_delta_y;
                                if (dir_y_sign) begin
                                    dda_y <= dda_y + 12'd256;
                                    hit_surface <= `SURFACE_YN;
                                end else begin
                                    dda_y <= dda_y - 12'd256;
                                    hit_surface <= `SURFACE_YP;
                                end
                            end else begin
                                cur_time <= dda_tmax_z;
                                dda_tmax_z <= dda_tmax_z + dir_delta_z;
                                if (dir_z_sign) begin
                                    dda_z <= dda_z + 12'd256;
                                    hit_surface <= `SURFACE_ZN;
                                end else begin
                                    dda_z <= dda_z - 12'd256;
                                    hit_surface <= `SURFACE_ZP;
                                end
                            end

                            dda_state <= DDA2_MARCH;
                        end
                    end

                    DDA4_HIT: begin 
                        if (crosshair) begin
                            crosshair_hit_blk_x <= dda_x_blk;
                            crosshair_hit_blk_y <= dda_y_blk;
                            crosshair_hit_blk_z <= dda_z_blk;
                            crosshair_hit_surface <= hit_surface;
                        end

                        dda_state <= DDA5_FILL;
                    end

                    DDA5_FILL: begin 
                        we_r_bram <= 1'b1;
                        if (flag_cur_blk_cross_hit)
                            dw_color_raw   <= brightened_texture_color;
                        else
                            dw_color_raw   <= texture_color_out;

                        if (wa_r_bram == 17'd76799)
                            state_bram_wr <= BRAMW_S4_FIN;
                        else begin
                            dda_state <= DDA0_IDLE;
                        end
                    end

                    default: dda_state <= DDA0_IDLE;
                endcase
            end

            BRAMW_S4_FIN: begin
                we_r_bram     <= 1'b0;
                write_sel_bram <= ~write_sel_bram;
                state_bram_wr <= BRAMW_S0_IDLE;
            end

            default: state_bram_wr <= BRAMW_S0_IDLE;
        endcase
    end
end

// ---- Block
`define BLOCK_AIR               4'd0
`define BLOCK_DIRT              4'd1
`define BLOCK_GRASS             4'd2
`define BLOCK_OAK               4'd3
`define BLOCK_AZALEA_LEAVES     4'd4
`define BLOCK_OAK_PLANKS        4'd5
`define BLOCK_GLASS             4'd6
`define BLOCK_JUKEBOX           4'd7
`define BLOCK_STONE_BRICKS      4'd8
`define BLOCK_COBBLESTONE       4'd9
`define BLOCK_CRAFTINT_TABLE    4'd10
`define BLOCK_IRON_BLOCK        4'd11
`define BLOCK_GOLD_BLOCK        4'd12
`define BLOCK_REDSTONE_BLOCK    4'd13
`define BLOCK_DIAMOND_BLOCK     4'd14
`define BLOCK_FURANCE           4'd15

//// dout_read_map -> remapped_blk_type
always@(posedge clk_ppl or posedge rst) begin
    if (rst)
        remapped_blk_type <= 5'd7;
    else if (dda_state == DDA0_IDLE)
        remapped_blk_type <= 5'd7;
    else if (dda_state == DDA3_CHECK)
        case (dout_read_map) 
            `BLOCK_AIR: begin
                remapped_blk_type <= 5'd7;
            end
            `BLOCK_DIRT: begin
                remapped_blk_type <= 5'd0;
            end
            `BLOCK_GRASS: begin
                remapped_blk_type <= (hit_surface == `SURFACE_ZP) ? 5'd2 : 
                                     (hit_surface == `SURFACE_ZN) ? 5'd0 : 5'd1;
            end
            `BLOCK_OAK: begin
                remapped_blk_type <= (hit_surface == `SURFACE_ZP || hit_surface == `SURFACE_ZN) ? 5'd4 : 5'd3;
            end
            `BLOCK_AZALEA_LEAVES: begin
                remapped_blk_type <= 5'd6;
            end
            `BLOCK_OAK_PLANKS: begin
                remapped_blk_type <= 5'd5;
            end
            `BLOCK_GLASS: begin
                remapped_blk_type <= 5'd7;
            end
            `BLOCK_JUKEBOX: begin
                remapped_blk_type <= (hit_surface == `SURFACE_ZP) ? 5'd23 : 5'd22;
            end
            `BLOCK_STONE_BRICKS: begin
                remapped_blk_type <= 5'd8;
            end
            `BLOCK_COBBLESTONE: begin
                remapped_blk_type <= 5'd10;
            end
            `BLOCK_CRAFTINT_TABLE: begin
                remapped_blk_type <= (hit_surface == `SURFACE_ZP || hit_surface == `SURFACE_ZN) ? 5'd13 : 
                                     (hit_surface == `SURFACE_YP || hit_surface == `SURFACE_YN) ? 5'd11 : 5'd12;
            end
            `BLOCK_IRON_BLOCK: begin
                remapped_blk_type <= 5'd14;
            end
            `BLOCK_GOLD_BLOCK: begin
                remapped_blk_type <= 5'd15;
            end
            `BLOCK_REDSTONE_BLOCK: begin
                remapped_blk_type <= 5'd16;
            end
            `BLOCK_DIAMOND_BLOCK: begin
                remapped_blk_type <= 5'd17;
            end
            `BLOCK_FURANCE: begin
                remapped_blk_type <= (hit_surface == `SURFACE_ZP || hit_surface == `SURFACE_ZN) ? 5'd20 : 
                                     (hit_surface == `SURFACE_YN) ? 5'd18 : 5'd19;
            end
            default: begin
                remapped_blk_type <= 5'd7;
            end
        endcase
    else
        remapped_blk_type <= remapped_blk_type;
end

//// hit_surface -> texture_pixel_x & texture_pixel_y
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        texture_pixel_x <= 4'd0;
        texture_pixel_y <= 4'd0;
    end else if (dda_state == DDA3_CHECK) begin
        case (hit_surface)
            `SURFACE_XN: begin
                texture_pixel_x <= 4'd15 - cur_pos_y[7:4];
                texture_pixel_y <= 4'd15 - cur_pos_z[7:4];
            end
            `SURFACE_XP: begin
                texture_pixel_x <= cur_pos_y[7:4];
                texture_pixel_y <= 4'd15 - cur_pos_z[7:4];
            end
            `SURFACE_YN: begin
                texture_pixel_x <= cur_pos_x[7:4];
                texture_pixel_y <= 4'd15 - cur_pos_z[7:4];
            end
            `SURFACE_YP: begin
                texture_pixel_x <= 4'd15 - cur_pos_x[7:4];
                texture_pixel_y <= 4'd15 - cur_pos_z[7:4];
            end
            `SURFACE_ZN: begin
                texture_pixel_x <= cur_pos_x[7:4];
                texture_pixel_y <= cur_pos_y[7:4];
            end
            `SURFACE_ZP: begin
                texture_pixel_x <= cur_pos_x[7:4];
                texture_pixel_y <= 4'd15 - cur_pos_y[7:4];
            end
            default : begin
                texture_pixel_x <= 4'd0;
                texture_pixel_y <= 4'd0;
            end
        endcase
    end else begin
        texture_pixel_x <= texture_pixel_x;
        texture_pixel_y <= texture_pixel_y;
    end
end


// wa_r_bram
reg [16 : 0] wa_r_bram_reg;
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        wa_r_bram_reg <= 17'd0;
    end else if (state_bram_wr == BRAMW_S4_FIN) begin
        wa_r_bram_reg <= 17'd0;
    end else if (we_r_bram) begin
        wa_r_bram_reg <= wa_r_bram_reg + 17'd1;
    end else begin
        wa_r_bram_reg <= wa_r_bram_reg;
    end
end

always@(posedge clk_ppl or posedge rst) begin
    if (rst)
        wa_r_bram <= 17'd0;
    else
        wa_r_bram <= wa_r_bram_reg;
end

assign w_frame_done = (state_bram_wr == BRAMW_S4_FIN);


//==========================================================================
// Write data
//==========================================================================
wire [11:0] dw_color_final = crosshair ? 12'hFFF : dw_color_raw;

//==========================================================================
// BMG IP: disp_bram_0, disp_bram_1  (76800 x 12-bit True Dual Port)
//==========================================================================
wire [16:0] wa_bram = wa_r_bram;
wire        we_bram = we_r_bram;
wire [16:0] ra_bram;

disp_bram_0 u_bram0 (
    .clka (clk_ppl), .ena(1'b1),
    .wea ((~write_sel_bram && we_bram) ? 1'b1 : 1'b0),
    .addra(wa_bram), .dina(dw_color_final), .douta(),
    .clkb (clk_vga), .enb(1'b1), .web(1'b0),
    .addrb(ra_bram), .dinb(12'd0), .doutb(rd0_bram)
);

disp_bram_1 u_bram1 (
    .clka (clk_ppl), .ena(1'b1),
    .wea ((write_sel_bram && we_bram) ? 1'b1 : 1'b0),
    .addra(wa_bram), .dina(dw_color_final), .douta(),
    .clkb (clk_vga), .enb(1'b1), .web(1'b0),
    .addrb(ra_bram), .dinb(12'd0), .doutb(rd1_bram)
);

//! --------------------------------- texture_rom ---- //
texture_rom 
u_texture_rom(
    .addra(addr_texture),
    .clka(clk_ppl),
    .douta(texture_color_out),
    .ena(1'b1)
);

rom_sin_256 
u_rom_sine_xy(
    .theta(theta_xy),
    .val(sin_xy)
);
rom_cos_256 
u_rom_cosine_xy(
    .theta(theta_xy),
    .val(cos_xy)
);

rom_sin_256 
u_rom_sine_z(
    .theta(theta_z),
    .val(sin_z)
);
rom_cos_256 
u_rom_cosine_z(
    .theta(theta_z),
    .val(cos_z)
);

//==========================================================================
// VGA Readout (clk_vga): pixel doubling 320x240  640x480
//==========================================================================
reg [16:0] ra_r;
always @(posedge clk_vga) begin
    ra_r <= dw_py[9:1] * 320 + dw_px[9:1];// + 3;
end
assign ra_bram = ra_r;

wire [11:0] rd_bram = read_sel ? rd1_bram : rd0_bram;

reg [3:0]  ro, go, bo;

always @(posedge clk_vga) begin
    if (ha && va) begin
        ro <= rd_bram[11:8];
        go <= rd_bram[ 7:4];
        bo <= rd_bram[ 3:0];
    end else begin
        ro <= 4'd0;
        go <= 4'd0;
        bo <= 4'd0;
    end
end

assign {vga_r, vga_g, vga_b} = {ro, go, bo};

//! 映射变换
viewport_params 
viewport_params_ins(
    .clk            (clk_ppl),
    .rst            (rst),
    .lookat_x       (lookat_x), // -256 ~ 256
    .lookat_y       (lookat_y),
    .lookat_z       (lookat_z),
    .pixel_u        (pixel_u), // -160 ~ 159 
    .pixel_v        (pixel_v), // -120 ~ 119
    .dir_x          (dir_x),  // 
    .dir_y          (dir_y),
    .dir_z          (dir_z),
    .sign_x         (dir_x_sign),
    .sign_y         (dir_y_sign),
    .sign_z         (dir_z_sign),
    .dir_delta_x    (dir_delta_x),
    .dir_delta_y    (dir_delta_y),
    .dir_delta_z    (dir_delta_z),
    .q16_div_dx     (q16_div_dx),
    .q16_div_dy     (q16_div_dy),
    .q16_div_dz     (q16_div_dz)
);

//==========================================================================
// BMG IP: map_ram (4096 x 4-bit True Dual Port)
// IMPORTANT: Must load map_ram.coe in Vivado IP config!
//   Open map_ram IP  Other Options  Load Init File  map_ram.coe
//==========================================================================
map_ram u_map_ram (
    .clka  (clk_ppl),
    .ena   (1'b1),
    .wea   (en_wirte_map),
    .addra (addr_wirte_map[16 : 0]),
    .dina  (blk_write_map),
    .douta (),
    .clkb  (clk_ppl),
    .enb   (1'b1),
    .web   (1'b0),
    .addrb (addr_read_map[16 : 0]),
    .dinb  (4'd0),
    .doutb (dout_read_map)
);

//? // --- Camera Pos X Y Z
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        cam_x_r <= INIT_CAM_X;
        cam_y_r <= INIT_CAM_Y;
        cam_z_r <= INIT_CAM_Z;
    end else if (pulse_clk_move) begin
        if          (key_up_valid) begin
            if (theta_xy < 8'd64) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_x_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_y_abs;
            end else if (theta_xy < 8'd128) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_x_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_y_abs;
            end else if (theta_xy < 8'd192) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_x_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_y_abs;
            end else begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_x_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_y_abs;
            end
        end else if (key_down_valid) begin
            if (theta_xy < 8'd64) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_x_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_y_abs;
            end else if (theta_xy < 8'd128) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_x_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_y_abs;
            end else if (theta_xy < 8'd192) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_x_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_y_abs;
            end else begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_x_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_y_abs;
            end
        end else if (key_left_valid) begin
            if (theta_xy < 8'd64) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_y_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_x_abs;
            end else if (theta_xy < 8'd128) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_y_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_x_abs;
            end else if (theta_xy < 8'd192) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_y_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_x_abs;
            end else begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_y_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_x_abs;
            end
        end else if (key_right_valid) begin
            if (theta_xy < 8'd64) begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_y_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_x_abs;
            end else if (theta_xy < 8'd128) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_y_abs;

                if (cam_y_r <= 6'd2 * 256 + `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r - mov_forward_x_abs;
            end else if (theta_xy < 8'd192) begin
                if (cam_x_r <= 6'd2 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r - mov_forward_y_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_x_abs;
            end else begin
                if (cam_x_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_x_r <= cam_x_r;
                else 
                    cam_x_r <= cam_x_r + mov_forward_y_abs;

                if (cam_y_r >= 6'd63 * 256 - `MOV_BORDER_RESTRICT)
                    cam_y_r <= cam_y_r;
                else 
                    cam_y_r <= cam_y_r + mov_forward_x_abs;
            end
        end else if (sw_mov_down_sta) begin
            if (cam_z_r <= 6'd1 * 256 + `MOV_BORDER_RESTRICT)
                cam_z_r <= cam_z_r;
            else 
                cam_z_r <= cam_z_r - `MOV_SPEED;
        end else if (sw_mov_up_sta) begin
            if (cam_z_r >= 6'd30 * 256 - `MOV_BORDER_RESTRICT)
                cam_z_r <= cam_z_r;
            else 
                cam_z_r <= cam_z_r + `MOV_SPEED;
        end
    end
end

always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        cam_x <= INIT_CAM_X;
        cam_y <= INIT_CAM_Y;
        cam_z <= INIT_CAM_Z;
    end else begin
        if (w_frame_done) begin
            cam_x <= cam_x_r;
            cam_y <= cam_y_r;
            cam_z <= cam_z_r;
        end
    end
end

//? Lookat angle revise
`define LOOKAT_INIT_XY  8'd0
`define LOOKAT_INIT_Z   8'd0
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        //? intial look at +y
        theta_xy_r <= `LOOKAT_INIT_XY;
        theta_z_r <= `LOOKAT_INIT_Z;
    end else if (pulse_clk_look) begin
        if (sw_look_reset_sta) begin
            theta_xy_r <= 8'd0;
            theta_z_r <= 8'd0;
        end else begin
            if (sw_look_up_sta) begin
                theta_z_r <= theta_z_r + 8'd1;
            end else if (sw_look_down_sta) begin
                theta_z_r <= theta_z_r - 8'd1;
            end else if (sw_look_left_sta) begin
                theta_xy_r <= theta_xy_r - 8'd1;
            end else if (sw_look_right_sta) begin
                theta_xy_r <= theta_xy_r + 8'd1;
            end
        end
    end
end

always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        theta_xy <= `LOOKAT_INIT_XY;
        theta_z <= `LOOKAT_INIT_Z;
    end else begin
        if (w_frame_done) begin
            theta_xy <= theta_xy_r;
            theta_z <= theta_z_r;
        end
    end
end

//? put_blk_sel change
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        put_blk_sel <= 4'd1;
    end else begin
        if (sw_prev_item_pos) begin
            if (put_blk_sel == 4'd1)
                put_blk_sel <= 4'd15;
            else
                put_blk_sel <= put_blk_sel - 4'd1;
        end else if (sw_next_item_pos) begin
            if (put_blk_sel == 4'd15)
                put_blk_sel <= 4'd1;
            else
                put_blk_sel <= put_blk_sel + 4'd1;
        end
    end
end

//? put or destrory block
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        addr_wirte_map <= 'd0;
        blk_write_map <= 'd0;
        en_wirte_map <= 1'b0;
    end else if (key_mid_pos) begin
        if (hit_blk_addr) begin
            if (~sw_sel_des_put_blk_sta) begin // put
                addr_wirte_map <= put_blk_addr; 
                blk_write_map <= put_blk_sel;
                en_wirte_map <= 1'b1;
            end else begin // destrory
                addr_wirte_map <= hit_blk_addr;
                blk_write_map <= 'd0;
                en_wirte_map <= 1'b1;
            end
        end else begin
            addr_wirte_map <= 'd0;
            blk_write_map <= 'd0;
            en_wirte_map <= 1'b0;
        end
    end else begin
        addr_wirte_map <= addr_wirte_map;
        blk_write_map <= blk_write_map;
        en_wirte_map <= 1'b0;
    end
end

//? LED & seg
wire [31 : 0] disp_val;
reg [15 : 0] led_buf;
assign leds = led_buf;
seg u_seg (
    .clk(clk_ppl), .rst_n(~rst),
    .seg_out(segs_n), .seg_sel(anodes_n),
    .seg_en(8'hFF), .seg_val_in(disp_val)
);

//? LED
always@(posedge clk_ppl or posedge rst) begin
    if (rst) begin
        led_buf <= 16'd0;
    end else begin
        led_buf <= 16'b1 << (put_blk_sel - 'd1);
    end
end

wire [3 : 0] cam_x_blk_w1 = cam_x_blk / 10;
wire [3 : 0] cam_x_blk_w0 = cam_x_blk % 10;
wire [3 : 0] cam_y_blk_w1 = cam_y_blk / 10;
wire [3 : 0] cam_y_blk_w0 = cam_y_blk % 10;
wire [3 : 0] cam_z_blk_w1 = cam_z_blk / 10;
wire [3 : 0] cam_z_blk_w0 = cam_z_blk % 10;
assign disp_val = {4'd0, 4'd0, cam_x_blk_w1, cam_x_blk_w0, cam_y_blk_w1, cam_y_blk_w0, cam_z_blk_w1, cam_z_blk_w0};

endmodule
