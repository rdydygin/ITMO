`timescale 1ns/1ps

// Controller for the 8-digit common-anode 7-segment display on Saylinx.
// Both SEG_SEL and SEG_DATA are active-low:
//   SEG_SEL[7] = leftmost digit (DP1 D1), SEG_SEL[0] = rightmost digit (DP2 D4)
//   SEG_DATA[7:0] = {a, b, c, d, e, f, g, dp}
module seg7_controller #(
    parameter integer REFRESH_BITS = 17
) (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] digits,
    input  wire [7:0]  blank,
    input  wire [7:0]  dp_mask,
    output reg  [7:0]  seg_data,
    output reg  [7:0]  seg_sel
);
    reg [REFRESH_BITS+2:0] counter;
    wire [2:0] idx = counter[REFRESH_BITS+2 : REFRESH_BITS];

    reg [3:0] nibble;
    reg [6:0] seg_abcdefg;

    always @* begin
        case (idx)
            3'd0: nibble = digits[3:0];
            3'd1: nibble = digits[7:4];
            3'd2: nibble = digits[11:8];
            3'd3: nibble = digits[15:12];
            3'd4: nibble = digits[19:16];
            3'd5: nibble = digits[23:20];
            3'd6: nibble = digits[27:24];
            3'd7: nibble = digits[31:28];
        endcase
    end

    always @* begin
        // Active-low {a, b, c, d, e, f, g}
        case (nibble)
            4'h0: seg_abcdefg = 7'b0000001;
            4'h1: seg_abcdefg = 7'b1001111;
            4'h2: seg_abcdefg = 7'b0010010;
            4'h3: seg_abcdefg = 7'b0000110;
            4'h4: seg_abcdefg = 7'b1001100;
            4'h5: seg_abcdefg = 7'b0100100;
            4'h6: seg_abcdefg = 7'b0100000;
            4'h7: seg_abcdefg = 7'b0001111;
            4'h8: seg_abcdefg = 7'b0000000;
            4'h9: seg_abcdefg = 7'b0000100;
            4'hA: seg_abcdefg = 7'b0001000;
            4'hB: seg_abcdefg = 7'b1100000;
            4'hC: seg_abcdefg = 7'b0110001;
            4'hD: seg_abcdefg = 7'b1000010;
            4'hE: seg_abcdefg = 7'b0110000;
            4'hF: seg_abcdefg = 7'b0111000;
        endcase
    end

    wire [7:0] next_data = blank[idx] ? {7'b1111111, ~dp_mask[idx]}
                                      : {seg_abcdefg, ~dp_mask[idx]};
    wire [7:0] next_sel  = ~(8'b0000_0001 << idx);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            counter  <= {(REFRESH_BITS+3){1'b0}};
            seg_data <= 8'hFF;
            seg_sel  <= 8'hFF;
        end else begin
            counter  <= counter + 1'b1;
            seg_data <= next_data;
            seg_sel  <= next_sel;
        end
    end

    initial begin
        counter  = {(REFRESH_BITS+3){1'b0}};
        seg_data = 8'hFF;
        seg_sel  = 8'hFF;
    end
endmodule
