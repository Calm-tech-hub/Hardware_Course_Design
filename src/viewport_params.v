//******************************************************************************
// viewport_params.v - Compute viewport parameters (COMBINATIONAL outputs)
//******************************************************************************

module viewport_params (
    input  wire         clk,
    input  wire         rst,
    input  wire signed [9 : 0]  lookat_x, // -256 ~ 256
    input  wire signed [9 : 0]  lookat_y,
    input  wire signed [9 : 0]  lookat_z,
    input  wire signed [9 : 0]  pixel_u, // -160 ~ 159 
    input  wire signed [9 : 0]  pixel_v, // -120 ~ 119
    output wire        [9 : 0]  dir_x,  // 
    output wire        [9 : 0]  dir_y,
    output wire        [9 : 0]  dir_z,
    output wire                 sign_x,
    output wire                 sign_y,
    output wire                 sign_z,
    output wire        [15 : 0] dir_delta_x,
    output wire        [15 : 0] dir_delta_y,
    output wire        [15 : 0] dir_delta_z,
    output wire        [15 : 0] q16_div_dx,
    output wire        [15 : 0] q16_div_dy,
    output wire        [15 : 0] q16_div_dz
);
    `define  PROXY_REL_FRAC         1
    `define  PROXY_REL_V            2
    `define  PROXY_REL_U            2
    `define  ANGLE_RADIUS           256

    wire signed [9 : 0] v_x, v_y, v_z; // 右向量
    assign v_x = lookat_y;
    assign v_y = -lookat_x;
    assign v_z = 10'd0;

    wire signed [19 : 0] ux_raw, uy_raw, uz_raw;
    assign ux_raw = v_y * lookat_z;
    assign uy_raw = -v_x * lookat_z;
    assign uz_raw = v_x * lookat_y - v_y * lookat_x;

    wire signed [9 : 0] u_x, u_y, u_z; // 上向量
    assign u_x = ux_raw[17 : 8];
    assign u_y = uy_raw[17 : 8];
    assign u_z = uz_raw[17 : 8];

    wire signed [19 : 0] term_vx, term_vy, term_ux, term_uy, term_uz;
    assign term_vx = v_x * pixel_u;
    assign term_vy = v_y * pixel_u;

    assign term_ux = u_x * pixel_v;
    assign term_uy = u_y * pixel_v;
    assign term_uz = u_z * pixel_v;

    wire signed [11 : 0] dir_x_s;
    wire signed [11 : 0] dir_y_s;
    wire signed [11 : 0] dir_z_s;
    assign dir_x_s = lookat_x * `PROXY_REL_FRAC + (term_vx >>> 8) * `PROXY_REL_V + (term_ux >>> 8) * `PROXY_REL_U;
    assign dir_y_s = lookat_y * `PROXY_REL_FRAC + (term_vy >>> 8) + `PROXY_REL_V + (term_uy >>> 8) * `PROXY_REL_U;
    assign dir_z_s = lookat_z * `PROXY_REL_FRAC +                                  (term_uz >>> 8) * `PROXY_REL_U;

    assign dir_x = (dir_x_s >= 0) ? dir_x_s : -dir_x_s;
    assign dir_y = (dir_y_s >= 0) ? dir_y_s : -dir_y_s;
    assign dir_z = (dir_z_s >= 0) ? dir_z_s : -dir_z_s;
    assign sign_x = (dir_x_s >= 0);
    assign sign_y = (dir_y_s >= 0);
    assign sign_z = (dir_z_s >= 0);

    // assign dir_delta_x = (dir_x) ? (65535 / dir_x) : 16'd65535;
    // assign dir_delta_y = (dir_y) ? (65535 / dir_y) : 16'd65535;
    // assign dir_delta_z = (dir_z) ? (65535 / dir_z) : 16'd65535;

    assign dir_delta_x = q16_div_dx;
    assign dir_delta_y = q16_div_dy;
    assign dir_delta_z = q16_div_dz;

    rom_q16_div_di u_q16_div_dx(.delta_i(dir_x), .q16_div_out(q16_div_dx));
    rom_q16_div_di u_q16_div_dy(.delta_i(dir_y), .q16_div_out(q16_div_dy));
    rom_q16_div_di u_q16_div_dz(.delta_i(dir_z), .q16_div_out(q16_div_dz));
endmodule