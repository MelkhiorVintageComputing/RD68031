// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 in an FPGA, at the MC68030's own pins (doc/rd68032.md, X6).
//
// The board gives the processor its bus clock, CLK, as a socket does (UM 5.12).
// A PLL makes clk_bus and clk_core from it, N times its frequency, both
// compensated to CLK at the pin: their rising edges are CLK's, so the pins are
// timed against CLK as the MC68030's are (tools/io_constraints.py). The PLL is
// the one vendor-specific part, rd68032_clkgen, one module per family:
//
//   fpga/xilinx/rd68032_clkgen.sv    MMCME2_BASE, zero delay (7 series)
//   fpga/cyclonev/rd68032_clkgen.sv  altera_pll, normal mode (Cyclone V)
//   fpga/max10/rd68032_clkgen.sv     altpll, normal mode (MAX 10)
//   sim/models/rd68032_clkgen.sv     the two clocks, for simulation
//
// rd68032_top's split pins (doc/pinout.md) become the part's: three-state
// where the MC68030's are (Table 5-2), RESET open drain and bidirectional, the
// data bus bidirectional.
//
// The core's rst_n is not an MC68030 pin. It is held until the PLL is locked
// and RST_N, the board's power-on reset if it has one, is high; then released
// on a rising edge of clk_bus, which is a rising edge of clk_core, two clocks
// later. The MC68030's own reset is the RESET pin, from the board, as ever.
//
// Not under rtl/: the PLL primitives are not portable, so the file list of
// `make lint` and `make audit` never sees this level. The reset synchroniser
// below takes its value from its reset branch, as everything in rtl/ does.

module rd68032_fpga_top #(
    parameter int N              = 2,     // clk_core / CLK: 2 or 4
    parameter int BUS_PERIOD_NS  = 50,    // CLK's period: 50, a 20 MHz bus
    parameter int ICACHE_ENTRIES = 64,
    parameter int DCACHE_ENTRIES = 64,
    parameter bit COPROCESSOR    = 1'b0
) (
    input  wire         CLK,
    input  wire         RST_N,

    output wire  [2:0]  FC,
    output wire  [31:0] A,
    inout  wire  [31:0] D,
    output wire  [1:0]  SIZ,
    output wire         ECS_N,
    output wire         OCS_N,
    output wire         RW,
    output wire         RMC_N,
    output wire         AS_N,
    output wire         DS_N,
    output wire         DBEN_N,
    input  wire  [1:0]  DSACK_N,      // [1] is DSACK1
    input  wire         STERM_N,
    input  wire         CIIN_N,
    output wire         CIOUT_N,
    output wire         CBREQ_N,
    input  wire         CBACK_N,
    input  wire  [2:0]  IPL_N,
    output wire         IPEND_N,
    input  wire         AVEC_N,
    input  wire         BR_N,
    output wire         BG_N,
    input  wire         BGACK_N,
    input  wire         BERR_N,
    inout  wire         RESET_N,
    input  wire         HALT_N,
    input  wire         CDIS_N,
    input  wire         MMUDIS_N,
    output wire         REFILL_N,
    output wire         STATUS_N
);

  // ---- the clocks -------------------------------------------------------------
  logic clk_bus, clk_core, locked;

  rd68032_clkgen #(.N (N), .BUS_PERIOD_NS (BUS_PERIOD_NS)) u_clkgen (
      .clk_in (CLK), .clk_bus (clk_bus), .clk_core (clk_core), .locked (locked));

  // ---- the core's power-on initialisation -------------------------------------
  logic       arst_n;
  logic [1:0] rst_q;
  assign arst_n = RST_N && locked;
  always_ff @(posedge clk_bus or negedge arst_n) begin
    if (!arst_n) rst_q <= 2'b00;
    else         rst_q <= {rst_q[0], 1'b1};
  end

  // ---- the core ---------------------------------------------------------------
  logic  [2:0] fc_o;
  logic        fc_oe;
  logic [31:0] a_o;
  logic        a_oe;
  logic [31:0] d_o;
  logic        d_oe;
  logic  [1:0] siz_o;
  logic        siz_oe;
  logic        ecs_n_o, ocs_n_o;
  logic        rw_o, rw_oe, rmc_n_o, rmc_oe;
  logic        as_n_o, as_oe, ds_n_o, ds_oe, dben_n_o, dben_oe;
  logic        ciout_n_o, ciout_oe, cbreq_n_o, cbreq_oe;
  logic        ipend_n_o, bg_n_o;
  logic        reset_n_o, reset_n_oe;
  logic        refill_n_o, status_n_o;

  rd68032_top #(
      .N (N), .CORE_DIV (1),
      .ICACHE_ENTRIES (ICACHE_ENTRIES), .DCACHE_ENTRIES (DCACHE_ENTRIES),
      .COPROCESSOR (COPROCESSOR)
  ) u_core (
      .clk_bus (clk_bus), .clk_core (clk_core), .rst_n (rst_q[1]),
      .fc_o (fc_o), .fc_oe (fc_oe),
      .a_o (a_o), .a_oe (a_oe),
      .d_i (D), .d_o (d_o), .d_oe (d_oe),
      .siz_o (siz_o), .siz_oe (siz_oe),
      .ecs_n_o (ecs_n_o), .ocs_n_o (ocs_n_o),
      .rw_o (rw_o), .rw_oe (rw_oe),
      .rmc_n_o (rmc_n_o), .rmc_oe (rmc_oe),
      .as_n_o (as_n_o), .as_oe (as_oe),
      .ds_n_o (ds_n_o), .ds_oe (ds_oe),
      .dben_n_o (dben_n_o), .dben_oe (dben_oe),
      .dsack_n_i (DSACK_N), .sterm_n_i (STERM_N),
      .ciin_n_i (CIIN_N), .ciout_n_o (ciout_n_o), .ciout_oe (ciout_oe),
      .cbreq_n_o (cbreq_n_o), .cbreq_oe (cbreq_oe), .cback_n_i (CBACK_N),
      .ipl_n_i (IPL_N), .ipend_n_o (ipend_n_o), .avec_n_i (AVEC_N),
      .br_n_i (BR_N), .bg_n_o (bg_n_o), .bgack_n_i (BGACK_N),
      .berr_n_i (BERR_N),
      .reset_n_i (RESET_N), .reset_n_o (reset_n_o), .reset_n_oe (reset_n_oe),
      .halt_n_i (HALT_N),
      .cdis_n_i (CDIS_N), .mmudis_n_i (MMUDIS_N),
      .refill_n_o (refill_n_o), .status_n_o (status_n_o));

  // ---- the pins (UM Table 5-2) ------------------------------------------------
  assign FC      = fc_oe    ? fc_o      : 3'bzzz;
  assign A       = a_oe     ? a_o       : {32{1'bz}};
  assign D       = d_oe     ? d_o       : {32{1'bz}};
  assign SIZ     = siz_oe   ? siz_o     : 2'bzz;
  assign ECS_N   = ecs_n_o;
  assign OCS_N   = ocs_n_o;
  assign RW      = rw_oe    ? rw_o      : 1'bz;
  assign RMC_N   = rmc_oe   ? rmc_n_o   : 1'bz;
  assign AS_N    = as_oe    ? as_n_o    : 1'bz;
  assign DS_N    = ds_oe    ? ds_n_o    : 1'bz;
  assign DBEN_N  = dben_oe  ? dben_n_o  : 1'bz;
  assign CIOUT_N = ciout_oe ? ciout_n_o : 1'bz;
  assign CBREQ_N = cbreq_oe ? cbreq_n_o : 1'bz;
  assign IPEND_N = ipend_n_o;
  assign BG_N    = bg_n_o;
  // Open drain: driven low or released, never driven high.
  assign RESET_N = (reset_n_oe && !reset_n_o) ? 1'b0 : 1'bz;
  assign REFILL_N = refill_n_o;
  assign STATUS_N = status_n_o;

endmodule
