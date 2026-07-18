# =============================================================================
# Makefile — VexRiscv SoC Firmware Build System
# Target: riscv32-unknown-elf toolchain (RV32IMC)
# =============================================================================

# ── Toolchain ────────────────────────────────────────────────────────────────
CROSS   := riscv-none-elf
CC      := $(CROSS)-gcc
OBJCOPY := $(CROSS)-objcopy
OBJDUMP := $(CROSS)-objdump
SIZE    := $(CROSS)-size

# ── Build flags ───────────────────────────────────────────────────────────────
ARCH    := -march=rv32imc -mabi=ilp32
CFLAGS  := $(ARCH) -O2 -Wall -Wextra \
            -ffreestanding -fno-builtin -nostdlib \
            -ffunction-sections -fdata-sections \
            -I.
LDFLAGS := $(ARCH) -nostdlib -nostartfiles \
            -T link.ld \
            -Wl,--gc-sections \
            -Wl,-Map,firmware.map

# ── Source files ──────────────────────────────────────────────────────────────
SRCS_C  := main.c st7789_driver.c
SRCS_S  := crt0.s
OBJS    := $(SRCS_S:.s=.o) $(SRCS_C:.c=.o)

# ── Output names ─────────────────────────────────────────────────────────────
TARGET  := firmware
ELF     := $(TARGET).elf
BIN     := $(TARGET).bin
COE     := $(TARGET).coe
LST     := $(TARGET).lst

# ── Default target ────────────────────────────────────────────────────────────
.PHONY: all clean coe disasm size

all: $(ELF) $(BIN) size

# ── Link ──────────────────────────────────────────────────────────────────────
$(ELF): $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $^
	@echo "[LD] $@"

# ── Compile C ─────────────────────────────────────────────────────────────────
%.o: %.c
	$(CC) $(CFLAGS) -c -o $@ $<
	@echo "[CC] $<"

# ── Assemble ──────────────────────────────────────────────────────────────────
%.o: %.s
	$(CC) $(ARCH) -c -o $@ $<
	@echo "[AS] $<"

# ── Binary ────────────────────────────────────────────────────────────────────
$(BIN): $(ELF)
	$(OBJCOPY) -O binary $< $@
	@echo "[BIN] $@"

# ── COE file for Vivado Block Memory Generator ────────────────────────────────
# Run after successful build. Output: firmware.coe
# Load this into the iBRAM Block Memory Generator (Other Options → Load Init File)
coe: $(BIN)
	python3 bin2coe.py $(BIN) $(COE) 32
	@echo "[COE] $(COE) ready — load into iBRAM Block Memory Generator"

# ── Disassembly (useful for debugging) ───────────────────────────────────────
disasm: $(ELF)
	$(OBJDUMP) -D -S $< > $(LST)
	@echo "[LST] $(LST)"

# ── Size report ───────────────────────────────────────────────────────────────
size: $(ELF)
	@echo ""
	@echo "=== Firmware size ==="
	$(SIZE) $(ELF)
	@echo ""

# ── Clean ────────────────────────────────────────────────────────────────────
clean:
	rm -f $(OBJS) $(ELF) $(BIN) $(COE) $(LST) firmware.map
	@echo "[CLEAN] done"