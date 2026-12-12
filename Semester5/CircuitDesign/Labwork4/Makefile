IVERILOG ?= iverilog
VVP ?= vvp
PYTHON ?= python3
TYPST ?= typst
QUARTUS_SH ?= quartus_sh

LAB1_RTL = ../Labwork1/rtl/boe_assign.v ../Labwork1/rtl/boe_param.v \
           ../Labwork1/rtl/result_register.v ../Labwork1/rtl/boe_registered.v
LAB2_RTL = ../Labwork2/rtl/mul_multicycle.v ../Labwork2/rtl/sqrt_multicycle.v \
           ../Labwork2/rtl/add_multicycle.v ../Labwork2/rtl/function_multicycle.v
LAB3_RTL = ../Labwork3/rtl/mul_pipeline.v ../Labwork3/rtl/sqrt_pipeline.v \
           ../Labwork3/rtl/add_pipeline.v ../Labwork3/rtl/function_pipeline.v

BUS_RTL  = rtl/bus_master.sv rtl/bus_slave.sv rtl/bus_interconnect.sv \
           rtl/lab1_wrapper.sv rtl/lab2_wrapper.sv rtl/lab3_wrapper.sv rtl/top.sv
BOARD_RTL = rtl/lab4_board.sv ../Labwork3/rtl/seg7_controller.v ../Labwork3/rtl/button_debouncer.v

ALL_CORES = $(LAB1_RTL) $(LAB2_RTL) $(LAB3_RTL)
WAVE = $(PYTHON) report/vcd_wave.py build/top.vcd

.PHONY: test test-top test-board figures report fpga
test: test-top test-board

build:
	mkdir -p build

test-top: | build
	$(IVERILOG) -g2012 -Wall -s tb_top -o build/top $(ALL_CORES) $(BUS_RTL) tb/tb_top.sv
	$(VVP) build/top

test-board: | build
	$(IVERILOG) -g2012 -Wall -s tb_lab4_board -o build/board $(ALL_CORES) $(BUS_RTL) $(BOARD_RTL) tb/tb_lab4_board.sv
	$(VVP) build/board

figures: test-top
	mkdir -p report/figures
	$(WAVE) report/figures/wave_bus_rw.svg 35 180 \
		tb_top.clk \
		tb_top.bus_valid=valid \
		tb_top.bus_write=write \
		tb_top.bus_addr=addr \
		tb_top.bus_wdata=wdata \
		tb_top.bus_rdata=rdata \
		tb_top.s1_valid=s1_valid \
		tb_top.resp_valid \
		tb_top.resp_rdata
	$(WAVE) report/figures/wave_concurrent.svg 570 1280 \
		tb_top.bus_valid=valid \
		tb_top.bus_write=write \
		tb_top.bus_addr=addr \
		tb_top.s0_valid=s0_valid \
		tb_top.s1_valid=s1_valid \
		tb_top.s2_valid=s2_valid \
		tb_top.bus_rdata=rdata

report:
	$(TYPST) compile --root . report/main.typ report/ЛР4_Тимошкин_РВ.pdf

fpga:
	cd quartus && $(QUARTUS_SH) --flow compile lab4 && quartus_cpf -c output_files/lab4.sof output_files/lab4.rbf
