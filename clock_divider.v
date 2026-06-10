// =============================================================================
// clock_divider.v
// Generates a single-cycle pulse (sample_tick) at the audio sample rate.
//
// clk_freq_hz / sample_rate_hz must be an integer for exact rate.
// 22579200 / 44100 = 512 exactly. No accumulator error.
//
// The tick pulse is used by i2s_tx to know when to load the next sample
// from the FIFO. It is not used to gate any clock -- all logic is clocked
// by audio_clk continuously.
// =============================================================================

`timescale 1ns / 1ps

module clock_divider #(
    parameter CLK_FREQ_HZ    = 22579200,
    parameter SAMPLE_RATE_HZ = 44100
)(
    input  wire clk,
    input  wire rst,
    output reg  sample_tick
);

    localparam integer DIVIDER = CLK_FREQ_HZ / SAMPLE_RATE_HZ;  // 512
    localparam integer CNT_W   = $clog2(DIVIDER);

    reg [CNT_W-1:0] count;

    // synthesis-time check
    initial begin
        if (CLK_FREQ_HZ % SAMPLE_RATE_HZ != 0) begin
            $display("ERROR: CLK_FREQ_HZ (%0d) is not divisible by SAMPLE_RATE_HZ (%0d)",
                     CLK_FREQ_HZ, SAMPLE_RATE_HZ);
            $fatal(1, "clock_divider: non-integer divider");
        end
    end

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            count       <= 0;
            sample_tick <= 0;
        end else begin
            sample_tick <= 0;
            if (count == DIVIDER - 1) begin
                count       <= 0;
                sample_tick <= 1;
            end else begin
                count <= count + 1;
            end
        end
    end

endmodule
