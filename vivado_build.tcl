# =============================================================================
# vivado_build.tcl
# Non-interactive Vivado build: synthesis + implementation + bitstream
#
# Usage (from repo root):
#   vivado -mode batch -source scripts/vivado_build.tcl
#
# Outputs:
#   build/audio_engine_top.bit   -- bitstream for programming
#   build/utilisation.rpt        -- resource utilisation report
#   build/timing.rpt             -- timing closure report
# =============================================================================

set PART    "xc7a35tcpg236-1"
set TOP     "audio_engine_top"
set OUTDIR  "./build"

file mkdir $OUTDIR

# ── Create in-memory project ────────────────────────────────────────────────
create_project -in_memory -part $PART

# ── Add RTL sources ─────────────────────────────────────────────────────────
set rtl_files [list \
    rtl/top/audio_engine_top.v    \
    rtl/pll/clk_gen.v             \
    rtl/clock/clock_divider.v     \
    rtl/memory/audio_rom.v        \
    rtl/fsm/controller_fsm.v      \
    rtl/fifo/dc_fifo.v            \
    rtl/dac/i2s_tx.v              \
]

foreach f $rtl_files {
    read_verilog $f
}

# ── Constraints ──────────────────────────────────────────────────────────────
read_xdc constraints/audio_engine_top.xdc

# ── Synthesis ────────────────────────────────────────────────────────────────
synth_design -top $TOP -part $PART \
             -flatten_hierarchy rebuilt \
             -directive PerformanceOptimized

write_checkpoint -force $OUTDIR/post_synth.dcp
report_utilization -file $OUTDIR/utilisation_synth.rpt

# ── Implementation ───────────────────────────────────────────────────────────
opt_design
place_design   -directive Explore
phys_opt_design
route_design   -directive Explore

write_checkpoint -force $OUTDIR/post_route.dcp

# ── Reports ──────────────────────────────────────────────────────────────────
report_utilization      -file $OUTDIR/utilisation.rpt
report_timing_summary   -file $OUTDIR/timing.rpt \
                         -max_paths 10 -warn_on_violation
report_clock_interaction -file $OUTDIR/clock_interaction.rpt

# Check timing closure
set tns [get_property STATS.TNS [get_runs impl_1]]
if {[llength $tns] > 0 && $tns < 0} {
    puts "WARNING: Negative TNS = $tns ns. Review timing.rpt before programming."
}

# ── Bitstream ────────────────────────────────────────────────────────────────
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
write_bitstream -force $OUTDIR/${TOP}.bit

puts "=== Build complete: $OUTDIR/${TOP}.bit ==="
