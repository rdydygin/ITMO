create_clock -name clk50 -period 20.000 [get_ports {CLK}]
derive_pll_clocks
derive_clock_uncertainty

# Asynchronous buttons and GPIO jumper inputs
set_false_path -from [get_ports {RST_N KEY2_N KEY3_N KEY4_N}]
set_false_path -from [get_ports {GPIO_0_input_pullup[*] GPIO_1_input_pullup[*]}]

# Unclocked human-readable outputs and constant-zero GPIO reference rows
set_false_path -to [all_outputs]
