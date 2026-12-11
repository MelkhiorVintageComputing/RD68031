# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032 in context on an Intel part: fpga/rd68032_fpga_top.sv with its PLL,
# its pins and their timing against the MC68030's AC specifications
# (doc/rd68032.md, X6). The Quartus counterpart of scripts/fpga.tcl.
#
#   quartus_sh -t scripts/fpga_quartus.tcl <build> <family> <part> <icache> \
#              <coprocessor> <dcache> <N> <bus period ns> <clkgen file> <CLK pin>
#
# <build> holds rtl.f (rd68032_top's files) and io.sdc (tools/io_constraints.py).
# scripts/fpga_sta.tcl then reports the pins, under quartus_sta.

package require ::quartus::project
package require ::quartus::flow

proc main {} {
    lassign $::quartus(args) build family part icache coproc dcache n tb clkgen clkpin
    set top  rd68032_fpga_top
    set here [pwd]
    set proj $build/$top

    if {[project_exists $proj]} {
        project_open -revision $top $proj
    } else {
        project_new -revision $top $proj
    }
    set_global_assignment -name FAMILY $family
    set_global_assignment -name DEVICE $part
    if {[string match -nocase "max*10" $family]} {
        set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"
    }
    set_global_assignment -name TOP_LEVEL_ENTITY $top
    set_global_assignment -name PROJECT_OUTPUT_DIRECTORY [file join $here $build quartus_out]
    set_global_assignment -name SDC_FILE [file join $here $build io.sdc]
    set_global_assignment -name VERILOG_INPUT_VERSION SYSTEMVERILOG_2005
    set_global_assignment -name NUM_PARALLEL_PROCESSORS 4
    # Every pin at 3.3 V; an adapter to a 5 V MC68030 socket puts its level
    # shifters between them and the socket.
    set_global_assignment -name STRATIX_DEVICE_IO_STANDARD "3.3-V LVTTL"

    set_parameter -name N $n
    set_parameter -name BUS_PERIOD_NS $tb
    set_parameter -name ICACHE_ENTRIES $icache
    set_parameter -name COPROCESSOR $coproc
    set_parameter -name DCACHE_ENTRIES $dcache

    remove_all_global_assignments -name SYSTEMVERILOG_FILE
    set fp [open [file join $here $build rtl.f] r]
    foreach f [split [string trim [read $fp]] "\n"] {
        if {[string length [string trim $f]] > 0} {
            set_global_assignment -name SYSTEMVERILOG_FILE $f
        }
    }
    close $fp
    set_global_assignment -name SYSTEMVERILOG_FILE [file join $here $clkgen]
    set_global_assignment -name SYSTEMVERILOG_FILE [file join $here fpga rd68032_fpga_top.sv]

    # CLK on a dedicated clock input that reaches the PLL: CLOCK_50 of a
    # DE1-SoC (AF14), MAX10_CLK1_50 of a DE10-Lite (P11). The other pins are
    # the fitter's: there is no board.
    remove_all_instance_assignments -name VIRTUAL_PIN
    set_location_assignment PIN_$clkpin -to CLK

    # The inputs' first registers in the pins' own cells, as on Xilinx
    # (scripts/rd68032_fpga.xdc): rd68032_biu samples each termination pin
    # alone, and the synchronisers' first ranks are the others'. DSACKx have
    # two registers, and the one that needs it is the fitter's to find.
    remove_all_instance_assignments -name FAST_INPUT_REGISTER
    foreach p {D[*] DSACK_N[*] BERR_N HALT_N AVEC_N STERM_N CBACK_N CIIN_N
               IPL_N[*] BR_N BGACK_N RESET_N CDIS_N MMUDIS_N} {
        set_instance_assignment -name FAST_INPUT_REGISTER ON -to $p
    }

    export_assignments
    foreach tool {map fit sta} {
        if {[catch {execute_module -tool $tool} result]} {
            puts "QUARTUS: $tool FAILED: $result"
            project_close
            exit 1
        }
    }
    puts "QUARTUS: fit ok"
    project_close
}

if {[catch {main} result]} {
    puts "QUARTUS: script failed: $result"
    puts $::errorInfo
    exit 1
}
