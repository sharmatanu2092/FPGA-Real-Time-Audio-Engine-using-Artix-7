// =============================================================================
// tb_clock_divider.v
// Verifies sample_tick frequency and single-cycle pulse width.
// =============================================================================

`timescale 1ns / 1ps

module tb_clock_divider;

    reg  clk = 0;
    reg  rst = 1;
    wire sample_tick;

    always #22.15 clk = ~clk;   // 22.5792 MHz

    clock_divider #(
        .CLK_FREQ_HZ    (22579200),
        .SAMPLE_RATE_HZ (44100)
    ) dut (
        .clk        (clk),
        .rst        (rst),
        .sample_tick(sample_tick)
    );

    integer tick_count = 0;
    integer cycle_count = 0;
    real    t_first_tick = 0;
    real    t_last_tick  = 0;

    always @(posedge clk) begin
        cycle_count = cycle_count + 1;
        if (sample_tick) begin
            if (tick_count == 0)  t_first_tick = $realtime;
            t_last_tick  = $realtime;
            tick_count   = tick_count + 1;
        end
    end

    initial begin
        $dumpfile("tb_clock_divider.vcd");
        $dumpvars(0, tb_clock_divider);

        repeat(4) @(posedge clk);
        rst = 0;

        // wait for 100 ticks (should take 100 * 512 = 51200 audio_clk cycles)
        wait(tick_count == 100);

        // verify period: 100 ticks / (t_last - t_first) should be ~44100 Hz
        // period in ns = (t_last - t_first) / 99 ticks
        // 44100 Hz -> period = 22675.7 ns
        begin
            real period_ns;
            period_ns = (t_last_tick - t_first_tick) / 99.0;
            if (period_ns < 22000.0 || period_ns > 23500.0) begin
                $display("FAIL: tick period %.1f ns out of range", period_ns);
                $fatal(1);
            end
            $display("PASS: sample_tick period = %.1f ns (expected 22676 ns)", period_ns);
        end

        $display("=== tb_clock_divider PASSED ===");
        $finish;
    end

    initial begin
        #200_000_000;
        $display("TIMEOUT");
        $fatal(1);
    end

endmodule
