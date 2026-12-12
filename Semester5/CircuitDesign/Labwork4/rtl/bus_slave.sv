`timescale 1ns/1ps

module bus_slave #(
    parameter logic [7:0] BASE_ADDR = 8'h00,
    parameter logic [7:0] ADDR_MASK = 8'hE0
) (
    input  logic        clk,
    input  logic        rst,

    // System bus interface
    input  logic [7:0]  addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    input  logic        write,
    input  logic        valid,

    // Local register file interface
    output logic        reg_wr_en,
    output logic        reg_rd_en,
    output logic [4:0]  reg_offset,
    output logic [31:0] reg_wdata,
    input  logic [31:0] reg_rdata,
    input  logic        reg_addr_valid
);
    logic addr_match;
    logic word_aligned;

    assign addr_match   = ((addr & ADDR_MASK) == BASE_ADDR);
    assign word_aligned = (addr[1:0] == 2'b00);

    assign reg_offset = addr[4:0];
    assign reg_wdata  = wdata;
    assign reg_wr_en  = valid && write  && addr_match && word_aligned;
    assign reg_rd_en  = valid && !write && addr_match && word_aligned;

    always_ff @(posedge clk) begin
        if (rst) begin
            rdata <= 32'd0;
        end else if (valid && !write) begin
            if (addr_match && word_aligned && reg_addr_valid)
                rdata <= reg_rdata;
            else
                rdata <= 32'd0;
        end
    end
endmodule
