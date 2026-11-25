// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68031 -- where the clocks go: each rising edge of the core's clock is put in
// exactly one class, from the sequencer's own stall terms (rd68031_seq, `stall`)
// and the bus unit's idle flag. For RD68032's milestone X1 (doc/rd68032.md): the
// classes that are core work shrink with a faster core clock, the bus waits do
// not, and that bounds the speedup a core at N times the bus clock can give.
//
//   idle      reset, STOP, the double bus fault's halt: no work at all
//   retire    a microword retires                          -- core work
//   div       the divider runs, nothing else waits         -- core work
//   bus       stalled, a bus cycle under way               -- bus time
//   start     stalled, the bus idle with a request at it
//             (an operand, a fetch, a table search) that
//             has not begun, or a cache answering one      -- either
//   internal  stalled, the bus idle and nothing asked of
//             it: the core catching up with itself         -- core latency
//
// `bus` is the stall while the bus unit is not idle, whatever the microword
// waits for: a fetch or a posted write it cannot see past is as much the bus as
// its own operand. `busy` (not a class: it overlaps the others) counts every
// clock the bus unit is not idle, the floor no core speed goes below for the
// same bus traffic.
//
// Watches only; prints with +perf, at the end of the simulation, one line:
//   PERF <tag> clocks=<n> idle=<n> retire=<n> div=<n> bus=<n> start=<n>
//        internal=<n> busy=<n> insns=<n>
// and with +perfmap=<file>, the same classes per micro-address (the microword
// a clock belongs to), one line per address that took any:
//   <upc> <retire> <div> <bus> <start> <internal>
// tools/perf_classify.py reads both. The tag is +perf=<tag>, or "-".

`timescale 1ns / 1ps

module rd68031_perf (
    input logic clk,
    input logic rst_n,
    input logic retire,
    input logic at_decode,
    input logic stopped,
    input logic dbf,
    input logic div_stall,
    input logic bus_idle,
    input logic bus_asked,
    input logic [11:0] upc
);

  longint unsigned n_clk, n_idle, n_ret, n_div, n_bus, n_st, n_int, n_busy, n_ins;
  string tag, mapf;
  bit on;
  // Per micro-address: retire, div, bus, start, internal.
  longint unsigned per [0:4095][0:4];
  int fd, a;

  initial begin
    n_clk = 0; n_idle = 0; n_ret = 0; n_div = 0;
    n_bus = 0; n_st = 0; n_int = 0; n_busy = 0; n_ins = 0;
    on = $test$plusargs("perf");
    if (!$value$plusargs("perf=%s", tag)) tag = "-";
    if (!$value$plusargs("perfmap=%s", mapf)) mapf = "";
    for (a = 0; a < 4096; a++) begin
      per[a][0] = 0; per[a][1] = 0; per[a][2] = 0; per[a][3] = 0; per[a][4] = 0;
    end
  end

  always @(posedge clk) begin
    n_clk <= n_clk + 1;
    if (!bus_idle) n_busy <= n_busy + 1;
    if (!rst_n || stopped || dbf)  n_idle <= n_idle + 1;
    else if (retire) begin
      n_ret <= n_ret + 1;
      per[upc][0] = per[upc][0] + 1;
      if (at_decode) n_ins <= n_ins + 1;
    end
    else if (div_stall) begin
      n_div <= n_div + 1;
      per[upc][1] = per[upc][1] + 1;
    end
    else if (!bus_idle) begin
      n_bus <= n_bus + 1;
      per[upc][2] = per[upc][2] + 1;
    end
    else if (bus_asked) begin
      n_st <= n_st + 1;
      per[upc][3] = per[upc][3] + 1;
    end
    else begin
      n_int <= n_int + 1;
      per[upc][4] = per[upc][4] + 1;
    end
  end

  final begin
    if (on && mapf != "") begin
      fd = $fopen(mapf, "w");
      for (a = 0; a < 4096; a++)
        if (per[a][0] + per[a][1] + per[a][2] + per[a][3] + per[a][4] != 0)
          $fdisplay(fd, "%0d %0d %0d %0d %0d %0d", a, per[a][0], per[a][1], per[a][2],
                    per[a][3], per[a][4]);
      $fclose(fd);
    end
    if (on)
      $display("PERF %0s clocks=%0d idle=%0d retire=%0d div=%0d bus=%0d start=%0d internal=%0d busy=%0d insns=%0d",
               tag, n_clk, n_idle, n_ret, n_div, n_bus, n_st, n_int, n_busy, n_ins);
  end

endmodule
