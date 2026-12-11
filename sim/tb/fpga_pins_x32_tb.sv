// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 -- the FPGA wrapper (fpga/rd68032_fpga_top.sv) at its pins, for
// `make fpga-sim` (doc/rd68032.md, X6).
//
// The same programs, slave models and memory map as core_pins_tb, but through
// the wrapper: one clock in, CLK, from which the PLL's stand-in
// (sim/models/rd68032_clkgen.sv) makes clk_bus and clk_core; three-state pins
// with pull-ups, as a board has; RESET open drain. Its transfers go through
// the same bus monitor, and `make fpga-sim` holds them to core_pins_tb's with
// tools/bus_diff.py: the wrapper must add nothing and lose nothing.
//
//   +image=<hex>   the program, read into the 32-bit port from $0
//   +pins=<file>   where the transfers go
//   +endaddr=, +endval=   the write that ends the run (core_pins_tb's)

`timescale 1ns / 1ps

module fpga_pins_x32_tb;

  localparam real CLK_PERIOD = 60.0;   // rd68031_core_harness.svh's

  logic CLK;
  logic RST_N;
  initial begin
    CLK = 1'b0;
    forever #(CLK_PERIOD / 2.0) CLK = ~CLK;
  end

  // ---- the pins, pulled up where nobody drives them ---------------------------
  wire  [2:0] FC;
  wire [31:0] A;
  wire [31:0] D;
  wire  [1:0] SIZ;
  wire        ECS_N, OCS_N, RW, RMC_N, AS_N, DS_N, DBEN_N;
  wire        CIOUT_N, CBREQ_N, IPEND_N, BG_N, RESET_N, REFILL_N, STATUS_N;
  pullup (RW);
  pullup (RMC_N);
  pullup (AS_N);
  pullup (DS_N);
  pullup (DBEN_N);
  pullup (CIOUT_N);
  pullup (CBREQ_N);
  pullup (RESET_N);

  logic  [1:0] dsack32, dsack16, dsack8, dsackb;
  wire  [31:0] d32, d16, d8, db;
  logic        oe32, oe16, oe8, oeb;
  logic        sterm32, sterm16, sterm8, stermb;
  logic        cback32, cback16, cback8, cbackb;
  logic        ciin32, ciin16, ciin8, ciinb;
  wire   [1:0] DSACK_N = dsack32 & dsack16 & dsack8 & dsackb;
  wire         STERM_N = sterm32 & sterm16 & sterm8 & stermb;
  wire         CBACK_N = cback32 & cback16 & cback8 & cbackb;
  wire         CIIN_N  = ciin32 & ciin16 & ciin8 & ciinb;
  assign D = oe32 ? d32 : 32'bz;
  assign D = oe16 ? d16 : 32'bz;
  assign D = oe8  ? d8  : 32'bz;
  assign D = oeb  ? db  : 32'bz;

  // A region that answers with BERR, as the harness's (core_pins_tb sets it).
  logic        berr_en;
  logic [31:0] berr_base, berr_mask;
  logic        wr_protect;
  initial begin
    berr_en = 1'b0; berr_base = 32'd0; berr_mask = 32'hFFFF_FFFF; wr_protect = 1'b0;
  end
  wire BERR_N = ~(berr_en && RST_N && !AS_N && ((A & berr_mask) == (berr_base & berr_mask)));

  rd68032_fpga_top #(.N (`RD_N), .BUS_PERIOD_NS (60)) fpga (
      .CLK (CLK), .RST_N (RST_N),
      .FC (FC), .A (A), .D (D), .SIZ (SIZ),
      .ECS_N (ECS_N), .OCS_N (OCS_N), .RW (RW), .RMC_N (RMC_N),
      .AS_N (AS_N), .DS_N (DS_N), .DBEN_N (DBEN_N),
      .DSACK_N (DSACK_N), .STERM_N (STERM_N),
      .CIIN_N (CIIN_N), .CIOUT_N (CIOUT_N), .CBREQ_N (CBREQ_N), .CBACK_N (CBACK_N),
      .IPL_N (3'b111), .IPEND_N (IPEND_N), .AVEC_N (1'b1),
      .BR_N (1'b1), .BG_N (BG_N), .BGACK_N (1'b1),
      .BERR_N (BERR_N), .RESET_N (RESET_N), .HALT_N (1'b1),
      .CDIS_N (1'b1), .MMUDIS_N (1'b1),
      .REFILL_N (REFILL_N), .STATUS_N (STATUS_N));

  wire clk   = fpga.clk_bus;
  wire rst_n = fpga.rst_q[1];

  rd68031_slave #(.PORT_BYTES (4), .WAITS (0), .BASE (32'h0000_0000),
                  .MASK (32'hF000_0000), .ABITS (16)) s32 (
      .clk (clk), .rst_n (rst_n), .a_i (A), .siz_i (SIZ), .fc_i (FC),
      .as_n_i (AS_N), .ds_n_i (DS_N), .rw_i (RW), .cbreq_n_i (CBREQ_N),
      .d_i (D), .wr_inhibit_i (wr_protect && !BERR_N),
      .d_o (d32), .d_oe (oe32), .dsack_n_o (dsack32), .sterm_n_o (sterm32),
      .cback_n_o (cback32), .ciin_n_o (ciin32));

  rd68031_slave #(.PORT_BYTES (2), .WAITS (0), .BASE (32'h1000_0000),
                  .MASK (32'hF000_0000), .ABITS (16)) s16 (
      .clk (clk), .rst_n (rst_n), .a_i (A), .siz_i (SIZ), .fc_i (FC),
      .as_n_i (AS_N), .ds_n_i (DS_N), .rw_i (RW), .cbreq_n_i (CBREQ_N),
      .d_i (D), .wr_inhibit_i (wr_protect && !BERR_N),
      .d_o (d16), .d_oe (oe16), .dsack_n_o (dsack16), .sterm_n_o (sterm16),
      .cback_n_o (cback16), .ciin_n_o (ciin16));

  rd68031_slave #(.PORT_BYTES (1), .WAITS (0), .BASE (32'h2000_0000),
                  .MASK (32'hF000_0000), .ABITS (16)) s8 (
      .clk (clk), .rst_n (rst_n), .a_i (A), .siz_i (SIZ), .fc_i (FC),
      .as_n_i (AS_N), .ds_n_i (DS_N), .rw_i (RW), .cbreq_n_i (CBREQ_N),
      .d_i (D), .wr_inhibit_i (wr_protect && !BERR_N),
      .d_o (d8), .d_oe (oe8), .dsack_n_o (dsack8), .sterm_n_o (sterm8),
      .cback_n_o (cback8), .ciin_n_o (ciin8));

  rd68031_slave #(.PORT_BYTES (4), .WAITS (0), .SYNC (1'b1), .BURST (1'b1),
                  .BASE (32'h3000_0000), .MASK (32'hF000_0000), .ABITS (16)) sB (
      .clk (clk), .rst_n (rst_n), .a_i (A), .siz_i (SIZ), .fc_i (FC),
      .as_n_i (AS_N), .ds_n_i (DS_N), .rw_i (RW), .cbreq_n_i (CBREQ_N),
      .d_i (D), .wr_inhibit_i (wr_protect && !BERR_N),
      .d_o (db), .d_oe (oeb), .dsack_n_o (dsackb), .sterm_n_o (stermb),
      .cback_n_o (cbackb), .ciin_n_o (ciinb));

  rd68031_busmon mon (
      .clk (clk), .rst_n (rst_n), .as_n (AS_N), .rw (RW), .a (A),
      .fc (FC), .siz (SIZ), .d (D), .dsack_n (DSACK_N), .sterm_n (STERM_N),
      .berr_n (BERR_N), .halt_n (1'b1), .avec_n (1'b1), .ciin_n (CIIN_N),
      .cbreq_n (CBREQ_N), .cback_n (CBACK_N), .ciout_n (CIOUT_N), .rmc_n (RMC_N));

`include "rd68031_knobs.svh"

  logic [31:0] end_addr, end_val;
  bit          mark_seen, ended;
  string       image;
  int          n;
  initial begin
    if (!$value$plusargs("endaddr=%h", end_addr)) end_addr = 32'h0000_8000;
    if (!$value$plusargs("endval=%h", end_val)) end_val = 32'd99;
    ended = 1'b0;
    mark_seen = 1'b0;
  end
  always @(negedge clk)
    if (AS_N) mark_seen = 1'b0;
    else if (rst_n && RW === 1'b0 && DSACK_N != 2'b11 && !mark_seen) begin
      mark_seen = 1'b1;
      if (A == 32'h0000_8000) knob_phase(int'(D));
      if (A == end_addr && D == end_val) ended = 1'b1;
    end

  initial begin
    if (!$value$plusargs("image=%s", image)) image = "build/programs/busprobe.hex";
    for (n = 0; n < 65536; n = n + 1) begin
      s32.mem[n] = 8'h00;
      s16.mem[n] = 8'h00;
      s8.mem[n]  = 8'h00;
      sB.mem[n]  = 8'h00;
    end
    $readmemh(image, s32.mem);
    berr_base = 32'h4000_0000;
    berr_mask = 32'hF000_0000;
    berr_en   = 1'b1;
    // The board's power-on reset: low for a few clocks, released off an edge.
    RST_N = 1'b0;
    repeat (4) @(posedge CLK);
    @(negedge CLK);
    RST_N = 1'b1;
    n = 0;
    while (!ended && n < 4_000_000) begin
      @(negedge clk);
      n = n + 1;
    end
    repeat (40) @(negedge clk);
    if (ended) $display("PASS: fpga_pins_x32_tb (%0d clocks)", n);
    else       $display("FAIL: fpga_pins_x32_tb: the program never reached its end");
    $finish;
  end

endmodule
