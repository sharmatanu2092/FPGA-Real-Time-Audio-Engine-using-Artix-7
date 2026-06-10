# FPGA-Real-Time-Audio-Engine-using-Artix-7
Real-time audio playback engine on Xilinx Artix-7 FPGA. Written entirely in Verilog from scratch -- no IP cores, no soft processor, no OS. PCM samples stream from a preloaded ROM through a dual-clock FIFO to an I2S DAC with less than 10 ms end-to-end latency.
