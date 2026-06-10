// =============================================================================
// audio_rom.v
// Single-port ROM containing preloaded 16-bit PCM audio samples.
//
// In the final hardware the ROM is initialised from a .coe file generated
// by scripts/wav_to_coe.py. For simulation and initial testing, the ROM
// contains a 1 kHz sine wave tone at 44.1 kHz sample rate.
//
// Memory type: BRAM inferred by Vivado when synthesis sees a synchronous
// read-only array. Confirmed in utilisation report as 1 RAMB36E1.
//
// To load real audio:
//   1. Run:  python3 scripts/wav_to_coe.py input.wav audio_samples.coe
//   2. Set ROM_FILE parameter to "audio_samples.coe"
//   3. Re-synthesise.
// =============================================================================

`timescale 1ns / 1ps

module audio_rom #(
    parameter DEPTH    = 16384,
    parameter WIDTH    = 16,
    parameter ROM_FILE = ""     // leave empty to use generated sine init
)(
    input  wire                      clk,
    input  wire [$clog2(DEPTH)-1:0]  addr,
    output reg  [WIDTH-1:0]          data
);

    reg [WIDTH-1:0] mem [0:DEPTH-1];

    // -------------------------------------------------------------------------
    // Initialisation
    // -------------------------------------------------------------------------
    generate
        if (ROM_FILE != "") begin : file_init
            initial $readmemh(ROM_FILE, mem);
        end else begin : sine_init
            // Generate a 1 kHz sine wave at 44.1 kHz: period = 44.1 samples
            // One full sine wave repeats every 44 samples.
            // 16-bit signed: 0x7FFF peak.
            integer i;
            real    pi = 3.14159265358979;
            initial begin
                for (i = 0; i < DEPTH; i = i + 1) begin
                    mem[i] = $rtoi(32767.0 *
                                   $sin(2.0 * pi * 1000.0 * i / 44100.0));
                end
            end
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Synchronous read (infers BRAM)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        data <= mem[addr];
    end

endmodule
