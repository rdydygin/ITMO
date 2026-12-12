`timescale 1ns/1ps

module lab2_wrapper #(
    parameter logic [7:0] BASE_ADDR = 8'h20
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
    localparam logic [4:0] REG_CTRL   = 5'h00;
    localparam logic [4:0] REG_STATUS = 5'h04;
    localparam logic [4:0] REG_ARG_A  = 5'h08;
    localparam logic [4:0] REG_ARG_B  = 5'h0C;
    localparam logic [4:0] REG_RES_LO = 5'h10;
    localparam logic [4:0] REG_RES_HI = 5'h14;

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

    logic [15:0] arg_a_reg;
    logic [15:0] arg_b_reg;
    logic        done_reg;

    logic        core_busy;
    logic        core_done;
    logic [47:0] core_y;
    logic        core_start;

    assign core_start = reg_wr_en && (reg_offset == REG_CTRL) && reg_wdata[0] && !core_busy;

    // Unmodified Labwork 2 computational block (multicycle y = a^3 + floor(sqrt(b)))
    function_multicycle u_lab2_core (
        .clk  (clk),
        .rst  (rst),
        .start(core_start),
        .a    (arg_a_reg),
        .b    (arg_b_reg),
        .busy (core_busy),
        .done (core_done),
        .y    (core_y)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            arg_a_reg <= 16'd0;
            arg_b_reg <= 16'd0;
            done_reg  <= 1'b0;
        end else begin
            if (core_start)
                done_reg <= 1'b0;
            else if (core_done)
                done_reg <= 1'b1;

            if (reg_wr_en) begin
                case (reg_offset)
                    REG_ARG_A: arg_a_reg <= reg_wdata[15:0];
                    REG_ARG_B: arg_b_reg <= reg_wdata[15:0];
                    default: ;
                endcase
            end
        end
    end

    logic [31:0] core_y_lo;
    logic [15:0] core_y_hi;
    assign core_y_lo = core_y[31:0];
    assign core_y_hi = core_y[47:32];

    always_comb begin
        reg_addr_valid = 1'b1;
        reg_rdata      = 32'd0;
        case (reg_offset)
            REG_CTRL:   reg_rdata = 32'd0;
            REG_STATUS: reg_rdata = {30'd0, done_reg, core_busy};
            REG_ARG_A:  reg_rdata = {16'd0, arg_a_reg};
            REG_ARG_B:  reg_rdata = {16'd0, arg_b_reg};
            REG_RES_LO: reg_rdata = core_y_lo;
            REG_RES_HI: reg_rdata = {16'd0, core_y_hi};
            default: begin
                reg_addr_valid = 1'b0;
                reg_rdata      = 32'd0;
            end
        endcase
    end
endmodule
