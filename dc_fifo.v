// =============================================================================
// dc_fifo.v
// Dual-clock FIFO with gray-code pointer synchronisation.
//
// This module is the core CDC fix described in the project narrative.
// Without it, the original design read ROM data on sys_clk and drove the
// I2S serialiser on audio_clk directly. Sampling data across an uncontrolled
// clock domain boundary caused metastability and glitches (pops/clicks).
//
// Solution:
//   Write side: sys_clk   -- controller_fsm writes samples here
//   Read  side: audio_clk -- i2s_tx reads samples here
//   Pointers are converted to Gray code before crossing the domain so that
//   only one bit changes per increment. A two-flop synchroniser on each
//   pointer guarantees metastability resolution within 2 clock cycles.
//
// Parameters:
//   DATA_WIDTH : word size in bits (16 for 16-bit PCM)
//   ADDR_WIDTH : log2(depth), depth = 2^ADDR_WIDTH
//                4 -> 16-word FIFO (sufficient for latency budget)
//
// Full/empty flags:
//   full  : asserted in wr_clk domain  -- stops FSM writing
//   empty : asserted in rd_clk domain  -- stops I2S TX, triggers underrun LED
// =============================================================================

`timescale 1ns / 1ps

module dc_fifo #(
    parameter DATA_WIDTH = 16,
    parameter ADDR_WIDTH = 4
)(
    // Write port
    input  wire                  wr_clk,
    input  wire                  wr_rst,
    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  full,

    // Read port
    input  wire                  rd_clk,
    input  wire                  rd_rst,
    input  wire                  rd_en,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output wire                  empty
);

    localparam DEPTH = 1 << ADDR_WIDTH;

    // -------------------------------------------------------------------------
    // Storage
    // -------------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // -------------------------------------------------------------------------
    // Write pointer (wr_clk domain) -- one extra bit for full/empty detection
    // -------------------------------------------------------------------------
    reg [ADDR_WIDTH:0] wr_ptr_bin;
    wire[ADDR_WIDTH:0] wr_ptr_gray = wr_ptr_bin ^ (wr_ptr_bin >> 1);

    // -------------------------------------------------------------------------
    // Read pointer (rd_clk domain)
    // -------------------------------------------------------------------------
    reg [ADDR_WIDTH:0] rd_ptr_bin;
    wire[ADDR_WIDTH:0] rd_ptr_gray = rd_ptr_bin ^ (rd_ptr_bin >> 1);

    // -------------------------------------------------------------------------
    // Two-flop synchronisers
    // -------------------------------------------------------------------------
    reg [ADDR_WIDTH:0] wr_ptr_sync1, wr_ptr_sync2;  // wr gray -> rd domain
    reg [ADDR_WIDTH:0] rd_ptr_sync1, rd_ptr_sync2;  // rd gray -> wr domain

    // Sync wr_ptr_gray into rd_clk domain
    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            wr_ptr_sync1 <= 0;
            wr_ptr_sync2 <= 0;
        end else begin
            wr_ptr_sync1 <= wr_ptr_gray;
            wr_ptr_sync2 <= wr_ptr_sync1;
        end
    end

    // Sync rd_ptr_gray into wr_clk domain
    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            rd_ptr_sync1 <= 0;
            rd_ptr_sync2 <= 0;
        end else begin
            rd_ptr_sync1 <= rd_ptr_gray;
            rd_ptr_sync2 <= rd_ptr_sync1;
        end
    end

    // -------------------------------------------------------------------------
    // Write logic
    // -------------------------------------------------------------------------
    assign full = (wr_ptr_gray == {~rd_ptr_sync2[ADDR_WIDTH:ADDR_WIDTH-1],
                                    rd_ptr_sync2[ADDR_WIDTH-2:0]});

    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            wr_ptr_bin <= 0;
        end else if (wr_en && !full) begin
            mem[wr_ptr_bin[ADDR_WIDTH-1:0]] <= wr_data;
            wr_ptr_bin <= wr_ptr_bin + 1;
        end
    end

    // -------------------------------------------------------------------------
    // Read logic
    // -------------------------------------------------------------------------
    assign empty = (rd_ptr_gray == wr_ptr_sync2);

    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            rd_ptr_bin <= 0;
            rd_data    <= 0;
        end else if (rd_en && !empty) begin
            rd_data    <= mem[rd_ptr_bin[ADDR_WIDTH-1:0]];
            rd_ptr_bin <= rd_ptr_bin + 1;
        end
    end

endmodule
