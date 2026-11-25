// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// Every change of the processor's output pins, for RD68032's pin-exact check
// (doc/rd68032.md, X2). With +pinlog=<file>, one line per time step in which an
// output or an output enable changed:
//
//     <bus edge> <pins, hex>
//
// A step in which several changes land may write the same line more than once;
// `uniq` folds them.
//
// <bus edge> counts the edges of clk, rising and falling, from time 0, so RD68031
// and RD68032 write the same file whatever the core clock. A change at a time that
// is not a bus edge, which RD68032 must never make, is marked OFF-EDGE.
//
// rd68031_core_harness.svh and rd68031_bus_harness.svh include this after the DUT.
// PINLOG_DUT names the instance that has the pins, and PINLOG_EXTRA gives the
// pins that only some DUTs have.
//
// It writes nothing without the plusarg.

wire [94:0] pinlog_pins = {
    `PINLOG_DUT.fc_o, `PINLOG_DUT.fc_oe, `PINLOG_DUT.a_o, `PINLOG_DUT.a_oe,
    `PINLOG_DUT.d_o, `PINLOG_DUT.d_oe, `PINLOG_DUT.siz_o, `PINLOG_DUT.siz_oe,
    `PINLOG_DUT.ecs_n_o, `PINLOG_DUT.ocs_n_o, `PINLOG_DUT.rw_o, `PINLOG_DUT.rw_oe,
    `PINLOG_DUT.rmc_n_o, `PINLOG_DUT.rmc_oe, `PINLOG_DUT.as_n_o, `PINLOG_DUT.as_oe,
    `PINLOG_DUT.ds_n_o, `PINLOG_DUT.ds_oe, `PINLOG_DUT.dben_n_o, `PINLOG_DUT.dben_oe,
    `PINLOG_DUT.ciout_n_o, `PINLOG_DUT.ciout_oe, `PINLOG_DUT.cbreq_n_o,
    `PINLOG_DUT.cbreq_oe, `PINLOG_DUT.bg_n_o, `PINLOG_DUT.reset_n_o,
    `PINLOG_DUT.reset_n_oe, `PINLOG_DUT.refill_n_o, `PINLOG_DUT.status_n_o,
    `PINLOG_EXTRA};

int  pinlog_fd;
int  pinlog_edge;
real pinlog_edge_t;

initial begin
  string fn;
  pinlog_fd     = 0;
  pinlog_edge   = 0;
  pinlog_edge_t = 0.0;
  if ($value$plusargs("pinlog=%s", fn)) pinlog_fd = $fopen(fn, "w");
end

always @(clk) begin
  pinlog_edge   = pinlog_edge + 1;
  pinlog_edge_t = $realtime;
end

// $fstrobe writes the values the time step ends with. A pin moved by a bus edge
// moves after the edge's own processes have run (in the nonblocking region), so
// pinlog_edge_t already holds this step's time.
always @(pinlog_pins) begin
  if (pinlog_fd != 0) begin
    if ($realtime == pinlog_edge_t)
      $fstrobe(pinlog_fd, "%0d %h", pinlog_edge, pinlog_pins);
    else
      $fstrobe(pinlog_fd, "%0d %h OFF-EDGE", pinlog_edge, pinlog_pins);
  end
end
