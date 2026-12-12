`timescale 1ns/1ps

module tb_top;
    // 100 MHz clock (period = 10 ns)
    logic        clk = 1'b0;
    logic        rst = 1'b1;

    logic        req_valid = 1'b0;
    logic        req_write = 1'b0;
    logic [7:0]  req_addr  = 8'd0;
    logic [31:0] req_wdata = 32'd0;
    logic        req_ready;
    logic        resp_valid;
    logic [31:0] resp_rdata;

    always #5 clk = ~clk;

    top dut (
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

    // Expose key bus signals for clean VCD waveform capture
    wire [7:0]  bus_addr  = dut.m_addr;
    wire [31:0] bus_wdata = dut.m_wdata;
    wire [31:0] bus_rdata = dut.m_rdata;
    wire        bus_write = dut.m_write;
    wire        bus_valid = dut.m_valid;
    wire        s0_valid  = dut.s0_valid;
    wire        s1_valid  = dut.s1_valid;
    wire        s2_valid  = dut.s2_valid;

    integer checks = 0;
    integer errors = 0;

    // Exact reference model for y = a^3 + floor(sqrt(b))
    function automatic [7:0] ref_isqrt(input [15:0] x);
        integer r;
        begin
            r = 0;
            while ((r + 1) * (r + 1) <= x)
                r = r + 1;
            ref_isqrt = r[7:0];
        end
    endfunction

    function automatic [47:0] ref_func(input [15:0] a, input [15:0] b);
        reg [47:0] a48;
        reg [47:0] cube;
        reg [7:0]  root;
        begin
            a48      = {32'd0, a};
            cube     = a48 * a48 * a48;
            root     = ref_isqrt(b);
            ref_func = cube + {40'd0, root};
        end
    endfunction

    task automatic bus_write_tx(input [7:0] a, input [31:0] d);
        begin
            while (!req_ready) @(posedge clk);
            @(negedge clk);
            req_valid = 1'b1;
            req_write = 1'b1;
            req_addr  = a;
            req_wdata = d;
            @(posedge clk);
            @(negedge clk);
            req_valid = 1'b0;
            req_write = 1'b0;
            while (!resp_valid) @(posedge clk);
        end
    endtask

    task automatic bus_read_tx(input [7:0] a, output [31:0] d);
        begin
            while (!req_ready) @(posedge clk);
            @(negedge clk);
            req_valid = 1'b1;
            req_write = 1'b0;
            req_addr  = a;
            req_wdata = 32'd0;
            @(posedge clk);
            @(negedge clk);
            req_valid = 1'b0;
            while (!resp_valid) @(posedge clk);
            d = resp_rdata;
        end
    endtask

    task automatic expect_eq32(input [31:0] got, input [31:0] exp, input [255:0] tag);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                $display("FAIL [%0s]: got=0x%08h exp=0x%08h at t=%0t", tag, got, exp, $time);
                errors = errors + 1;
            end
        end
    endtask

    task automatic expect_eq48(input [47:0] got, input [47:0] exp, input [255:0] tag);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                $display("FAIL [%0s]: got=0x%012h exp=0x%012h at t=%0t", tag, got, exp, $time);
                errors = errors + 1;
            end
        end
    endtask

    task automatic run_lab1_vec(input [7:0] d_in, input sel_in);
        logic [31:0] st, res, exp;
        integer timeout;
        begin
            bus_write_tx(8'h08, {24'd0, d_in});
            bus_write_tx(8'h0C, {31'd0, sel_in});
            bus_write_tx(8'h00, 32'd1);

            timeout = 0;
            st = 32'd0;
            while (!st[1] && timeout < 10) begin
                bus_read_tx(8'h04, st);
                timeout = timeout + 1;
            end
            expect_eq32({31'd0, st[1]}, 32'd1, "lab1_done");

            bus_read_tx(8'h10, res);
            exp = sel_in ? {16'd0, d_in, 8'h00} : {24'd0, d_in};
            expect_eq32(res, exp, "lab1_result");
        end
    endtask

    task automatic run_calc_vec(input [7:0] base, input [15:0] a_in, input [15:0] b_in);
        logic [31:0] st, lo, hi;
        logic [47:0] got, exp;
        integer timeout;
        begin
            bus_write_tx(base + 8'h08, {16'd0, a_in});
            bus_write_tx(base + 8'h0C, {16'd0, b_in});
            bus_write_tx(base + 8'h00, 32'd1);

            timeout = 0;
            st = 32'd0;
            while (!st[1] && timeout < 60) begin
                bus_read_tx(base + 8'h04, st);
                timeout = timeout + 1;
            end
            expect_eq32({31'd0, st[1]}, 32'd1, "calc_done");

            bus_read_tx(base + 8'h10, lo);
            bus_read_tx(base + 8'h14, hi);
            got = {hi[15:0], lo};
            exp = ref_func(a_in, b_in);
            expect_eq48(got, exp, (base == 8'h20) ? "lab2_result" : "lab3_result");
        end
    endtask

    logic [7:0]  l1_d   [0:11];
    logic        l1_sel [0:11];
    logic [15:0] vec_a  [0:11];
    logic [15:0] vec_b  [0:11];
    logic [31:0] rval, st2, st3, lo2, hi2, lo3, hi3;
    integer i;

    initial begin
        $dumpfile("build/top.vcd");
        $dumpvars(0, tb_top);

        // 12 test vectors for Labwork 1 (8-bit 1-to-2 demux + register)
        l1_d[0]  = 8'h00; l1_sel[0]  = 1'b0;
        l1_d[1]  = 8'h00; l1_sel[1]  = 1'b1;
        l1_d[2]  = 8'hFF; l1_sel[2]  = 1'b0;
        l1_d[3]  = 8'hFF; l1_sel[3]  = 1'b1;
        l1_d[4]  = 8'hA5; l1_sel[4]  = 1'b0;
        l1_d[5]  = 8'hA5; l1_sel[5]  = 1'b1;
        l1_d[6]  = 8'h5A; l1_sel[6]  = 1'b0;
        l1_d[7]  = 8'h5A; l1_sel[7]  = 1'b1;
        l1_d[8]  = 8'h01; l1_sel[8]  = 1'b0;
        l1_d[9]  = 8'h80; l1_sel[9]  = 1'b1;
        l1_d[10] = 8'h3C; l1_sel[10] = 1'b0;
        l1_d[11] = 8'hC3; l1_sel[11] = 1'b1;

        // 12 test vectors for Labwork 2 and Labwork 3 (y = a^3 + floor(sqrt(b)))
        vec_a[0]  = 16'h0003; vec_b[0]  = 16'h0009;
        vec_a[1]  = 16'h0000; vec_b[1]  = 16'h0000;
        vec_a[2]  = 16'h0000; vec_b[2]  = 16'hFFFF;
        vec_a[3]  = 16'h0001; vec_b[3]  = 16'h0001;
        vec_a[4]  = 16'h0002; vec_b[4]  = 16'h0002;
        vec_a[5]  = 16'h0003; vec_b[5]  = 16'h000F;
        vec_a[6]  = 16'h0007; vec_b[6]  = 16'h0030;
        vec_a[7]  = 16'h0007; vec_b[7]  = 16'h0031;
        vec_a[8]  = 16'h0010; vec_b[8]  = 16'h0040;
        vec_a[9]  = 16'h0100; vec_b[9]  = 16'h0100;
        vec_a[10] = 16'h03E8; vec_b[10] = 16'h2710;
        vec_a[11] = 16'hFFFF; vec_b[11] = 16'hFFFF;

        // Synchronous reset
        rst = 1'b1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        @(posedge clk);

        // 1. Basic protocol write/read check + invalid/unaligned addresses
        bus_write_tx(8'h28, 32'h0000_0005);
        bus_read_tx(8'h28, rval);
        expect_eq32(rval, 32'h0000_0005, "proto_rw_lab2_arga");

        // Reserved address space (0x60..0xFF): write ignored, read returns 0
        bus_write_tx(8'h60, 32'hDEAD_BEEF);
        bus_read_tx(8'h60, rval);
        expect_eq32(rval, 32'd0, "reserved_0x60");

        bus_write_tx(8'hFC, 32'hCAFE_BABE);
        bus_read_tx(8'hFC, rval);
        expect_eq32(rval, 32'd0, "reserved_0xFC");

        // Unmapped offsets inside slave ranges
        bus_write_tx(8'h14, 32'h1234_5678);
        bus_read_tx(8'h14, rval);
        expect_eq32(rval, 32'd0, "unmapped_lab1_0x14");

        bus_write_tx(8'h38, 32'h1234_5678);
        bus_read_tx(8'h38, rval);
        expect_eq32(rval, 32'd0, "unmapped_lab2_0x38");

        bus_write_tx(8'h5C, 32'h1234_5678);
        bus_read_tx(8'h5C, rval);
        expect_eq32(rval, 32'd0, "unmapped_lab3_0x5C");

        // Unaligned address must not overwrite ARG_A (0x28) and must read 0
        bus_write_tx(8'h29, 32'hFFFF_FFFF);
        bus_read_tx(8'h29, rval);
        expect_eq32(rval, 32'd0, "unaligned_read_0x29");
        bus_read_tx(8'h28, rval);
        expect_eq32(rval, 32'h0000_0005, "unaligned_no_corrupt");

        // 2. Concurrent / non-blocking bus access while Lab2 & Lab3 are computing
        bus_write_tx(8'h28, 32'h0000_0100);
        bus_write_tx(8'h2C, 32'h0000_0100);
        bus_write_tx(8'h20, 32'd1); // Start Lab2 (38 cycles)

        bus_write_tx(8'h48, 32'h0000_0007);
        bus_write_tx(8'h4C, 32'h0000_0031);
        bus_write_tx(8'h40, 32'd1); // Start Lab3 (35 cycles)

        // While Lab2 & Lab3 are busy, check their BUSY flags and use Lab1 on the bus
        bus_read_tx(8'h24, st2);
        expect_eq32({31'd0, st2[0]}, 32'd1, "concurrent_lab2_busy");
        bus_read_tx(8'h44, st3);
        expect_eq32({31'd0, st3[0]}, 32'd1, "concurrent_lab3_busy");

        run_lab1_vec(8'hA5, 1'b1);

        // Wait for both Lab2 and Lab3 to finish
        st2 = 32'd0;
        while (!st2[1]) bus_read_tx(8'h24, st2);
        st3 = 32'd0;
        while (!st3[1]) bus_read_tx(8'h44, st3);

        bus_read_tx(8'h30, lo2);
        bus_read_tx(8'h34, hi2);
        expect_eq48({hi2[15:0], lo2}, ref_func(16'h0100, 16'h0100), "concurrent_lab2_res");

        bus_read_tx(8'h50, lo3);
        bus_read_tx(8'h54, hi3);
        expect_eq48({hi3[15:0], lo3}, ref_func(16'h0007, 16'h0031), "concurrent_lab3_res");

        // 3. Test Labwork 1 on 12 vectors
        for (i = 0; i < 12; i = i + 1)
            run_lab1_vec(l1_d[i], l1_sel[i]);

        // 4. Test Labwork 2 on 12 vectors
        for (i = 0; i < 12; i = i + 1)
            run_calc_vec(8'h20, vec_a[i], vec_b[i]);

        // 5. Test Labwork 3 on 12 vectors
        for (i = 0; i < 12; i = i + 1)
            run_calc_vec(8'h40, vec_a[i], vec_b[i]);

        // 6. Test synchronous reset clears registers
        @(negedge clk);
        rst = 1'b1;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        @(posedge clk);

        bus_read_tx(8'h08, rval); expect_eq32(rval, 32'd0, "rst_lab1_argd");
        bus_read_tx(8'h28, rval); expect_eq32(rval, 32'd0, "rst_lab2_arga");
        bus_read_tx(8'h48, rval); expect_eq32(rval, 32'd0, "rst_lab3_arga");
        bus_read_tx(8'h30, rval); expect_eq32(rval, 32'd0, "rst_lab2_reslo");
        bus_read_tx(8'h50, rval); expect_eq32(rval, 32'd0, "rst_lab3_reslo");

        repeat (5) @(posedge clk);

        if (errors == 0)
            $display("PASS: tb_top (%0d checks, 12 vectors per slave)", checks);
        else
            $display("FAIL: tb_top (%0d errors out of %0d checks)", errors, checks);

        $finish;
    end
endmodule
