`timescale 1ns/1ps

module add_pipeline (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [47:0] a,
    input  wire [7:0]  b,
    output reg         valid_out,
    output reg  [48:0] y
);
    // Stage 0: add low 16-bit word and 8-bit root.
    reg        v_s0;
    reg [15:0] sum_s0;
    reg        carry_s0;
    reg [31:0] a_hi_s0;

    wire [16:0] word0 = {1'b0, a[15:0]} + {9'd0, b};

    // Stage 1: propagate carry through middle 16-bit word.
    reg        v_s1;
    reg [31:0] sum_s1;
    reg        carry_s1;
    reg [15:0] a_hi_s1;

    wire [16:0] word1 = {1'b0, a_hi_s0[15:0]} + {16'd0, carry_s0};

    // Stage 2: propagate carry through high 16-bit word.
    wire [16:0] word2 = {1'b0, a_hi_s1} + {16'd0, carry_s1};

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            v_s0      <= 1'b0;
            sum_s0    <= 16'd0;
            carry_s0  <= 1'b0;
            a_hi_s0   <= 32'd0;

            v_s1      <= 1'b0;
            sum_s1    <= 32'd0;
            carry_s1  <= 1'b0;
            a_hi_s1   <= 16'd0;

            valid_out <= 1'b0;
            y         <= 49'd0;
        end else begin
            v_s0      <= valid_in;
            sum_s0    <= word0[15:0];
            carry_s0  <= word0[16];
            a_hi_s0   <= a[47:16];

            v_s1      <= v_s0;
            sum_s1    <= {word1[15:0], sum_s0};
            carry_s1  <= word1[16];
            a_hi_s1   <= a_hi_s0[31:16];

            valid_out <= v_s1;
            y         <= {word2[16], word2[15:0], sum_s1};
        end
    end
endmodule
