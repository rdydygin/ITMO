`timescale 1ns/1ps

module lab3_board #(
    parameter integer DEBOUNCE_BITS = 20,
    parameter integer REFRESH_BITS  = 17
) (
    input  wire       CLK,
    input  wire       RST_N,
    input  wire       KEY2_N,
    input  wire       KEY3_N,
    input  wire       KEY4_N,
    output wire [3:0] LED,
    output wire [7:0] SEG_DATA,
    output wire [7:0] SEG_SEL
);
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

    // Debounced control buttons.
    wire key2_press, key2_held;
    wire key3_press, key3_held;
    wire key4_press, key4_held;

    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key2 (
        .clk(clk), .rst(rst), .btn_n(KEY2_N), .pressed(key2_press), .held(key2_held)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key3 (
        .clk(clk), .rst(rst), .btn_n(KEY3_N), .pressed(key3_press), .held(key3_held)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key4 (
        .clk(clk), .rst(rst), .btn_n(KEY4_N), .pressed(key4_press), .held(key4_held)
    );

    // Display modes:
    //   VIEW_INPUT  (LED0): edit operands a.b on display; K2 -> a+1, K3 -> b+1, K2+K3 -> FFFF.FFFF, K4 -> run
    //   VIEW_RES_LO (LED1): show y[31:0]; K2 -> toggle y[47:32], K4 -> back to input
    //   VIEW_RES_HI (LED2): show y[47:32]; K2 -> toggle y[31:0], K4 -> back to input
    localparam [1:0] VIEW_INPUT  = 2'd0;
    localparam [1:0] VIEW_RES_LO = 2'd1;
    localparam [1:0] VIEW_RES_HI = 2'd2;

    reg [1:0]  view_mode;
    reg [15:0] a_reg;
    reg [15:0] b_reg;
    reg        calc_start;

    wire combo_max = (key2_press && key3_press) ||
                     (key2_press && key3_held)  ||
                     (key3_press && key2_held);

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            view_mode  <= VIEW_INPUT;
            a_reg      <= 16'd0;
            b_reg      <= 16'd0;
            calc_start <= 1'b0;
        end else begin
            calc_start <= 1'b0;

            case (view_mode)
                VIEW_INPUT: begin
                    if (key4_press) begin
                        calc_start <= 1'b1;
                        view_mode  <= VIEW_RES_LO;
                    end else if (combo_max) begin
                        a_reg <= 16'hFFFF;
                        b_reg <= 16'hFFFF;
                    end else begin
                        if (key2_press)
                            a_reg <= a_reg + 16'd1;
                        if (key3_press)
                            b_reg <= b_reg + 16'd1;
                    end
                end

                VIEW_RES_LO: begin
                    if (key4_press)
                        view_mode <= VIEW_INPUT;
                    else if (key2_press)
                        view_mode <= VIEW_RES_HI;
                end

                VIEW_RES_HI: begin
                    if (key4_press)
                        view_mode <= VIEW_INPUT;
                    else if (key2_press)
                        view_mode <= VIEW_RES_LO;
                end

                default: view_mode <= VIEW_INPUT;
            endcase
        end
    end

    wire        pipe_valid_out;
    wire [47:0] pipe_y;

    function_pipeline calculator (
        .clk(clk),
        .rst(rst),
        .valid_in(calc_start),
        .a(a_reg),
        .b(b_reg),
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
        case (view_mode)
            VIEW_INPUT: begin
                disp_digits = {a_reg, b_reg};
                disp_blank  = 8'b0000_0000;
                disp_dp     = 8'b0001_0000; // dot between a and b: aaaa.bbbb
            end
            VIEW_RES_LO: begin
                disp_digits = result_q[31:0];
                disp_blank  = 8'b0000_0000;
                disp_dp     = 8'b0000_0000;
            end
            default: begin
                disp_digits = {16'd0, result_q[47:32]};
                disp_blank  = 8'b1111_0000;
                disp_dp     = 8'b0000_0000;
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

    assign LED[0] = (view_mode == VIEW_INPUT);
    assign LED[1] = (view_mode == VIEW_RES_LO);
    assign LED[2] = (view_mode == VIEW_RES_HI);
    assign LED[3] = (view_mode != VIEW_INPUT) && (result_q[47:32] != 16'd0);
endmodule
