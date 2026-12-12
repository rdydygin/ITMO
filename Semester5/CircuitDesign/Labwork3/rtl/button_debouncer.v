`timescale 1ns/1ps

// Synchronizer + debouncer for an active-low push button.
// Emits a single-cycle `pressed` pulse when a stable high->low transition occurs.
module button_debouncer #(
    parameter integer DEBOUNCE_BITS = 20
) (
    input  wire clk,
    input  wire rst,
    input  wire btn_n,
    output reg  pressed,
    output wire held
);
    reg sync_0, sync_1;
    reg stable;
    reg [DEBOUNCE_BITS-1:0] cnt;

    assign held = ~stable;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            sync_0  <= 1'b1;
            sync_1  <= 1'b1;
            stable  <= 1'b1;
            cnt     <= {DEBOUNCE_BITS{1'b0}};
            pressed <= 1'b0;
        end else begin
            sync_0  <= btn_n;
            sync_1  <= sync_0;
            pressed <= 1'b0;

            if (sync_1 == stable) begin
                cnt <= {DEBOUNCE_BITS{1'b0}};
            end else begin
                cnt <= cnt + 1'b1;
                if (&cnt) begin
                    stable <= sync_1;
                    cnt    <= {DEBOUNCE_BITS{1'b0}};
                    if (stable == 1'b1 && sync_1 == 1'b0)
                        pressed <= 1'b1;
                end
            end
        end
    end
endmodule
