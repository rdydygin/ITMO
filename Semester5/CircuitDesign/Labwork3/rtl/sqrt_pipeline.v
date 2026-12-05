`timescale 1ns/1ps

module sqrt_pipeline (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [15:0] x,
    output wire        valid_out,
    output wire [7:0]  y
);
    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : stage
            localparam [15:0] MASK = 16'h4000 >> (2 * i);

            wire        v_in;
            wire [15:0] rem_in;
            wire [15:0] root_in;

            if (i == 0) begin : from_input
                assign v_in    = valid_in;
                assign rem_in  = x;
                assign root_in = 16'd0;
            end else begin : from_prev
                assign v_in    = stage[i-1].valid_q;
                assign rem_in  = stage[i-1].rem_q;
                assign root_in = stage[i-1].root_q;
            end

            wire [15:0] trial      = root_in | MASK;
            wire [16:0] difference = {1'b0, rem_in} - {1'b0, trial};
            wire        accept_bit = !difference[16];
            wire [15:0] next_rem   = accept_bit ? difference[15:0] : rem_in;
            wire [15:0] next_root  = (root_in >> 1) | (accept_bit ? MASK : 16'd0);

            reg        valid_q;
            reg [15:0] rem_q;
            reg [15:0] root_q;

            always @(posedge clk or posedge rst) begin
                if (rst) begin
                    valid_q <= 1'b0;
                    rem_q   <= 16'd0;
                    root_q  <= 16'd0;
                end else begin
                    valid_q <= v_in;
                    rem_q   <= next_rem;
                    root_q  <= next_root;
                end
            end
        end
    endgenerate

    assign valid_out = stage[7].valid_q;
    assign y         = stage[7].root_q[7:0];
endmodule
