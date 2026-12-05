# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032 timing constraints, out of context (doc/rd68032.md, X4).
#
# Two clocks from one PLL: the board's bus clock and the core clock at N times
# it, their rising edges aligned. X4's target is a 25 MHz bus and a 50 MHz core
# (N=2). Both are created on their ports with aligned waveforms, so Vivado
# times every path between them as synchronous, which they are: the phase
# reference flop (rd68032_phase) and the core-to-bus-side handshakes are
# ordinary timed paths, not crossings.
#
# A template: scripts/impl.tcl puts the periods in from N and PERIOD_CORE
# (mk/rd68032.mk) and reads the result from the build directory.

create_clock -period @TC@ -name clk_core -waveform {0.000 @HC@} [get_ports clk_core]
create_clock -period @TB@ -name clk_bus  -waveform {0.000 @HB@} [get_ports clk_bus]

# rst_n is asynchronous by construction and is not timed.
set_false_path -from [get_ports rst_n]
