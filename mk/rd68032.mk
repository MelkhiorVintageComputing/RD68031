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
R32_FORKS := top biu sync dedge_ff
R32_NEW   := phase
R32_SRCS  := $(foreach m,$(R32_FORKS) $(R32_NEW),rtl/rd68032/rd68032_$(m).sv)

TOP   := rd68032_top
SRCS  := $(filter-out $(foreach m,$(R32_FORKS),rtl/rd68031_$(m).sv),$(SRCS)) $(R32_SRCS)
RTL   := $(PKGS) $(GENPKG) $(GENSRC) $(SRCS)
VLT   := $(VLT) rtl/rd68032/rd68032.vlt
BUILD := build/rd68032-n$(N)

# The testbenches' harnesses instantiate rd68032_top, with its two clocks, when
# RD_VARIANT_32 is defined.
IVFLAGS += -DRD_VARIANT_32 -DRD_N=$(N)
