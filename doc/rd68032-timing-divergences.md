# Where RD68032 takes a different number of clocks

RD68032's goals are RD68031's (`CLAUDE.md`): instruction cycle counts need not
match a real MC68030, but **every divergence is measured, reported and
justified**. Bus timing is not negotiable, and it is RD68031's, in bus clocks
(`doc/rd68032.md`). This file does for RD68032 what `doc/timing-divergences.md`
does for RD68031, and leans on it: a divergence RD68032 inherits from RD68031
is justified there.

`make VARIANT=rd68032 N=n cycles` measures every row of `tools/cycles.py`, at N=2
and at N=4, and holds the design to the counts frozen in `tools/cycles32.py`
(`tools/cycles.py freeze32` writes them). The target fails:
- on a row whose count changes, in either direction, in bus or in core clocks;
- on a row with no frozen count;
- on a row that takes **more bus clocks than RD68031** on either bus. That is the
  rule this file exists for: a faster core may not make any instruction slower.

The table at the end is generated from the frozen counts, both N side by side.

## How it is counted

The bench is RD68031's (`doc/timing-divergences.md`, M15): each instruction
in a loop, measured on the second, warm pass, on a synchronous 32-bit port
(STERM) and on an asynchronous one (DSACK), the data cache off unless the row
says `[D hit]`. Each cell is STERM / DSACK.

- **Core clocks** are exact: the `clk_core` rising edges from the boundary that
  begins the instruction to the one that ends it.
- **Bus clocks** are the `clk_bus` rising edges in the same span. An
  instruction shorter than a bus clock spans one edge or none, depending on
  where the loop puts it against the bus's phase: at N=4, `NOP` takes one core
  clock and shows 0 bus clocks. A row's bus count is that quantised figure, and
  its neighbours' absorb the rest; the totals, and the programs' clocks in
  `doc/rd68032.md`, are what to compare.

## Against RD68031

**No row takes more bus clocks than RD68031,** at either N, on either bus. The
check enforces it.

**In core clocks, no row takes more than N times RD68031's clocks.** 56 of the
152 rows take exactly RD68031's count in core clocks, so they run N times
faster. They are the register-to-register instructions, the branches, `DBcc`,
the divides, `MOVE` to and from SR and CCR, `LEA`, `JMP (A5)`, the `TRAPcc`
family. The other 96 take more core clocks than RD68031 takes clocks, for one
of these reasons, in the order they cost:

| Why | Rows | Example, RD68031 → N=2 core → N=4 core (STERM) |
|---|---|---|
| **The bus.** An operand, a fetch, a table search takes the bus clocks it takes on RD68031, and each is N core clocks. | every row with a bus access | `ADD.L (A0),D4`: 5 → 8 → 12 |
| **The request register** (X4). An operand request is registered before the data cache and the ATC see it: one core clock per request, data-cache hits included. | every operand access | `ADD.L (A0),D4 [D hit]`: 3 → 4 → 6 |
| **A unit's output register** (X5, `SLOW`). The shifter, the multiplier and the bit-field unit are read one core clock after their inputs. | 29 microwords | `LSL.L #1,D4`: 1 → 2 → 2; `MULU.W D1,D4`: 4 → 5 → 5; `BFEXTU D4{0:8},D5`: 3 → 5 → 5 |
| **An order on a bus edge** (X3). A `MOVEC` to a control register, an MMU instruction other than `PTEST` and `PLOAD`, and RTE's hand-back of an operand are given to the bus side on a bus edge, as RD68031 gives them. | those instructions | `MOVEC D4,SFC`: 3 → 4 → 6 |

None of these is a choice between two speeds. The bus and the orders on a bus
edge are what keeps the pins RD68031's. The request register and the output
registers are what makes the core meet 20 ns. `doc/rd68032.md` has what each
costs on real programs: the request register up to 10.7 % (`corners` at N=2)
and 3 % on the Linux boot (X4); the output registers up to 4.5 % and 0.2 % on
the Linux boot (X5).

**Rows that gain nothing.** At N=4 every row takes fewer bus clocks than on
RD68031. At N=2, 22 rows on the synchronous bus take RD68031's count:

- **One bus clock already:** `NOP`, `MOVEQ`, `ADDQ.L #1,D4`, `ABCD D0,D4`,
  `ADDX.L D0,D4`, `EXT.L D4`, `SWAP D4`. One or two core clocks span one bus
  edge, so at N=2 the bus count can't fall below one.
- **The shifts and rotates** (`LSL` twice, `ASL`, `ASR`, `ROL`, `ROXL`: six rows):
  one clock on RD68031, two core clocks here for the shifter's output register,
  so still one bus clock at N=2.
- **The register bit-field rows** (`BFTST`, `BFEXTU`, `BFFFO`, `BFCHG` on D4):
  the bit-field unit's output register, one core clock a waiting microword,
  and a bus clock where that clock moves the end past a bus edge.
- **Bound by the bus:** `ADDQ.L #1,(A0)`, `CLR.L (A0)`, `MOVE.L D0,(A2)`,
  `MOVE.L (A0),(A2)` and its `[D hit]` case. Each ends with a write, whose bus
  cycle takes RD68031's bus clocks; what the core does around it fits in the
  same span.

## Against UM 11

The manual's figure is UM 11.6's instruction-cache case (CC), as in
`doc/timing-divergences.md`; 144 of the 152 rows have one.

On the synchronous bus RD68031 takes more clocks than the manual on 38 rows.
RD68032 does on 9 at N=2 and on 1 at N=4. **Every one of them is above the
manual on RD68031 too**, and RD68032 takes fewer bus clocks than RD68031 on
each: the divergence is RD68031's, justified in `doc/timing-divergences.md`,
and RD68032 narrows it. RD68032 adds none.

| Row (STERM) | UM 11 CC | RD68031 | N=2 | N=4 |
|---|---:|---:|---:|---:|
| `ADD.L ([A0]),D4` | 12 | 18 | 13 | 9 |
| `ADD.L D4,(A0)` | 6 | 8 | 7 | 5 |
| `ADDI.W #1,(A0)` | 6 | 9 | 8 | 5 |
| `CMPM.L (A0)+,(A1)+` | 8 | 13 | 10 | 8 |
| `MOVEP.L (0,A0),D4` | 14 | 22 | 17 | 13 |
| `RTE (format 0)` | 18 | 27 | 20 | 14 |
| `RTE (coprocessor)` | 26 | 55 | 43 | 31 |
| `ILLEGAL` | 18 | 28 | 21 | 16 |
| `line A` | 18 | 28 | 21 | 16 |

`RTE (coprocessor)`, the one left at N=4, restores the longest frame in the
table, the coprocessor's mid-instruction frame (format $9, ten words). Its reads
are bus cycles, which a faster core does not shorten: RD68031's +29 becomes +17
at N=2 and +5 at N=4.

## Totals

| | STERM bus | DSACK bus | STERM core | DSACK core |
|---|---:|---:|---:|---:|
| RD68031, the table | 2,202 | 2,310 | | |
| N=2, the table | 1,742 | 1,864 | 3,418 | 3,662 |
| N=4, the table | 1,371 | 1,510 | 5,540 | 6,096 |
| UM 11's mix (RESET and the coprocessor aside): the manual 1,330 | | | | |
| RD68031, UM 11's mix | 1,075 | 1,156 | | |
| N=2, UM 11's mix | 736 | 824 | 1,420 | 1,596 |
| N=4, UM 11's mix | 454 | 554 | 1,862 | 2,262 |

On UM 11's mix RD68032 takes 0.55 of the manual's clocks on the synchronous
bus at N=2, and 0.34 at N=4, in bus clocks.

## The table

<!-- cycles:begin -- generated by tools/cycles.py; do not edit -->
| Instruction | UM 11 CC | RD68031 | N=2 bus | N=2 core | N=4 bus | N=4 core |
|---|---:|---:|---:|---:|---:|---:|
| `NOP` | 2 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `MOVEQ #1,D4` | 2 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `ADD.L D0,D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ADD.L (A0),D4` | 5 | 5 / 6 | 4 / 5 | 8 / 10 | 3 / 4 | 12 / 16 |
| `ADD.L (A0)+,D4` | 5 | 5 / 6 | 4 / 5 | 8 / 10 | 3 / 4 | 12 / 16 |
| `ADD.L -(A1),D4` | 6 | 5 / 6 | 4 / 5 | 8 / 10 | 3 / 4 | 12 / 16 |
| `ADD.L (8,A0),D4` | 6 | 6 / 7 | 5 / 6 | 10 / 12 | 4 / 5 | 16 / 20 |
| `ADD.L ($2000).W,D4` | 6 | 7 / 8 | 5 / 6 | 10 / 12 | 4 / 5 | 16 / 20 |
| `ADD.L ($2000).L,D4` | 6 | 8 / 9 | 6 / 7 | 12 / 14 | 4 / 5 | 16 / 20 |
| `ADD.L #imm,D4` | 6 | 4 / 4 | 2 / 2 | 4 / 4 | 1 / 1 | 4 / 4 |
| `ADD.L (3,A0,D3.L),D4` | 8 | 9 / 10 | 6 / 7 | 12 / 14 | 4 / 5 | 16 / 20 |
| `ADD.L ([A0]),D4` | 12 | 18 / 20 | 13 / 15 | 26 / 30 | 9 / 11 | 36 / 44 |
| `ADD.L D4,(A0)` | 6 | 8 / 9 | 7 / 8 | 13 / 15 | 5 / 6 | 19 / 23 |
| `CMP.L D0,D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `CMPA.L A0,A2` | 4 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `MULU.W D1,D4` | 28 | 4 / 4 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `MULU.L D1,D4` | 46 | 6 / 6 | 4 / 4 | 7 / 7 | 2 / 2 | 7 / 7 |
| `DIVU.W D1,D4` | 44 | 44 / 44 | 22 / 22 | 44 / 44 | 11 / 11 | 44 / 44 |
| `DIVS.W D1,D4` | 56 | 44 / 44 | 22 / 22 | 44 / 44 | 11 / 11 | 44 / 44 |
| `DIVU.L D1,D4` | 80 | 44 / 44 | 22 / 22 | 44 / 44 | 11 / 11 | 44 / 44 |
| `DIVS.L D1,D4` | 92 | 44 / 44 | 22 / 22 | 44 / 44 | 11 / 11 | 44 / 44 |
| `ADDQ.L #1,D4` | 2 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `ADDQ.L #1,(A0)` | 6 | 6 / 7 | 6 / 7 | 11 / 13 | 4 / 5 | 15 / 19 |
| `ADDI.L #imm,D4` | 6 | 4 / 4 | 2 / 2 | 4 / 4 | 1 / 1 | 4 / 4 |
| `ADDI.W #1,(A0)` | 6 | 9 / 10 | 8 / 9 | 15 / 17 | 5 / 6 | 19 / 23 |
| `ABCD D0,D4` | 4 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `ABCD -(A1),-(A2)` | 13 | 14 / 16 | 12 / 14 | 23 / 27 | 9 / 11 | 35 / 43 |
| `ADDX.L D0,D4` | 2 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `CMPM.L (A0)+,(A1)+` | 8 | 13 / 15 | 10 / 12 | 20 / 24 | 8 / 10 | 32 / 40 |
| `PACK D0,D4,#0` | 6 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `UNPK D0,D4,#0` | 8 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `CLR.L D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `CLR.L (A0)` | 5 | 2 / 2 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `NEG.L D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `EXT.L D4` | 4 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `NBCD D4` | 6 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ST D4` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `TAS D4` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `TAS (A0)` | 14 | 11 / 13 | 9 / 11 | 17 / 21 | 7 / 9 | 27 / 35 |
| `TST.L D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `TST.L (A0)` | 5 | 5 / 6 | 4 / 5 | 8 / 10 | 3 / 4 | 12 / 16 |
| `LSL.L #1,D4` | 4 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `LSL.L D1,D4` | 6 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ASL.L #1,D4` | 6 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ASR.L #1,D4` | 4 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ROL.L #1,D4` | 6 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ROXL.L #1,D4` | 12 | 1 / 1 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `LSL.W (A0)` | 7 | 8 / 9 | 7 / 8 | 13 / 15 | 5 / 6 | 19 / 23 |
| `BTST #3,D4` | 4 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `BTST D1,D4` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `BSET D1,D4` | 6 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `BTST D1,(A0)` | 7 | 8 / 9 | 6 / 7 | 11 / 13 | 4 / 5 | 17 / 21 |
| `BSET D1,(A0)` | 9 | 10 / 11 | 8 / 9 | 15 / 17 | 6 / 7 | 23 / 27 |
| `BTST #3,(A0)` | 7 | 10 / 11 | 7 / 8 | 13 / 15 | 4 / 5 | 17 / 21 |
| `BFTST D4{0:8}` | 8 | 2 / 2 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `BFEXTU D4{0:8},D5` | 10 | 3 / 3 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `BFINS D5,D4{0:8}` | 12 | 4 / 4 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `BFFFO D4{0:8},D5` | 20 | 3 / 3 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `BFCHG D4{0:8}` | 14 | 4 / 4 | 4 / 4 | 7 / 7 | 2 / 2 | 7 / 7 |
| `BFEXTU (A0){0:8},D5` | 14 | 11 / 12 | 9 / 10 | 17 / 19 | 6 / 7 | 23 / 27 |
| `BFINS D5,(A0){0:8}` | 14 | 13 / 14 | 9 / 10 | 18 / 20 | 6 / 7 | 24 / 28 |
| `BFTST (A0){4:32}` | 16 | 12 / 14 | 10 / 12 | 19 / 23 | 7 / 9 | 29 / 37 |
| `BRA.S (taken)` | 6 | 6 / 6 | 3 / 3 | 6 / 6 | 1 / 1 | 6 / 6 |
| `BRA.W (taken)` | 6 | 6 / 6 | 3 / 3 | 6 / 6 | 1 / 1 | 6 / 6 |
| `BRA.L (taken)` | 6 | 8 / 8 | 4 / 4 | 8 / 8 | 2 / 2 | 8 / 8 |
| `BEQ.S (not taken)` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `BEQ.W (not taken)` | 6 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `BEQ.L (not taken)` | 6 | 5 / 5 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `DBF (count not expired)` | 6 | 6 / 6 | 3 / 3 | 6 / 6 | 1 / 1 | 6 / 6 |
| `DBF (count expired)` | 10 | 4 / 4 | 2 / 2 | 4 / 4 | 1 / 1 | 4 / 4 |
| `DBT (cc true)` | 6 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `EXG D0,D4` | 4 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `SWAP D4` | 4 | 1 / 1 | 1 / 1 | 1 / 1 | 0 / 0 | 1 / 1 |
| `MOVE SR,D4` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `MOVE D0,CCR` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `MOVE #$2700,SR` | 10 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `MOVE A0,USP` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `MOVEC CACR,D4` | 6 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `MOVEC D4,SFC` | 12 | 3 / 3 | 2 / 2 | 4 / 4 | 1 / 1 | 6 / 6 |
| `MOVEM.L D0-D3,(A2)` | 14 | 17 / 17 | 11 / 14 | 21 / 27 | 8 / 11 | 33 / 45 |
| `MOVEM.L (A0),D4-D5` | 18 | 15 / 17 | 11 / 13 | 21 / 25 | 7 / 9 | 29 / 37 |
| `MOVEP.L D4,(0,A2)` | 14 | 18 / 18 | 13 / 13 | 26 / 26 | 8 / 11 | 32 / 44 |
| `MOVEP.L (0,A0),D4` | 14 | 22 / 26 | 17 / 21 | 34 / 42 | 13 / 17 | 52 / 68 |
| `MOVES.L (A0),D4` | 9 | 11 / 12 | 7 / 8 | 14 / 16 | 5 / 6 | 20 / 24 |
| `MOVE.L D0,D4` | 2 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `MOVEA.L A0,A4` | 2 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `MOVE.W #1,D4` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `MOVE.L #imm,D4` | 6 | 4 / 4 | 2 / 2 | 4 / 4 | 1 / 1 | 4 / 4 |
| `MOVE.L D0,(A2)` | 3 | 3 / 3 | 3 / 3 | 5 / 5 | 2 / 2 | 7 / 7 |
| `MOVE.L D0,-(A2)` | 4 | 4 / 4 | 3 / 3 | 6 / 6 | 2 / 2 | 8 / 8 |
| `MOVE.L (A0),D4` | 5 | 5 / 6 | 4 / 5 | 8 / 10 | 3 / 4 | 12 / 16 |
| `MOVE.L (8,A0),D4` | 6 | 6 / 7 | 5 / 6 | 10 / 12 | 4 / 5 | 16 / 20 |
| `MOVE.L (3,A0,D3.L),D4` | 8 | 9 / 10 | 6 / 7 | 12 / 14 | 4 / 5 | 16 / 20 |
| `MOVE.L (A0),(A2)` | 7 | 6 / 7 | 6 / 7 | 11 / 13 | 4 / 5 | 15 / 19 |
| `MOVE.L (A0)+,(A2)+` | 7 | 7 / 8 | 6 / 7 | 12 / 14 | 4 / 5 | 16 / 20 |
| `ORI #0,CCR` | 12 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `ANDI #$FFFF,SR` | 12 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `LEA (A0),A4` | 4 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `LEA (8,A0),A4` | 4 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `PEA (A0)` | 6 | 6 / 6 | 4 / 4 | 7 / 7 | 2 / 2 | 7 / 7 |
| `LINK.W A4,#-8` | 4 | 6 / 6 | 4 / 4 | 8 / 8 | 2 / 2 | 10 / 10 |
| `LINK.L A4,#-8` | 6 | 8 / 8 | 5 / 5 | 10 / 10 | 3 / 3 | 12 / 12 |
| `UNLK A4` | 5 | 7 / 8 | 5 / 6 | 10 / 12 | 4 / 6 | 14 / 22 |
| `JMP (A5)` | 6 | 6 / 6 | 3 / 3 | 6 / 6 | 1 / 1 | 6 / 6 |
| `JSR (A4) [own line]` | 6 | 9 / 9 | 6 / 6 | 11 / 11 | 4 / 4 | 13 / 13 |
| `BSR.S` | 6 | 9 / 9 | 6 / 6 | 11 / 11 | 3 / 3 | 11 / 11 |
| `RTS` | 9 | 7 / 9 | 5 / 7 | 11 / 15 | 4 / 6 | 19 / 27 |
| `RTR` | 12 | 15 / 17 | 11 / 13 | 22 / 26 | 8 / 11 | 32 / 44 |
| `RTD #4` | 10 | 11 / 12 | 7 / 9 | 14 / 18 | 5 / 7 | 22 / 30 |
| `RTE (format 0)` | 18 | 27 / 31 | 20 / 24 | 39 / 47 | 14 / 19 | 57 / 77 |
| `RTE (coprocessor)` | 26 | 55 / 63 | 43 / 51 | 85 / 101 | 31 / 40 | 125 / 161 |
| `CHK.L D1,D4 (in range)` | 8 | 5 / 5 | 3 / 3 | 5 / 5 | 1 / 1 | 5 / 5 |
| `CHK2.L (A0),D4` | 21 | 20 / 22 | 13 / 15 | 26 / 30 | 8 / 10 | 34 / 42 |
| `CMP2.L (A0),D4` | 23 | 19 / 21 | 13 / 15 | 25 / 29 | 8 / 10 | 33 / 41 |
| `CAS.L (unsuccessful)` | 13 | 12 / 13 | 8 / 9 | 15 / 17 | 5 / 6 | 19 / 23 |
| `CAS.L (successful)` | 15 | 15 / 17 | 11 / 13 | 22 / 26 | 8 / 11 | 32 / 44 |
| `CAS2.L (successful)` | 24 | 34 / 38 | 24 / 28 | 48 / 56 | 17 / 22 | 68 / 88 |
| `TRAPV (no trap)` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `TRAPF` | 4 | 2 / 2 | 1 / 1 | 2 / 2 | 0 / 0 | 2 / 2 |
| `TRAPF.W` | 6 | 3 / 3 | 2 / 2 | 3 / 3 | 1 / 1 | 3 / 3 |
| `TRAPF.L` | 8 | 4 / 4 | 2 / 2 | 4 / 4 | 1 / 1 | 4 / 4 |
| `TRAP #0 [own line]` | 18 | 24 / 27 | 17 / 21 | 35 / 43 | 13 / 18 | 55 / 75 |
| `ILLEGAL` | 18 | 28 / 32 | 21 / 26 | 42 / 52 | 16 / 22 | 64 / 88 |
| `line A` | 18 | 28 / 32 | 21 / 26 | 42 / 52 | 16 / 22 | 64 / 88 |
| `RESET` | 518 | 515 / 515 | 514 / 514 | 1027 / 1027 | 513 / 513 | 2051 / 2051 |
| `FNOP` | 18 | 18 / 18 | 14 / 14 | 27 / 27 | 10 / 10 | 41 / 41 |
| `FBEQ.W (taken)` | 20 | 21 / 21 | 15 / 15 | 30 / 30 | 11 / 11 | 44 / 44 |
| `FBEQ.W (not taken)` | 18 | 18 / 18 | 14 / 14 | 27 / 27 | 10 / 10 | 41 / 41 |
| `FSEQ D0` | 18 | 22 / 22 | 16 / 16 | 31 / 31 | 11 / 11 | 45 / 45 |
| `FMOVE.L D0,FPCR` | 28 | 25 / 25 | 21 / 21 | 41 / 41 | 17 / 17 | 69 / 69 |
| `FMOVE.L FPCR,D0` | 31 | 27 / 27 | 23 / 23 | 45 / 45 | 18 / 18 | 73 / 73 |
| `FMOVE.L (A0),FPCR` | 35 | 28 / 29 | 24 / 25 | 47 / 49 | 20 / 21 | 81 / 85 |
| `FMOVEM.L FPcr*3,(A0)` | 47 | 43 / 45 | 37 / 40 | 73 / 79 | 32 / 35 | 129 / 141 |
| `FMOVEM.X (A0),FP0-FP2` | 130 | 87 / 96 | 78 / 87 | 155 / 173 | 72 / 81 | 289 / 325 |
| `FMOVEM.X FP0-FP2,-(A7)` | 118 | 91 / 97 | 81 / 87 | 161 / 173 | 73 / 82 | 293 / 329 |
| `FSAVE -(A7) (idle)` | 58 | 63 / 63 | 50 / 55 | 100 / 110 | 45 / 51 | 180 / 204 |
| `FRESTORE (A7)+ (idle)` | 63 | 65 / 72 | 57 / 64 | 113 / 127 | 49 / 57 | 195 / 227 |
| `ADD.L (A0),D4 [D hit]` | 4 | 3 / 3 | 2 / 2 | 4 / 4 | 2 / 2 | 6 / 6 |
| `ADD.L -(A1),D4 [D hit]` | 5 | 4 / 4 | 3 / 3 | 5 / 5 | 2 / 2 | 7 / 7 |
| `ADD.L (8,A0),D4 [D hit]` | 5 | 4 / 4 | 3 / 3 | 6 / 6 | 2 / 2 | 6 / 6 |
| `ADD.L ([A0]),D4 [D hit]` | 12 | 14 / 14 | 8 / 8 | 17 / 17 | 4 / 4 | 17 / 17 |
| `MOVE.L (A0),(A2) [D hit]` | 6 | 4 / 4 | 4 / 4 | 7 / 7 | 3 / 3 | 9 / 9 |
| `CMPM.L (A0)+,(A1)+ [D hit]` | 8 | 9 / 9 | 6 / 6 | 13 / 13 | 4 / 4 | 15 / 15 |
| `TAS (A0) [D hit]` | 14 | 11 / 13 | 9 / 11 | 17 / 21 | 7 / 9 | 25 / 33 |
| `PMOVE TC,(A0)` | -- | 13 / 13 | 8 / 8 | 15 / 15 | 4 / 4 | 15 / 15 |
| `PMOVE (A0),TC` | -- | 18 / 19 | 11 / 12 | 22 / 24 | 7 / 8 | 28 / 32 |
| `PMOVE (A0),TT0` | -- | 18 / 19 | 11 / 12 | 22 / 24 | 7 / 8 | 28 / 32 |
| `PMOVE.Q CRP,(A0)` | -- | 15 / 15 | 9 / 10 | 17 / 19 | 6 / 7 | 23 / 27 |
| `PMOVE MMUSR,(A0)` | -- | 13 / 13 | 8 / 8 | 15 / 15 | 4 / 4 | 15 / 15 |
| `PFLUSHA` | -- | 7 / 7 | 4 / 4 | 8 / 8 | 2 / 2 | 10 / 10 |
| `PFLUSH #0,#0` | -- | 7 / 7 | 4 / 4 | 8 / 8 | 2 / 2 | 10 / 10 |
| `PTESTR #1,(A0),#0` | -- | 13 / 13 | 7 / 7 | 14 / 14 | 4 / 4 | 18 / 18 |
<!-- cycles:end -->
