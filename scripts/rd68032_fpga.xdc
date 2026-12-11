# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032 in context on a Xilinx part (scripts/fpga.tcl): what is not the
# MC68030's timing, which tools/io_constraints.py writes (io.xdc).
#
# The MMCM's two outputs under the names the rest of the flow uses; Vivado
# derives their waveforms from CLK.
create_generated_clock -name clk_bus  [get_pins u_clkgen/u_mmcm/CLKOUT0]
create_generated_clock -name clk_core [get_pins u_clkgen/u_mmcm/CLKOUT1]

# CLK on a clock-capable input: E3, the 100 MHz oscillator's pin on the
# Arty A7 and the Nexys A7, whose part this is. The other pins are the
# placer's: there is no board, and an adapter to a 5 V MC68030 socket would put
# its level shifters between them and the socket. All at 3.3 V.
set_property PACKAGE_PIN E3 [get_ports CLK]
set_property IOSTANDARD LVCMOS33 [get_ports *]

# The inputs' first registers in the pins' own cells (doc/rd68032.md, X6). The
# MC68030's setup at 20 MHz is 4 ns (specifications 27, 47A, 60); an Artix-7
# -1 input register with the MMCM's deskew needs about 3.3, and a register in
# the fabric needs the route to it as well. rd68032_biu samples each of these
# pins alone for that reason, and the synchronisers' first ranks are the others'
# registers. DSACKx have two (dsack_f on the falling edge, dsack_e on the
# rising, for the port size); the IOB property goes on the one that is timed to
# #47A, and dsack_e has half a bus clock more (io.xdc, tools/io_constraints.py).
set_property IOB TRUE [get_ports {D[*] BERR_N HALT_N AVEC_N STERM_N CBACK_N CIIN_N}]
set_property IOB TRUE [get_ports {IPL_N[*] BR_N BGACK_N RESET_N CDIS_N MMUDIS_N}]
set_property IOB TRUE [get_cells {u_core/u_biu/dsack_f_reg[*]}]
