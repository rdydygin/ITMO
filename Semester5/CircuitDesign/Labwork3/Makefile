IVERILOG ?= iverilog
VVP ?= vvp
PYTHON ?= python3
TYPST ?= typst
QUARTUS_SH ?= quartus_sh

ARITHMETIC = rtl/mul_pipeline.v rtl/sqrt_pipeline.v rtl/add_pipeline.v
CORE = rtl/function_pipeline.v $(ARITHMETIC)
LAB2_REF = ../Labwork2/rtl/function_multicycle.v ../Labwork2/rtl/mul_multicycle.v \
           ../Labwork2/rtl/sqrt_multicycle.v ../Labwork2/rtl/add_multicycle.v
BOARD = rtl/lab3_board.v rtl/seg7_controller.v rtl/button_debouncer.v
WAVE = $(PYTHON) report/vcd_wave.py build/function_pipeline.vcd

.PHONY: test test-arithmetic test-function test-board figures report fpga
test: test-arithmetic test-function test-board

build:
	mkdir -p build

test-arithmetic: | build
	$(IVERILOG) -g2012 -Wall -s tb_arithmetic_pipeline -o build/arithmetic $(ARITHMETIC) tb/tb_arithmetic_pipeline.v
	$(VVP) build/arithmetic

test-function: | build
	$(IVERILOG) -g2012 -Wall -s tb_function_pipeline -o build/function $(CORE) $(LAB2_REF) tb/tb_function_pipeline.v
	$(VVP) build/function

test-board: | build
	$(IVERILOG) -g2012 -Wall -s tb_lab3_board -o build/board $(CORE) $(BOARD) tb/tb_lab3_board.v
	$(VVP) build/board

figures: test-function
	mkdir -p report/figures
	$(WAVE) report/figures/wave_pipeline_fill.svg 0 470 \
		tb_function_pipeline.valid_in \
		tb_function_pipeline.a_low=a[7:0] \
		tb_function_pipeline.b_low=b[7:0] \
		tb_function_pipeline.dut.root_valid=root_valid \
		tb_function_pipeline.dut.sq_valid=sq_valid \
		tb_function_pipeline.dut.cube_valid=cube_valid \
		tb_function_pipeline.valid_out \
		tb_function_pipeline.y_low=y[7:0]
	$(WAVE) report/figures/wave_pipeline_stream.svg 340 460 \
		tb_function_pipeline.clk \
		tb_function_pipeline.valid_out \
		tb_function_pipeline.y_low12=y[11:0]
	$(WAVE) report/figures/wave_pipeline_gaps.svg 450 660 \
		tb_function_pipeline.valid_out \
		tb_function_pipeline.y_low=y[7:0]

report:
	$(TYPST) compile --root . report/main.typ report/ЛР3_Тимошкин_РВ.pdf

fpga:
	cd quartus && $(QUARTUS_SH) --flow compile lab3 && quartus_cpf -c output_files/lab3.sof output_files/lab3.rbf
