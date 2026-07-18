# =============================================================================
# crt0.s — VexRiscv Startup Code
# Initialises stack pointer, clears BSS, then calls main().
# Compiled with: riscv32-unknown-elf-gcc -march=rv32imc -mabi=ilp32
# =============================================================================

.section .text.start
.global _start
.type   _start, @function

_start:
    # ── 1. Set stack pointer to top of data BRAM ─────────────────────────────
    # link.ld defines __stack_top at end of data BRAM (0x80010000 + size)
    la   sp, __stack_top

    # ── 2. Clear BSS section ─────────────────────────────────────────────────
    la   a0, __bss_start
    la   a1, __bss_end
    bge  a0, a1, .bss_done
.bss_loop:
    sw   zero, 0(a0)
    addi a0, a0, 4
    blt  a0, a1, .bss_loop
.bss_done:

    # ── 3. Copy .data section from LMA to VMA ────────────────────────────────
    # (If .data is in BRAM and already loaded via COE, this is a no-op
    #  because LMA == VMA. Kept for correctness with objcopy workflows.)
    la   a0, __data_start
    la   a1, __data_end
    la   a2, __data_load
    bge  a0, a1, .data_done
.data_loop:
    lw   t0, 0(a2)
    sw   t0, 0(a0)
    addi a0, a0, 4
    addi a2, a2, 4
    blt  a0, a1, .data_loop
.data_done:

    # ── 4. Call main ──────────────────────────────────────────────────────────
    call main

    # ── 5. Halt if main returns (should never happen) ─────────────────────────
.halt:
    j    .halt

.size _start, . - _start