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
    wire [15:0] gpio0_zero;
    reg  [15:0] gpio0_in = 16'hFFFF;
    wire [15:0] gpio1_zero;
    reg  [15:0] gpio1_in = 16'hFFFF;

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
        .SEG_SEL(seg_sel),
        .GPIO_0_out_zero_value(gpio0_zero),
        .GPIO_0_input_pullup(gpio0_in),
        .GPIO_1_out_zero_value(gpio1_zero),
        .GPIO_1_input_pullup(gpio1_in)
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
        // Check GPIO zero reference rows
        #5;
        if (gpio0_zero !== 16'd0 || gpio1_zero !== 16'd0)
            $fatal(1, "GPIO out_zero_value must be 0");
        if (seg_sel !== 8'hFF || seg_data !== 8'hFF)
            $fatal(1, "Display must be blank during reset");

        // Release reset and wait for PLL lock + pipeline fill
        #25 rst_n = 1'b1;
        wait (dut.locked === 1'b1);
        repeat (50) @(posedge dut.clk);

        // Default polarity (jumper = 1): all open (0xFFFF) => a=0, b=0, y=0
        if (led !== 4'b0001)
            $fatal(1, "Initial LED state mismatch: got %b", led);
        check_display(32'h0000_0000, 8'b0000_0000, 8'b0000_0000);

        // Set jumpers for a=3 (0x0003), b=15 (0x000F) -> y = 27 + 3 = 30 (0x0000001E)
        gpio0_in = ~16'h0003;
        gpio1_in = ~16'h000F;
        repeat (45) @(posedge dut.clk);
        check_display(32'h0000_001E, 8'b0000_0000, 8'b0000_0000);

        // Switch to direct pullup mode (KEY3): open pins = 1
        gpio0_in = 16'hFFFF;
        gpio1_in = 16'hFFFF;
        press_key3();
        repeat (45) @(posedge dut.clk);
        // a = FFFF, b = FFFF -> y = FFFD_0003_00FE
        if (led !== 4'b1001)
            $fatal(1, "Expected LED=1001 in direct mode, got %b", led);
        check_display(32'h0003_00FE, 8'b0000_0000, 8'b0000_0000);

        // Mode 1 (KEY2): high 16 bits y[47:32] = FFFD on right 4 digits, left 4 blank
        press_key2();
        if (led !== 4'b1010)
            $fatal(1, "Expected LED=1010 in high-word mode, got %b", led);
        check_display(32'h0000_FFFD, 8'b1111_0000, 8'b0000_0000);

        // Mode 2 (KEY2): inputs {a, b} = FFFF.FFFF with dot on digit 4
        press_key2();
        if (led !== 4'b1100)
            $fatal(1, "Expected LED=1100 in inputs mode, got %b", led);
        check_display(32'hFFFF_FFFF, 8'b0000_0000, 8'b0001_0000);

        // Back to Mode 0 (KEY2)
        press_key2();
        if (led !== 4'b1001)
            $fatal(1, "Expected LED=1001 back in low-word mode, got %b", led);
        check_display(32'h0003_00FE, 8'b0000_0000, 8'b0000_0000);

        // Test Hold (KEY4): freeze display while changing GPIO inputs
        press_key4();
        gpio0_in = 16'h0000;
        gpio1_in = 16'h0000;
        repeat (55) @(posedge dut.clk);
        check_display(32'h0003_00FE, 8'b0000_0000, 8'b0000_0001);

        // Release Hold (KEY4): display updates to 0
        press_key4();
        repeat (45) @(posedge dut.clk);
        check_display(32'h0000_0000, 8'b0000_0000, 8'b0000_0000);

        $display("PASS: lab3_board (GPIO input, 7-segment display, mode/polarity/hold buttons)");
        $finish;
    end

    initial begin
        #50000;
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
