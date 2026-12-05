# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032 Quartus timing constraints. Mirrors scripts/rd68032.xdc: the bus
# clock and the core clock at N times it, rising edges aligned, timed as the
# synchronous pair they are (doc/rd68032.md, X4).
#
# A template: scripts/quartus.tcl puts the periods in from N and PERIOD_CORE
# (mk/rd68032.mk) and reads the result from the build directory.
#
# derive_clock_uncertainty is added explicitly because Quartus adds none by default
# where Vivado does; without it the two tools are not reporting the same thing.

create_clock -period @TC@ -name clk_core -waveform {0.000 @HC@} [get_ports clk_core]
create_clock -period @TB@ -name clk_bus  -waveform {0.000 @HB@} [get_ports clk_bus]
derive_clock_uncertainty

set_false_path -from [get_ports rst_n]
