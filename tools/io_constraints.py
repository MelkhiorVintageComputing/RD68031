#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

"""RD68032's pin timing, from the MC68030's AC specifications (doc/rd68032.md, X6).

    io_constraints.py xdc|sdc <bus period ns> <N> <out file>

Writes the clock and I/O constraints of fpga/rd68032_fpga_top for Vivado (xdc)
or Quartus (sdc). The numbers are the MC68030EC's own, from
Inputs/doc/MC68030_Doc_More_Readable/MC68030EC_split/ac-electrical-specifications.csv,
in the column of the slowest part that runs at the bus clock: a board built for
a 25 MHz MC68030 gets the 25 MHz part's timing at the socket.

The reference. Every bus edge, rising or falling, is a rising edge of clk_core
(N is even), and the PLL puts clk_core's edges on the board clock's. So the pins
are timed against a virtual clock at the core's rate, aligned with CLK:

- an output the part drives within `max` ns of a clock edge, and not before
  `min` ns after it, gets an output delay of Tcore - max (-max) and -min (-min):
  whichever core edge launches it, the pin settles within `max` ns of that edge,
  which is a bus edge, and changes no sooner than `min` ns after it;
- an input the part needs `setup` ns before an edge and `hold` ns after it gets
  an input delay of Tcore - setup (-max) and hold (-min).

The specifications each group is held to are in GROUPS, below, by number.
"""

import csv
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV = os.path.join(ROOT, 'Inputs', 'doc', 'MC68030_Doc_More_Readable',
                   'MC68030EC_split', 'ac-electrical-specifications.csv')

# The speed grades, as the CSV's columns name them, and each one's highest
# frequency in MHz.
GRADES = [('f20', 20.0), ('f25', 25.0), ('f33', 33.33), ('f40', 40.0), ('f50', 50.0)]

# Outputs: (ports, specifications of the latest change, specifications of the
# earliest), each a list of (number, 'min' or 'max'). The port takes the
# smallest maximum and the largest minimum of its list: the strictest of the
# edges it changes on.
#
# - #7 and #16, a pin released, allow 40 ns; the release is held to the pin's
#   valid time instead, which is stricter. The enable is timed to the same port.
# - AS, DS and CBREQ: #9's 3 ns is the assertion's earliest; #12 lets the
#   negation come at 0 ns. Both are held to 3.
# - The data: #53, held 3 ns after the clock's rising edge on a write.
# - RESET is open drain and has no clock-referenced output timing (#56 is its
#   width, 512 clocks); it is not timed out.
OUTPUTS = [
    ('A[*] FC[*] SIZ[*] RMC_N CIOUT_N IPEND_N',
     [('6', 'max')], [('8', 'min')]),
    ('ECS_N OCS_N',
     [('6A', 'max'), ('12A', 'max')], [('6A', 'min'), ('12A', 'min')]),
    ('AS_N DS_N CBREQ_N',
     [('9', 'max'), ('12', 'max')], [('9', 'min'), ('12', 'min')]),
    ('RW',
     [('18', 'max'), ('20', 'max')], [('18', 'min'), ('20', 'min')]),
    ('D[*]',
     [('23', 'max')], [('53', 'min')]),
    ('DBEN_N',
     [('40', 'max'), ('41', 'max'), ('42', 'max'), ('43', 'max')],
     [('40', 'min'), ('41', 'min'), ('42', 'min'), ('43', 'min')]),
    ('BG_N',
     [('33', 'max'), ('34', 'max')], [('33', 'min'), ('34', 'min')]),
    ('STATUS_N REFILL_N',
     [('62', 'max'), ('63', 'max')], [('62', 'min'), ('63', 'min')]),
]

# An asynchronous read's data hold: #12's minimum plus #29's, 0 ns.
HOLD0 = '12+29'

# Inputs: (ports, setup specifications, hold specifications), each the largest
# of its list.
#
# - The asynchronous inputs (#47A, #47B) are taken through synchronisers. Their
#   setup and hold are what guarantees recognition on a given edge (UM 5.x,
#   "asynchronous inputs"), so they are timed to the first rank.
# - STERM, CIIN and CBACK are synchronous (#60, #61).
# - The data: #27 (asynchronous) and #60 (synchronous) before the edge. After
#   it, #30's 8 ns for a synchronous read, but an asynchronous read's data need
#   only stay until AS and DS are negated (#29, 0 ns), which may be at the very
#   edge that latches it (#12, 0 ns, the end of S4): 0 ns of hold. HOLD0 below.
INPUTS = [
    ('DSACK_N[*] BERR_N HALT_N AVEC_N IPL_N[*] BR_N BGACK_N RESET_N CDIS_N MMUDIS_N',
     ['47A'], ['47B']),
    ('STERM_N CIIN_N CBACK_N',
     ['60'], ['61']),
    ('D[*]',
     ['27', '60'], [HOLD0]),
]


def load():
    rows = {}
    with open(CSV, newline='') as f:
        for r in csv.DictReader(f):
            # #45 and #45A have two rows each, by condition; none is used here.
            rows.setdefault(r['num'], r)
    return rows


def grade(bus_mhz):
    for g, fmax in GRADES:
        if bus_mhz <= fmax + 1e-6:
            return g
    sys.exit(f'io_constraints: no MC68030 runs its bus at {bus_mhz:.2f} MHz')


def val(rows, g, num, which):
    if num == HOLD0:
        return 0.0
    v = rows[num][f'{g}_{which}']
    if v == '':
        sys.exit(f'io_constraints: specification {num} has no {which} at {g}')
    return float(v)


def main():
    if len(sys.argv) != 5 or sys.argv[1] not in ('xdc', 'sdc'):
        sys.exit(__doc__)
    tool, tb, n, out = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    if n % 2:
        sys.exit('io_constraints: N must be even')
    tc = tb / n
    rows = load()
    g = grade(1000.0 / tb)

    def ports(p):
        return '[get_ports {%s}]' % p

    lines = [
        '# Generated by tools/io_constraints.py: do not edit.',
        f'# RD68032 at a {1000.0 / tb:.2f} MHz bus, N={n}: the MC68030EC\'s',
        f'# {g[1:]} MHz column (ac-electrical-specifications.csv).',
        '',
        f'create_clock -period {tb:.3f} -name CLK -waveform {{0.000 {tb / 2:.3f}}} [get_ports CLK]',
    ]
    if tool == 'sdc':
        lines += ['derive_pll_clocks']
    lines += [
        '# The board\'s clock at the core\'s rate: every bus edge is one of its',
        '# rising edges (tools/io_constraints.py).',
        f'create_clock -period {tc:.3f} -name vclk_core -waveform {{0.000 {tc / 2:.3f}}}',
    ]
    if tool == 'sdc':
        lines += ['derive_clock_uncertainty']
    # RST_N is the wrapper's, not an MC68030 pin: the PLL's lock and the board's
    # reset, synchronised (rst_q) and held for the core's reset. Nothing on the
    # bus is timed against it, and the pins it releases were released in a
    # reset, not at a bus edge. RESET_N is open drain and driven by RESET's 512
    # clocks (UM 7.8), which no edge-relative specification bounds.
    rst = 'get_cells rst_q_reg*' if tool == 'xdc' else 'get_registers rst_q*'
    lines += [
        '',
        'set_false_path -from [get_ports RST_N]',
        f'set_false_path -from [{rst}]',
        'set_false_path -to [get_ports RESET_N]',
        '',
    ]
    report = []
    for p, mx, mn in OUTPUTS:
        dmax = min(val(rows, g, s, w) for s, w in mx)
        dmin = max(val(rows, g, s, w) for s, w in mn)
        lines.append(f'# {p}: settled within {dmax:g} ns of the edge, no change before {dmin:g} ns'
                     f' ({", ".join(sorted(set("#" + s for s, _ in mx + mn)))})')
        lines.append(f'set_output_delay -clock vclk_core -max {tc - dmax:.3f} {ports(p)}')
        lines.append(f'set_output_delay -clock vclk_core -min {-dmin if dmin else 0.0:.3f} {ports(p)}')
        report.append(('out', p, dmax, dmin))
    for p, su, ho in INPUTS:
        s = max(val(rows, g, x, 'min') for x in su)
        h = max(val(rows, g, x, 'min') for x in ho)
        lines.append(f'# {p}: set up {s:g} ns before the edge, held {h:g} ns after'
                     f' ({", ".join("#" + x for x in su + [y for y in ho if y != HOLD0])})')
        lines.append(f'set_input_delay -clock vclk_core -max {tc - s:.3f} {ports(p)}')
        lines.append(f'set_input_delay -clock vclk_core -min {h:.3f} {ports(p)}')
        report.append(('in', p, s, h))
    # The port size (rd68032_biu's dsack_e, X6). DSACKx are sampled a second
    # time on the rising edge after the falling edge that recognised the
    # cycle's end, for the port size, as RD68031 reads them in that half clock.
    # That sample is not held to #47A: the first DSACKx was set up #47A before
    # the recognising edge, the other is valid within #31A of it, and the
    # rising edge is half a bus clock after. So the pins are valid
    # tb/2 + #47A - #31A before it, and the path from them to that register has
    # that long. A maximum delay from the pins, which both tools count from
    # their input delay (tc - #47A, above): so that, plus the budget. Vivado's
    # -datapath_only leaves out the clocks' skew, which the input delay already
    # stands for, and the hold check, which #47B's above still covers for the
    # register that needs it (dsack_f).
    s47 = val(rows, g, '47A', 'min')
    s31 = val(rows, g, '31A', 'max')
    budget = tb / 2 + s47 - s31
    lines.append(f'# DSACKx to the port-size sample: valid {budget:g} ns before its edge'
                 f' (half a bus clock, #47A, #31A)')
    if tool == 'xdc':
        lines.append(f'set_max_delay -datapath_only {tc - s47 + budget:.3f} -from [get_ports {{DSACK_N[*]}}]'
                     ' -to [get_cells -hier -filter {NAME =~ *u_biu/dsack_e_reg*}]')
    else:
        lines.append(f'set_max_delay {tc - s47 + budget:.3f} -from [get_ports {{DSACK_N[*]}}]'
                     ' -to [get_registers {*u_biu|dsack_e*}]')
    report.append(('in', 'DSACK_N[*]', budget, val(rows, g, '47B', 'min'), '*u_biu/dsack_e_reg*'))
    with open(out, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    # The budget, for scripts/io_report.tcl, scripts/fpga_sta.tcl and the
    # reader: one line per group -- direction, pins, the limits, and the
    # registers the group's paths end at, when it is not all of them.
    with open(out + '.groups', 'w') as f:
        for r in report:
            f.write('%s\t%s\t%g\t%g\t%s\n' % (r + ('',) * (5 - len(r))))


if __name__ == '__main__':
    main()
