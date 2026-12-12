// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 (X7; doc/rd68032.md): no pin moves at a core edge that is not a bus
// edge. The MC68030's outputs move on its clock's edges, and the AC tables time
// them from those edges; the timing testbench snapshots the pins just after
// each bus edge and labels each transition with that edge, so a pin that moved
// a core clock later would be judged at the wrong time. With N = 2 or 4 there
// are N - 1 core edges between two bus edges at which nothing may change.
//
// Included by rd68031_core_harness.svh and rd68031_bus_harness.svh under
// RD_VARIANT_32, after `fails` and r32_pins -- every output of the core and its
// enable -- are declared. A transition in the same time step as a bus edge
// counts as on it; one in the same step as a core edge only fails; one at no
// clock edge at all (an input reaching a pin through logic) is counted apart.

realtime     r32_t_bus, r32_t_core;
int unsigned r32_on_bus, r32_on_core, r32_off_clock;

initial begin
  r32_t_bus     = -1.0;
  r32_t_core    = -1.0;
  r32_on_bus    = 0;
  r32_on_core   = 0;
  r32_off_clock = 0;
end

// Each runs in the active region of the step its clock moves in, before any
// flop the edge clocks has updated, so before a pin can move in that step.
always @(clk)      r32_t_bus  = $realtime;
always @(clk_core) r32_t_core = $realtime;

always @(r32_pins)
  if (rst_n === 1'b1) begin
    if ($realtime == r32_t_bus)
      r32_on_bus = r32_on_bus + 1;
    else if ($realtime == r32_t_core) begin
      r32_on_core = r32_on_core + 1;
      fails = fails + 1;
      if (r32_on_core <= 5)
        $display("  FAIL: RD68032: a pin moved at %0t, on a core edge that is not a bus edge",
                 $realtime);
    end else
      r32_off_clock = r32_off_clock + 1;
  end

final
  $display("  RD68032 pins: %0d transitions on bus edges, %0d on a core edge between two, %0d at no clock edge",
           r32_on_bus, r32_on_core, r32_off_clock);
