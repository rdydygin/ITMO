`timescale 1ns/1ps

module lab3_board #(
    parameter integer DEBOUNCE_BITS = 20,
    parameter integer REFRESH_BITS  = 17
) (
    input  wire        CLK,
    input  wire        RST_N,
    input  wire        KEY2_N,
    input  wire        KEY3_N,
    input  wire        KEY4_N,
    output wire [3:0]  LED,
    output wire [7:0]  SEG_DATA,
    output wire [7:0]  SEG_SEL,
    output wire [15:0] GPIO_0_out_zero_value,
    input  wire [15:0] GPIO_0_input_pullup,
    output wire [15:0] GPIO_1_out_zero_value,
    input  wire [15:0] GPIO_1_input_pullup
);
    // Drive the reference rows on J1 (GPIO_0) and J2 (GPIO_1) low so jumpers pull inputs to 0.
    assign GPIO_0_out_zero_value = 16'd0;
    assign GPIO_1_out_zero_value = 16'd0;

    wire clk, locked;
    pll_100mhz pll (.clk50(CLK), .clk100(clk), .locked(locked));

    wire reset_request = !RST_N || !locked;
    reg [1:0] reset_pipe = 2'b11;
    wire rst = reset_pipe[1];

    always @(posedge clk or posedge reset_request) begin
        if (reset_request)
            reset_pipe <= 2'b11;
        else
            reset_pipe <= {reset_pipe[0], 1'b0};
    end

    // Two-stage synchronizers for external GPIO inputs.
    reg [15:0] gpio0_s0, gpio0_s1;
    reg [15:0] gpio1_s0, gpio1_s1;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            gpio0_s0 <= 16'hFFFF;
            gpio0_s1 <= 16'hFFFF;
            gpio1_s0 <= 16'hFFFF;
            gpio1_s1 <= 16'hFFFF;
        end else begin
            gpio0_s0 <= GPIO_0_input_pullup;
            gpio0_s1 <= gpio0_s0;
            gpio1_s0 <= GPIO_1_input_pullup;
            gpio1_s1 <= gpio1_s0;
        end
    end

    // Debounced control buttons.
    wire key2_press, key3_press, key4_press;

    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key2 (
        .clk(clk), .rst(rst), .btn_n(KEY2_N), .pressed(key2_press)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key3 (
        .clk(clk), .rst(rst), .btn_n(KEY3_N), .pressed(key3_press)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key4 (
        .clk(clk), .rst(rst), .btn_n(KEY4_N), .pressed(key4_press)
    );

    // Display mode: 0 = y[31:0], 1 = y[47:32], 2 = {a, b}.
    // gpio_direct: 0 = jumper sets bit to 1 (~pullup), 1 = open pin is 1 (pullup).
    // hold: 0 = stream inputs every clock (II = 1), 1 = pause new requests and freeze display.
    reg [1:0] disp_mode;
    reg       gpio_direct;
    reg       hold;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            disp_mode   <= 2'd0;
            gpio_direct <= 1'b0;
            hold        <= 1'b0;
        end else begin
            if (key2_press)
                disp_mode <= (disp_mode == 2'd2) ? 2'd0 : (disp_mode + 2'd1);
            if (key3_press)
                gpio_direct <= ~gpio_direct;
            if (key4_press)
                hold <= ~hold;
        end
    end

    wire [15:0] a_in = gpio_direct ? gpio0_s1 : ~gpio0_s1;
    wire [15:0] b_in = gpio_direct ? gpio1_s1 : ~gpio1_s1;

    wire        pipe_valid_out;
    wire [47:0] pipe_y;

    function_pipeline calculator (
        .clk(clk),
        .rst(rst),
        .valid_in(~hold),
        .a(a_in),
        .b(b_in),
        .valid_out(pipe_valid_out),
        .y(pipe_y)
    );

    reg [47:0] result_q;

    always @(posedge clk or posedge rst) begin
        if (rst)
            result_q <= 48'd0;
        else if (pipe_valid_out)
            result_q <= pipe_y;
    end

    reg [31:0] disp_digits;
    reg [7:0]  disp_blank;
    reg [7:0]  disp_dp;

    always @* begin
        case (disp_mode)
            2'd0: begin
                disp_digits = result_q[31:0];
                disp_blank  = 8'b0000_0000;
                disp_dp     = {7'b0000_000, hold};
            end
            2'd1: begin
                disp_digits = {16'd0, result_q[47:32]};
                disp_blank  = 8'b1111_0000;
                disp_dp     = {7'b0000_000, hold};
            end
            default: begin
                disp_digits = {a_in, b_in};
                disp_blank  = 8'b0000_0000;
                disp_dp     = {3'b000, 1'b1, 3'b000, hold};
            end
        endcase
    end

    seg7_controller #(.REFRESH_BITS(REFRESH_BITS)) display (
        .clk(clk),
        .rst(rst),
        .digits(disp_digits),
        .blank(disp_blank),
        .dp_mask(disp_dp),
        .seg_data(SEG_DATA),
        .seg_sel(SEG_SEL)
    );

    assign LED[0] = (disp_mode == 2'd0);
    assign LED[1] = (disp_mode == 2'd1);
    assign LED[2] = (disp_mode == 2'd2);
    assign LED[3] = gpio_direct;
endmodule
