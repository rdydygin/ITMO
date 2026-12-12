`timescale 1ns/1ps

module lab1_wrapper #(
    parameter logic [7:0] BASE_ADDR = 8'h00,
    parameter integer     WIDTH     = 8
) (
    input  logic        clk,
    input  logic        rst,

    // System bus interface
    input  logic [7:0]  addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    input  logic        write,
    input  logic        valid
);
    localparam logic [4:0] REG_CTRL    = 5'h00;
    localparam logic [4:0] REG_STATUS  = 5'h04;
    localparam logic [4:0] REG_ARG_D   = 5'h08;
    localparam logic [4:0] REG_ARG_SEL = 5'h0C;
    localparam logic [4:0] REG_RESULT  = 5'h10;

    logic        reg_wr_en;
    logic        reg_rd_en;
    logic [4:0]  reg_offset;
    logic [31:0] reg_wdata;
    logic [31:0] reg_rdata;
    logic        reg_addr_valid;

    bus_slave #(
        .BASE_ADDR(BASE_ADDR),
        .ADDR_MASK(8'hE0)
    ) u_slave (
        .clk           (clk),
        .rst           (rst),
        .addr          (addr),
        .wdata         (wdata),
        .rdata         (rdata),
        .write         (write),
        .valid         (valid),
        .reg_wr_en     (reg_wr_en),
        .reg_rd_en     (reg_rd_en),
        .reg_offset    (reg_offset),
        .reg_wdata     (reg_wdata),
        .reg_rdata     (reg_rdata),
        .reg_addr_valid(reg_addr_valid)
    );

    logic [WIDTH-1:0]   arg_d_reg;
    logic               arg_sel_reg;
    logic [WIDTH-1:0]   work_d_reg;
    logic               work_sel_reg;
    logic               busy_reg;
    logic               done_reg;
    logic [2*WIDTH-1:0] core_result;

    // Unmodified Labwork 1 computational block (8-bit 1-to-2 demux + result register)
    boe_registered #(
        .WIDTH(WIDTH)
    ) u_lab1_core (
        .clk   (clk),
        .rst   (rst),
        .d     (work_d_reg),
        .sel   (work_sel_reg),
        .result(core_result)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            arg_d_reg    <= '0;
            arg_sel_reg  <= 1'b0;
            work_d_reg   <= '0;
            work_sel_reg <= 1'b0;
            busy_reg     <= 1'b0;
            done_reg     <= 1'b0;
        end else begin
            if (busy_reg) begin
                busy_reg <= 1'b0;
                done_reg <= 1'b1;
            end

            if (reg_wr_en) begin
                case (reg_offset)
                    REG_CTRL: begin
                        if (reg_wdata[0]) begin
                            work_d_reg   <= arg_d_reg;
                            work_sel_reg <= arg_sel_reg;
                            busy_reg     <= 1'b1;
                            done_reg     <= 1'b0;
                        end
                    end
                    REG_ARG_D:   arg_d_reg   <= reg_wdata[WIDTH-1:0];
                    REG_ARG_SEL: arg_sel_reg <= reg_wdata[0];
                    default: ;
                endcase
            end
        end
    end

    always_comb begin
        reg_addr_valid = 1'b1;
        reg_rdata      = 32'd0;
        case (reg_offset)
            REG_CTRL:    reg_rdata = 32'd0;
            REG_STATUS:  reg_rdata = {30'd0, done_reg, busy_reg};
            REG_ARG_D:   reg_rdata = {{(32-WIDTH){1'b0}}, arg_d_reg};
            REG_ARG_SEL: reg_rdata = {31'd0, arg_sel_reg};
            REG_RESULT:  reg_rdata = {{(32-2*WIDTH){1'b0}}, core_result};
            default: begin
                reg_addr_valid = 1'b0;
                reg_rdata      = 32'd0;
            end
        endcase
    end
endmodule
