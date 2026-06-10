// =============================================================================
// pcm5102a_model.v
// Behavioural model of the PCM5102A I2S DAC.
// Used in simulation to verify correct I2S framing without real hardware.
//
// Captures BCLK, LRCLK, SDATA and reassembles 16-bit left/right samples.
// Prints decoded sample values to the simulation console.
// Asserts protocol_error if any framing violation is detected.
// =============================================================================
`timescale 1ns / 1ps

module pcm5102a_model (
    input wire bclk,
    input wire lrclk,
    input wire sdata,
    output reg protocol_error
);

    reg  [15:0] shift_reg  = 0;
    reg  [4:0]  bit_cnt    = 0;
    reg         lrclk_prev = 0;
    integer     frame_cnt  = 0;

    protocol_error = 0;

    // sample on rising BCLK edge (I2S: data changes on falling, sampled on rising)
    always @(posedge bclk) begin
        shift_reg  <= {shift_reg[14:0], sdata};
        bit_cnt    <= bit_cnt + 1;
        lrclk_prev <= lrclk;

        // LRCLK should not toggle mid-frame
        if (lrclk !== lrclk_prev && bit_cnt !== 0 && bit_cnt !== 16) begin
            $display("[DAC MODEL] protocol_error: LRCLK changed mid-frame at bit %0d",
                     bit_cnt);
            protocol_error <= 1;
        end

        // at bit 15 (end of left channel) capture left sample
        if (bit_cnt == 15 && lrclk == 0) begin
            $display("[DAC MODEL] frame %0d  LEFT  = 0x%04X (%0d)",
                     frame_cnt, shift_reg, $signed(shift_reg));
        end

        // at bit 31 (end of right channel) capture right sample
        if (bit_cnt == 31) begin
            $display("[DAC MODEL] frame %0d  RIGHT = 0x%04X (%0d)",
                     frame_cnt, shift_reg, $signed(shift_reg));
            bit_cnt   <= 0;
            frame_cnt <= frame_cnt + 1;
        end
    end

endmodule
