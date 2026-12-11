# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

# RD68032's pins against the MC68030's AC specifications, in Vivado (sourced by
# scripts/fpga.tcl). The groups and their limits are tools/io_constraints.py's
# (io.xdc.groups): for each, the worst path to or from its pins, as the time
# the part needs, beside the time the specification allows.
#
#   output: the latest the pin settles after its clock edge (the limit less the
#           slack), and the earliest it changes (the minimum plus the hold
#           slack);
#   input:  the setup and hold the part needs at the pin (the limit less the
#           slack). A negative hold is time to spare before the edge.
#
# Returns 1 if a group misses.

proc rd_io_report {tag groups rpt} {
    set bad 0
    set out [open $rpt w]
    set f [open $groups r]
    foreach line [split [string trim [read $f]] "\n"] {
        lassign [split $line "\t"] dir pins lmax lmin dest
        set ports [get_ports $pins]
        # A group timed to some of its registers only (the port-size sample).
        set to {}
        if {$dest ne ""} {
            set to [list -to [get_cells -hier -filter "NAME =~ $dest"]]
            append pins " to $dest"
        }
        if {$dir eq "out"} {
            set pmax [get_timing_paths -delay_type max -max_paths 1 -to $ports]
            set pmin [get_timing_paths -delay_type min -max_paths 1 -to $ports]
            set smax [get_property SLACK $pmax]
            set smin [get_property SLACK $pmin]
            set msg [format "%s: out %-40s settles %6.2f ns after the edge (limit %g), changes %6.2f ns after (limit %g)" \
                         $tag $pins [expr {$lmax - $smax}] $lmax [expr {$lmin + $smin}] $lmin]
        } else {
            set pmax [get_timing_paths -delay_type max -max_paths 1 -from $ports {*}$to]
            set pmin [get_timing_paths -delay_type min -max_paths 1 -from $ports {*}$to]
            set smax [get_property SLACK $pmax]
            set smin [get_property SLACK $pmin]
            # A path under a -datapath_only maximum has no hold check.
            if {$smin eq ""} {
                set smin 0
                set msg [format "%s: in  %-40s needs setup %6.2f ns (limit %g), no hold check" \
                             $tag $pins [expr {$lmax - $smax}] $lmax]
            } else {
                set msg [format "%s: in  %-40s needs setup %6.2f ns (limit %g), hold %6.2f ns (limit %g)" \
                             $tag $pins [expr {$lmax - $smax}] $lmax [expr {$lmin - $smin}] $lmin]
            }
        }
        if {$smax < 0 || $smin < 0} {
            set bad 1
            append msg "  MISSED"
        }
        puts $msg
        puts $out $msg
        puts $out "    setup: [get_property STARTPOINT_PIN $pmax] -> [get_property ENDPOINT_PIN $pmax]"
        if {$pmin ne ""} {
            puts $out "    hold:  [get_property STARTPOINT_PIN $pmin] -> [get_property ENDPOINT_PIN $pmin]"
        }
    }
    close $f
    close $out
    return $bad
}
