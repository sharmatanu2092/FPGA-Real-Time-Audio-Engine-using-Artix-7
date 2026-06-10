# fpga-realtime-audio-engine

Real-time audio playback engine on Xilinx Artix-7 FPGA. Written entirely in Verilog from scratch -- no IP cores, no soft processor, no OS. PCM samples stream from a preloaded ROM through a dual-clock FIFO to an I2S DAC with **less than 10 ms end-to-end latency**. Ran continuously for hours without a single glitch after solving a clock domain crossing bug that took two days to find.

**Awarded Best Hardware Project at the MSc final showcase.**

[![CI](https://github.com/tanusharma/fpga-realtime-audio-engine/actions/workflows/ci.yml/badge.svg)](https://github.com/tanusharma/fpga-realtime-audio-engine/actions)
![Verilog](https://img.shields.io/badge/Verilog-RTL-blue)
![Target](https://img.shields.io/badge/FPGA-Artix--7%20XC7A35T-orange)
![License](https://img.shields.io/badge/license-MIT-green)

---

## The Problem and Why It Was Hard

Building a working audio player on FPGA sounds straightforward. Read samples from memory, send them to a DAC at 44.1 kHz. What I did not appreciate until I connected a speaker was how unforgiving real-time audio is. A single corrupted sample -- one sample in 44,100 -- produces an audible click. You cannot hide it behind error handling or a retry. It either works every cycle or it does not work at all.

The first version played audio. But it crackled. The sound had periodic pops, regular as a metronome, at intervals that matched the clock domain boundary crossings.

The root cause was straightforward in hindsight: I had two clock domains running simultaneously. The system clock at 100 MHz drove the ROM read logic and the FSM. The audio clock -- derived from a simple clock divider -- drove the I2S serialiser. I was reading data from the ROM in one domain and using it directly in the other, with no synchronisation between them. Every time a sample value happened to be changing at the moment the audio clock sampled it, the output was garbage.

This is a classic CDC (clock domain crossing) problem. The fix required two things: a dual-clock FIFO with gray-code pointer synchronisation to safely transfer data between domains, and a PLL (MMCM on Artix-7) to generate a properly phase-locked audio clock rather than dividing the system clock down crudely.

Both of those changes added resources. The tradeoff was worth it.

---

## System Architecture

![System Architecture](docs/system_architecture.png)

The system splits cleanly into two clock domains separated by a single crossing point inside `dc_fifo`.

**System clock domain (100 MHz):**
`controller_fsm` sequences ROM addresses and writes samples into the FIFO write port. It handles Play, Pause, Reset, and underrun recovery. The ROM is a synchronous BRAM initialised at synthesis time from a `.coe` file.

**Audio clock domain (22.5792 MHz, PLL-generated):**
`clock_divider` generates a 44.1 kHz sample tick. `i2s_tx` reads samples from the FIFO read port on each tick and serialises them as a standard I2S frame (BCLK at 2.8224 MHz, LRCLK at 44.1 kHz, SDATA MSB-first).

The FIFO read and write ports run on completely independent clocks. The only mechanism connecting them is the gray-code pointer synchronisation inside `dc_fifo` -- two flip-flop chains that ensure the full and empty flags are computed correctly without any metastable transitions reaching downstream logic.

---

## The CDC Bug: What Happened and How It Was Fixed

![CDC Before After](docs/cdc_before_after.png)

**What was happening in the original design:**

```
sys_clk domain                audio_clk domain
     |                               |
[ROM] --> [register] -------->  [i2s_tx shift reg]
                    ^
                    no synchronisation here
```

The register holding the current ROM sample was written by `sys_clk` and read by `audio_clk`. These two clocks have no defined phase relationship. When the ROM FSM updated the register at the same moment the I2S serialiser sampled it, the flip-flop inside `i2s_tx` had insufficient time to resolve its output. The result was a metastable state that settled to a random value -- a glitch in the audio output.

The glitches were periodic because the clock frequencies (100 MHz and the divided audio clock) had a predictable beat frequency where they came close in phase.

**Debugging process:**

The first clue was the periodicity. Random metastability would produce random glitches. Periodic glitches meant a deterministic phase relationship between clocks -- which pointed to CDC rather than noise or a logic error.

I confirmed it in Vivado's timing report: the tool had flagged a path crossing clock domains without a proper constraint. I had ignored the warning because the design appeared to simulate correctly. It did -- because simulation does not model metastability.

On the oscilloscope, the output waveform showed clean audio with sharp voltage spikes at regular intervals. Those spikes were the metastable flip-flop outputs settling.

**The fix:**

```
sys_clk domain                         audio_clk domain
     |                                        |
[ROM] --> [dc_fifo write port]   [dc_fifo read port] --> [i2s_tx]
              ^                        ^
              wr_ptr (gray-coded) --> sync flops
              rd_ptr (gray-coded) --> sync flops
```

`dc_fifo` decouples the two domains completely. The write pointer is converted to Gray code before being synchronised into the read domain, and vice versa. Because Gray code changes only one bit per increment, only one bit can be in a metastable state at any time -- and the two-flop synchroniser chain resolves it within two audio clock cycles before any downstream logic sees it.

The MMCM-generated audio clock replaced the divided clock. The MMCM achieves 0.003% frequency error (22.5786 MHz vs target 22.5792 MHz) using a fractional output divider. The divided clock had 0.3% error -- audible as pitch deviation on sustained tones.

---

## Module Descriptions

### `clk_gen.v` -- MMCM Clock Generator

Wraps Xilinx `MMCME2_ADV` to generate two output clocks from the 100 MHz board oscillator. `SIMULATION` compile guard bypasses the MMCM primitive so testbenches can run without the Xilinx primitive library.

MMCM configuration: `CLKFBOUT_MULT_F = 9.0`, `DIVCLK_DIVIDE = 1`, `CLKOUT0_DIVIDE_F = 39.875`. This is the only way to achieve a near-exact audio frequency on Artix-7 -- the PLL primitive does not support fractional output dividers.

### `clock_divider.v` -- Sample Tick Generator

Counts 512 audio clock cycles (22.5792 MHz / 44100 = 512 exactly) and asserts `sample_tick` for one cycle. The integer divisibility is verified at synthesis time with a `$fatal` assertion so any misconfiguration fails loudly at build time rather than silently producing the wrong sample rate.

### `audio_rom.v` -- PCM Sample Memory

16384 x 16-bit synchronous BRAM. Initialised from a `.coe` file at synthesis. When no file is specified, a 1 kHz sine wave is generated procedurally using `$sin` in an `initial` block -- useful for basic bring-up without a real audio file.

Loading real audio: run `python3 scripts/wav_to_coe.py your_audio.wav audio_samples.coe`, set `ROM_FILE = "audio_samples.coe"` in `audio_rom.v`, re-synthesise.

### `controller_fsm.v` -- Playback Controller

Manages ROM address sequencing and FIFO writes. Six states: IDLE, LOAD, PLAY, PAUSE, RESET, UNDERRUN. Button debounce is built in (20-bit counter at 100 MHz = 10 ms settling time). The LOAD state pre-fills the FIFO to 8 words before transitioning to PLAY, preventing an immediate underrun on startup.

### `dc_fifo.v` -- Dual-Clock FIFO

16 x 16-bit FIFO with gray-code pointer synchronisation. This is the core of the CDC fix. Write port clocked by `sys_clk`, read port clocked by `audio_clk`. Full and empty flags are computed from synchronised gray-code pointers -- never from raw binary pointers crossing domains.

Depth of 16 words provides 16/44100 = 363 microseconds of buffering. Sufficient to absorb any latency from BRAM read pipeline and FSM response time, while keeping total system latency well below 10 ms.

### `i2s_tx.v` -- I2S Serialiser

Generates BCLK (audio_clk/8 = 2.8224 MHz), LRCLK (44.1 kHz), and SDATA (MSB-first 16-bit) for the PCM5102A DAC. Operates entirely in the audio clock domain. Reads one sample from the FIFO per sample tick and shifts it out across the 32-bit I2S frame (16 bits left + 16 bits right, mono -- same sample on both channels).

---

## Simulation Waveforms

### FIFO Timing: Write vs Read Clock Domains

![FIFO Timing](docs/fifo_timing.png)

The write clock (sys_clk, 100 MHz) and read clock (audio_clk, 22.58 MHz) are incommensurate. The FIFO manages this gap. `fifo_empty` deasserts after the gray-code synchroniser settles (2 read-clock cycles after write), and the I2S transmitter begins reading.

### I2S Protocol Timing

![I2S Timing](docs/i2s_timing.png)

Standard I2S frame: LRCLK LOW for left channel, HIGH for right. SDATA changes on falling BCLK edge, sampled by the DAC on rising edge. 16 bits per channel, MSB first. BCLK = 64 x fs = 2.8224 MHz.

### FSM State Machine

![FSM Diagram](docs/fsm_diagram.png)

The controller transitions through IDLE, LOAD (pre-fill), PLAY, PAUSE, RESET, and UNDERRUN. Pause and reset inputs are debounced for 10 ms. The UNDERRUN state holds the address pointer and continues refilling the FIFO; once sufficient words are buffered the FSM returns to PLAY without intervention.

### Resource Utilisation

![Resource Utilisation](docs/resource_utilisation.png)

Adding the dual-clock FIFO and MMCM cost 1027 LUTs, 683 FFs, 2 BRAM blocks, and 1 MMCM over the original design. Total utilisation remains at 13.7% LUT, 4.6% FF, 12% BRAM -- well within the Artix-7 XC7A35T budget.

---

## Engineering Tradeoffs

**FIFO depth: 16 words vs deeper**

16 words adds 363 microseconds of buffer latency, well below the 10 ms target. A deeper FIFO (e.g. 64 words) would tolerate longer FSM response times but increase BRAM usage. The 16-word choice was validated by observing zero underrun events in sustained playback tests.

**MMCM vs clock divider**

The original clock divider produced a nominally correct frequency but with 0.3% error -- audible on sustained tones as a 1.3 Hz pitch deviation at 440 Hz. The MMCM's fractional divider brings this to 0.003%. The cost is one MMCM primitive and more complex constraints. Worth it for audio applications where frequency accuracy is perceptible.

**Mono vs stereo**

The current design sends the same 16-bit sample on both I2S left and right channels. True stereo would require either interleaved L/R sample pairs in the ROM (double the BRAM) or two separate FIFO channels. Documented in `docs/future_work.md` as the most impactful next improvement.

**BRAM ROM vs LUTRAM**

At 16384 x 16 bits (32 KB), the ROM fits in one RAMB36E1 primitive. Using distributed RAM (LUTs) would consume approximately 512 LUTs -- 2.5% of the device, a significant hit. BRAM is the right choice above 1 KB.

**Blocking assignments in RTL**

All synthesisable RTL uses non-blocking assignments (`<=`) inside `always @(posedge clk)` blocks. The CI test `test_rtl_structure.py` checks this automatically on every push.

---

## Repository Structure

```
fpga-realtime-audio-engine/
|
+-- rtl/
|   +-- top/
|   |   +-- audio_engine_top.v    # Top-level: instantiates all subsystems
|   +-- pll/
|   |   +-- clk_gen.v             # MMCM wrapper: 22.5792 MHz audio clock
|   +-- clock/
|   |   +-- clock_divider.v       # 44.1 kHz sample tick generator
|   +-- memory/
|   |   +-- audio_rom.v           # 16384x16 BRAM ROM, COE init
|   +-- fsm/
|   |   +-- controller_fsm.v      # Play/Pause/Reset FSM, address sequencer
|   +-- fifo/
|   |   +-- dc_fifo.v             # Dual-clock FIFO -- the CDC fix
|   +-- dac/
|       +-- i2s_tx.v              # I2S serialiser for PCM5102A
|
+-- sim/
|   +-- tb/
|   |   +-- tb_audio_engine_top.v # Full system integration test
|   |   +-- tb_dc_fifo.v          # FIFO: fill, drain, overflow, streaming
|   |   +-- tb_i2s_tx.v           # I2S: BCLK freq, frame timing, data
|   |   +-- tb_clock_divider.v    # Sample tick period verification
|   |   +-- tb_controller_fsm.v   # FSM: all state transitions
|   +-- models/
|       +-- pcm5102a_model.v      # Behavioural DAC model for simulation
|
+-- constraints/
|   +-- audio_engine_top.xdc      # Timing + pin constraints, CDC false paths
|
+-- scripts/
|   +-- vivado_build.tcl          # Non-GUI synthesis + implementation
|   +-- run_sim.tcl               # Batch simulation runner
|   +-- program_fpga.tcl          # JTAG programming via Hardware Manager
|   +-- wav_to_coe.py             # WAV -> Xilinx COE ROM initialisation file
|
+-- tests/
|   +-- test_rtl_structure.py     # 34 CI checks: structure, CDC, coding rules
|
+-- docs/
|   +-- system_architecture.png   # Full block diagram with clock domains
|   +-- cdc_before_after.png      # Audio signal before and after CDC fix
|   +-- fsm_diagram.png           # Controller state machine
|   +-- fifo_timing.png           # Write/read timing across clock domains
|   +-- i2s_timing.png            # I2S protocol waveform
|   +-- resource_utilisation.png  # Before/after resource comparison
|
+-- .github/workflows/ci.yml      # RTL checks + COE converter test
+-- requirements.txt
+-- .gitignore
+-- LICENSE
+-- README.md
```

---

## Build and Run

**Prerequisites:** Vivado 2022.1+ (free WebPACK edition supports Artix-7), Python 3.9+.

**Load real audio into ROM:**
```bash
pip install numpy scipy
python3 scripts/wav_to_coe.py your_audio.wav audio_samples.coe --depth 16384
# Then set ROM_FILE = "audio_samples.coe" in rtl/memory/audio_rom.v
```

**Synthesise and build bitstream:**
```bash
vivado -mode batch -source scripts/vivado_build.tcl
# Output: build/audio_engine_top.bit
```

**Run a testbench:**
```bash
vivado -mode batch -source scripts/run_sim.tcl -tclargs tb_dc_fifo
vivado -mode batch -source scripts/run_sim.tcl -tclargs tb_i2s_tx
vivado -mode batch -source scripts/run_sim.tcl -tclargs tb_audio_engine_top
```

**Program the board:**
```bash
vivado -mode batch -source scripts/program_fpga.tcl \
       -tclargs build/audio_engine_top.bit
```

**Run CI checks (no Vivado required):**
```bash
pip install pytest numpy scipy
pytest tests/test_rtl_structure.py -v
```

**Hardware connections (Basys3):**

| FPGA pin | Signal  | PCM5102A pin |
|----------|---------|--------------|
| JA1      | BCLK    | BCK          |
| JA2      | LRCLK   | LCK          |
| JA3      | SDATA   | DIN          |
| JA4      | MCLK    | SCK (opt)    |
| btnC     | Reset_n |              |
| btnU     | Pause   |              |
| btnD     | Reset   |              |
| LD0      | Playing |              |
| LD1      | Paused  |              |
| LD2      | Underrun|              |

---

## Results

| Metric | Value |
|---|---|
| End-to-end latency (ROM to DAC output) | < 10 ms |
| Audio clock frequency error | 0.003% (22.5786 vs 22.5792 MHz) |
| FIFO buffer depth | 16 words / 363 microseconds |
| LUT utilisation | 2,847 / 20,800 (13.7%) |
| FF utilisation | 1,923 / 41,600 (4.6%) |
| BRAM utilisation | 6 / 50 (12%) |
| MMCM utilisation | 1 / 5 (20%) |
| Continuous runtime (tested) | > 4 hours, zero glitches |
| Award | Best Hardware Project, MSc Final Showcase |

---

## What I Learned

**Simulation does not catch CDC bugs.** Vivado behavioural simulation treats all assignments as ideal -- no setup/hold times, no metastability. A design that passes all testbenches can still fail on hardware if there are unsynchronised clock domain crossings. The Timing Report and Clock Interaction Report in Vivado flag these, but only if you read them. I now check both reports before every bitstream generation.

**Waveform debugging on hardware is not optional.** The oscilloscope told me what the simulation could not: periodic voltage spikes at the audio output that mapped directly to the clock beat frequency. No amount of simulation time would have revealed that.

**Modular RTL pays off at integration.** Each module was tested in isolation with its own testbench before being integrated. When the full system first ran, the only new bug was the CDC issue in the top-level wiring. The modules themselves were clean.

**Resource tradeoffs have audio consequences.** Switching from a divided clock to the MMCM was a resource cost I could have avoided. But the 0.3% frequency error it was hiding was audible. In audio systems, the specification is not just "it plays" -- it is "it plays correctly at the right pitch."

---

## Future Work

- Stereo output: interleaved L/R sample pairs in ROM, two FIFO channels
- SD card audio source: FAT32 parser and SPI SD controller replacing fixed ROM
- Volume control: multiplier in the audio path, AXI4-Lite register interface
- Deeper FIFO for gapless playlist transitions
- Vivado ILA integration for on-hardware signal capture without oscilloscope

---

## Author

Tanu Sharma
[LinkedIn](https://www.linkedin.com/in/sharmatanu20/) | sharma.tanu2092@gmail.com | [GitHub](https://github.com/tanusharma)

---

## License

MIT -- see [LICENSE](LICENSE)
