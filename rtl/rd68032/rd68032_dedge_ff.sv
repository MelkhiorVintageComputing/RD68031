// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 - SystemVerilog MC68030, the core at N times the bus clock
//
// An output that changes on both edges of the bus clock: rd68031_dedge_ff.sv on
// clk_core.
//
// RD68031 builds it from a rising-edge and a falling-edge flop joined by an XOR,
// because DBEN moves on both edges of the bus clock (UM 7.1.6, specifications 40
// to 43). With N even, both of those edges are rising edges of clk_core, so here
// it is one flop: it flips on the core edge that is a rising bus edge (en_r) when
// toggle_p asks, and on the one that is a falling bus edge (en_f) when toggle_n
// asks. The port is RD68031's, so the caller is unchanged; the output is a
// register, so it cannot glitch.

module rd68032_dedge_ff #(
    parameter bit RESET_VAL = 1'b0
) (
    input  logic clk,        // clk_core
    input  logic en_r,       // this clk edge is a rising bus-clock edge
    input  logic en_f,       // ... a falling one
    input  logic rst_n,
    input  logic toggle_p,   // flip on the next rising bus edge
    input  logic toggle_n,   // flip on the next falling bus edge
    output logic q
);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      q <= RESET_VAL;
    end else if ((en_r && toggle_p) || (en_f && toggle_n)) begin
      q <= ~q;
    end
  end

endmodule
