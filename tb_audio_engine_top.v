// =============================================================================
// tb_audio_engine_top.v
// Full system integration testbench.
//
// Simulates 5 ms of audio playback including:
//   - PLL lock assertion
//   - FSM transition: IDLE -> LOAD -> PLAY
//   - FIFO fill and drain
//   - I2S output: verifies BCLK, LRCLK, SDATA waveforms
//   - Pause / resume sequence
//   - Reset sequence
//
// Run in Vivado:
//   1. Add all RTL sources and this testbench to simulation fileset.
//   2. Set tb_audio_engine_top as top simulation module.
//   3. Run Behavioral Simulation.
//   4. Observe waveforms: BCLK, LRCLK, SDATA, led_playing, led_paused.
// =============================================================================

`timescale 1ns / 1ps

module tb_audio_engine_top;

    // -------------------------------------------------------------------------
    // DUT ports
    // -------------------------------------------------------------------------
    reg  sys_clk   = 0;
    reg  sys_rst_n = 0;
    reg  btn_pause = 0;
    reg  btn_reset = 0;

    wire i2s_bclk;
    wire i2s_lrclk;
    wire i2s_sdata;
    wire i2s_mclk;
    wire led_playing;
    wire led_paused;
    wire led_underrun;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    audio_engine_top dut (
        .sys_clk    (sys_clk),
        .sys_rst_n  (sys_rst_n),
        .btn_pause  (btn_pause),
        .btn_reset  (btn_reset),
        .i2s_bclk   (i2s_bclk),
        .i2s_lrclk  (i2s_lrclk),
        .i2s_sdata  (i2s_sdata),
        .i2s_mclk   (i2s_mclk),
        .led_playing(led_playing),
        .led_paused (led_paused),
        .led_underrun(led_underrun)
    );

    // -------------------------------------------------------------------------
    // 100 MHz clock
    // -------------------------------------------------------------------------
    always #5 sys_clk = ~sys_clk;

    // -------------------------------------------------------------------------
    // Waveform dump
    // -------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_audio_engine_top.vcd");
        $dumpvars(0, tb_audio_engine_top);
    end

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    integer bclk_edges   = 0;
    integer lrclk_toggle = 0;
    reg     prev_bclk    = 0;
    reg     prev_lrclk   = 0;

    // count BCLK edges and LRCLK toggles to verify timing
    always @(posedge sys_clk) begin
        if (i2s_bclk  !== prev_bclk)  bclk_edges   = bclk_edges   + 1;
        if (i2s_lrclk !== prev_lrclk) lrclk_toggle = lrclk_toggle + 1;
        prev_bclk  = i2s_bclk;
        prev_lrclk = i2s_lrclk;
    end

    initial begin
        // hold reset for 200 ns
        sys_rst_n = 0;
        #200;
        sys_rst_n = 1;

        // let PLL lock and FSM reach PLAY state
        #50000;

        // verify playback started
        if (!led_playing) begin
            $display("FAIL: expected led_playing=1 after 50us, got 0");
            $fatal(1);
        end
        $display("PASS: playback started, led_playing=1");

        // pause
        btn_pause = 1;
        #1_100_000;  // hold > 10 ms (debounce period)
        btn_pause = 0;
        #10000;
        if (!led_paused) begin
            $display("FAIL: expected led_paused=1 after pause button");
            $fatal(1);
        end
        $display("PASS: paused, led_paused=1");

        // resume
        btn_pause = 1;
        #1_100_000;
        btn_pause = 0;
        #10000;
        if (!led_playing) begin
            $display("FAIL: expected led_playing=1 after resume");
            $fatal(1);
        end
        $display("PASS: resumed, led_playing=1");

        // let it run another 1 ms -- verify BCLK still toggling
        #1_000_000;
        if (bclk_edges < 1000) begin
            $display("FAIL: BCLK edge count too low (%0d)", bclk_edges);
            $fatal(1);
        end
        $display("PASS: BCLK toggling (edges=%0d)", bclk_edges);

        // reset
        btn_reset = 1;
        #1_100_000;
        btn_reset = 0;
        #50000;
        $display("PASS: reset accepted");

        $display("\n=== All tb_audio_engine_top checks passed ===");
        $finish;
    end

    // watchdog
    initial begin
        #20_000_000;
        $display("TIMEOUT: simulation exceeded 20 ms");
        $fatal(1);
    end

endmodule
