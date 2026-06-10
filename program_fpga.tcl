# =============================================================================
# program_fpga.tcl
# Program the Artix-7 over JTAG using Vivado Hardware Manager.
#
# Usage:
#   vivado -mode batch -source scripts/program_fpga.tcl \
#          -tclargs build/audio_engine_top.bit
# =============================================================================

set BITFILE [lindex $argv 0]
if {$BITFILE eq ""} { set BITFILE "build/audio_engine_top.bit" }

if {![file exists $BITFILE]} {
    puts "ERROR: bitfile not found: $BITFILE"
    puts "Run scripts/vivado_build.tcl first."
    exit 1
}

open_hw_manager
connect_hw_server -allow_non_jtag

# auto-detect connected device
open_hw_target

set device [lindex [get_hw_devices] 0]
current_hw_device $device
refresh_hw_device $device

set_property PROGRAM.FILE $BITFILE [get_hw_devices $device]
program_hw_devices [get_hw_devices $device]
refresh_hw_device  [get_hw_devices $device]

puts "=== Programmed $BITFILE to [get_property NAME $device] ==="
close_hw_manager
