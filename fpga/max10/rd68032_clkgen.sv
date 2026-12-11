// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032's two clocks on a MAX 10 (fpga/rd68032_fpga_top.sv).
//
// One PLL in normal mode, compensated on clk_bus's output: the registers see
// both clocks' rising edges on CLK's at the pin. CLK must come in on a
// dedicated clock input.

module rd68032_clkgen #(
    parameter int N             = 2,
    parameter int BUS_PERIOD_NS = 40
) (
    input  wire  clk_in,
    output wire  clk_bus,
    output wire  clk_core,
    output wire  locked
);

  wire [4:0] clk;

  altpll #(
      .intended_device_family  ("MAX 10"),
      .lpm_type                ("altpll"),
      .operation_mode          ("NORMAL"),
      .compensate_clock        ("CLK0"),
      .pll_type                ("AUTO"),
      .bandwidth_type          ("AUTO"),
      .inclk0_input_frequency  (BUS_PERIOD_NS * 1000),
      .clk0_multiply_by        (1),
      .clk0_divide_by          (1),
      .clk0_duty_cycle         (50),
      .clk0_phase_shift        ("0"),
      .clk1_multiply_by        (N),
      .clk1_divide_by          (1),
      .clk1_duty_cycle         (50),
      .clk1_phase_shift        ("0"),
      .port_clk0               ("PORT_USED"),
      .port_clk1               ("PORT_USED"),
      .port_clk2               ("PORT_UNUSED"),
      .port_clk3               ("PORT_UNUSED"),
      .port_clk4               ("PORT_UNUSED"),
      .port_inclk0             ("PORT_USED"),
      .port_inclk1             ("PORT_UNUSED"),
      .port_locked             ("PORT_USED"),
      .port_areset             ("PORT_UNUSED"),
      .width_clock             (5)
  ) u_pll (
      .inclk  ({1'b0, clk_in}),
      .clk    (clk),
      .locked (locked)
  );

  assign clk_bus  = clk[0];
  assign clk_core = clk[1];

endmodule
