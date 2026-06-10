# =============================================================================
# audio_engine_top.xdc
# Timing and pin constraints for Basys3 (XC7A35T-1CPG236C)
# Author: Tanu Sharma
# =============================================================================

# ------------------------------------------------------------------------------
# Primary clock
# ------------------------------------------------------------------------------
create_clock -period 10.000 -name sys_clk [get_ports sys_clk]
set_property PACKAGE_PIN W5  [get_ports sys_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk]

# ------------------------------------------------------------------------------
# Reset and buttons
# ------------------------------------------------------------------------------
set_property PACKAGE_PIN U18 [get_ports sys_rst_n]
set_property PACKAGE_PIN T18 [get_ports btn_pause]
set_property PACKAGE_PIN U17 [get_ports btn_reset]

set_property IOSTANDARD LVCMOS33 [get_ports sys_rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports btn_pause]
set_property IOSTANDARD LVCMOS33 [get_ports btn_reset]

# ------------------------------------------------------------------------------
# I2S DAC interface (JA PMOD header)
# PCM5102A connections:
#   JA1 = BCK  (BCLK)
#   JA2 = LCK  (LRCLK)
#   JA3 = DIN  (SDATA)
#   JA4 = SCK  (MCLK, optional)
# ------------------------------------------------------------------------------
set_property PACKAGE_PIN J1 [get_ports i2s_bclk]
set_property PACKAGE_PIN L2 [get_ports i2s_lrclk]
set_property PACKAGE_PIN J2 [get_ports i2s_sdata]
set_property PACKAGE_PIN G2 [get_ports i2s_mclk]

set_property IOSTANDARD LVCMOS33 [get_ports i2s_bclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_lrclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_sdata]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_mclk]

# I2S output timing: data valid before rising BCLK edge
set_output_delay -clock [get_clocks -of_objects [get_nets audio_clk]] \
                 -max  5.0 [get_ports {i2s_sdata i2s_lrclk}]
set_output_delay -clock [get_clocks -of_objects [get_nets audio_clk]] \
                 -min -2.0 [get_ports {i2s_sdata i2s_lrclk}]

# ------------------------------------------------------------------------------
# Status LEDs
# ------------------------------------------------------------------------------
set_property PACKAGE_PIN U16 [get_ports led_playing]
set_property PACKAGE_PIN E19 [get_ports led_paused]
set_property PACKAGE_PIN U19 [get_ports led_underrun]

set_property IOSTANDARD LVCMOS33 [get_ports led_playing]
set_property IOSTANDARD LVCMOS33 [get_ports led_paused]
set_property IOSTANDARD LVCMOS33 [get_ports led_underrun]

# ------------------------------------------------------------------------------
# CDC constraints
# The only CDC path is through dc_fifo's gray-code pointer synchronisers.
# These are correctly handled by the two-flop synchroniser inside dc_fifo.
# Mark as false paths for timing analysis -- the gray-code guarantee makes
# multi-bit metastability impossible by construction.
# ------------------------------------------------------------------------------
set_false_path -from [get_cells -hierarchical -filter {NAME =~ "*u_fifo/wr_ptr_bin*"}] \
               -to   [get_cells -hierarchical -filter {NAME =~ "*u_fifo/wr_ptr_sync1*"}]

set_false_path -from [get_cells -hierarchical -filter {NAME =~ "*u_fifo/rd_ptr_bin*"}] \
               -to   [get_cells -hierarchical -filter {NAME =~ "*u_fifo/rd_ptr_sync1*"}]

# ------------------------------------------------------------------------------
# Configuration
# ------------------------------------------------------------------------------
set_property CONFIG_VOLTAGE    3.3 [current_design]
set_property CFGBVS            VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
