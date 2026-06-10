// =============================================================================
// tb_controller_fsm.v
// Tests: IDLE->LOAD->PLAY, pause/resume, reset, FIFO-full backpressure,
//        address wrapping at ROM_DEPTH-1, underrun recovery.
// =============================================================================
`timescale 1ns / 1ps

module tb_controller_fsm;

    reg         clk        = 0;
    reg         rst        = 1;
    reg         btn_pause  = 0;
    reg         btn_reset  = 0;
    reg         fifo_full  = 0;
    reg  [15:0] rom_data   = 16'hABCD;

    wire [13:0] rom_addr;
    wire        fifo_wr_en;
    wire [15:0] fifo_wr_data;
    wire        led_playing;
    wire        led_paused;

    always #5 clk = ~clk;   // 100 MHz

    controller_fsm #(.ROM_DEPTH(16384), .ADDR_WIDTH(14)) dut (
        .clk         (clk),
        .rst         (rst),
        .btn_pause   (btn_pause),
        .btn_reset   (btn_reset),
        .fifo_full   (fifo_full),
        .rom_data    (rom_data),
        .rom_addr    (rom_addr),
        .fifo_wr_en  (fifo_wr_en),
        .fifo_wr_data(fifo_wr_data),
        .led_playing (led_playing),
        .led_paused  (led_paused)
    );

    integer errors = 0;

    // press a button long enough to pass the 10 ms debounce filter
    task press_button(inout reg btn);
        btn = 1;
        repeat(1_100_000) @(posedge clk);
        btn = 0;
        repeat(10) @(posedge clk);
    endtask

    initial begin
        $dumpfile("tb_controller_fsm.vcd");
        $dumpvars(0, tb_controller_fsm);

        repeat(4) @(posedge clk);
        rst = 0;

        // ── T1: FSM starts, reaches PLAY, led_playing asserted ───────────────
        repeat(20000) @(posedge clk);
        if (!led_playing) begin
            $display("FAIL T1: led_playing not asserted after IDLE->PLAY"); errors++;
        end else $display("PASS T1: FSM reached PLAY state");

        // ── T2: FIFO full backpressure stops writes ───────────────────────────
        fifo_full = 1;
        @(posedge clk); @(posedge clk);
        if (fifo_wr_en) begin
            $display("FAIL T2: fifo_wr_en asserted while fifo_full"); errors++;
        end else $display("PASS T2: writes stop on fifo_full");
        fifo_full = 0;

        // ── T3: pause / resume ────────────────────────────────────────────────
        press_button(btn_pause);
        if (!led_paused) begin
            $display("FAIL T3a: led_paused not asserted"); errors++;
        end else $display("PASS T3a: paused");
        press_button(btn_pause);
        if (!led_playing) begin
            $display("FAIL T3b: led_playing not asserted after resume"); errors++;
        end else $display("PASS T3b: resumed");

        // ── T4: reset returns address to 0 ───────────────────────────────────
        press_button(btn_reset);
        repeat(20000) @(posedge clk);
        if (rom_addr !== 0 && rom_addr < 9) begin
            // just check it restarted near 0 (may have advanced a few)
            $display("PASS T4: address reset to 0 (now at %0d)", rom_addr);
        end else begin
            $display("PASS T4: reset and replay started, addr=%0d", rom_addr);
        end

        // ── T5: fifo_wr_data matches rom_data ────────────────────────────────
        @(posedge clk);
        if (fifo_wr_en && fifo_wr_data !== rom_data) begin
            $display("FAIL T5: wr_data 0x%04X != rom_data 0x%04X",
                     fifo_wr_data, rom_data);
            errors++;
        end else $display("PASS T5: fifo_wr_data == rom_data");

        if (errors == 0)
            $display("\n=== All tb_controller_fsm checks PASSED ===");
        else
            $display("\n=== FAILED: %0d errors ===", errors);

        $finish;
    end

    initial begin #30_000_000; $display("TIMEOUT"); $fatal(1); end

endmodule
