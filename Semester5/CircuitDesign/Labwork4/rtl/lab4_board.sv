`timescale 1ns/1ps

module lab4_board #(
    parameter integer DEBOUNCE_BITS = 20,
    parameter integer REFRESH_BITS  = 17
) (
    input  logic       CLK,
    input  logic       RST_N,
    input  logic       KEY2_N,
    input  logic       KEY3_N,
    input  logic       KEY4_N,
    output logic [3:0] LED,
    output logic [7:0] SEG_DATA,
    output logic [7:0] SEG_SEL
);
    logic clk, locked;
    pll_100mhz pll (.clk50(CLK), .clk100(clk), .locked(locked));

    logic reset_request;
    assign reset_request = !RST_N || !locked;

    logic [1:0] reset_pipe = 2'b11;
    logic rst;
    assign rst = reset_pipe[1];

    always_ff @(posedge clk or posedge reset_request) begin
        if (reset_request)
            reset_pipe <= 2'b11;
        else
            reset_pipe <= {reset_pipe[0], 1'b0};
    end

    // Debounced buttons
    logic key2_press, key2_held;
    logic key3_press, key3_held;
    logic key4_press, key4_held;

    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key2 (
        .clk(clk), .rst(rst), .btn_n(KEY2_N), .pressed(key2_press), .held(key2_held)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key3 (
        .clk(clk), .rst(rst), .btn_n(KEY3_N), .pressed(key3_press), .held(key3_held)
    );
    button_debouncer #(.DEBOUNCE_BITS(DEBOUNCE_BITS)) db_key4 (
        .clk(clk), .rst(rst), .btn_n(KEY4_N), .pressed(key4_press), .held(key4_held)
    );

    // System bus top instance
    logic        req_valid;
    logic        req_write;
    logic [7:0]  req_addr;
    logic [31:0] req_wdata;
    logic        req_ready;
    logic        resp_valid;
    logic [31:0] resp_rdata;

    top u_system (
        .clk       (clk),
        .rst       (rst),
        .req_valid (req_valid),
        .req_write (req_write),
        .req_addr  (req_addr),
        .req_wdata (req_wdata),
        .req_ready (req_ready),
        .resp_valid(resp_valid),
        .resp_rdata(resp_rdata)
    );

    // Preset test vectors (8 per device)
    logic [1:0]  dev_sel;   // 0 = Lab1, 1 = Lab2, 2 = Lab3
    logic [2:0]  vec_idx;
    logic [15:0] cur_a;
    logic [15:0] cur_b;
    logic [7:0]  cur_d;
    logic        cur_sel;

    always_comb begin
        case (vec_idx)
            3'd0: begin cur_a = 16'h0003; cur_b = 16'h0009; cur_d = 8'hA5; cur_sel = 1'b0; end
            3'd1: begin cur_a = 16'h0000; cur_b = 16'h0000; cur_d = 8'hA5; cur_sel = 1'b1; end
            3'd2: begin cur_a = 16'h0000; cur_b = 16'hFFFF; cur_d = 8'h5A; cur_sel = 1'b0; end
            3'd3: begin cur_a = 16'h0001; cur_b = 16'h0001; cur_d = 8'h5A; cur_sel = 1'b1; end
            3'd4: begin cur_a = 16'h0007; cur_b = 16'h0031; cur_d = 8'hFF; cur_sel = 1'b0; end
            3'd5: begin cur_a = 16'h0010; cur_b = 16'h0040; cur_d = 8'hFF; cur_sel = 1'b1; end
            3'd6: begin cur_a = 16'h0100; cur_b = 16'h0100; cur_d = 8'h3C; cur_sel = 1'b0; end
            default: begin cur_a = 16'hFFFF; cur_b = 16'hFFFF; cur_d = 8'hC3; cur_sel = 1'b1; end
        endcase
    end

    logic [7:0] base_addr;
    always_comb begin
        case (dev_sel)
            2'd0:    base_addr = 8'h00;
            2'd1:    base_addr = 8'h20;
            default: base_addr = 8'h40;
        endcase
    end

    // Bus transaction sequencer FSM
    localparam logic [3:0] S_INPUT       = 4'd0;
    localparam logic [3:0] S_WR_ARG1     = 4'd1;
    localparam logic [3:0] S_WR_ARG1_W   = 4'd2;
    localparam logic [3:0] S_WR_ARG2     = 4'd3;
    localparam logic [3:0] S_WR_ARG2_W   = 4'd4;
    localparam logic [3:0] S_WR_START    = 4'd5;
    localparam logic [3:0] S_WR_START_W  = 4'd6;
    localparam logic [3:0] S_RD_STAT     = 4'd7;
    localparam logic [3:0] S_RD_STAT_W   = 4'd8;
    localparam logic [3:0] S_RD_RES_LO   = 4'd9;
    localparam logic [3:0] S_RD_RES_LO_W = 4'd10;
    localparam logic [3:0] S_RD_RES_HI   = 4'd11;
    localparam logic [3:0] S_RD_RES_HI_W = 4'd12;
    localparam logic [3:0] S_SHOW_LO     = 4'd13;
    localparam logic [3:0] S_SHOW_HI     = 4'd14;

    logic [3:0]  fsm_state;
    logic [31:0] res_lo_q;
    logic [15:0] res_hi_q;

    always_ff @(posedge clk) begin
        if (rst) begin
            fsm_state <= S_INPUT;
            dev_sel   <= 2'd0;
            vec_idx   <= 3'd0;
            req_valid <= 1'b0;
            req_write <= 1'b0;
            req_addr  <= 8'd0;
            req_wdata <= 32'd0;
            res_lo_q  <= 32'd0;
            res_hi_q  <= 16'd0;
        end else begin
            req_valid <= 1'b0;

            case (fsm_state)
                S_INPUT: begin
                    if (key2_press)
                        dev_sel <= (dev_sel == 2'd2) ? 2'd0 : (dev_sel + 2'd1);
                    else if (key3_press)
                        vec_idx <= vec_idx + 3'd1;
                    else if (key4_press)
                        fsm_state <= S_WR_ARG1;
                end

                S_WR_ARG1: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_addr  <= base_addr + 8'h08;
                        req_wdata <= (dev_sel == 2'd0) ? {24'd0, cur_d} : {16'd0, cur_a};
                        fsm_state <= S_WR_ARG1_W;
                    end
                end

                S_WR_ARG1_W: begin
                    if (resp_valid)
                        fsm_state <= S_WR_ARG2;
                end

                S_WR_ARG2: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_addr  <= base_addr + 8'h0C;
                        req_wdata <= (dev_sel == 2'd0) ? {31'd0, cur_sel} : {16'd0, cur_b};
                        fsm_state <= S_WR_ARG2_W;
                    end
                end

                S_WR_ARG2_W: begin
                    if (resp_valid)
                        fsm_state <= S_WR_START;
                end

                S_WR_START: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b1;
                        req_addr  <= base_addr + 8'h00;
                        req_wdata <= 32'd1;
                        fsm_state <= S_WR_START_W;
                    end
                end

                S_WR_START_W: begin
                    if (resp_valid)
                        fsm_state <= S_RD_STAT;
                end

                S_RD_STAT: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_addr  <= base_addr + 8'h04;
                        fsm_state <= S_RD_STAT_W;
                    end
                end

                S_RD_STAT_W: begin
                    if (resp_valid) begin
                        if (resp_rdata[1]) // DONE bit
                            fsm_state <= S_RD_RES_LO;
                        else
                            fsm_state <= S_RD_STAT;
                    end
                end

                S_RD_RES_LO: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_addr  <= base_addr + 8'h10;
                        fsm_state <= S_RD_RES_LO_W;
                    end
                end

                S_RD_RES_LO_W: begin
                    if (resp_valid) begin
                        res_lo_q <= resp_rdata;
                        if (dev_sel == 2'd0) begin
                            res_hi_q  <= 16'd0;
                            fsm_state <= S_SHOW_LO;
                        end else begin
                            fsm_state <= S_RD_RES_HI;
                        end
                    end
                end

                S_RD_RES_HI: begin
                    if (req_ready) begin
                        req_valid <= 1'b1;
                        req_write <= 1'b0;
                        req_addr  <= base_addr + 8'h14;
                        fsm_state <= S_RD_RES_HI_W;
                    end
                end

                S_RD_RES_HI_W: begin
                    if (resp_valid) begin
                        res_hi_q  <= resp_rdata[15:0];
                        fsm_state <= S_SHOW_LO;
                    end
                end

                S_SHOW_LO: begin
                    if (key4_press)
                        fsm_state <= S_INPUT;
                    else if (key2_press && (dev_sel != 2'd0))
                        fsm_state <= S_SHOW_HI;
                end

                S_SHOW_HI: begin
                    if (key4_press)
                        fsm_state <= S_INPUT;
                    else if (key2_press)
                        fsm_state <= S_SHOW_LO;
                end

                default: fsm_state <= S_INPUT;
            endcase
        end
    end

    // 7-segment display formatting
    logic [15:0] res_lo_low16;
    assign res_lo_low16 = res_lo_q[15:0];

    logic [31:0] disp_digits;
    logic [7:0]  disp_blank;
    logic [7:0]  disp_dp;

    always_comb begin
        if (fsm_state == S_SHOW_HI) begin
            disp_digits = {16'd0, res_hi_q};
            disp_blank  = 8'b1111_0000;
            disp_dp     = 8'b0000_0000;
        end else if (fsm_state == S_SHOW_LO) begin
            if (dev_sel == 2'd0) begin
                // Lab 1: show {y1[7:0], y0[7:0]} as "    yy.yy"
                disp_digits = {16'd0, res_lo_low16};
                disp_blank  = 8'b1111_0000;
                disp_dp     = 8'b0000_0100;
            end else begin
                disp_digits = res_lo_q;
                disp_blank  = 8'b0000_0000;
                disp_dp     = 8'b0000_0000;
            end
        end else begin
            // Input selection screen
            if (dev_sel == 2'd0) begin
                // Lab 1 input: "   dd.  s"
                disp_digits = {12'd0, cur_d, 8'd0, 3'd0, cur_sel};
                disp_blank  = 8'b1110_0110;
                disp_dp     = 8'b0000_1000;
            end else begin
                // Lab 2 / Lab 3 input: "aaaa.bbbb"
                disp_digits = {cur_a, cur_b};
                disp_blank  = 8'b0000_0000;
                disp_dp     = 8'b0001_0000;
            end
        end
    end

    seg7_controller #(.REFRESH_BITS(REFRESH_BITS)) display (
        .clk     (clk),
        .rst     (rst),
        .digits  (disp_digits),
        .blank   (disp_blank),
        .dp_mask (disp_dp),
        .seg_data(SEG_DATA),
        .seg_sel (SEG_SEL)
    );

    assign LED[0] = (dev_sel == 2'd0);
    assign LED[1] = (dev_sel == 2'd1);
    assign LED[2] = (dev_sel == 2'd2);
    assign LED[3] = (fsm_state == S_SHOW_LO) || (fsm_state == S_SHOW_HI);
endmodule
