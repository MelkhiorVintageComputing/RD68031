// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032's PLL, for simulation (fpga/rd68032_fpga_top.sv): what the vendors'
// deliver, a clk_bus that is the input clock and a clk_core at N times it with
// its rising edges on clk_bus's, and `locked` once a few input clocks have
// been measured.
//
// clk_core rises in the same time step as each clk_in edge, from the same
// event, so a bus edge and the core edge on it are one step, as the harness's
// single clock process makes them (rd68031_core_harness.svh). Between bus
// edges, the next N/2 - 1 rises are spaced by the measured half-period.

`timescale 1ns / 1ps

module rd68032_clkgen #(
    parameter int N             = 2,
    parameter int BUS_PERIOD_NS = 40
) (
    input  wire  clk_in,
    output wire  clk_bus,
    output logic clk_core,
    output logic locked
);

  assign clk_bus = clk_in;

  realtime last, half;
  int      seen;
  initial begin
    clk_core = 1'b0;
    locked   = 1'b0;
    last     = 0;
    half     = 0;
    seen     = 0;
  end

  always @(clk_in) begin
    if (seen > 0) half = $realtime - last;
    last = $realtime;
    if (seen < 8) seen = seen + 1;
    else locked = 1'b1;
    clk_core = 1'b1;
    if (half > 0) fork
      begin : core_edges
        int k;
        for (k = 0; k < N / 2; k = k + 1) begin
          if (k > 0) clk_core = 1'b1;
          #(half / N);
          clk_core = 1'b0;
          if (k < N / 2 - 1) #(half / N);
        end
      end
    join_none
  end

endmodule
