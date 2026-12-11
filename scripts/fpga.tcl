# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032 in context on a Xilinx part: fpga/rd68032_fpga_top.sv with its MMCM,
# its pins and their timing against the MC68030's AC specifications
# (doc/rd68032.md, X6).
#
#   vivado -mode batch -source scripts/fpga.tcl -tclargs \
#          <part> <repo-root> <N> <bus period ns> <icache> <coprocessor> <dcache>
#
# Run from the build directory, which holds rtl.f (rd68032_top's files,
# absolute paths), io.xdc and io.xdc.groups (tools/io_constraints.py). Placed
# and routed as a whole design: the pins are the part's, the clock comes in on
# one, and the MMCM is real -- what `make impl`'s out-of-context run cannot
# say. Exits non-zero if any path, inside or at a pin, misses.

set part   [lindex $argv 0]
set root   [lindex $argv 1]
set n      [lindex $argv 2]
set tb     [lindex $argv 3]
set icache [lindex $argv 4]
set coproc [lindex $argv 5]
set dcache [lindex $argv 6]
set top    rd68032_fpga_top

set_param general.maxThreads 4
set_msg_config -id "Synth 8-6901" -new_severity ERROR

puts "RD68032-FPGA: $top on $part, N=$n, CLK $tb ns"

set f [open rtl.f r]
set rtl [split [string trim [read $f]] "\n"]
close $f
read_verilog -sv $rtl
read_verilog -sv [list $root/fpga/xilinx/rd68032_clkgen.sv $root/fpga/rd68032_fpga_top.sv]
read_xdc io.xdc
read_xdc $root/scripts/rd68032_fpga.xdc

synth_design -top $top -part $part -flatten_hierarchy none \
             -generic N=$n -generic BUS_PERIOD_NS=$tb \
             -generic ICACHE_ENTRIES=$icache -generic DCACHE_ENTRIES=$dcache \
             -generic COPROCESSOR=$coproc
opt_design
place_design
phys_opt_design
route_design

report_utilization              -file fpga_utilization.rpt
report_timing_summary -delay_type min_max -max_paths 20 -report_unconstrained -file fpga_timing.rpt
report_clocks                   -file fpga_clocks.rpt
report_io                       -file fpga_io_placement.rpt
write_checkpoint -force ${top}_routed.dcp

source $root/scripts/fmax.tcl
source $root/scripts/io_report.tcl

set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
puts "RD68032-FPGA: worst slack $wns ns, hold $whs ns, every path"
rd_report_fmax "RD68032-FPGA: clk_core" clk_core clk_core
rd_report_fmax "RD68032-FPGA: clk_bus"  clk_bus  clk_bus
rd_report_fmax "RD68032-FPGA: clk_core to clk_bus" clk_core clk_bus
rd_report_fmax "RD68032-FPGA: clk_bus to clk_core" clk_bus clk_core
set io_bad [rd_io_report RD68032-FPGA io.xdc.groups fpga_io.rpt]

puts "RD68032-FPGA: cells: LUT [llength [get_cells -hier -filter {PRIMITIVE_GROUP == LUT}]] \
     FF [llength [get_cells -hier -filter {PRIMITIVE_GROUP == FLOP_LATCH}]] \
     DSP [llength [get_cells -hier -filter {REF_NAME =~ DSP*}]] \
     BRAM [llength [get_cells -hier -filter {REF_NAME =~ RAMB*}]] \
     IOB FF [llength [get_cells -hier -filter {PRIMITIVE_GROUP == FLOP_LATCH && LOC =~ *LOGIC*}]]"

if {$wns < 0 || $whs < 0 || $io_bad} {
    puts "RD68032-FPGA: TIMING NOT MET"
    exit 1
}
puts "RD68032-FPGA: implementation ok"
exit 0
