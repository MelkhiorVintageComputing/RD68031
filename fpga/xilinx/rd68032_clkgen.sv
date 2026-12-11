// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032's two clocks on a Xilinx 7-series part (fpga/rd68032_fpga_top.sv).
//
// One MMCM in zero-delay mode: its feedback goes through a BUFG like the two
// outputs, so the phase it locks is the phase at the clock buffers' far side,
// and the clocks reach the registers with their rising edges on CLK's at the
// pin. The VCO runs at 1000 MHz: CLK's period in ns is the multiplier (40 for a
// 25 MHz bus), clk_bus divides by the same, clk_core by that over N.

module rd68032_clkgen #(
    parameter int N             = 2,
    parameter int BUS_PERIOD_NS = 40
) (
    input  wire  clk_in,
    output wire  clk_bus,
    output wire  clk_core,
    output wire  locked
);

  wire fb_out, fb_in, bus_mmcm, core_mmcm;

  MMCME2_BASE #(
      .CLKIN1_PERIOD    (real'(BUS_PERIOD_NS)),
      .DIVCLK_DIVIDE    (1),
      .CLKFBOUT_MULT_F  (real'(BUS_PERIOD_NS)),
      .CLKOUT0_DIVIDE_F (real'(BUS_PERIOD_NS)),
      .CLKOUT1_DIVIDE   (BUS_PERIOD_NS / N)
  ) u_mmcm (
      .CLKIN1   (clk_in),
      .CLKFBIN  (fb_in),
      .CLKFBOUT (fb_out),
      .CLKFBOUTB(),
      .CLKOUT0  (bus_mmcm),
      .CLKOUT0B (),
      .CLKOUT1  (core_mmcm),
      .CLKOUT1B (),
      .CLKOUT2  (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (),
      .CLKOUT4  (), .CLKOUT5 (), .CLKOUT6 (),
      .LOCKED   (locked),
      .PWRDWN   (1'b0),
      .RST      (1'b0)
  );

  BUFG u_bufg_fb   (.I (fb_out),    .O (fb_in));
  BUFG u_bufg_bus  (.I (bus_mmcm),  .O (clk_bus));
  BUFG u_bufg_core (.I (core_mmcm), .O (clk_core));

endmodule
