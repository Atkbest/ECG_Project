#!/usr/bin/env python3
# =============================================================================
# bin2coe.py — Convert binary firmware to Vivado COE (Coefficient) format
#
# Usage:
#   python3 bin2coe.py <input.bin> <output.coe> [data_width]
#
# Arguments:
#   input.bin    : raw binary produced by objcopy -O binary
#   output.coe   : output COE file for Vivado Block Memory Generator
#   data_width   : memory width in bits — 32 for iBRAM (default: 32)
#
# The COE file is loaded into the iBRAM Block Memory Generator:
#   Double-click blk_mem_gen_0 → Other Options tab
#   → check "Load Init File" → browse to firmware.coe → OK
#   Then re-run Generate Bitstream (no re-synthesis needed).
#
# Alternatively use Vivado's updatemem utility (faster for iteration):
#   updatemem -force --meminfo design.mmi --data firmware.elf \
#             --bit design.bit --proc <hier_path> --out updated.bit
# =============================================================================

import sys
import os
import math

def bin_to_coe(bin_path: str, coe_path: str, data_width: int = 32) -> None:
    bytes_per_word = data_width // 8

    with open(bin_path, 'rb') as f:
        raw = f.read()

    # Pad to word boundary
    remainder = len(raw) % bytes_per_word
    if remainder:
        raw += b'\x00' * (bytes_per_word - remainder)

    n_words = len(raw) // bytes_per_word
    addr_bits = max(1, math.ceil(math.log2(n_words))) if n_words > 1 else 1

    print(f"[bin2coe] Input : {bin_path}  ({len(raw)} bytes, {n_words} words)")
    print(f"[bin2coe] Width : {data_width}-bit   Depth: {n_words}")
    print(f"[bin2coe] Output: {coe_path}")

    with open(coe_path, 'w') as f:
        f.write("; =============================================================\n")
        f.write(f"; COE file generated from: {os.path.basename(bin_path)}\n")
        f.write(f"; Data width : {data_width} bits\n")
        f.write(f"; Depth      : {n_words} words\n")
        f.write("; Load into iBRAM Block Memory Generator (Other Options tab)\n")
        f.write("; =============================================================\n")
        f.write("\n")
        f.write(f"memory_initialization_radix=16;\n")
        f.write(f"memory_initialization_vector=\n")

        for i in range(n_words):
            chunk = raw[i * bytes_per_word : (i + 1) * bytes_per_word]
            # Little-endian: LSB first in binary → reconstruct as little-endian word
            word = int.from_bytes(chunk, byteorder='little')
            hex_str = f"{word:0{data_width // 4}X}"
            # Last word ends with semicolon, others with comma
            sep = ';' if i == n_words - 1 else ','
            f.write(f"{hex_str}{sep}\n")

    print(f"[bin2coe] Done. {n_words} words written.")
    print(f"[bin2coe] Load {coe_path} into Vivado → blk_mem_gen_0 → Other Options → Load Init File")


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print("Usage: python3 bin2coe.py <input.bin> <output.coe> [data_width=32]")
        sys.exit(1)

    bin_path   = sys.argv[1]
    coe_path   = sys.argv[2]
    data_width = int(sys.argv[3]) if len(sys.argv) > 3 else 32

    if data_width not in (8, 16, 32, 64):
        print(f"Error: data_width must be 8, 16, 32 or 64. Got {data_width}")
        sys.exit(1)

    if not os.path.exists(bin_path):
        print(f"Error: {bin_path} not found")
        sys.exit(1)

    bin_to_coe(bin_path, coe_path, data_width)