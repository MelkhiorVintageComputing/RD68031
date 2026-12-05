// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 - SystemVerilog MC68030, the core at N times the bus clock
//
// Which rising edge of clk_core is which edge of the bus clock (doc/rd68032.md,
// "Clocks").
//
// clk_core is N times clk_bus, N even, with its rising edges on clk_bus's edges,
// so every bus edge, rising or falling, is a rising core edge, and N/2 core
// clocks apart. The bus unit needs to know, at each rising core edge:
//   - en_r: this edge is a rising edge of clk_bus;
//   - en_f: this edge is a falling edge of clk_bus.
//
// clk_bus is sampled on the FALLING edge of clk_core, half a core clock away from
// any bus edge, where it is stable: the two clocks come from one PLL, so static
// timing covers that path, and it is not a synchroniser. Each bus half period is
// then a run of exactly N/2 equal samples, and the edge after the last sample of
// a run is the bus edge that ends it:
//   - the last of a run of lows: the next core edge is a rising bus edge;
//   - the last of a run of highs: a falling one.
// `run` counts the samples of the current run.
//
// No state is needed from before rst_n is released, which must be on an edge of
// clk_bus, rising or falling, as the testbenches do it and as the FPGA wrapper's
// reset synchroniser will (doc/rd68032.md). The first sample after the release
// then starts a run, whatever its level. Until that sample neither enable is
// set: the edge rst_n is released on is not acted on, which is what RD68031's
// registers do when rst_n rises with their clock. Released between two bus
// edges, the first bus half period is mislabelled and phase_err says so.
//
// The enables are REGISTERS, on the rising edge of clk_core (X4): they fan out
// to every flop of the bus unit, and taken straight from the falling-edge
// samples they gave each of those a half core clock to settle in. So the
// sample before an edge predicts the edge after it: one edge further than the
// sample itself says, and registered on the edge between. In consequence the
// enables start one core edge later after rst_n than the samples allow; that
// edge is in the bus unit's reset state in RD68031 as well.
//
// phase_err: a run that was not N/2 samples long. Nothing in the design reads it;
// the testbenches check that it never rises.

module rd68032_phase #(
    parameter int N = 2
) (
    input  logic clk_core,
    input  logic clk_bus,
    input  logic rst_n,
    output logic en_r,
    output logic en_f,
    output logic phase_err
);

  localparam logic [3:0] HALF = 4'(N / 2);

  logic       first;   // no sample taken since rst_n was released
  logic       samp;
  logic [3:0] run;

  always_ff @(negedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      first     <= 1'b1;
      samp      <= 1'b0;
      run       <= 4'd0;
      phase_err <= 1'b0;
    end else begin
      first <= 1'b0;
      samp  <= clk_bus;
      if (first || (clk_bus != samp)) begin
        run       <= 4'd1;
        phase_err <= phase_err || (!first && (run != HALF));
      end else if (run != HALF) begin
        run <= run + 4'd1;
      end else begin
        // A run longer than N/2: the bus clock stopped or the ratio is not N.
        phase_err <= 1'b1;
      end
    end
  end

  // The edge after the coming one. With N=2 every core edge is a bus edge,
  // and the one after a falling edge is rising; otherwise the coming edge is
  // the last but one of the run.
  logic r_nx, f_nx;
  assign r_nx = (HALF == 4'd1) ? ( samp && (run == HALF)) : (!samp && (run == HALF - 4'd1));
  assign f_nx = (HALF == 4'd1) ? (!samp && (run == HALF)) : ( samp && (run == HALF - 4'd1));

  always_ff @(posedge clk_core or negedge rst_n) begin
    if (!rst_n) begin
      en_r <= 1'b0;
      en_f <= 1'b0;
    end else begin
      en_r <= !first && r_nx;
      en_f <= !first && f_nx;
    end
  end

endmodule
