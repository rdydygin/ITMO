`timescale 1ns/1ps

module tb_function_pipeline;
    localparam integer LATENCY = 35;

    reg        clk = 1'b0;
    reg        rst = 1'b0;
    reg        valid_in = 1'b0;
    reg [15:0] a = 16'd0, b = 16'd0;
    wire       valid_out;
    wire [47:0] y;

    // Convenience slices for VCD timing diagrams
    wire [7:0]  a_low   = a[7:0];
    wire [7:0]  b_low   = b[7:0];
    wire [7:0]  y_low   = y[7:0];
    wire [11:0] y_low12 = y[11:0];

    function_pipeline dut (
        .clk(clk),
        .rst(rst),
        .valid_in(valid_in),
        .a(a),
        .b(b),
        .valid_out(valid_out),
        .y(y)
    );

    // Reference multicycle implementation from Labwork 2 for direct equivalence check
    reg        mc_start = 1'b0;
    reg [15:0] mc_a = 16'd0, mc_b = 16'd0;
    wire       mc_busy, mc_done;
    wire [47:0] mc_y;

    function_multicycle ref_mc (
        .clk(clk),
        .rst(rst),
        .start(mc_start),
        .a(mc_a),
        .b(mc_b),
        .busy(mc_busy),
        .done(mc_done),
        .y(mc_y)
    );

    always #5 clk = ~clk; // 100 MHz (10 ns period)

    function [47:0] expected_y(input [15:0] a_in, input [15:0] b_in);
        integer lo, hi, mid;
        reg [47:0] a_wide;
        begin
            lo = 0;
            hi = 256;
            while (hi - lo > 1) begin
                mid = (lo + hi) >> 1;
                if (mid * mid <= b_in)
                    lo = mid;
                else
                    hi = mid;
            end
            a_wide = {32'd0, a_in};
            expected_y = a_wide * a_wide * a_wide + lo;
        end
    endfunction

    // Delay line modeling expected pipeline output at every clock edge
    reg        q_valid [0:LATENCY-1];
    reg [15:0] q_a     [0:LATENCY-1];
    reg [15:0] q_b     [0:LATENCY-1];
    reg [47:0] q_y     [0:LATENCY-1];

    integer checked = 0;
    integer k, i, seed = 2026;
    reg [15:0] vec_a [0:15];
    reg [15:0] vec_b [0:15];
    reg [47:0] pipe_saved [0:15];
    integer saved_idx = 0;
    integer mc_checked = 0;

    task clear_queue;
        begin
            for (k = 0; k < LATENCY; k = k + 1) begin
                q_valid[k] = 1'b0;
                q_a[k]     = 16'd0;
                q_b[k]     = 16'd0;
                q_y[k]     = 48'd0;
            end
        end
    endtask

    task step_cycle(input v_in, input [15:0] a_in, input [15:0] b_in, input record_out);
        begin
            @(negedge clk);
            valid_in = v_in;
            a        = a_in;
            b        = b_in;

            for (k = LATENCY - 1; k > 0; k = k - 1) begin
                q_valid[k] = q_valid[k-1];
                q_a[k]     = q_a[k-1];
                q_b[k]     = q_b[k-1];
                q_y[k]     = q_y[k-1];
            end
            q_valid[0] = v_in;
            q_a[0]     = a_in;
            q_b[0]     = b_in;
            q_y[0]     = expected_y(a_in, b_in);

            @(posedge clk);
            #1;
            if (valid_out !== q_valid[LATENCY-1])
                $fatal(1, "valid_out mismatch at t=%0t: got %b, expected %b",
                       $time, valid_out, q_valid[LATENCY-1]);
            if (q_valid[LATENCY-1]) begin
                if (y !== q_y[LATENCY-1])
                    $fatal(1, "Data mismatch for a=%h b=%h: got %h, expected %h",
                           q_a[LATENCY-1], q_b[LATENCY-1], y, q_y[LATENCY-1]);
                checked = checked + 1;
                if (record_out && saved_idx < 16) begin
                    pipe_saved[saved_idx] = y;
                    $display("PIPE[%02d] t=%0d ns: a=%h b=%h -> y=%h",
                             saved_idx, $time - 1, q_a[LATENCY-1], q_b[LATENCY-1], y);
                    saved_idx = saved_idx + 1;
                end
            end
        end
    endtask

    task check_against_multicycle(input [15:0] a_in, input [15:0] b_in, input [47:0] pipe_val);
        begin
            @(negedge clk);
            mc_a     = a_in;
            mc_b     = b_in;
            mc_start = 1'b1;
            @(posedge clk);
            @(negedge clk);
            mc_start = 1'b0;
            wait (mc_done === 1'b1);
            #1;
            if (mc_y !== pipe_val)
                $fatal(1, "Pipeline vs Multicycle mismatch for a=%h b=%h: pipe=%h mc=%h",
                       a_in, b_in, pipe_val, mc_y);
            mc_checked = mc_checked + 1;
            @(posedge clk);
        end
    endtask

    initial begin
        $dumpfile("build/function_pipeline.vcd");
        $dumpvars(1, tb_function_pipeline,
                  dut.sq_valid, dut.cube_valid, dut.root_valid,
                  dut.a_sq, dut.a_cube, dut.root);

        // Reference vectors (matching Labwork 2 table + extra boundary cases)
        vec_a[0]  = 16'h0003; vec_b[0]  = 16'h000f;
        vec_a[1]  = 16'h0000; vec_b[1]  = 16'h0000;
        vec_a[2]  = 16'h0000; vec_b[2]  = 16'hffff;
        vec_a[3]  = 16'h0001; vec_b[3]  = 16'h0001;
        vec_a[4]  = 16'h0002; vec_b[4]  = 16'h0002;
        vec_a[5]  = 16'h0007; vec_b[5]  = 16'h0030;
        vec_a[6]  = 16'h0007; vec_b[6]  = 16'h0031;
        vec_a[7]  = 16'h0007; vec_b[7]  = 16'h0032;
        vec_a[8]  = 16'h0100; vec_b[8]  = 16'h0100;
        vec_a[9]  = 16'hffff; vec_b[9]  = 16'hffff;
        vec_a[10] = 16'h0005; vec_b[10] = 16'h0050;
        vec_a[11] = 16'h000a; vec_b[11] = 16'h0064;
        vec_a[12] = 16'h1234; vec_b[12] = 16'h5678;
        vec_a[13] = 16'h7fff; vec_b[13] = 16'h8000;
        vec_a[14] = 16'h8000; vec_b[14] = 16'hfe01;
        vec_a[15] = 16'hffff; vec_b[15] = 16'h0000;

        clear_queue();
        #1 rst = 1'b1;
        #2;
        if ({valid_out, y} !== 49'd0)
            $fatal(1, "Asynchronous reset failed");
        #1 rst = 1'b0;

        // Phase 1: Back-to-back streaming (II = 1) for 10 control vectors
        for (i = 0; i < 10; i = i + 1)
            step_cycle(1'b1, vec_a[i], vec_b[i], 1'b1);

        // Phase 2: Requests with gaps (bubbles) of 2, 1, 3, 2, 1, 4 cycles
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[10], vec_b[10], 1'b1);

        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[11], vec_b[11], 1'b1);

        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[12], vec_b[12], 1'b1);

        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[13], vec_b[13], 1'b1);

        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[14], vec_b[14], 1'b1);

        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);
        step_cycle(1'b1, vec_a[15], vec_b[15], 1'b1);

        // Drain the pipeline
        for (i = 0; i < LATENCY + 2; i = i + 1)
            step_cycle(1'b0, 16'h0000, 16'h0000, 1'b1);

        // Phase 3: Direct equivalence check against Labwork 2 function_multicycle
        for (i = 0; i < 16; i = i + 1)
            check_against_multicycle(vec_a[i], vec_b[i], pipe_saved[i]);

        // Phase 4: 512 pseudo-random vectors with continuous bursts and random gaps
        for (i = 0; i < 512; i = i + 1) begin
            if (i % 13 == 5 || i % 19 == 7)
                step_cycle(1'b0, $random(seed), $random(seed), 1'b0);
            step_cycle(1'b1, $random(seed), $random(seed), 1'b0);
        end
        for (i = 0; i < LATENCY + 2; i = i + 1)
            step_cycle(1'b0, 16'd0, 16'd0, 1'b0);

        // Phase 5: Asynchronous reset while pipeline is full
        for (i = 0; i < 20; i = i + 1)
            step_cycle(1'b1, i[15:0], i[15:0] * 16'd7, 1'b0);
        #1 rst = 1'b1;
        valid_in = 1'b0;
        clear_queue();
        #1;
        if ({valid_out, y} !== 49'd0)
            $fatal(1, "Reset while pipeline active failed");
        #1 rst = 1'b0;
        for (i = 0; i < LATENCY + 5; i = i + 1)
            step_cycle(1'b0, 16'd0, 16'd0, 1'b0);

        // Verify recovery after reset
        step_cycle(1'b1, 16'h0004, 16'h0019, 1'b0);
        for (i = 0; i < LATENCY; i = i + 1)
            step_cycle(1'b0, 16'd0, 16'd0, 1'b0);

        $display("PASS: function_pipeline (%0d vectors, %0d matched Lab2 multicycle, latency=%0d cycles, II=1 at 100 MHz)",
                 checked, mc_checked, LATENCY);
        $finish;
    end
endmodule
