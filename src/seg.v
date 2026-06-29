module seg(
    input wire clk,
    input wire rst_n,

    output wire [7 : 0] seg_out,
    output wire [7 : 0] seg_sel,

    input wire [7 :  0] seg_en,
    input wire [31 : 0] seg_val_in
);

reg [7 : 0] Seg_Table [15 : 0];
initial begin
    Seg_Table[0] <= 8'hC0;
    Seg_Table[1] <= 8'hF9;
    Seg_Table[2] <= 8'hA4;
    Seg_Table[3] <= 8'hB0;
    Seg_Table[4] <= 8'h99;
    Seg_Table[5] <= 8'h92;
    Seg_Table[6] <= 8'h82;
    Seg_Table[7] <= 8'hF8;
    Seg_Table[8] <= 8'h80;
    Seg_Table[9] <= 8'h90;
    Seg_Table[10] <= 8'h88; // A
    Seg_Table[11] <= 8'h83; // b
    Seg_Table[12] <= 8'hC6; // C
    Seg_Table[13] <= 8'hA1; // d
    Seg_Table[14] <= 8'h86; // E
    Seg_Table[15] <= 8'h8E; // F
end
//seg code

reg [19 : 0] cnt_clk;
reg [2 : 0] cnt_bit;
reg [7 : 0] sel_buf;
reg [7 : 0] val_buf;
assign seg_sel = ~(sel_buf & seg_en);

localparam WAIT_MAX = 'd50_000; // 1ms

always@(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        sel_buf <= 8'b0000_0001;
    end else if (cnt_clk == WAIT_MAX - 'd1) begin
        sel_buf <= {sel_buf[6 : 0], sel_buf[7]};
    end
end

always@(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        cnt_bit <= 3'd0;
    end else if (cnt_clk == WAIT_MAX - 'd1) begin
        cnt_bit <= cnt_bit + 3'd1;
    end
end

// clk
always@(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        cnt_clk <= 'd0;
    end else begin
        if (cnt_clk == WAIT_MAX - 'd1)
            cnt_clk <= 'd0;
        else 
            cnt_clk <= cnt_clk + 'd1;
    end
end

always@(*) begin
    case (cnt_bit)
        3'd7: val_buf <= seg_val_in[31 : 28];
        3'd6: val_buf <= seg_val_in[27 : 24];
        3'd5: val_buf <= seg_val_in[23 : 20];
        3'd4: val_buf <= seg_val_in[19 : 16];
        3'd3: val_buf <= seg_val_in[15 : 12];
        3'd2: val_buf <= seg_val_in[11 : 8];
        3'd1: val_buf <= seg_val_in[7 : 4];
        3'd0: val_buf <= seg_val_in[3 : 0];
    endcase
end
assign seg_out = Seg_Table[val_buf];

endmodule
