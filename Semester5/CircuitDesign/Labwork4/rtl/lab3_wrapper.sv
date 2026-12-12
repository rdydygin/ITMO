`timescale 1ns/1ps

module lab3_wrapper #(
    parameter logic [7:0] BASE_ADDR = 8'h40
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
    logic [47:0] res_reg;
    logic [5:0]  in_flight;
    logic        done_reg;

    logic        pipe_valid_in;
    logic        pipe_valid_out;
    logic [47:0] pipe_y;
    logic        busy_flag;

    assign pipe_valid_in = reg_wr_en && (reg_offset == REG_CTRL) && reg_wdata[0];
    assign busy_flag     = (in_flight != 6'd0);

    // Unmodified Labwork 3 computational block (35-stage pipelined y = a^3 + floor(sqrt(b)))
    function_pipeline u_lab3_core (
        .clk      (clk),
        .rst      (rst),
        .valid_in (pipe_valid_in),
        .a        (arg_a_reg),
        .b        (arg_b_reg),
        .valid_out(pipe_valid_out),
        .y        (pipe_y)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            arg_a_reg <= 16'd0;
            arg_b_reg <= 16'd0;
            res_reg   <= 48'd0;
            in_flight <= 6'd0;
            done_reg  <= 1'b0;
        end else begin
            case ({pipe_valid_in, pipe_valid_out})
                2'b10: in_flight <= in_flight + 6'd1;
                2'b01: in_flight <= in_flight - 6'd1;
                default: ;
            endcase

            if (pipe_valid_out) begin
                res_reg  <= pipe_y;
                done_reg <= 1'b1;
            end else if (pipe_valid_in) begin
                done_reg <= 1'b0;
            end

            if (reg_wr_en) begin
                case (reg_offset)
                    REG_ARG_A: arg_a_reg <= reg_wdata[15:0];
                    REG_ARG_B: arg_b_reg <= reg_wdata[15:0];
                    default: ;
                endcase
            end
        end
    end

    logic [31:0] res_lo;
    logic [15:0] res_hi;
    assign res_lo = res_reg[31:0];
    assign res_hi = res_reg[47:32];

    always_comb begin
        reg_addr_valid = 1'b1;
        reg_rdata      = 32'd0;
        case (reg_offset)
            REG_CTRL:   reg_rdata = 32'd0;
            REG_STATUS: reg_rdata = {24'd0, in_flight, done_reg, busy_flag};
            REG_ARG_A:  reg_rdata = {16'd0, arg_a_reg};
            REG_ARG_B:  reg_rdata = {16'd0, arg_b_reg};
            REG_RES_LO: reg_rdata = res_lo;
            REG_RES_HI: reg_rdata = {16'd0, res_hi};
            default: begin
                reg_addr_valid = 1'b0;
                reg_rdata      = 32'd0;
            end
        endcase
    end
endmodule
