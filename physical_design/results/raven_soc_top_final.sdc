###############################################################################
# Created by write_sdc
###############################################################################
current_design raven_soc_top
###############################################################################
# Timing Constraints
###############################################################################
create_clock -name core_clock -period 25.0000 [get_ports {clk}]
set_propagated_clock [get_clocks {core_clock}]
create_clock -name vclk_core_clock -period 25.0000 
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {fetch_en}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[0]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[1]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[2]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[3]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[4]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[5]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[6]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[7]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_addr[8]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_sel}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[0]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[10]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[11]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[12]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[13]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[14]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[15]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[16]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[17]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[18]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[19]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[1]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[20]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[21]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[22]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[23]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[24]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[25]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[26]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[27]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[28]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[29]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[2]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[30]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[31]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[3]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[4]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[5]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[6]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[7]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[8]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_wdata[9]}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {prog_we}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {rst_n}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {acc_busy_o}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[0]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[1]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[2]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[3]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[4]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[5]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[6]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {gpio_o[7]}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {irq_o}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {test_done_o}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core_clock}] -add_delay [get_ports {test_pass_o}]
set_false_path\
    -from [list [get_ports {fetch_en}]\
           [get_ports {rst_n}]]
###############################################################################
# Environment
###############################################################################
###############################################################################
# Design Rules
###############################################################################
