`timescale 1ns/1ps

// Behavioral stub for PLL in simulation (passes 100 MHz directly)
module pll_100mhz (
    input  wire clk50,
    output wire clk100,
    output wire locked
);
    assign clk100 = clk50;
    assign locked = 1'b1;
endmodule

module tb_lab4_board;
    logic       CLK    = 1'b0;
    logic       RST_N  = 1'b0;
    logic       KEY2_N = 1'b1;
    logic       KEY3_N = 1'b1;
    logic       KEY4_N = 1'b1;
    logic [3:0] LED;
    logic [7:0] SEG_DATA;
    logic [7:0] SEG_SEL;

    always #5 CLK = ~CLK;

    lab4_board #(
        .DEBOUNCE_BITS(3),
        .REFRESH_BITS (3)
    ) dut (
        .CLK     (CLK),
        .RST_N   (RST_N),
        .KEY2_N  (KEY2_N),
        .KEY3_N  (KEY3_N),
        .KEY4_N  (KEY4_N),
        .LED     (LED),
        .SEG_DATA(SEG_DATA),
        .SEG_SEL (SEG_SEL)
    );

    integer errors = 0;

    task automatic press_key(input integer which);
        begin
            case (which)
                2: KEY2_N = 1'b0;
                3: KEY3_N = 1'b0;
                4: KEY4_N = 1'b0;
                default: ;
            endcase
            repeat (16) @(posedge CLK);
            KEY2_N = 1'b1;
            KEY3_N = 1'b1;
            KEY4_N = 1'b1;
            repeat (16) @(posedge CLK);
        end
    endtask

    initial begin
        RST_N = 1'b0;
        repeat (5) @(posedge CLK);
        RST_N = 1'b1;
        repeat (10) @(posedge CLK);

        // 1. Slave 0 (Labwork 1), vec 0: d=0xA5, sel=0 -> result 0x00A5
        if (LED !== 4'b0001) begin
            $display("FAIL: initial LED=%b exp=0001", LED);
            errors = errors + 1;
        end
        press_key(4); // Run on Lab1
        repeat (40) @(posedge CLK);
        if (dut.res_lo_q !== 32'h0000_00A5 || LED !== 4'b1001) begin
            $display("FAIL: Lab1 board res=0x%08h LED=%b", dut.res_lo_q, LED);
            errors = errors + 1;
        end
        press_key(4); // Back to input

        // 2. Switch to Slave 1 (Labwork 2), vec 0: a=3, b=9 -> y=30 (0x1E)
        press_key(2);
        press_key(4);
        repeat (120) @(posedge CLK);
        if (dut.res_lo_q !== 32'h0000_001E || dut.res_hi_q !== 16'h0000 || LED !== 4'b1010) begin
            $display("FAIL: Lab2 board res=%04h_%08h LED=%b", dut.res_hi_q, dut.res_lo_q, LED);
            errors = errors + 1;
        end
        press_key(4); // Back to input

        // 3. Switch to Slave 2 (Labwork 3), select vec 7 (a=FFFF, b=FFFF -> FFFD_0003_00FE)
        press_key(2);
        repeat (7) press_key(3);
        press_key(4);
        repeat (120) @(posedge CLK);
        if (dut.res_lo_q !== 32'h0003_00FE || dut.res_hi_q !== 16'hFFFD || LED !== 4'b1100) begin
            $display("FAIL: Lab3 board max res=%04h_%08h LED=%b", dut.res_hi_q, dut.res_lo_q, LED);
            errors = errors + 1;
        end

        // Toggle RES_HI view
        press_key(2);
        if (dut.fsm_state !== dut.S_SHOW_HI) begin
            $display("FAIL: expected S_SHOW_HI");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("PASS: tb_lab4_board (Lab1, Lab2, Lab3 verified via system bus)");
        else
            $display("FAIL: tb_lab4_board (%0d errors)", errors);

        $finish;
    end
endmodule
