// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032's two clocks on a Cyclone V (fpga/rd68032_fpga_top.sv).
//
// One fractional PLL in normal mode: it compensates the global clock network's
// delay, so the registers see the clocks' rising edges on CLK's at the pin.
// CLK must come in on a dedicated clock input. Quartus picks the counters from
// the frequencies, which altera_pll takes as strings: Quartus cannot make one
// from a number ($sformatf is not synthesisable), so they are a table, of the
// buses the flow builds (`make fpga-quartus BUS_PERIOD=`): 20, 25 and 12.5 MHz.

module rd68032_clkgen #(
    parameter int N             = 2,
    parameter int BUS_PERIOD_NS = 40
) (
    input  wire  clk_in,
    output wire  clk_bus,
    output wire  clk_core,
    output wire  locked
);

  localparam string SBUS  = (BUS_PERIOD_NS == 40) ? "25.0 MHz"
                          : (BUS_PERIOD_NS == 50) ? "20.0 MHz"
                          : (BUS_PERIOD_NS == 80) ? "12.5 MHz" : "unsupported";
  localparam string SCORE = (BUS_PERIOD_NS * 10 / N == 200) ? "50.0 MHz"
                          : (BUS_PERIOD_NS * 10 / N == 250) ? "40.0 MHz"
                          : (BUS_PERIOD_NS * 10 / N == 100) ? "100.0 MHz"
                          : (BUS_PERIOD_NS * 10 / N == 125) ? "80.0 MHz"
                          : (BUS_PERIOD_NS * 10 / N == 400) ? "25.0 MHz" : "unsupported";

  wire [1:0] outclk;

  altera_pll #(
      .fractional_vco_multiplier ("false"),
      .reference_clock_frequency (SBUS),
      .operation_mode            ("normal"),
      .number_of_clocks          (2),
      .output_clock_frequency0   (SBUS),
      .phase_shift0              ("0 ps"),
      .duty_cycle0               (50),
      .output_clock_frequency1   (SCORE),
      .phase_shift1              ("0 ps"),
      .duty_cycle1               (50),
      .pll_type                  ("General"),
      .pll_subtype               ("General")
  ) u_pll (
      .refclk   (clk_in),
      .rst      (1'b0),
      .outclk   (outclk),
      .locked   (locked),
      .fboutclk (),
      .fbclk    (1'b0)
  );

  assign clk_bus  = outclk[0];
  assign clk_core = outclk[1];

endmodule
