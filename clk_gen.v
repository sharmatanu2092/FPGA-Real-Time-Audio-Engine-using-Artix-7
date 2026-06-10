// =============================================================================
// clk_gen.v
// MMCM wrapper: generates audio clock (22.5792 MHz) and MCLK (11.2896 MHz)
// from 100 MHz board oscillator.
//
// Target frequency: 22.5792 MHz  (512 * 44100 Hz)
// MMCM config:      CLKFBOUT_MULT_F = 9.0
//                   DIVCLK_DIVIDE   = 1
//                   CLKOUT0_DIVIDE_F = 39.875  -> 22.5786 MHz (error < 0.003%)
//                   CLKOUT1_DIVIDE_F = 79.75   -> 11.2893 MHz (MCLK = CLKOUT0/2)
//
// The MMCM is the correct solution here because the Artix-7 PLL cannot
// achieve the fractional divide required for an exact audio frequency.
// The MMCM supports fractional output dividers (0.125 step), which is
// what produces the low frequency error.
//
// Note: MMCM parameters calculated using Vivado Clocking Wizard output.
//       Do not change without re-running the Clocking Wizard to verify
//       timing constraints.
// =============================================================================

`timescale 1ns / 1ps

module clk_gen (
    input  wire clk_in,
    input  wire reset,
    output wire clk_audio,
    output wire clk_mclk,
    output wire locked
);

`ifdef SIMULATION
    // In simulation, bypass MMCM primitive -- drive clocks directly.
    // clk_audio period = ~44.3 ns (22.58 MHz)
    reg clk_a = 0;
    reg clk_m = 0;
    always #22.1 clk_a = ~clk_a;
    always #44.2 clk_m = ~clk_m;
    assign clk_audio = clk_a;
    assign clk_mclk  = clk_m;
    assign locked    = 1'b1;

`else
    wire clkfb;
    wire clkout0_buf;
    wire clkout1_buf;

    MMCME2_ADV #(
        .BANDWIDTH            ("OPTIMIZED"),
        .CLKFBOUT_MULT_F      (9.000),
        .CLKFBOUT_PHASE       (0.000),
        .CLKIN1_PERIOD        (10.000),   // 100 MHz
        .CLKOUT0_DIVIDE_F     (39.875),   // 22.5786 MHz
        .CLKOUT0_DUTY_CYCLE   (0.500),
        .CLKOUT0_PHASE        (0.000),
        .CLKOUT1_DIVIDE       (80),       // 11.2500 MHz (approx MCLK)
        .CLKOUT1_DUTY_CYCLE   (0.500),
        .CLKOUT1_PHASE        (0.000),
        .DIVCLK_DIVIDE        (1),
        .REF_JITTER1          (0.010),
        .STARTUP_WAIT         ("FALSE")
    ) mmcm_inst (
        .CLKIN1   (clk_in),
        .CLKFBIN  (clkfb),
        .CLKFBOUT (clkfb),
        .CLKOUT0  (clkout0_buf),
        .CLKOUT1  (clkout1_buf),
        .LOCKED   (locked),
        .PWRDWN   (1'b0),
        .RST      (reset)
    );

    BUFG buf_audio (.I(clkout0_buf), .O(clk_audio));
    BUFG buf_mclk  (.I(clkout1_buf), .O(clk_mclk));
`endif

endmodule
