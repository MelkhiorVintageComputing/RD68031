# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032's pins against the MC68030's AC specifications, in Quartus: the
# counterpart of scripts/io_report.tcl, run under quartus_sta after
# scripts/fpga_quartus.tcl's fit.
#
#   quartus_sta -t scripts/fpga_sta.tcl <build>
#
# For each group of tools/io_constraints.py's (io.sdc.groups), the worst path
# over every operating condition the part has, as the time the part needs
# beside the time the specification allows; then every clock's worst setup
# and hold slack over the same conditions. Prints QUARTUS-IO lines, and
# exits non-zero if anything misses.

package require ::quartus::sta

# Absolute: project_open moves the working directory into the project.
set build [file normalize [lindex $quartus(args) 0]]
set top   rd68032_fpga_top
project_open -revision $top $build/$top
create_timing_netlist
read_sdc
update_timing_netlist

set f [open $build/io.sdc.groups r]
set groups [split [string trim [read $f]] "\n"]
close $f

# group -> {worst max slack, worst min slack}
array set wmax {}
array set wmin {}
array set cset {}
array set chold {}
foreach cond [get_available_operating_conditions] {
    set_operating_conditions $cond
    update_timing_netlist
    foreach line $groups {
        lassign [split $line "\t"] dir pins lmax lmin dest
        if {$dir eq "out"} {
            set sel [list -to [get_ports $pins]]
        } else {
            set sel [list -from [get_ports $pins]]
        }
        # A group timed to some of its registers only (the port-size sample):
        # Vivado's pattern, a/b/c_reg*, is Quartus' *a|b|c*.
        if {$dest ne ""} {
            regsub -all {/} [regsub {_reg\*$} $dest {*}] {|} qdest
            lappend sel -to [get_registers $qdest]
        }
        set rs [report_timing {*}$sel -setup -npaths 1 -file $build/fpga_io_detail.rpt -append]
        set rh [report_timing {*}$sel -hold  -npaths 1 -file $build/fpga_io_detail.rpt -append]
        set ss [lindex $rs 1]
        set sh [lindex $rh 1]
        # No path is no constraint broken (a hold check a maximum delay took).
        if {$ss eq ""} { set ss 1e9 }
        if {$sh eq ""} { set sh 1e9 }
        if {![info exists wmax($line)] || $ss < $wmax($line)} { set wmax($line) $ss }
        if {![info exists wmin($line)] || $sh < $wmin($line)} { set wmin($line) $sh }
    }
    foreach_in_collection c [get_clocks] {
        set name [get_clock_info -name $c]
        set s [lindex [report_timing -to_clock $name -setup -npaths 1 -file $build/fpga_clk_detail.rpt -append] 1]
        set h [lindex [report_timing -to_clock $name -hold  -npaths 1 -file $build/fpga_clk_detail.rpt -append] 1]
        if {$s ne "" && (![info exists cset($name)] || $s < $cset($name))} { set cset($name) $s }
        if {$h ne "" && (![info exists chold($name)] || $h < $chold($name))} { set chold($name) $h }
    }
}

set bad 0
foreach line $groups {
    lassign [split $line "\t"] dir pins lmax lmin dest
    if {$dest ne ""} { append pins " to $dest" }
    set smax $wmax($line)
    set smin $wmin($line)
    if {$dir eq "out"} {
        set msg [format "QUARTUS-IO: out %-40s settles %6.2f ns after the edge (limit %g), changes %6.2f ns after (limit %g)" \
                     $pins [expr {$lmax - $smax}] $lmax [expr {$lmin + $smin}] $lmin]
    } else {
        if {$smin >= 1e9} {
            set smin 0
            set msg [format "QUARTUS-IO: in  %-40s needs setup %6.2f ns (limit %g), no hold check" \
                         $pins [expr {$lmax - $smax}] $lmax]
        } else {
            set msg [format "QUARTUS-IO: in  %-40s needs setup %6.2f ns (limit %g), hold %6.2f ns (limit %g)" \
                         $pins [expr {$lmax - $smax}] $lmax [expr {$lmin - $smin}] $lmin]
        }
    }
    if {$smax < 0 || $smin < 0} { set bad 1; append msg "  MISSED" }
    puts $msg
}
foreach name [lsort [array names cset]] {
    puts [format "QUARTUS-IO: clock %s: worst setup slack %.3f ns, hold %.3f ns, every condition" \
              $name $cset($name) $chold($name)]
    if {$cset($name) < 0 || $chold($name) < 0} { set bad 1 }
}
delete_timing_netlist
project_close
exit $bad
