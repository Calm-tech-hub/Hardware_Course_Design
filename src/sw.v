module sw(
    input wire clk,
    input wire rst,
    input wire sw_in,
    output reg sw_pos,
    output reg sw_neg,
    output reg sw_sta
);

localparam  S0_IDLE = 3'd0,
            S1_WAIT = 3'd1,
            S2_REMAIN = 3'd2,
            S3_FIN = 3'd3;
reg [2 : 0] state;
reg [20 : 0] cnt_clk;

localparam WAIT_MAX = 'd2000000; // 20ms

reg  sw_in_pre1, sw_in_pre2;
always@(posedge clk or posedge rst) begin
    if (rst) begin
        {sw_in_pre2, sw_in_pre1} <= ~8'b0;
    end else begin
        {sw_in_pre2, sw_in_pre1} <= {sw_in_pre1, sw_in};
    end
end

wire flag_S0_S1 = (sw_in_pre2 != sw_sta);
wire flag_S1_S0 = (sw_in_pre2 == sw_sta);
wire flag_S1_S2 = (cnt_clk == WAIT_MAX - 'd1);
wire flag_S2_S3 = (1'b1);
wire flag_S3_S0 = 1'b1;

always@(posedge clk or posedge rst) begin
    if (rst) begin
        state <= S0_IDLE;
    end else begin
        case(state)
            S0_IDLE: begin
                if (flag_S0_S1) 
                    state <= S1_WAIT;
                else 
                    state <= S0_IDLE;
            end

            S1_WAIT: begin
                if (flag_S1_S0) 
                    state <= S0_IDLE;
                else if (flag_S1_S2)
                    state <= S2_REMAIN;
                else 
                    state <= S1_WAIT;
            end

            S2_REMAIN: begin
                if (flag_S2_S3) 
                    state <= S3_FIN;
                else 
                    state <= S2_REMAIN;
            end

            S3_FIN: begin
                if (flag_S3_S0) 
                    state <= S0_IDLE;
                else 
                    state <= S3_FIN;
            end

            default:
               state <= state;
        endcase
    end
end

// clk
always@(posedge clk or posedge rst) begin
    if (rst) begin
        cnt_clk <= 'd0;
    end else if (state == S1_WAIT) begin
        if (cnt_clk == WAIT_MAX - 'd1)
            cnt_clk <= cnt_clk;
        else 
            cnt_clk <= cnt_clk + 'd1;
    end else begin
        cnt_clk <= 'd0;
    end
end

// out
always@(posedge clk or posedge rst) begin
    if (rst) begin
        sw_sta <= 1'b0;
        sw_pos <= 1'b0;
        sw_neg <= 1'b0;
    end else if (state == S2_REMAIN) begin
        sw_sta <= sw_in_pre2;

        if ({sw_sta, sw_in_pre2} == 2'b01)
            sw_pos <= 1'b1;
        else if ({sw_sta, sw_in_pre2} == 2'b10)
            sw_neg <= 1'b1;
    end else begin
        sw_sta <= sw_sta;
        sw_pos <= 1'b0;
        sw_neg <= 1'b0;
    end
end

endmodule