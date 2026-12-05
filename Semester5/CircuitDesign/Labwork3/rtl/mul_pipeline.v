`timescale 1ns/1ps

module mul_pipeline #(
    parameter integer A_WIDTH = 32,
    parameter integer B_WIDTH = 16
) (
    input  wire                       clk,
    input  wire                       rst,
    input  wire                       valid_in,
    input  wire [A_WIDTH-1:0]         a,
    input  wire [B_WIDTH-1:0]         b,
    output wire                       valid_out,
    output wire [A_WIDTH+B_WIDTH-1:0] y
);
    genvar i;
    generate
        for (i = 0; i < B_WIDTH; i = i + 1) begin : stage
            reg               valid_q;
            reg [A_WIDTH+i:0] acc_q;

            if (i == 0) begin : first
                reg [A_WIDTH-1:0] a_q;
                reg [B_WIDTH-2:0] b_q;

                wire [A_WIDTH:0] init_acc = b[0] ? {1'b0, a} : {(A_WIDTH+1){1'b0}};

                always @(posedge clk or posedge rst) begin
                    if (rst) begin
                        valid_q <= 1'b0;
                        acc_q   <= {(A_WIDTH+1){1'b0}};
                        a_q     <= {A_WIDTH{1'b0}};
                        b_q     <= {(B_WIDTH-1){1'b0}};
                    end else begin
                        valid_q <= valid_in;
                        acc_q   <= init_acc;
                        a_q     <= a;
                        b_q     <= b[B_WIDTH-1:1];
                    end
                end
            end else if (i < B_WIDTH - 1) begin : mid
                reg [A_WIDTH-1:0]   a_q;
                reg [B_WIDTH-2-i:0] b_q;

                wire [A_WIDTH-1:0] prev_a;
                wire               cur_b;
                wire [B_WIDTH-2-i:0] next_b;

                if (i == 1) begin : from_first
                    assign prev_a = stage[0].first.a_q;
                    assign cur_b  = stage[0].first.b_q[0];
                    assign next_b = stage[0].first.b_q[B_WIDTH-2:1];
                end else begin : from_mid
                    assign prev_a = stage[i-1].mid.a_q;
                    assign cur_b  = stage[i-1].mid.b_q[0];
                    assign next_b = stage[i-1].mid.b_q[B_WIDTH-1-i:1];
                end

                wire [A_WIDTH-1:0] addend = cur_b ? prev_a : {A_WIDTH{1'b0}};
                wire [A_WIDTH:0]   upper_sum = {1'b0, stage[i-1].acc_q[A_WIDTH+i-1:i]} + {1'b0, addend};

                always @(posedge clk or posedge rst) begin
                    if (rst) begin
                        valid_q <= 1'b0;
                        acc_q   <= {(A_WIDTH+i+1){1'b0}};
                        a_q     <= {A_WIDTH{1'b0}};
                        b_q     <= {(B_WIDTH-1-i){1'b0}};
                    end else begin
                        valid_q <= stage[i-1].valid_q;
                        acc_q   <= {upper_sum, stage[i-1].acc_q[i-1:0]};
                        a_q     <= prev_a;
                        b_q     <= next_b;
                    end
                end
            end else begin : last
                wire [A_WIDTH-1:0] prev_a = stage[i-1].mid.a_q;
                wire               cur_b  = stage[i-1].mid.b_q[0];
                wire [A_WIDTH-1:0] addend = cur_b ? prev_a : {A_WIDTH{1'b0}};
                wire [A_WIDTH:0]   upper_sum = {1'b0, stage[i-1].acc_q[A_WIDTH+i-1:i]} + {1'b0, addend};

                always @(posedge clk or posedge rst) begin
                    if (rst) begin
                        valid_q <= 1'b0;
                        acc_q   <= {(A_WIDTH+B_WIDTH){1'b0}};
                    end else begin
                        valid_q <= stage[i-1].valid_q;
                        acc_q   <= {upper_sum, stage[i-1].acc_q[i-1:0]};
                    end
                end
            end
        end
    endgenerate

    assign valid_out = stage[B_WIDTH-1].valid_q;
    assign y         = stage[B_WIDTH-1].acc_q;
endmodule
