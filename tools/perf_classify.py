#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

"""What a core at N times the bus clock could gain: RD68032's milestone X1.

Reads the PERF lines sim/models/rd68031_perf.sv (and rd-virt, with
RDVIRT_PERF=1) print, which put each bus clock of a run on RD68031 in one class:
idle, retire, div, bus, start, internal. Then, per workload:

    work      = clocks - idle
    core      = retire + div                     clocks of core work
    T_mid(N)  = max(busy, bus + start + (core + internal) / N)
    T_opt(N)  = max(busy, bus + (core + start + internal) / N)
    T_pess(N) = max(busy, bus + start + internal + core / N)

`start` is a stall with the bus idle and a request at it: the clock between a
request and its S0, which a faster core does not shorten (S0 waits for a bus
edge), or a cache answering, which it does. `internal` is a stall with nothing
asked of the bus: the core's own latency. T_mid takes the first reading of
each, T_opt counts both as core time and T_pess both as fixed. All keep the
bus waits as they are -- the same transfers, at the same bus clock -- and none
goes below `busy`, the clocks the bus unit was not idle. The speedup is work / T. It is an estimate, not a proof: a
faster core issues its requests earlier, which can hide a bus wait, or expose
one that a microword used to overlap.

    python3 tools/perf_classify.py [--n 2,4] LOG... [--map MAP...]

With --map, the per-micro-address files of +perfmap= (or RDVIRT_PERFMAP=)
summed and folded onto the microcode routine each address is in (the last
label at or below it, every label at that address, tools/ucode/program.py):
where the core clocks go,
which is where X5 retimes.
"""

import argparse
import os
import re
import sys

PERF = re.compile(r'^PERF (\S+) (.*)$')


def read_perf(paths):
    rows = []
    for p in paths:
        with open(p, errors='replace') as f:
            for line in f:
                m = PERF.match(line.strip())
                if not m:
                    continue
                kv = dict(x.split('=') for x in m.group(2).split())
                tag = m.group(1)
                if tag == '-':
                    tag = os.path.splitext(os.path.basename(p))[0]
                rows.append((tag, {k: int(v) for k, v in kv.items()}))
    return rows


def estimate(r, n):
    work = r['clocks'] - r['idle']
    core = r['retire'] + r['div']
    st, it = r.get('start', 0), r['internal']
    mid = max(r['busy'], r['bus'] + st + (core + it) / n)
    opt = max(r['busy'], r['bus'] + (core + st + it) / n)
    pess = max(r['busy'], r['bus'] + st + it + core / n)
    return work, mid, opt, pess


def pct(a, b):
    return 100.0 * a / b if b else 0.0


def table(rows, ns):
    hdr = ('| Workload | work clocks | insns | retire | div | bus | start | internal | busy |'
           + ''.join(f' N={n} |' for n in ns))
    print(hdr)
    print('|' + '---|' * (9 + len(ns)))
    for tag, r in rows:
        work = r['clocks'] - r['idle']
        cells = [tag, f'{work:,}', f"{r['insns']:,}"]
        for k in ('retire', 'div', 'bus', 'start', 'internal', 'busy'):
            cells.append(f'{pct(r.get(k, 0), work):.1f} %')
        for n in ns:
            _, mid, opt, pess = estimate(r, n)
            cells.append(f'**{work / mid:.2f}×** ({work / pess:.2f}–{work / opt:.2f})')
        print('| ' + ' | '.join(cells) + ' |')


def routines():
    sys.path.insert(0, os.path.join(os.path.dirname(__file__), 'ucode'))
    import program  # noqa: E402  (tools/ucode, run for its side effects)
    # The assembler merges identical microwords, so one address can carry the
    # labels of several routines: the plain end-of-instruction DECODE word is
    # every routine's that ends on it. Name an address by all of them.
    names = {}
    for n, a in program.LABELS.items():
        names.setdefault(a, []).append(n)
    labels = []
    for a in sorted(names):
        ns = sorted(names[a])
        labels.append((a, '/'.join(ns[:3]) + (f' (+{len(ns) - 3})' if len(ns) > 3 else '')))
    return labels


def fold(maps, top):
    labels = routines()
    import bisect
    addrs = [a for a, _ in labels]
    acc = {}
    for p in maps:
        with open(p) as f:
            for line in f:
                v = [int(x) for x in line.split()]
                if len(v) == 5:
                    v = v[:4] + [0] + v[4:]
                if len(v) != 6:
                    continue
                i = bisect.bisect_right(addrs, v[0]) - 1
                name = labels[i][1] if i >= 0 else '?'
                a = acc.setdefault(name, [0, 0, 0, 0, 0])
                for k in range(5):
                    a[k] += v[k + 1]
    tot = [sum(a[k] for a in acc.values()) for k in range(5)]
    core_tot = tot[0] + tot[1] + tot[4]
    print()
    print(f'Core clocks (retire + div + internal) by microcode routine, '
          f'the {top} largest of {len(acc)}:')
    print()
    print('| Routine | retire | div | internal | start | bus | share of core clocks |')
    print('|---|---|---|---|---|---|---|')
    order = sorted(acc.items(), key=lambda kv: -(kv[1][0] + kv[1][1] + kv[1][4]))
    for name, a in order[:top]:
        c = a[0] + a[1] + a[4]
        print(f'| `{name}` | {a[0]:,} | {a[1]:,} | {a[4]:,} | {a[3]:,} | {a[2]:,} | '
              f'{pct(c, core_tot):.1f} % |')


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('logs', nargs='*')
    ap.add_argument('--n', default='2,4')
    ap.add_argument('--map', nargs='*', default=[])
    ap.add_argument('--top', type=int, default=30)
    a = ap.parse_args()
    ns = [int(x) for x in a.n.split(',')]
    rows = read_perf(a.logs)
    if rows:
        table(rows, ns)
    if a.map:
        fold(a.map, a.top)
    if not rows and not a.map:
        print('perf_classify: no PERF lines', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
