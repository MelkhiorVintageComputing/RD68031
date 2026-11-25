#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Copyright 2026 Romain Dolbeau
# Source location: https://github.com/MelkhiorVintageComputing/RD68031

"""The RD68031 changes RD68032's forked modules have not taken yet.

rtl/rd68032/FORKS names each module RD68032 has copied, the RD68031 file it was
copied from, and the RD68031 commit the copy is current with. This lists, per
module, the commits since then that touched that file, on each branch given
(default: master and HEAD), and exits 1 if there are any, so that a port is
never forgotten:

    python3 tools/fork_diff.py [--forks rtl/rd68032/FORKS] [ref ...]

A file whose RD68031 side is generated (rtl/gen/) is listed in FORKS the same
way. Porting a change means editing the rd68032_ copy, then moving the commit in
FORKS to the one ported up to.
"""

import argparse
import subprocess
import sys


def git(*args):
    return subprocess.run(('git',) + args, check=True, capture_output=True,
                          text=True).stdout


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--forks', default='rtl/rd68032/FORKS')
    ap.add_argument('refs', nargs='*', default=['master', 'HEAD'])
    a = ap.parse_args()

    pending = 0
    with open(a.forks) as f:
        for line in f:
            line = line.split('#', 1)[0].split()
            if not line:
                continue
            mod, path, base = line
            seen = set()
            for ref in a.refs:
                out = git('log', '--format=%h %s', f'{base}..{ref}', '--', path)
                for c in out.splitlines():
                    if c not in seen:
                        seen.add(c)
                        print(f'{mod:10} {path:28} {ref:8} {c}')
            pending += len(seen)
    if pending:
        print(f'fork_diff: {pending} RD68031 change(s) not ported to RD68032')
        return 1
    print('fork_diff: every forked module is current')
    return 0


if __name__ == '__main__':
    sys.exit(main())
