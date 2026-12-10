# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# Quartus analysis and synthesis, and optionally the fit.
#
#   quartus_sh -t scripts/quartus.tcl <stage> <build> <top> <family> <part> \
#              <icache_entries> <coprocessor> <dcache_entries> \
#              [<sdc template> <N> <core period>]
#
# The last three are RD68032's (doc/rd68032.md): its two clocks' constraints,
# its clock ratio and its core period in ns. RD68031 passes none of them.
#
# <stage> is "map" (analysis and synthesis, the front-end check) or "fit" (place and
# route, for a second post-route frequency).
#
# Every port but the clocks is made a virtual pin. This design is a processor core, not a
# board design; without it Quartus tries to place 137 pins and the fit is about the
# package rather than the logic, which is also what Vivado's out-of-context mode
# avoids.

package require ::quartus::project
package require ::quartus::flow

# quartus_sh reports a failed script as "Error (23031): Evaluation of Tcl script
# unsuccessful" and throws the message away, which tells you nothing. Catch it here
# and print the stack, or every failure costs a bisection.
proc main {} {

    set stage   [lindex $::quartus(args) 0]
    set build   [lindex $::quartus(args) 1]
    set top     [lindex $::quartus(args) 2]
    set family  [lindex $::quartus(args) 3]
    set part    [lindex $::quartus(args) 4]
    set icache  [lindex $::quartus(args) 5]
    set coproc  [lindex $::quartus(args) 6]
    set dcache  [lindex $::quartus(args) 7]
    set sdct    [lindex $::quartus(args) 8]
    set rd_n    [expr {[llength $::quartus(args)] > 9  ? [lindex $::quartus(args) 9]  : 0}]
    set rd_tc   [expr {[llength $::quartus(args)] > 10 ? [lindex $::quartus(args) 10] : 0}]

    set proj $build/$top

    # project_new/project_open change the working directory to the project's, so
    # every path taken from the command line has to be made absolute first or it
    # silently stops resolving. Measured: "couldn't open build/rtl.f".
    set here [pwd]
    set rtlf [file join $here $build rtl.f]
    set sdc  [file join $here scripts rd68031.sdc]
    if {$rd_n > 0} {
        # The template's periods filled in (scripts/rd68032.sdc).
        set tb [expr {$rd_tc * $rd_n}]
        set f [open $sdct r]; set t [read $f]; close $f
        set t [string map [list @TC@ $rd_tc @HC@ [expr {$rd_tc / 2.0}] \
                               @TB@ $tb @HB@ [expr {$tb / 2.0}]] $t]
        set sdc [file join $here $build clocks.sdc]
        set f [open $sdc w]; puts -nonewline $f $t; close $f
    }

    if {[project_exists $proj]} {
        project_open -revision $top $proj
    } else {
        project_new -revision $top $proj
    }

    set_global_assignment -name FAMILY $family
    set_global_assignment -name DEVICE $part
    # A MAX 10 configures from its own flash, and only one of its configuration
    # modes carries initialised memory: without it Quartus will not infer the
    # microcode store as a ROM at all ("MIF is not supported for the selected
    # family") and builds it from half the part's logic elements.
    if {[string match -nocase "max 10" $family] || [string match -nocase "max10" $family]} {
        set_global_assignment -name INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"
    }
    set_global_assignment -name TOP_LEVEL_ENTITY $top
    set_global_assignment -name PROJECT_OUTPUT_DIRECTORY [file join $here $build quartus_out]
    set_global_assignment -name SDC_FILE $sdc
    set_global_assignment -name VERILOG_INPUT_VERSION SYSTEMVERILOG_2005
    set_global_assignment -name NUM_PARALLEL_PROCESSORS 4

    set_parameter -name ICACHE_ENTRIES $icache
    set_parameter -name COPROCESSOR $coproc
    set_parameter -name DCACHE_ENTRIES $dcache
    if {$rd_n > 0} {
        set_parameter -name N $rd_n
    }

    set fp [open $rtlf r]
    foreach f [split [string trim [read $fp]] "\n"] {
        if {[string length [string trim $f]] > 0} {
            set_global_assignment -name SYSTEMVERILOG_FILE [file join $here $f]
        }
    }
    close $fp

    # Out of context, by hand: everything but the clock becomes a virtual pin.
    # The project file keeps assignments from run to run, so they are cleared
    # first.
    remove_all_instance_assignments -name VIRTUAL_PIN
    if {$rd_n > 0} {
        # RD68032 (doc/rd68032.md, X5): every port but the two clocks, by its
        # name -- all of them end in _i, _o or _oe, or are rst_n -- and the two
        # clocks on dedicated clock inputs. The wildcard RD68031 uses also made
        # the clocks' input buffers virtual ("clock port is fed by virtual pin
        # clk_core~input"), so the clocks were driven from logic cells, one of
        # them 1.75 ns further from its global buffer than the other, and the
        # hold checks between the core side and the bus side measured that
        # skew -- which on a board, with both clocks from one PLL (X6), is not
        # there. Two clock inputs of a DE1-SoC and of a DE10-Lite; on any other
        # part the fitter places them.
        foreach pat {*_i* *_o* rst_n} {
            set_instance_assignment -name VIRTUAL_PIN ON -to $pat
        }
        set clkpins [dict create 5CSEMA5F31C6 {AF14 AA16} 10M50DAF484C6GES {P11 N14}]
        if {[dict exists $clkpins $part]} {
            lassign [dict get $clkpins $part] pc pb
            set_location_assignment PIN_$pc -to clk_core
            set_location_assignment PIN_$pb -to clk_bus
        }
    } else {
        set_instance_assignment -name VIRTUAL_PIN ON -to *
        set_instance_assignment -name VIRTUAL_PIN OFF -to clk
    }

    export_assignments

    if {$stage eq "map"} {
        if {[catch {execute_module -tool map} result]} {
            puts "QUARTUS: analysis and synthesis FAILED: $result"
            project_close
            exit 1
        }
        puts "QUARTUS: analysis and synthesis ok"
    } elseif {$stage eq "fit"} {
        foreach tool {map fit sta} {
            if {[catch {execute_module -tool $tool} result]} {
                puts "QUARTUS: $tool FAILED: $result"
                project_close
                exit 1
            }
        }
        puts "QUARTUS: fit ok"
    } else {
        puts "QUARTUS: unknown stage '$stage'"
        project_close
        exit 1
    }

    project_close
}

if {[catch {main} result]} {
    puts "QUARTUS: script failed: $result"
    puts $::errorInfo
    exit 1
}
