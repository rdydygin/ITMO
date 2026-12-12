`timescale 1ns/1ps

module bus_master (
    input  logic        clk,
    input  logic        rst,

    // Host command / response interface
    input  logic        req_valid,
    input  logic        req_write,
    input  logic [7:0]  req_addr,
    input  logic [31:0] req_wdata,
    output logic        req_ready,
    output logic        resp_valid,
    output logic [31:0] resp_rdata,

    // System bus interface
    output logic [7:0]  addr,
    output logic [31:0] wdata,
    input  logic [31:0] rdata,
    output logic        write,
    output logic        valid
);
    localparam logic [1:0] ST_IDLE      = 2'd0;
    localparam logic [1:0] ST_WRITE     = 2'd1;
    localparam logic [1:0] ST_READ_REQ  = 2'd2;
    localparam logic [1:0] ST_READ_DATA = 2'd3;

    logic [1:0] state;

    assign req_ready = (state == ST_IDLE);

    always_ff @(posedge clk) begin
        if (rst) begin
            state      <= ST_IDLE;
            addr       <= 8'd0;
            wdata      <= 32'd0;
            write      <= 1'b0;
            valid      <= 1'b0;
            resp_valid <= 1'b0;
            resp_rdata <= 32'd0;
        end else begin
            resp_valid <= 1'b0;

            case (state)
                ST_IDLE: begin
                    valid <= 1'b0;
                    write <= 1'b0;
                    if (req_valid) begin
                        valid <= 1'b1;
                        write <= req_write;
                        addr  <= req_addr;
                        wdata <= req_wdata;
                        state <= req_write ? ST_WRITE : ST_READ_REQ;
                    end
                end

                ST_WRITE: begin
                    // On this posedge clk, slave latches wdata; transaction ends.
                    valid      <= 1'b0;
                    write      <= 1'b0;
                    resp_valid <= 1'b1;
                    state      <= ST_IDLE;
                end

                ST_READ_REQ: begin
                    // On this posedge clk, slave captures requested register into rdata.
                    valid <= 1'b0;
                    write <= 1'b0;
                    state <= ST_READ_DATA;
                end

                ST_READ_DATA: begin
                    // On this posedge clk, master accepts rdata and finishes read.
                    resp_rdata <= rdata;
                    resp_valid <= 1'b1;
                    state      <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                    valid <= 1'b0;
                    write <= 1'b0;
                end
            endcase
        end
    end
endmodule
