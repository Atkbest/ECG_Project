/* =============================================================================
 * link.ld — VexRiscv Linker Script
 *
 * Memory map (must match Vivado Address Editor):
 *   iBRAM: 0x80000000  64KB  — instruction fetch + .text + .rodata
 *   dBRAM: 0x80010000  64KB  — stack + .data + .bss
 *
 * NOTE: Both BRAMs are accessible by both iBus and dBus in this SoC
 * (AXI interconnect connects all masters to all slaves). Keeping .text
 * in iBRAM and .data/.bss/.stack in dBRAM avoids bus conflicts.
 * ============================================================================= */

MEMORY {
    IBRAM (rx)  : ORIGIN = 0x80000000, LENGTH = 64K
    DBRAM (rwx) : ORIGIN = 0x80010000, LENGTH = 64K
}

/* Stack at top of dBRAM, growing downward */
__stack_size = 4K;

SECTIONS {

    /* ── Text, read-only data → iBRAM ────────────────────────────────────── */
    .text : {
        KEEP(*(.text.start))    /* crt0.s _start must be first */
        *(.text*)
        *(.rodata*)
        . = ALIGN(4);
    } > IBRAM

    /* ── Initialised data → dBRAM ────────────────────────────────────────── */
    /* LMA = load address (where objcopy puts it in .bin / COE file)          */
    /* VMA = runtime address (where code accesses it)                         */
    /* For BRAM-only flow LMA == VMA; crt0 copy loop handles split-load flow  */
    .data : {
        __data_start = .;
        *(.data*)
        . = ALIGN(4);
        __data_end = .;
    } > DBRAM AT > IBRAM
    __data_load = LOADADDR(.data);

    /* ── BSS (zero-initialised) → dBRAM ─────────────────────────────────── */
    .bss : {
        __bss_start = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DBRAM

    /* ── Stack at top of dBRAM ───────────────────────────────────────────── */
    . = ALIGN(16);
    __stack_bottom = .;
    . += __stack_size;
    __stack_top = .;

    /* ── Discard C++ exception tables (not used) ─────────────────────────── */
    /DISCARD/ : {
        *(.eh_frame)
        *(.eh_frame_hdr)
    }
}

/* ── Sanity assertions ────────────────────────────────────────────────────── */
ASSERT(__stack_top <= 0x80010000 + 64K,
       "ERROR: dBRAM overflow — reduce stack size or code size")
ASSERT(SIZEOF(.text) <= 64K,
       "ERROR: iBRAM overflow — firmware too large for 64KB")