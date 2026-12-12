`timescale 1ns/1ps

module bus_interconnect (
    input  logic        clk,
    input  logic        rst,

    // Master port
    input  logic [7:0]  m_addr,
    input  logic [31:0] m_wdata,
    output logic [31:0] m_rdata,
    input  logic        m_write,
    input  logic        m_valid,

    // Slave 0: 0x00 - 0x1F (Labwork 1)
    output logic [7:0]  s0_addr,
    output logic [31:0] s0_wdata,
    input  logic [31:0] s0_rdata,
    output logic        s0_write,
    output logic        s0_valid,

    // Slave 1: 0x20 - 0x3F (Labwork 2)
    output logic [7:0]  s1_addr,
    output logic [31:0] s1_wdata,
    input  logic [31:0] s1_rdata,
    output logic        s1_write,
    output logic        s1_valid,

    // Slave 2: 0x40 - 0x5F (Labwork 3)
    output logic [7:0]  s2_addr,
    output logic [31:0] s2_wdata,
    input  logic [31:0] s2_rdata,
    output logic        s2_write,
    output logic        s2_valid
);
    localparam logic [1:0] SEL_S0   = 2'd0;
    localparam logic [1:0] SEL_S1   = 2'd1;
    localparam logic [1:0] SEL_S2   = 2'd2;
    localparam logic [1:0] SEL_NONE = 2'd3;

    logic sel0, sel1, sel2;
    logic [1:0] rd_sel_q;

    assign sel0 = (m_addr[7:5] == 3'b000); // 0x00..0x1F
    assign sel1 = (m_addr[7:5] == 3'b001); // 0x20..0x3F
    assign sel2 = (m_addr[7:5] == 3'b010); // 0x40..0x5F

    assign s0_addr  = m_addr;
    assign s0_wdata = m_wdata;
    assign s0_write = m_write;
    assign s0_valid = m_valid && sel0;

    assign s1_addr  = m_addr;
    assign s1_wdata = m_wdata;
    assign s1_write = m_write;
    assign s1_valid = m_valid && sel1;

    assign s2_addr  = m_addr;
    assign s2_wdata = m_wdata;
    assign s2_write = m_write;
    assign s2_valid = m_valid && sel2;

    // Remember which slave was targeted by the read request on T2,
    // so its registered rdata is routed to master on T2..T3.
    always_ff @(posedge clk) begin
        if (rst) begin
            rd_sel_q <= SEL_NONE;
        end else if (m_valid && !m_write) begin
            if (sel0)
                rd_sel_q <= SEL_S0;
            else if (sel1)
                rd_sel_q <= SEL_S1;
            else if (sel2)
                rd_sel_q <= SEL_S2;
            else
                rd_sel_q <= SEL_NONE;
        end
    end

    always_comb begin
        case (rd_sel_q)
            SEL_S0:  m_rdata = s0_rdata;
            SEL_S1:  m_rdata = s1_rdata;
            SEL_S2:  m_rdata = s2_rdata;
            default: m_rdata = 32'd0;
        endcase
    end
endmodule
