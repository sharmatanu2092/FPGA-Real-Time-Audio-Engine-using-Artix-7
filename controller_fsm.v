// =============================================================================
// controller_fsm.v
// Playback controller: manages ROM address sequencing and FIFO writes.
//
// States: IDLE -> LOAD -> PLAY <-> PAUSE -> RESET -> IDLE
//         PLAY -> UNDERRUN -> PLAY  (recovers when FIFO refills)
//
// The FSM runs in sys_clk domain. It reads one 16-bit sample from ROM per
// cycle when the FIFO has space, incrementing the address pointer. When the
// end of ROM is reached the address wraps (looping playback).
//
// btn_pause and btn_reset are debounced inside this module using a simple
// 20-bit counter. No external debounce logic required.
// =============================================================================

`timescale 1ns / 1ps

module controller_fsm #(
    parameter ROM_DEPTH  = 16384,
    parameter ADDR_WIDTH = 14
)(
    input  wire                  clk,
    input  wire                  rst,

    input  wire                  btn_pause,
    input  wire                  btn_reset,
    input  wire                  fifo_full,
    input  wire [15:0]           rom_data,

    output reg  [ADDR_WIDTH-1:0] rom_addr,
    output reg                   fifo_wr_en,
    output reg  [15:0]           fifo_wr_data,
    output reg                   led_playing,
    output reg                   led_paused
);

    // -------------------------------------------------------------------------
    // State encoding
    // -------------------------------------------------------------------------
    localparam S_IDLE     = 3'd0;
    localparam S_LOAD     = 3'd1;
    localparam S_PLAY     = 3'd2;
    localparam S_PAUSE    = 3'd3;
    localparam S_RESET    = 3'd4;
    localparam S_UNDERRUN = 3'd5;

    reg [2:0] state, next_state;

    // -------------------------------------------------------------------------
    // Button debounce (20-bit counter @ 100 MHz = ~10 ms)
    // -------------------------------------------------------------------------
    reg [19:0] db_pause_cnt, db_reset_cnt;
    reg        pause_stable, reset_stable;
    reg        pause_prev,   reset_prev;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            db_pause_cnt <= 0; db_reset_cnt <= 0;
            pause_stable <= 0; reset_stable <= 0;
            pause_prev   <= 0; reset_prev   <= 0;
        end else begin
            // pause debounce
            if (btn_pause != pause_prev) begin
                db_pause_cnt <= 0;
                pause_prev   <= btn_pause;
            end else if (db_pause_cnt < 20'hFFFFF) begin
                db_pause_cnt <= db_pause_cnt + 1;
            end else begin
                pause_stable <= btn_pause;
            end
            // reset debounce
            if (btn_reset != reset_prev) begin
                db_reset_cnt <= 0;
                reset_prev   <= btn_reset;
            end else if (db_reset_cnt < 20'hFFFFF) begin
                db_reset_cnt <= db_reset_cnt + 1;
            end else begin
                reset_stable <= btn_reset;
            end
        end
    end

    // rising edge detect
    reg pause_d, reset_d;
    wire pause_pulse = pause_stable & ~pause_d;
    wire reset_pulse = reset_stable & ~reset_d;

    always @(posedge clk or posedge rst) begin
        if (rst) begin pause_d <= 0; reset_d <= 0; end
        else     begin pause_d <= pause_stable; reset_d <= reset_stable; end
    end

    // -------------------------------------------------------------------------
    // FIFO pre-fill threshold: wait until FIFO has at least 8 words
    // before transitioning LOAD -> PLAY to prevent immediate underrun.
    // -------------------------------------------------------------------------
    reg [3:0] load_count;

    // -------------------------------------------------------------------------
    // State register
    // -------------------------------------------------------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) state <= S_IDLE;
        else     state <= next_state;
    end

    // -------------------------------------------------------------------------
    // Next-state logic
    // -------------------------------------------------------------------------
    always @(*) begin
        next_state = state;
        case (state)
            S_IDLE:     next_state = S_LOAD;
            S_LOAD:     if (load_count == 4'd8)   next_state = S_PLAY;
            S_PLAY:     begin
                if (reset_pulse)  next_state = S_RESET;
                else if (pause_pulse) next_state = S_PAUSE;
            end
            S_PAUSE:    begin
                if (reset_pulse)  next_state = S_RESET;
                else if (pause_pulse) next_state = S_PLAY;
            end
            S_RESET:    next_state = S_IDLE;
            S_UNDERRUN: if (!fifo_full) next_state = S_PLAY;
            default:    next_state = S_IDLE;
        endcase
    end

    // -------------------------------------------------------------------------
    // Output logic and ROM address counter
    // -------------------------------------------------------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rom_addr      <= 0;
            fifo_wr_en    <= 0;
            fifo_wr_data  <= 0;
            led_playing   <= 0;
            led_paused    <= 0;
            load_count    <= 0;
        end else begin
            fifo_wr_en   <= 0;
            led_playing  <= 0;
            led_paused   <= 0;

            case (state)
                S_IDLE: begin
                    rom_addr   <= 0;
                    load_count <= 0;
                end

                S_LOAD: begin
                    if (!fifo_full && load_count < 4'd8) begin
                        fifo_wr_en   <= 1;
                        fifo_wr_data <= rom_data;
                        rom_addr     <= (rom_addr == ROM_DEPTH-1) ? 0 : rom_addr + 1;
                        load_count   <= load_count + 1;
                    end
                end

                S_PLAY: begin
                    led_playing <= 1;
                    if (!fifo_full) begin
                        fifo_wr_en   <= 1;
                        fifo_wr_data <= rom_data;
                        rom_addr     <= (rom_addr == ROM_DEPTH-1) ? 0 : rom_addr + 1;
                    end
                end

                S_PAUSE: begin
                    led_paused <= 1;
                    // hold address, stop writing FIFO
                end

                S_RESET: begin
                    rom_addr   <= 0;
                    load_count <= 0;
                end

                S_UNDERRUN: begin
                    // keep writing until FIFO refills
                    if (!fifo_full) begin
                        fifo_wr_en   <= 1;
                        fifo_wr_data <= rom_data;
                        rom_addr     <= (rom_addr == ROM_DEPTH-1) ? 0 : rom_addr + 1;
                    end
                end
            endcase
        end
    end

endmodule
