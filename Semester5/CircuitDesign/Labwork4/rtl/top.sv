`timescale 1ns/1ps

module top (
    input  logic        clk,
    input  logic        rst,

    // Master command / response interface
    input  logic        req_valid,
    input  logic        req_write,
    input  logic [7:0]  req_addr,
    input  logic [31:0] req_wdata,
    output logic        req_ready,
    output logic        resp_valid,
    output logic [31:0] resp_rdata
);
    // Master <-> Interconnect bus signals
    logic [7:0]  m_addr;
    logic [31:0] m_wdata;
    logic [31:0] m_rdata;
    logic        m_write;
    logic        m_valid;

    // Interconnect <-> Slave 0 (Labwork 1: 0x00..0x1F)
    logic [7:0]  s0_addr;
    logic [31:0] s0_wdata;
    logic [31:0] s0_rdata;
    logic        s0_write;
    logic        s0_valid;

    // Interconnect <-> Slave 1 (Labwork 2: 0x20..0x3F)
    logic [7:0]  s1_addr;
    logic [31:0] s1_wdata;
    logic [31:0] s1_rdata;
    logic        s1_write;
    logic        s1_valid;

    // Interconnect <-> Slave 2 (Labwork 3: 0x40..0x5F)
    logic [7:0]  s2_addr;
    logic [31:0] s2_wdata;
    logic [31:0] s2_rdata;
    logic        s2_write;
    logic        s2_valid;

    bus_master u_master (
        .clk       (clk),
        .rst       (rst),
        .req_valid (req_valid),
        .req_write (req_write),
        .req_addr  (req_addr),
        .req_wdata (req_wdata),
        .req_ready (req_ready),
        .resp_valid(resp_valid),
        .resp_rdata(resp_rdata),
        .addr      (m_addr),
        .wdata     (m_wdata),
        .rdata     (m_rdata),
        .write     (m_write),
        .valid     (m_valid)
    );

    bus_interconnect u_interconnect (
        .clk     (clk),
        .rst     (rst),
        .m_addr  (m_addr),
        .m_wdata (m_wdata),
        .m_rdata (m_rdata),
        .m_write (m_write),
        .m_valid (m_valid),
        .s0_addr (s0_addr),
        .s0_wdata(s0_wdata),
        .s0_rdata(s0_rdata),
        .s0_write(s0_write),
        .s0_valid(s0_valid),
        .s1_addr (s1_addr),
        .s1_wdata(s1_wdata),
        .s1_rdata(s1_rdata),
        .s1_write(s1_write),
        .s1_valid(s1_valid),
        .s2_addr (s2_addr),
        .s2_wdata(s2_wdata),
        .s2_rdata(s2_rdata),
        .s2_write(s2_write),
        .s2_valid(s2_valid)
    );

    lab1_wrapper #(
        .BASE_ADDR(8'h00),
        .WIDTH    (8)
    ) u_lab1 (
        .clk  (clk),
        .rst  (rst),
        .addr (s0_addr),
        .wdata(s0_wdata),
        .rdata(s0_rdata),
        .write(s0_write),
        .valid(s0_valid)
    );

    lab2_wrapper #(
        .BASE_ADDR(8'h20)
    ) u_lab2 (
        .clk  (clk),
        .rst  (rst),
        .addr (s1_addr),
        .wdata(s1_wdata),
        .rdata(s1_rdata),
        .write(s1_write),
        .valid(s1_valid)
    );

    lab3_wrapper #(
        .BASE_ADDR(8'h40)
    ) u_lab3 (
        .clk  (clk),
        .rst  (rst),
        .addr (s2_addr),
        .wdata(s2_wdata),
        .rdata(s2_rdata),
        .write(s2_write),
        .valid(s2_valid)
    );
endmodule
