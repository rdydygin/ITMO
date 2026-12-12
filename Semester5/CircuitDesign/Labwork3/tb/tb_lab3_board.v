`timescale 1ns/1ps

module tb_lab3_board;
    reg        clk50 = 1'b0;
    reg        rst_n = 1'b0;
    reg        key2_n = 1'b1;
    reg        key3_n = 1'b1;
    reg        key4_n = 1'b1;
    wire [3:0] led;
    wire [7:0] seg_data;
    wire [7:0] seg_sel;

    lab3_board #(
        .DEBOUNCE_BITS(3),
        .REFRESH_BITS(2)
    ) dut (
        .CLK(clk50),
        .RST_N(rst_n),
        .KEY2_N(key2_n),
        .KEY3_N(key3_n),
        .KEY4_N(key4_n),
        .LED(led),
        .SEG_DATA(seg_data),
        .SEG_SEL(seg_sel)
    );

    always #10 clk50 = ~clk50; // 50 MHz input oscillator

    // Helper: decode active-low 7-segment pattern {a,b,c,d,e,f,g} to hex digit (0..15) or 16 for blank
    function [4:0] decode_seg(input [6:0] s);
        case (s)
            7'b0000001: decode_seg = 5'd0;
            7'b1001111: decode_seg = 5'd1;
            7'b0010010: decode_seg = 5'd2;
            7'b0000110: decode_seg = 5'd3;
            7'b1001100: decode_seg = 5'd4;
            7'b0100100: decode_seg = 5'd5;
            7'b0100000: decode_seg = 5'd6;
            7'b0001111: decode_seg = 5'd7;
            7'b0000000: decode_seg = 5'd8;
            7'b0000100: decode_seg = 5'd9;
            7'b0001000: decode_seg = 5'd10;
            7'b1100000: decode_seg = 5'd11;
            7'b0110001: decode_seg = 5'd12;
            7'b1000010: decode_seg = 5'd13;
            7'b0110000: decode_seg = 5'd14;
            7'b0111000: decode_seg = 5'd15;
            7'b1111111: decode_seg = 5'd16; // blank
            default:    decode_seg = 5'd31; // invalid
        endcase
    endfunction

    task press_key2;
        begin
            key2_n = 1'b0;
            repeat (14) @(posedge dut.clk);
            key2_n = 1'b1;
            repeat (14) @(posedge dut.clk);
        end
    endtask

    task press_key3;
        begin
            key3_n = 1'b0;
            repeat (14) @(posedge dut.clk);
            key3_n = 1'b1;
            repeat (14) @(posedge dut.clk);
        end
    endtask

    task press_key4;
        begin
            key4_n = 1'b0;
            repeat (14) @(posedge dut.clk);
            key4_n = 1'b1;
            repeat (14) @(posedge dut.clk);
        end
    endtask

    task press_key2_and_key3;
        begin
            key2_n = 1'b0;
            repeat (14) @(posedge dut.clk);
            key3_n = 1'b0;
            repeat (14) @(posedge dut.clk);
            key3_n = 1'b1;
            key2_n = 1'b1;
            repeat (14) @(posedge dut.clk);
        end
    endtask

    // Capture a complete 8-digit scan frame from SEG_SEL/SEG_DATA and verify it
    task check_display(input [31:0] exp_digits, input [7:0] exp_blank, input [7:0] exp_dp);
        reg [7:0]  seen;
        reg [31:0] cap_digits;
        reg [7:0]  cap_blank;
        reg [7:0]  cap_dp;
        integer step, d;
        reg [4:0] val;
        begin
            seen       = 8'd0;
            cap_digits = 32'd0;
            cap_blank  = 8'd0;
            cap_dp     = 8'd0;
            for (step = 0; step < 64; step = step + 1) begin
                @(posedge dut.clk);
                #1;
                for (d = 0; d < 8; d = d + 1) begin
                    if (seg_sel === ~(8'b0000_0001 << d)) begin
                        val = decode_seg(seg_data[7:1]);
                        if (val == 5'd31)
                            $fatal(1, "Invalid 7-seg pattern %b on digit %0d", seg_data[7:1], d);
                        seen[d] = 1'b1;
                        cap_dp[d] = ~seg_data[0];
                        if (val == 5'd16) begin
                            cap_blank[d] = 1'b1;
                        end else begin
                            cap_blank[d] = 1'b0;
                            cap_digits[d*4 +: 4] = val[3:0];
                        end
                    end
                end
            end
            if (seen !== 8'hFF)
                $fatal(1, "Not all 8 display digits scanned: seen=%b", seen);
            if (cap_blank !== exp_blank)
                $fatal(1, "Display blank mismatch: got %b, expected %b", cap_blank, exp_blank);
            if (cap_dp !== exp_dp)
                $fatal(1, "Display dp mismatch: got %b, expected %b", cap_dp, exp_dp);
            for (d = 0; d < 8; d = d + 1) begin
                if (!exp_blank[d] && cap_digits[d*4 +: 4] !== exp_digits[d*4 +: 4])
                    $fatal(1, "Digit %0d mismatch: got %h, expected %h (full=%h exp=%h)",
                           d, cap_digits[d*4 +: 4], exp_digits[d*4 +: 4], cap_digits, exp_digits);
            end
        end
    endtask

    initial begin
        #5;
        if (seg_sel !== 8'hFF || seg_data !== 8'hFF)
            $fatal(1, "Display must be blank during reset");

        // Release reset and wait for PLL lock
        #25 rst_n = 1'b1;
        wait (dut.locked === 1'b1);
        repeat (10) @(posedge dut.clk);

        // Initial state: VIEW_INPUT (LED0), a=0000, b=0000 -> 0000.0000
        if (led !== 4'b0001)
            $fatal(1, "Initial LED state mismatch: got %b", led);
        check_display(32'h0000_0000, 8'b0000_0000, 8'b0001_0000);

        // Enter a=3 (3x K2), b=9 (9x K3)
        repeat (3) press_key2();
        repeat (9) press_key3();
        check_display(32'h0003_0009, 8'b0000_0000, 8'b0001_0000);

        // Press K4 to run calculation: 3^3 + floor(sqrt(9)) = 27 + 3 = 30 (0x0000001E)
        press_key4();
        repeat (40) @(posedge dut.clk);
        if (led !== 4'b0010)
            $fatal(1, "Expected LED=0010 (VIEW_RES_LO), got %b", led);
        check_display(32'h0000_001E, 8'b0000_0000, 8'b0000_0000);

        // Press K4 to return to input: a=0003, b=0009 preserved
        press_key4();
        if (led !== 4'b0001)
            $fatal(1, "Expected LED=0001 back in input mode, got %b", led);
        check_display(32'h0003_0009, 8'b0000_0000, 8'b0001_0000);

        // Hold K2 + press K3 to load maximum operands FFFF.FFFF
        press_key2_and_key3();
        check_display(32'hFFFF_FFFF, 8'b0000_0000, 8'b0001_0000);

        // Press K4 to run: FFFF^3 + floor(sqrt(FFFF)) = FFFD_0003_00FE
        press_key4();
        repeat (40) @(posedge dut.clk);
        // LED1 (res_lo) + LED3 (high bits nonzero)
        if (led !== 4'b1010)
            $fatal(1, "Expected LED=1010 for 48-bit result low word, got %b", led);
        check_display(32'h0003_00FE, 8'b0000_0000, 8'b0000_0000);

        // Press K2 to inspect high 16 bits y[47:32] = FFFD
        press_key2();
        if (led !== 4'b1100)
            $fatal(1, "Expected LED=1100 for 48-bit result high word, got %b", led);
        check_display(32'h0000_FFFD, 8'b1111_0000, 8'b0000_0000);

        // Press K2 again to return to low word
        press_key2();
        if (led !== 4'b1010)
            $fatal(1, "Expected LED=1010 back on low word, got %b", led);
        check_display(32'h0003_00FE, 8'b0000_0000, 8'b0000_0000);

        // Hardware reset via K1 returns to 0000.0000
        rst_n = 1'b0;
        repeat (4) @(posedge dut.clk);
        rst_n = 1'b1;
        repeat (10) @(posedge dut.clk);
        if (led !== 4'b0001)
            $fatal(1, "Expected LED=0001 after reset, got %b", led);
        check_display(32'h0000_0000, 8'b0000_0000, 8'b0001_0000);

        $display("PASS: lab3_board (button input K2/K3, run K4, 7-segment display, 48-bit view, reset)");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Board simulation timeout");
    end
endmodule

// Behavioral PLL model for Icarus Verilog simulation.
module pll_100mhz (
    input  wire clk50,
    output reg  clk100 = 1'b0,
    output reg  locked = 1'b0
);
    always #5 clk100 = ~clk100;
    initial begin
        repeat (4) @(posedge clk50);
        locked = 1'b1;
    end
endmodule
