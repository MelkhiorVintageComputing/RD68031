// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 - SystemVerilog MC68030, the core at N times the bus clock
//
// Two-rank input synchroniser: rd68031_sync.sv on clk_core.
//
// UM 7.1: "for all asynchronous inputs, the processor latches the level of the
// input during a sample window around the falling edge of the clock signal"
// (figure 7-2), and figure 7-1 shows the synchronisation delay that follows.
// RD68031 clocks both ranks on the falling edge of the bus clock. Here both are
// clocked on clk_core and enabled by `en`, which the bus unit ties to en_f: the
// core edge that is the bus clock's falling edge. The sample points, and the
// latency in bus clocks, are RD68031's.
//
// Which inputs go through it, and which do not, is in rd68031_sync.sv and
// rd68032_biu.sv.

module rd68032_sync #(
    parameter int WIDTH = 1,
    // An active-low input resets to its negated value (rd68031_sync.sv).
    parameter logic [WIDTH-1:0] RESET_VAL = '1
) (
    input  logic             clk,   // clk_core
    input  logic             en,    // this clk edge is a falling bus-clock edge
    input  logic             rst_n,
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);

  logic [WIDTH-1:0] rank0;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rank0 <= RESET_VAL;
      q     <= RESET_VAL;
    end else if (en) begin
      rank0 <= d;
      q     <= rank0;
    end
  end

endmodule
