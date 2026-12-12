# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032, the core clocked at N times the bus clock: `make VARIANT=rd68032 ...`.
# Included by the Makefile after RD68031's file list, which it edits: a module
# RD68032 has forked (rtl/rd68032/rd68032_*.sv) replaces RD68031's, every other
# is shared. doc/rd68032.md.
#
# N, the clock ratio, is even: 2 (the default) or 4. Each N builds into its own
# directory, so the two and RD68031 never share an object.

N ?= 2

# The forked modules, and the RD68031 files they replace; then RD68032's own.
R32_FORKS := top biu sync dedge_ff seq mmu dcache
R32_NEW   := phase
R32_SRCS  := $(foreach m,$(R32_FORKS) $(R32_NEW),rtl/rd68032/rd68032_$(m).sv)

# Generated: the microcode store, with each microword's SLOW beside it (X5),
# from the same program as RD68031's (tools/ucode/assemble.py).
R32_GEN   := ucode_rom

TOP    := rd68032_top
SRCS   := $(filter-out $(foreach m,$(R32_FORKS),rtl/rd68031_$(m).sv),$(SRCS)) $(R32_SRCS)
GENSRC := $(filter-out $(foreach m,$(R32_GEN),rtl/gen/rd68031_$(m).sv),$(GENSRC)) \
          $(foreach m,$(R32_GEN),rtl/rd68032/gen/rd68032_$(m).sv)
RTL   := $(PKGS) $(GENPKG) $(GENSRC) $(SRCS)
VLT   := $(VLT) rtl/rd68032/rd68032.vlt
BUILD := build/rd68032-n$(N)

# The testbenches' harnesses instantiate rd68032_top, with its two clocks, when
# RD_VARIANT_32 is defined.
IVFLAGS += -DRD_VARIANT_32 -DRD_N=$(N)

# COMPAT=1: the compatibility mode, rd68032_top's CORE_DIV = N -- the core side
# at the bus rate, the pins RD68031's edge for edge (X2; doc/rd68032.md). Its own
# build directory.
COMPAT ?= 0
ifeq ($(COMPAT),1)
BUILD := $(BUILD)-compat
IVFLAGS += -DRD_COMPAT -DRD_CORE_DIV=$(N)
else
IVFLAGS += -DRD_CORE_DIV=1
endif

# rd-virt's RTL machine (sim/virt/build.sh): rd68032_top, the variant's files.
VIRTENV := VTOP=rd68032_top RD_N=$(N) RTL_FILES="$(RTL)"

# RD68032's own testbenches (sim/tb/*_x32_tb.sv), which `make sim` adds to
# RD68031's: what only a core faster than the bus can get wrong. Not in the
# compatibility mode, whose testbench list is RD68031's for the pin comparison.
ifneq ($(COMPAT),1)
VTBS := core_rawhit_x32_tb
endif

# `make cycles` writes RD68032's table (bus and core clocks beside RD68031's
# frozen counts and UM 11) to $(BUILD)/cycles32.md, holds each row to its count
# frozen for this N in tools/cycles32.py (X7), and regenerates the table of
# RD68032's own document from the frozen counts -- tools/cycles.py table32.
# RD68031's document is left alone.
CYCLES_DOC := doc/rd68032-timing-divergences.md

# `make impl`: the two clocks, the core's period in ns (X4's target: 20, a 50 MHz
# core on a 25 MHz bus at N=2). scripts/rd68032.xdc.
PERIOD_CORE ?= 20
IMPLARGS := $(CURDIR)/scripts/rd68032.xdc $(N) $(PERIOD_CORE)
QUARTUSARGS := scripts/rd68032.sdc $(N) $(PERIOD_CORE)

# `make fpga` and `make fpga-quartus` (X6): the board's clock, CLK, in ns -- a
# whole number the PLL modules divide by N (fpga/*/rd68032_clkgen.sv). 50 is
# a 20 MHz bus, and the MC68030EC's 20 MHz column for its pins: the grade X6
# gates at (doc/rd68032.md). BUS_PERIOD=40 is the 25 MHz one, reported.
BUS_PERIOD ?= 50

# MAME's Sun-3/80 (X7): the same MAME, ROMs, disks and m68030 runs as RD68031's
# (BASEBUILD); this core's shared object in $(BUILD)/mame, built from this file
# list, and its runs named for it, on ports of their own, so that each N and
# RD68031 can run side by side.
MAMERUN    := $(notdir $(BUILD))
MAMEVARS   := RD_N=$(N) RTL_FILES="$(RTL)"
SUN3XPORT  := 45$(N)2
NETBSDPORT := 45$(N)6
SUNOSPORT  := 45$(N)7
