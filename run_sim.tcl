# =============================================================================
# run_sim.tcl
# Run a named testbench in Vivado batch simulation.
#
# Usage:
#   vivado -mode batch -source scripts/run_sim.tcl \
#          -tclargs tb_audio_engine_top
#
# Supported testbenches:
#   tb_audio_engine_top
#   tb_dc_fifo
#   tb_i2s_tx
#   tb_clock_divider
#   tb_controller_fsm
# =============================================================================

set TB [lindex $argv 0]
if {$TB eq ""} { set TB "tb_audio_engine_top" }

set PART "xc7a35tcpg236-1"

create_project -in_memory -part $PART

# RTL sources
foreach f [list \
    rtl/top/audio_engine_top.v  \
    rtl/pll/clk_gen.v           \
    rtl/clock/clock_divider.v   \
    rtl/memory/audio_rom.v      \
    rtl/fsm/controller_fsm.v    \
    rtl/fifo/dc_fifo.v          \
    rtl/dac/i2s_tx.v            \
] { read_verilog $f }

# Simulation models
foreach f [glob -nocomplain sim/models/*.v] { read_verilog $f }

# Testbench
read_verilog sim/tb/${TB}.v

set_property top $TB [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]

# Enable `define SIMULATION so clk_gen bypasses MMCM
set_property verilog_define "SIMULATION=1" [get_filesets sim_1]

launch_simulation -simset sim_1 -mode behavioral

run 20ms

close_sim
puts "=== Simulation $TB complete ==="
