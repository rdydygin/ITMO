`timescale 1ns/1ps

module function_pipeline (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [15:0] a,
    input  wire [15:0] b,
    output wire        valid_out,
    output wire [47:0] y
);
    // Branch A, stages 1..16: a^2 (16x16 -> 32) and 16-cycle delay for a.
    wire        sq_valid;
    wire [31:0] a_sq;

    mul_pipeline #(
        .A_WIDTH(16),
        .B_WIDTH(16)
    ) mul_square (
        .clk(clk),
        .rst(rst),
        .valid_in(valid_in),
        .a(a),
        .b(a),
        .valid_out(sq_valid),
        .y(a_sq)
    );

    reg [15:0] a_delay [0:15];
    integer i;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                a_delay[i] <= 16'd0;
        end else begin
            a_delay[0] <= a;
            for (i = 1; i < 16; i = i + 1)
                a_delay[i] <= a_delay[i-1];
        end
    end

    // Branch A, stages 17..32: a^3 = a^2 * a (32x16 -> 48).
    wire        cube_valid;
    wire [47:0] a_cube;

    mul_pipeline #(
        .A_WIDTH(32),
        .B_WIDTH(16)
    ) mul_cube (
        .clk(clk),
        .rst(rst),
        .valid_in(sq_valid),
        .a(a_sq),
        .b(a_delay[15]),
        .valid_out(cube_valid),
        .y(a_cube)
    );

    // Branch B, stages 1..8: floor(sqrt(b)) (16 -> 8).
    wire       root_valid;
    wire [7:0] root;

    sqrt_pipeline square_root (
        .clk(clk),
        .rst(rst),
        .valid_in(valid_in),
        .x(b),
        .valid_out(root_valid),
        .y(root)
    );

    // Branch B, stages 9..32: 24-cycle delay to align root with a^3.
    reg [7:0] root_delay [0:23];
    integer j;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (j = 0; j < 24; j = j + 1)
                root_delay[j] <= 8'd0;
        end else begin
            root_delay[0] <= root;
            for (j = 1; j < 24; j = j + 1)
                root_delay[j] <= root_delay[j-1];
        end
    end

    // Join, stages 33..35: a^3 + floor(sqrt(b)) (48 + 8 -> 49, low 48 bits fit ODZ).
    wire [48:0] sum_full;

    add_pipeline adder (
        .clk(clk),
        .rst(rst),
        .valid_in(cube_valid),
        .a(a_cube),
        .b(root_delay[23]),
        .valid_out(valid_out),
        .y(sum_full)
    );

    assign y = sum_full[47:0];
endmodule
