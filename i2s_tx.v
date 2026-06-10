// =============================================================================
// i2s_tx.v
// I2S transmitter: serialises 16-bit PCM samples to a DAC (PCM5102A).
//
// I2S protocol (Philips standard):
//   BCLK  : 64 * fs = 2.8224 MHz  (bit clock)
//   LRCLK : fs = 44.1 kHz         (word select; LOW=left, HIGH=right)
//   SDATA : MSB-first, bit changes on falling BCLK edge, sampled on rising
//
// This module operates entirely in the audio_clk domain (22.5792 MHz).
// The sample_tick input (one pulse per 44.1 kHz period) tells the module
// when to load the next sample from the FIFO.
//
// Mono output: the same sample is sent on both left and right channels.
// Extending to stereo requires a second FIFO channel or interleaved
// L/R sample packing -- noted in docs/future_work.md.
//
// BCLK generation:
//   22.5792 MHz / 8 = 2.8224 MHz (BCLK)
//   Each BCLK half-period = 4 audio_clk cycles.
// =============================================================================

`timescale 1ns / 1ps

module i2s_tx (
    input  wire        audio_clk,
    input  wire        rst,
    input  wire        sample_tick,
    input  wire [15:0] fifo_data,
    input  wire        fifo_empty,
    output reg         fifo_rd_en,
    output reg         bclk,
    output reg         lrclk,
    output reg         sdata
);

    // BCLK divider: audio_clk / 8 = BCLK
    // BCLK period = 8 audio_clk cycles; toggle every 4
    localparam BCLK_DIV = 4;
    reg [2:0]  bclk_cnt;
    wire       bclk_fall = (bclk_cnt == BCLK_DIV - 1);
    wire       bclk_rise = (bclk_cnt == BCLK_DIV*2 - 1) || (bclk_cnt == 0 && bclk);

    // Bit counter: 32 bits per LRCLK frame (16 left + 16 right)
    reg [4:0]  bit_cnt;    // 0..31
    reg [15:0] shift_reg;
    reg [15:0] sample_latch;
    reg        load_pending;

    // -------------------------------------------------------------------------
    // BCLK generation
    // -------------------------------------------------------------------------
    always @(posedge audio_clk or posedge rst) begin
        if (rst) begin
            bclk_cnt <= 0;
            bclk     <= 0;
        end else begin
            if (bclk_cnt == BCLK_DIV - 1) begin
                bclk_cnt <= 0;
                bclk     <= ~bclk;
            end else begin
                bclk_cnt <= bclk_cnt + 1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Sample latch and FIFO read
    // -------------------------------------------------------------------------
    always @(posedge audio_clk or posedge rst) begin
        if (rst) begin
            sample_latch <= 16'h0000;
            fifo_rd_en   <= 0;
            load_pending <= 0;
        end else begin
            fifo_rd_en <= 0;

            if (sample_tick && !fifo_empty) begin
                fifo_rd_en   <= 1;
                load_pending <= 1;
            end

            // latch data one cycle after rd_en (FIFO output registered)
            if (load_pending) begin
                sample_latch <= fifo_data;
                load_pending <= 0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Serialiser: shift out MSB-first on falling BCLK
    // LRCLK toggles every 16 BCLK edges (one channel per half-frame)
    // -------------------------------------------------------------------------
    always @(posedge audio_clk or posedge rst) begin
        if (rst) begin
            bit_cnt   <= 0;
            lrclk     <= 0;
            sdata     <= 0;
            shift_reg <= 0;
        end else begin
            // act on falling BCLK edge
            if (bclk_fall) begin
                if (bit_cnt == 0) begin
                    // start of new frame: load shift register
                    shift_reg <= sample_latch;
                    lrclk     <= 0;      // left channel
                    sdata     <= sample_latch[15];
                end else if (bit_cnt == 16) begin
                    // right channel (same sample -- mono)
                    shift_reg <= sample_latch;
                    lrclk     <= 1;
                    sdata     <= sample_latch[15];
                end else begin
                    shift_reg <= {shift_reg[14:0], 1'b0};
                    sdata     <= shift_reg[15];
                end

                bit_cnt <= (bit_cnt == 31) ? 5'd0 : bit_cnt + 1;
            end
        end
    end

endmodule
