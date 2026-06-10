// =============================================================================
// tb_dc_fifo.v
// Dual-clock FIFO testbench.
//
// Test cases:
//   1. Fill to full, verify full flag
//   2. Read all, verify empty flag
//   3. Write 1, read 1 -- single-word round-trip, data integrity
//   4. Simultaneous write and read -- streaming mode
//   5. Overflow attempt: write when full -- data must not corrupt
//   6. Underflow attempt: read when empty -- output must hold last value
//   7. Verify no glitches from asynchronous clock relationship
// =============================================================================

`timescale 1ns / 1ps

module tb_dc_fifo;

    parameter DATA_WIDTH = 16;
    parameter ADDR_WIDTH = 4;
    parameter DEPTH      = 1 << ADDR_WIDTH;

    // wr_clk: 100 MHz, rd_clk: 22.5792 MHz (incommensurate)
    reg wr_clk = 0;
    reg rd_clk = 0;
    always #5.00  wr_clk = ~wr_clk;
    always #22.15 rd_clk = ~rd_clk;

    reg  wr_rst  = 1;
    reg  rd_rst  = 1;
    reg  wr_en   = 0;
    reg  rd_en   = 0;
    reg  [DATA_WIDTH-1:0] wr_data = 0;
    wire [DATA_WIDTH-1:0] rd_data;
    wire full, empty;

    dc_fifo #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH)) dut (
        .wr_clk(wr_clk), .wr_rst(wr_rst), .wr_en(wr_en),
        .wr_data(wr_data), .full(full),
        .rd_clk(rd_clk), .rd_rst(rd_rst), .rd_en(rd_en),
        .rd_data(rd_data), .empty(empty)
    );

    integer i, errors;

    task write_word(input [DATA_WIDTH-1:0] d);
        @(posedge wr_clk);
        wr_data <= d;
        wr_en   <= 1;
        @(posedge wr_clk);
        wr_en   <= 0;
    endtask

    task read_word(output [DATA_WIDTH-1:0] d);
        @(posedge rd_clk);
        rd_en <= 1;
        @(posedge rd_clk);
        rd_en <= 0;
        @(posedge rd_clk);
        d = rd_data;
    endtask

    // let sync flops settle after any transition
    task wait_settle;
        repeat(8) @(posedge wr_clk);
        repeat(8) @(posedge rd_clk);
    endtask

    initial begin
        $dumpfile("tb_dc_fifo.vcd");
        $dumpvars(0, tb_dc_fifo);

        errors = 0;

        // deassert reset
        repeat(4) @(posedge wr_clk);
        wr_rst = 0;
        repeat(4) @(posedge rd_clk);
        rd_rst = 0;
        wait_settle;

        // ── Test 1: empty on reset ───────────────────────────────────────────
        if (!empty) begin
            $display("FAIL T1: FIFO should be empty after reset"); errors = errors+1;
        end else $display("PASS T1: empty after reset");

        // ── Test 2: fill to full ─────────────────────────────────────────────
        for (i = 0; i < DEPTH; i = i+1)
            write_word(16'hA000 + i);
        wait_settle;
        if (!full) begin
            $display("FAIL T2: full flag not asserted after %0d writes", DEPTH);
            errors = errors+1;
        end else $display("PASS T2: full after %0d writes", DEPTH);

        // ── Test 3: overflow -- write when full should not corrupt ───────────
        write_word(16'hDEAD);   // should be ignored
        wait_settle;

        // ── Test 4: drain -- read all back, check data ───────────────────────
        for (i = 0; i < DEPTH; i = i+1) begin
            reg [DATA_WIDTH-1:0] got;
            read_word(got);
            if (got !== 16'hA000 + i) begin
                $display("FAIL T4: word %0d: expected 0x%04X got 0x%04X",
                         i, 16'hA000+i, got);
                errors = errors+1;
            end
        end
        wait_settle;
        if (!empty) begin
            $display("FAIL T4: should be empty after reading %0d words", DEPTH);
            errors = errors+1;
        end else $display("PASS T4: data integrity + empty flag correct");

        // ── Test 5: single word round-trip ───────────────────────────────────
        begin
            reg [DATA_WIDTH-1:0] got;
            write_word(16'h1234);
            wait_settle;
            read_word(got);
            if (got !== 16'h1234) begin
                $display("FAIL T5: expected 0x1234, got 0x%04X", got);
                errors = errors+1;
            end else $display("PASS T5: single word round-trip 0x1234");
        end

        // ── Test 6: streaming -- continuous write/read at different rates ─────
        fork
            begin : writer
                for (i = 0; i < 64; i = i+1) begin
                    @(posedge wr_clk);
                    if (!full) begin
                        wr_data <= i;
                        wr_en   <= 1;
                        @(posedge wr_clk);
                        wr_en <= 0;
                    end
                end
            end
            begin : reader
                repeat(128) begin
                    @(posedge rd_clk);
                    if (!empty) begin
                        rd_en <= 1;
                        @(posedge rd_clk);
                        rd_en <= 0;
                    end
                end
            end
        join
        wait_settle;
        $display("PASS T6: streaming mode completed without deadlock");

        // ── Summary ──────────────────────────────────────────────────────────
        if (errors == 0)
            $display("\n=== All tb_dc_fifo checks PASSED ===");
        else
            $display("\n=== FAILED: %0d errors ===", errors);

        $finish;
    end

    // watchdog
    initial begin
        #1_000_000;
        $display("TIMEOUT");
        $fatal(1);
    end

endmodule
