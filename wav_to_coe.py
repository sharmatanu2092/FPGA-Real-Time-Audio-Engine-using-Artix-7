#!/usr/bin/env python3
"""
wav_to_coe.py
Convert a WAV file to a Xilinx .coe (Coefficient File) for BRAM/ROM init.

Usage:
    python3 wav_to_coe.py input.wav output.coe [--depth 16384] [--target-fs 44100]

The script:
    1. Reads the WAV file (any sample rate, mono or stereo)
    2. Resamples to target_fs (default 44100 Hz) using scipy
    3. Converts to 16-bit signed PCM
    4. Truncates or zero-pads to --depth samples
    5. Writes a .coe file with:
           memory_initialization_radix  = 16;
           memory_initialization_vector = <hex values...>;

The .coe file is then referenced in audio_rom.v via the ROM_FILE parameter.

Author : Tanu Sharma
Email  : sharma.tanu2092@gmail.com
"""

import argparse
import struct
import sys
import wave
import numpy as np

try:
    from scipy.signal import resample_poly
    from math import gcd
    HAS_SCIPY = True
except ImportError:
    HAS_SCIPY = False


def read_wav(path):
    with wave.open(path, 'rb') as wf:
        n_channels = wf.getnchannels()
        sampwidth  = wf.getsampwidth()
        framerate  = wf.getframerate()
        n_frames   = wf.getnframes()
        raw        = wf.readframes(n_frames)

    if sampwidth == 2:
        dtype = np.int16
    elif sampwidth == 4:
        dtype = np.int32
    elif sampwidth == 1:
        dtype = np.uint8
    else:
        raise ValueError(f"Unsupported sample width: {sampwidth} bytes")

    samples = np.frombuffer(raw, dtype=dtype).astype(np.float64)

    if sampwidth == 1:
        samples = (samples - 128.0) / 128.0
    else:
        samples = samples / np.iinfo(dtype).max

    if n_channels == 2:
        # mix stereo to mono
        samples = (samples[0::2] + samples[1::2]) / 2.0
    elif n_channels > 2:
        samples = samples[0::n_channels]

    return samples, framerate


def resample(samples, src_fs, dst_fs):
    if src_fs == dst_fs:
        return samples
    if not HAS_SCIPY:
        print("WARNING: scipy not available, skipping resample. "
              "Install: pip install scipy", file=sys.stderr)
        return samples
    g   = __import__('math').gcd(src_fs, dst_fs)
    up  = dst_fs // g
    down = src_fs // g
    return resample_poly(samples, up, down)


def to_int16(samples):
    samples = np.clip(samples, -1.0, 1.0)
    return (samples * 32767.0).astype(np.int16)


def write_coe(path, data_int16, depth):
    n = len(data_int16)
    if n > depth:
        data_int16 = data_int16[:depth]
    elif n < depth:
        pad = np.zeros(depth - n, dtype=np.int16)
        data_int16 = np.concatenate([data_int16, pad])

    with open(path, 'w') as f:
        f.write("memory_initialization_radix  = 16;\n")
        f.write("memory_initialization_vector =\n")
        hex_vals = [f"{int(v) & 0xFFFF:04X}" for v in data_int16]
        for i, hv in enumerate(hex_vals):
            sep = ',' if i < depth - 1 else ';'
            f.write(f"{hv}{sep}\n")

    print(f"Written {depth} samples ({depth * 2 / 1024:.1f} KB) to {path}")


def main():
    p = argparse.ArgumentParser(description="WAV to Xilinx COE converter")
    p.add_argument("input",              help="Input .wav file")
    p.add_argument("output",             help="Output .coe file")
    p.add_argument("--depth",     type=int, default=16384, help="ROM depth in samples")
    p.add_argument("--target-fs", type=int, default=44100, help="Target sample rate")
    args = p.parse_args()

    samples, src_fs = read_wav(args.input)
    print(f"Read {len(samples)} samples at {src_fs} Hz from {args.input}")

    if src_fs != args.target_fs:
        samples = resample(samples, src_fs, args.target_fs)
        print(f"Resampled to {args.target_fs} Hz: {len(samples)} samples")

    data_i16 = to_int16(samples)
    write_coe(args.output, data_i16, args.depth)

    # print audio duration
    duration_s = min(len(data_i16), args.depth) / args.target_fs
    print(f"Audio duration: {duration_s:.3f} s at {args.target_fs} Hz")


if __name__ == "__main__":
    main()
