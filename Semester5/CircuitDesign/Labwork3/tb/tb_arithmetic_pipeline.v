`timescale 1ns/1ps

module tb_arithmetic_pipeline;
    reg clk = 1'b0;
    reg rst = 1'b0;

    reg        mul16_vin = 1'b0;
    reg [15:0] mul16_a = 16'd0, mul16_b = 16'd0;
    wire       mul16_vout;
    wire [31:0] mul16_y;

    reg        mul32_vin = 1'b0;
    reg [31:0] mul32_a = 32'd0;
    reg [15:0] mul32_b = 16'd0;
    wire       mul32_vout;
    wire [47:0] mul32_y;

    reg        sqrt_vin = 1'b0;
    reg [15:0] sqrt_x = 16'd0;
    wire       sqrt_vout;
    wire [7:0] sqrt_y;

    reg        add_vin = 1'b0;
    reg [47:0] add_a = 48'd0;
    reg [7:0]  add_b = 8'd0;
    wire       add_vout;
    wire [48:0] add_y;

    mul_pipeline #(.A_WIDTH(16), .B_WIDTH(16)) u_mul16 (
        .clk(clk), .rst(rst), .valid_in(mul16_vin), .a(mul16_a), .b(mul16_b),
        .valid_out(mul16_vout), .y(mul16_y)
    );
    mul_pipeline #(.A_WIDTH(32), .B_WIDTH(16)) u_mul32 (
        .clk(clk), .rst(rst), .valid_in(mul32_vin), .a(mul32_a), .b(mul32_b),
        .valid_out(mul32_vout), .y(mul32_y)
    );
    sqrt_pipeline u_sqrt (
        .clk(clk), .rst(rst), .valid_in(sqrt_vin), .x(sqrt_x),
        .valid_out(sqrt_vout), .y(sqrt_y)
    );
    add_pipeline u_add (
        .clk(clk), .rst(rst), .valid_in(add_vin), .a(add_a), .b(add_b),
        .valid_out(add_vout), .y(add_y)
    );

    always #5 clk = ~clk;

    // Reference delay queues for streaming verification
    reg        q_m16_v [0:15];
    reg [31:0] q_m16_y [0:15];
    reg        q_m32_v [0:15];
    reg [47:0] q_m32_y [0:15];
    reg        q_sq_v  [0:7];
    reg [7:0]  q_sq_y  [0:7];
    reg        q_add_v [0:2];
    reg [48:0] q_add_y [0:2];

    integer k, sample, tick, seed = 33;
    integer expected_root = 0;

    task reset_all;
        begin
            #1 rst = 1'b1;
            mul16_vin = 1'b0; mul32_vin = 1'b0; sqrt_vin = 1'b0; add_vin = 1'b0;
            for (k = 0; k < 16; k = k + 1) begin
                q_m16_v[k] = 1'b0; q_m16_y[k] = 32'd0;
                q_m32_v[k] = 1'b0; q_m32_y[k] = 48'd0;
            end
            for (k = 0; k < 8; k = k + 1) begin
                q_sq_v[k] = 1'b0; q_sq_y[k] = 8'd0;
            end
            for (k = 0; k < 3; k = k + 1) begin
                q_add_v[k] = 1'b0; q_add_y[k] = 49'd0;
            end
            #2;
            if ({mul16_vout, mul32_vout, sqrt_vout, add_vout} !== 4'b0000)
                $fatal(1, "Reset failed to clear valid_out");
            #1 rst = 1'b0;
        end
    endtask

    initial begin
        reset_all();

        // 1. Single-pulse latency check at maximum operands
        @(negedge clk);
        mul16_vin = 1'b1; mul16_a = 16'hffff; mul16_b = 16'hffff;
        mul32_vin = 1'b1; mul32_a = 32'hffffffff; mul32_b = 16'hffff;
        sqrt_vin  = 1'b1; sqrt_x  = 16'hffff;
        add_vin   = 1'b1; add_a   = 48'hffffffffffff; add_b = 8'hff;

        for (tick = 1; tick <= 18; tick = tick + 1) begin
            @(posedge clk);
            #1;
            if ({mul16_vout, mul32_vout, sqrt_vout, add_vout} !==
                {(tick == 16), (tick == 16), (tick == 8), (tick == 3)})
                $fatal(1, "Incorrect pipeline latency at tick %0d: got %b",
                       tick, {mul16_vout, mul32_vout, sqrt_vout, add_vout});
            if (tick == 16 && mul16_y !== 32'hfffe0001)
                $fatal(1, "mul16 max failed: got %h", mul16_y);
            if (tick == 16 && mul32_y !== 48'hfffeffff0001)
                $fatal(1, "mul32 max failed: got %h", mul32_y);
            if (tick == 8 && sqrt_y !== 8'hff)
                $fatal(1, "sqrt max failed: got %h", sqrt_y);
            if (tick == 3 && add_y !== 49'h10000000000fe)
                $fatal(1, "add carry-out failed: got %h", add_y);
            @(negedge clk);
            mul16_vin = 1'b0; mul32_vin = 1'b0; sqrt_vin = 1'b0; add_vin = 1'b0;
        end

        // 2. Exhaustive II=1 streaming check for sqrt_pipeline (all 65536 values)
        expected_root = 0;
        for (sample = 0; sample < 65536 + 10; sample = sample + 1) begin
            @(negedge clk);
            if (sample < 65536) begin
                if (sample == (expected_root + 1) * (expected_root + 1))
                    expected_root = expected_root + 1;
                sqrt_vin = 1'b1;
                sqrt_x   = sample[15:0];
            end else begin
                sqrt_vin = 1'b0;
                sqrt_x   = 16'd0;
            end
            for (k = 7; k > 0; k = k - 1) begin
                q_sq_v[k] = q_sq_v[k-1];
                q_sq_y[k] = q_sq_y[k-1];
            end
            q_sq_v[0] = sqrt_vin;
            q_sq_y[0] = expected_root[7:0];

            @(posedge clk);
            #1;
            if (sqrt_vout !== q_sq_v[7])
                $fatal(1, "sqrt streaming valid mismatch at sample %0d", sample);
            if (q_sq_v[7] && sqrt_y !== q_sq_y[7])
                $fatal(1, "sqrt streaming mismatch at sample %0d: got %0d, expected %0d",
                       sample - 7, sqrt_y, q_sq_y[7]);
        end

        // 3. Random streaming + bubbles for mul16, mul32, and add
        for (sample = 0; sample < 512 + 20; sample = sample + 1) begin
            @(negedge clk);
            if (sample < 512) begin
                mul16_vin = (sample % 7 != 3);
                mul16_a   = $random(seed);
                mul16_b   = $random(seed);

                mul32_vin = (sample % 5 != 2);
                mul32_a   = $random(seed);
                mul32_b   = $random(seed);

                add_vin   = (sample % 6 != 4);
                add_a     = {$random(seed), $random(seed)};
                add_b     = $random(seed);
            end else begin
                mul16_vin = 1'b0; mul32_vin = 1'b0; add_vin = 1'b0;
            end

            for (k = 15; k > 0; k = k - 1) begin
                q_m16_v[k] = q_m16_v[k-1]; q_m16_y[k] = q_m16_y[k-1];
                q_m32_v[k] = q_m32_v[k-1]; q_m32_y[k] = q_m32_y[k-1];
            end
            q_m16_v[0] = mul16_vin;
            q_m16_y[0] = {16'd0, mul16_a} * {16'd0, mul16_b};
            q_m32_v[0] = mul32_vin;
            q_m32_y[0] = {16'd0, mul32_a} * {32'd0, mul32_b};

            for (k = 2; k > 0; k = k - 1) begin
                q_add_v[k] = q_add_v[k-1]; q_add_y[k] = q_add_y[k-1];
            end
            q_add_v[0] = add_vin;
            q_add_y[0] = {1'b0, add_a} + {41'd0, add_b};

            @(posedge clk);
            #1;
            if (mul16_vout !== q_m16_v[15] || (q_m16_v[15] && mul16_y !== q_m16_y[15]))
                $fatal(1, "mul16 streaming mismatch at cycle %0d", sample);
            if (mul32_vout !== q_m32_v[15] || (q_m32_v[15] && mul32_y !== q_m32_y[15]))
                $fatal(1, "mul32 streaming mismatch at cycle %0d", sample);
            if (add_vout !== q_add_v[2] || (q_add_v[2] && add_y !== q_add_y[2]))
                $fatal(1, "add streaming mismatch at cycle %0d", sample);
        end

        $display("PASS: pipelined arithmetic modules (65536 sqrt II=1, 512 streaming mul16/mul32/add)");
        $finish;
    end
endmodule
