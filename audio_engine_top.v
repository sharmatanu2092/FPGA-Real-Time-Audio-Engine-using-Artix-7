// =============================================================================
// audio_engine_top.v
// Top-level module: FPGA Real-Time Audio Playback Engine
// Target : Xilinx Artix-7 XC7A35T (Basys3 / Nexys A7)
// Author : Tanu Sharma
// Email  : sharma.tanu2092@gmail.com
// LinkedIn: https://www.linkedin.com/in/sharmatanu20/
//
// Description:
//   Instantiates and wires all subsystems:
//     - clk_gen        : MMCM-based PLL generating 22.5792 MHz audio clock
//     - clock_divider  : sample-tick generator (44.1 kHz) from audio clock
//     - audio_rom      : 16-bit PCM samples preloaded at synthesis
//     - controller_fsm : Play/Pause/Reset sequencer, ROM address counter
//     - dc_fifo        : dual-clock FIFO crossing sys_clk -> audio_clk domain
//     - i2s_tx         : serialiser driving PCM5102A DAC
//
//   CDC strategy:
//     All data crosses the clock domain boundary exactly once, inside dc_fifo.
//     No other signals cross domains. Control signals (pause, reset) are
//     synchronised before use in the audio domain via two-flop synchronisers
//     inside controller_fsm.
// =============================================================================

`timescale 1ns / 1ps

module audio_engine_top (
    input  wire sys_clk,       // 100 MHz board oscillator
    input  wire sys_rst_n,     // active-low reset (btnC on Basys3)
    input  wire btn_pause,     // pause toggle (btnU)
    input  wire btn_reset,     // playback reset (btnD)

    // I2S DAC interface
    output wire i2s_bclk,
    output wire i2s_lrclk,
    output wire i2s_sdata,
    output wire i2s_mclk,      // 256*fs = 11.2896 MHz (optional)

    // Status LEDs
    output wire led_playing,
    output wire led_paused,
    output wire led_underrun
);

    // -------------------------------------------------------------------------
    // Clocks
    // -------------------------------------------------------------------------
    wire audio_clk;      // 22.5792 MHz from MMCM
    wire pll_locked;
    wire sys_rst = ~sys_rst_n | ~pll_locked;

    clk_gen u_clk_gen (
        .clk_in     (sys_clk),
        .reset      (~sys_rst_n),
        .clk_audio  (audio_clk),
        .clk_mclk   (i2s_mclk),
        .locked     (pll_locked)
    );

    // -------------------------------------------------------------------------
    // Sample tick: 44.1 kHz pulse in audio_clk domain
    // -------------------------------------------------------------------------
    wire sample_tick;

    clock_divider #(
        .CLK_FREQ_HZ   (22579200),
        .SAMPLE_RATE_HZ(44100)
    ) u_clkdiv (
        .clk        (audio_clk),
        .rst        (sys_rst),
        .sample_tick(sample_tick)
    );

    // -------------------------------------------------------------------------
    // ROM -- 16-bit PCM samples, 16384 entries (~0.37 s at 44.1 kHz)
    // -------------------------------------------------------------------------
    wire [13:0] rom_addr;
    wire [15:0] rom_data;

    audio_rom u_rom (
        .clk    (sys_clk),
        .addr   (rom_addr),
        .data   (rom_data)
    );

    // -------------------------------------------------------------------------
    // Controller FSM (sys_clk domain)
    // -------------------------------------------------------------------------
    wire        fifo_wr_en;
    wire [15:0] fifo_wr_data;
    wire        fifo_full;
    wire        fsm_playing;
    wire        fsm_paused;

    controller_fsm u_fsm (
        .clk         (sys_clk),
        .rst         (sys_rst),
        .btn_pause   (btn_pause),
        .btn_reset   (btn_reset),
        .fifo_full   (fifo_full),
        .rom_data    (rom_data),
        .rom_addr    (rom_addr),
        .fifo_wr_en  (fifo_wr_en),
        .fifo_wr_data(fifo_wr_data),
        .led_playing (fsm_playing),
        .led_paused  (fsm_paused)
    );

    assign led_playing = fsm_playing;
    assign led_paused  = fsm_paused;

    // -------------------------------------------------------------------------
    // Dual-clock FIFO (sys_clk write / audio_clk read)
    // -------------------------------------------------------------------------
    wire        fifo_rd_en;
    wire [15:0] fifo_rd_data;
    wire        fifo_empty;

    dc_fifo #(
        .DATA_WIDTH(16),
        .ADDR_WIDTH(4)   // depth = 2^4 = 16 words
    ) u_fifo (
        .wr_clk  (sys_clk),
        .wr_rst  (sys_rst),
        .wr_en   (fifo_wr_en),
        .wr_data (fifo_wr_data),
        .full    (fifo_full),

        .rd_clk  (audio_clk),
        .rd_rst  (sys_rst),
        .rd_en   (fifo_rd_en),
        .rd_data (fifo_rd_data),
        .empty   (fifo_empty)
    );

    assign led_underrun = fifo_empty & fsm_playing;

    // -------------------------------------------------------------------------
    // I2S Transmitter (audio_clk domain)
    // -------------------------------------------------------------------------
    i2s_tx u_i2s (
        .audio_clk  (audio_clk),
        .rst        (sys_rst),
        .sample_tick(sample_tick),
        .fifo_data  (fifo_rd_data),
        .fifo_empty (fifo_empty),
        .fifo_rd_en (fifo_rd_en),
        .bclk       (i2s_bclk),
        .lrclk      (i2s_lrclk),
        .sdata      (i2s_sdata)
    );

endmodule
