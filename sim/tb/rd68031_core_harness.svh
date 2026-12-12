// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68031 -- the core-level test harness.
//
// The whole processor against memory: a 32-bit port at $0000_0000 holding the
// exception vectors, and 16- and 8-bit ports at $1000_0000 and $2000_0000 so
// that the same program can be run through each and give the same answer. Since
// M10 a fourth, at $3000_0000: a 32-bit SYNCHRONOUS port that answers CBREQ with
// CBACK (UM 7.3.7), for the caches' line fills. Nothing reaches it unless a
// testbench puts something there.
//
// Instruction boundaries are sampled on the FALLING edge. The bus unit's output
// stage is negative-edge clocked and the acknowledge only settles in the second
// half of the clock, so a testbench that samples just after the rising edge
// misses the end of a bus-cycle microword.

localparam real CLK_PERIOD = 60.0;

logic clk;
logic rst_n;
`ifdef RD_VARIANT_32
logic clk_core;   // RD68032's core clock; clk is its clk_bus
`endif

// Pins.
logic  [2:0] fc_o;
logic        fc_oe;
logic [31:0] a_o;
logic        a_oe;
logic [31:0] d_o;
logic        d_oe;
logic  [1:0] siz_o;
logic        siz_oe;
logic        ecs_n_o, ocs_n_o;
logic        rw_o, rw_oe;
logic        rmc_n_o, rmc_oe;
logic        as_n_o, as_oe;
logic        ds_n_o, ds_oe;
logic        dben_n_o, dben_oe;
logic  [1:0] dsack_n_i;
logic        sterm_n_i, cback_n_i, ciin_n_i;
logic        ciout_n_o, ciout_oe;
logic        cbreq_n_o, cbreq_oe;
logic        refill_n_o, status_n_o;
logic        ipend_n_o;
logic        bg_n_o;
logic        reset_n_o, reset_n_oe;

// The RESET pin is open drain and bidirectional (UM 5.10.1): the processor's
// own RESET instruction pulls it low and reads that back, as a board's wired
// pin would, and a testbench pulls it low from outside with `reset_in_n` to
// reset the processor -- UM 7.8, 8.1.1.
logic        reset_in_n;
initial reset_in_n = 1'b1;

// The asynchronous inputs, driven rather than tied, so a testbench can raise an
// interrupt or answer an acknowledge cycle. Everything that does not care gets
// the idle level and never touches them.
logic  [2:0] ipl_n_i;
logic        avec_n_i;
logic        cdis_n_i;
logic        mmudis_n_i;
initial begin
  cdis_n_i = 1'b1;
  mmudis_n_i = 1'b1;
  ipl_n_i  = 3'b111;
  avec_n_i = 1'b1;
end

// IPL reaches the pins 1 ns after a testbench sets it, as through a board's
// wiring. The testbenches raise and drop it on a falling edge (`@(negedge clk)`,
// or as AS asserts), which is where the synchroniser samples it (UM 7.1): left
// at the same instant, whether the sample takes the old level or the new one is
// up to the order in which the simulator runs that time step's processes. Moved
// off the edge, it is taken on the next falling edge, whatever the order and
// whatever the core clock (RD68032, doc/rd68032.md).
wire [2:0] ipl_pin_n;
assign #1 ipl_pin_n = ipl_n_i;

// BERR has two sources and one pin, so the pin is driven here and the two ways
// of asking for it are variables a testbench sets.
//
//   `berr_force`  assert it for whatever cycle is running -- an acknowledge
//                 cycle nobody answers, say
//   `berr_base` / `berr_mask`   a region of the address map that answers with a
//                 bus error instead of with data, which is what a page that is
//                 not resident looks like. `berr_en` turns it on.
//
// The region is switched off by a bit of its own rather than by an address no
// cycle can use, because there is no such address: the first attempt parked it
// at $FFFF_FFFF, which is exactly where a level 7 interrupt acknowledge goes --
// UM figure 7-42 puts the level on A3-A1 with every bit above them set.
//
//   `berr_late`   the region answers with DSACK and THEN a bus error, after the
//                 bus unit's first sample -- UM Table 7-8 case 4, which only the
//                 second sample, entering S5, sees. That is the one fault an
//                 early retire has to see coming.
logic        berr_n_i;
logic        berr_force;
// A write a bus error refuses does not reach memory -- the MMU in front of it
// said no. Off by default, so every other testbench's memory behaves as it
// always has; core_cow_tb turns it on.
logic        wr_protect;
initial wr_protect = 1'b0;
logic        berr_en;
logic        berr_late;
logic [31:0] berr_base;
logic [31:0] berr_mask;
initial begin
  berr_force = 1'b0;
  berr_en    = 1'b0;
  berr_late  = 1'b0;
  berr_base  = 32'd0;
  berr_mask  = 32'hFFFF_FFFF;
end

wire berr_region = berr_en && rst_n && as_oe
                && ((a_o & berr_mask) == (berr_base & berr_mask));
wire berr_hit    = berr_region && !berr_late && !as_n_o;
wire berr_late_hit = berr_region && berr_late
                  && (dut.u_biu.st_n == rd68031_pkg::ST_S3);

assign berr_n_i = ~(berr_force | berr_hit | berr_late_hit);

wire [31:0] dbus;
assign dbus = d_oe ? d_o : 32'bz;

// The caches come from the Makefile's ICACHE_ENTRIES and DCACHE_ENTRIES, so that
// `make cache` can run every core testbench with them built and built out. A
// testbench that is ABOUT the caches sets them itself before including this.
`ifndef TB_ICACHE_ENTRIES
`define TB_ICACHE_ENTRIES 64
`endif
`ifndef TB_DCACHE_ENTRIES
`define TB_DCACHE_ENTRIES 64
`endif

// The 32-bit port's store, as a power of two of bytes. 64 KB is what every
// testbench and program here was written for (the poke and peek tasks below
// index it with sixteen bits); core_cputest_tb needs the cputest corpus's
// memory map and asks for more before including this.
`ifndef TB_S32_ABITS
`define TB_S32_ABITS 16
`endif

// The 32-bit port ends its cycles with DSACK (three clocks) unless a testbench
// asks for STERM (two clocks, UM 7.3.6): `make cycles` runs its table both ways,
// the second being the two-clock bus every UM section 11 figure assumes.
`ifndef TB_S32_SYNC
`define TB_S32_SYNC 1'b0
`endif

// The coprocessor interface is built only when a testbench asks for it, and a
// testbench that does gets the scripted coprocessor of sim/models/rd68031_cpmodel.sv
// at CpID 1 as well.
`ifdef TB_COPROCESSOR
localparam bit TB_CP = 1'b1;
`else
localparam bit TB_CP = 1'b0;
`endif

// RD68032's core divider, 1 unless the build says (mk/rd68032.mk).
`ifndef RD_CORE_DIV
`define RD_CORE_DIV 1
`endif
`ifdef RD_VARIANT_32
rd68032_top #(.N (`RD_N), .CORE_DIV (`RD_CORE_DIV),
              .ICACHE_ENTRIES (`TB_ICACHE_ENTRIES),
              .DCACHE_ENTRIES (`TB_DCACHE_ENTRIES),
              .COPROCESSOR (TB_CP)) dut (
    .clk_bus (clk), .clk_core (clk_core), .rst_n (rst_n),
`else
rd68031_top #(.ICACHE_ENTRIES (`TB_ICACHE_ENTRIES),
              .DCACHE_ENTRIES (`TB_DCACHE_ENTRIES),
              .COPROCESSOR (TB_CP)) dut (
    .clk (clk), .rst_n (rst_n),
`endif
    .fc_o (fc_o), .fc_oe (fc_oe),
    .a_o (a_o), .a_oe (a_oe),
    .d_i (dbus), .d_o (d_o), .d_oe (d_oe),
    .siz_o (siz_o), .siz_oe (siz_oe),
    .ecs_n_o (ecs_n_o), .ocs_n_o (ocs_n_o),
    .rw_o (rw_o), .rw_oe (rw_oe),
    .rmc_n_o (rmc_n_o), .rmc_oe (rmc_oe),
    .as_n_o (as_n_o), .as_oe (as_oe),
    .ds_n_o (ds_n_o), .ds_oe (ds_oe),
    .dben_n_o (dben_n_o), .dben_oe (dben_oe),
    .dsack_n_i (dsack_n_i), .sterm_n_i (sterm_n_i),
    .ciin_n_i (ciin_n_i), .ciout_n_o (ciout_n_o), .ciout_oe (ciout_oe),
    .cbreq_n_o (cbreq_n_o), .cbreq_oe (cbreq_oe), .cback_n_i (cback_n_i),
    .ipl_n_i (ipl_pin_n), .ipend_n_o (ipend_n_o), .avec_n_i (avec_n_i),
    .br_n_i (1'b1), .bg_n_o (bg_n_o), .bgack_n_i (1'b1),
    .berr_n_i (berr_n_i),
    .reset_n_i (reset_in_n & ~reset_n_oe), .reset_n_o (reset_n_o),
    .reset_n_oe (reset_n_oe),
    .halt_n_i (1'b1),
    .cdis_n_i (cdis_n_i), .mmudis_n_i (mmudis_n_i),
    .refill_n_o (refill_n_o), .status_n_o (status_n_o)
);

`define PINLOG_DUT dut
`define PINLOG_EXTRA dut.ipend_n_o
`include "rd68031_pinlog.svh"

// Where the clocks go, printed with +perf (sim/models/rd68031_perf.sv; RD68032's
// X1, doc/rd68032.md). It only watches.
rd68031_perf u_perf (
    .clk (clk), .rst_n (rst_n),
    .retire (dut.u_seq.retire), .at_decode (dut.u_seq.at_decode),
    .stopped (dut.u_seq.stopped_q), .dbf (dut.u_seq.dbf_q),
    .div_stall (dut.u_seq.div_stall), .bus_idle (dut.bus_idle),
    .bus_asked (dut.req_valid || dut.fetch_valid || dut.tw_valid),
    .upc (dut.u_seq.upc));

logic [1:0] dsack32, dsack16, dsack8, dsackb;
wire [31:0] d32, d16, d8, db;
logic       oe32, oe16, oe8, oeb;
logic       sterm32, sterm16, sterm8, stermb;
logic       cback32, cback16, cback8, cbackb;
logic       ciin32, ciin16, ciin8, ciinb;
logic       sterm_cp;
assign sterm_n_i = sterm32 & sterm16 & sterm8 & stermb & sterm_cp;
assign cback_n_i = cback32 & cback16 & cback8 & cbackb;
assign ciin_n_i  = ciin32  & ciin16  & ciin8  & ciinb;

// One more device, for a testbench to wire in whatever the three memories are
// not. The interrupt acknowledge is the reason: its address is SYNTHESISED in
// CPU space, so no memory can ever be selected by it and something else has to
// answer. Left idle, it changes nothing.
logic  [1:0] dsack_ext;
logic [31:0] d_ext;
logic        oe_ext;
initial begin
  dsack_ext = 2'b11;
  d_ext     = 32'd0;
  oe_ext    = 1'b0;
end

assign dbus = oe32 ? d32 : 32'bz;
assign dbus = oe16 ? d16 : 32'bz;
assign dbus = oe8  ? d8  : 32'bz;
assign dbus = oeb  ? db  : 32'bz;
assign dbus = oe_ext ? d_ext : 32'bz;
wire  [1:0] dsack_cp;
`ifdef TB_COPROCESSOR
wire [31:0] d_cp;
wire        oe_cp;
assign dbus = oe_cp ? d_cp : 32'bz;
rd68031_cpmodel #(.CPID (3'd1)) cp (
    .clk (clk), .rst_n (rst_n), .a_i (a_o), .fc_i (fc_o), .siz_i (siz_o),
    .as_n_i (as_n_o), .ds_n_i (ds_n_o), .rw_i (rw_o), .d_i (dbus),
    .cbreq_n_i (cbreq_n_o),
    .d_o (d_cp), .d_oe (oe_cp), .dsack_n_o (dsack_cp), .sterm_n_o (sterm_cp));
`else
assign dsack_cp = 2'b11;
assign sterm_cp = 1'b1;
`endif
assign dsack_n_i = dsack32 & dsack16 & dsack8 & dsackb & dsack_ext & dsack_cp;

rd68031_slave #(.PORT_BYTES (4), .WAITS (0), .SYNC (`TB_S32_SYNC), .BASE (32'h0000_0000),
                .MASK (32'hF000_0000), .ABITS (`TB_S32_ABITS)) s32 (
    .clk (clk), .rst_n (rst_n), .a_i (a_o), .siz_i (siz_o), .fc_i (fc_o),
    .as_n_i (as_n_o), .ds_n_i (ds_n_o), .rw_i (rw_o), .cbreq_n_i (cbreq_n_o),
    .d_i (dbus), .wr_inhibit_i (wr_protect && !berr_n_i),
    .d_o (d32), .d_oe (oe32), .dsack_n_o (dsack32), .sterm_n_o (sterm32),
    .cback_n_o (cback32), .ciin_n_o (ciin32));

rd68031_slave #(.PORT_BYTES (2), .WAITS (0), .BASE (32'h1000_0000),
                .MASK (32'hF000_0000), .ABITS (16)) s16 (
    .clk (clk), .rst_n (rst_n), .a_i (a_o), .siz_i (siz_o), .fc_i (fc_o),
    .as_n_i (as_n_o), .ds_n_i (ds_n_o), .rw_i (rw_o), .cbreq_n_i (cbreq_n_o),
    .d_i (dbus), .wr_inhibit_i (wr_protect && !berr_n_i),
    .d_o (d16), .d_oe (oe16), .dsack_n_o (dsack16), .sterm_n_o (sterm16),
    .cback_n_o (cback16), .ciin_n_o (ciin16));

rd68031_slave #(.PORT_BYTES (1), .WAITS (0), .BASE (32'h2000_0000),
                .MASK (32'hF000_0000), .ABITS (16)) s8 (
    .clk (clk), .rst_n (rst_n), .a_i (a_o), .siz_i (siz_o), .fc_i (fc_o),
    .as_n_i (as_n_o), .ds_n_i (ds_n_o), .rw_i (rw_o), .cbreq_n_i (cbreq_n_o),
    .d_i (dbus), .wr_inhibit_i (wr_protect && !berr_n_i),
    .d_o (d8), .d_oe (oe8), .dsack_n_o (dsack8), .sterm_n_o (sterm8),
    .cback_n_o (cback8), .ciin_n_o (ciin8));

rd68031_slave #(.PORT_BYTES (4), .WAITS (0), .SYNC (1'b1), .BURST (1'b1),
                .BASE (32'h3000_0000), .MASK (32'hF000_0000), .ABITS (16)) sB (
    .clk (clk), .rst_n (rst_n), .a_i (a_o), .siz_i (siz_o), .fc_i (fc_o),
    .as_n_i (as_n_o), .ds_n_i (ds_n_o), .rw_i (rw_o), .cbreq_n_i (cbreq_n_o),
    .d_i (dbus), .wr_inhibit_i (wr_protect && !berr_n_i),
    .d_o (db), .d_oe (oeb), .dsack_n_o (dsackb), .sterm_n_o (stermb),
    .cback_n_o (cbackb), .ciin_n_o (ciinb));

`ifdef RD_VARIANT_32
// RD68032: clk_bus (clk here) and clk_core, N times its frequency, from one
// process, so that a bus edge and the core edge it falls on are the same time
// step. clk_core starts high and rises on every even half-period count;
// clk toggles on the counts N, 2N, 3N, ..., as in RD68031 (first rise at
// CLK_PERIOD/2), so with N even each bus edge is a rising clk_core edge
// (doc/rd68032.md).
int unsigned clk_k;
initial begin
  clk = 1'b0;
  clk_core = 1'b1;
  clk_k = 0;
  forever begin
    #(CLK_PERIOD/(2.0*`RD_N));
    clk_k = clk_k + 1;
    clk_core = ~clk_core;
    if (clk_k % `RD_N == 0) clk = ~clk;
  end
end
`else
initial begin
  clk = 1'b0;
  forever #(CLK_PERIOD/2.0) clk = ~clk;
end
`endif

// The clock the core side runs on, for whatever samples the sequencer or the
// fetch unit: RD68031's one clock, RD68032's clk_core (from X3, the sequencer
// and the fetch unit retire on every core edge) -- but the bus clock in its
// compatibility mode (COMPAT=1, CORE_DIV = N). `CPERIOD is its period.
`ifdef RD_COMPAT
`define CCLK clk
`define CPERIOD (CLK_PERIOD)
`define CRATIO 1
`elsif RD_VARIANT_32
`define CCLK clk_core
`define CPERIOD (CLK_PERIOD / `RD_N)
`define CRATIO `RD_N
`else
`define CCLK clk
`define CPERIOD (CLK_PERIOD)
`define CRATIO 1
`endif

int unsigned fails;
int unsigned checks;
initial begin
  fails  = 0;
  checks = 0;
end

`ifdef RD_VARIANT_32
// The sequencer's orders to the units at the bus rate land on a bus edge, the
// only edge they act on (rd68032_seq): the MMU's commands, the cache clears,
// and RTE's hand-back and its cancellation -- one that cancels something: a
// microword after RESUME that asked for an operand has taken the hand-back.
// In the compatibility mode the core is on the bus clock, so they always do.
`ifndef RD_COMPAT
always @(posedge clk_core)
  if (rst_n && !dut.en_r
      && (dut.mmu_go || (dut.cach_op != 4'd0) || dut.rst_op_valid
          || (dut.rst_cancel && dut.u_biu.rst_pend_q && !dut.u_biu.rst_post_q))) begin
    fails = fails + 1;
    $display("  FAIL: RD68032: an order to the bus side off a bus edge at %0t (mmu_go %b cach_op %b rst_op_valid %b rst_cancel %b)",
             $time, dut.mmu_go, dut.cach_op, dut.rst_op_valid, dut.rst_cancel);
  end
`endif

always @(posedge dut.phase_err) begin
  fails = fails + 1;
  $display("  FAIL: RD68032 phase_err: a bus half period was not N/2 core clocks");
end

// X7: the pins move on bus edges only (rd68032_pinedge.svh).
logic [127:0] r32_pins;
assign r32_pins = {fc_o, fc_oe, a_o, a_oe, d_o, d_oe, siz_o, siz_oe, ecs_n_o, ocs_n_o,
                          rw_o, rw_oe, rmc_n_o, rmc_oe, as_n_o, as_oe, ds_n_o, ds_oe,
                          dben_n_o, dben_oe, ciout_n_o, ciout_oe, cbreq_n_o, cbreq_oe,
                          bg_n_o, reset_n_o, reset_n_oe, refill_n_o, status_n_o, ipend_n_o};
`include "rd68032_pinedge.svh"

// X4: the bus unit's nx_s0 and nx_abt, its start decision written with the
// ATC's answer last, are st_p_nxt's S0 and ABT on every core clock (sampled
// mid-clock, settled).
always @(negedge clk_core) begin
  if (rst_n && ((dut.u_biu.nx_s0 !== (dut.u_biu.st_p_nxt == rd68031_pkg::ST_S0))
                || (dut.u_biu.nx_abt !== (dut.u_biu.st_p_nxt == rd68031_pkg::ST_ABT)))) begin
    fails = fails + 1;
    $display("  FAIL: RD68032: nx_s0/nx_abt %b%b against st_p_nxt %0d at %0t",
             dut.u_biu.nx_s0, dut.u_biu.nx_abt, dut.u_biu.st_p_nxt, $time);
  end
end

// X4: the data cache settles a write's second page on the edge after
// dc_wb_go, from the write it captured (rd68032_dcache, LATE). No write is
// taken on dc_wb_go's edge, so the captured write is still that one.
always @(posedge dut.clk) begin
  if (rst_n && dut.dc_wb_go && dut.dc_wr_take) begin
    fails = fails + 1;
    $display("  FAIL: RD68032: a write taken on dc_wb_go's edge at %0t", $time);
  end
end

// X5: a microword waiting on a unit's output register (its SLOW count not yet
// reached) writes nothing: no register or cache commits, no operand is asked
// for, and nothing is ordered to the MMU or the caches.
always @(negedge clk_core) begin
  if (rst_n && dut.u_seq.slow_wait
      && (dut.u_seq.retire || dut.u_seq.req_want || dut.mmu_go || (dut.cach_op != 4'd0))) begin
    fails = fails + 1;
    $display("  FAIL: RD68032: a write while a microword is slow at %0t", $time);
  end
end

// X5: MOVEM's REGNR compares the register it stores with stage D's bits 2:0,
// not with rsel, which is that field whenever REGNR is read.
always @(negedge clk_core) begin
  if (rst_n && (dut.u_seq.uw[rd68031_ucode_pkg::U_ASRC_LSB +: rd68031_ucode_pkg::U_ASRC_W]
                == rd68031_ucode_pkg::U_ASRC_REGNR)
      && (dut.u_seq.rsel !== dut.u_seq.stg_d[2:0])) begin
    fails = fails + 1;
    $display("  FAIL: RD68032: REGNR read with rsel %0d, not stage D's %0d at %0t",
             dut.u_seq.rsel, dut.u_seq.stg_d[2:0], $time);
  end
end

`endif
task automatic check(input bit ok, input string what);
  checks = checks + 1;
  if (!ok) begin
    fails = fails + 1;
    $display("  FAIL: %s", what);
  end
endtask

// Reset is released on a FALLING edge, and never on the edge the design samples.
// Releasing it on a rising edge is a race: whether the always_ff blocks for that
// edge run before or after the testbench's blocking assignment is up to the
// simulator, so the reset branch may still fire and its non-blocking writes land
// after anything the testbench deposited. It cost an afternoon here, and adding
// a $display to find it made it go away.
task automatic reset_dut();
  rst_n = 1'b0;
  repeat (4) @(posedge clk);
  @(negedge clk);
  rst_n = 1'b1;
  @(negedge clk);
endtask

// Write one word into whichever slave owns the address. The index must be the
// same width the slave uses, or a poke lands somewhere the core will not read --
// and 64 KB is enough that nothing a test uses wraps onto the vector table.
task automatic poke_w(input logic [31:0] a, input logic [15:0] v);
  case (a[31:28])
    4'h0: begin s32.mem[a[15:0]] = v[15:8]; s32.mem[a[15:0] + 1] = v[7:0]; end
    4'h1: begin s16.mem[a[15:0]] = v[15:8]; s16.mem[a[15:0] + 1] = v[7:0]; end
    4'h2: begin s8.mem[a[15:0]]  = v[15:8]; s8.mem[a[15:0] + 1]  = v[7:0]; end
    4'h3: begin sB.mem[a[15:0]]  = v[15:8]; sB.mem[a[15:0] + 1]  = v[7:0]; end
    default: $display("  FAIL: poke_w to unmapped %08h", a);
  endcase
endtask

task automatic poke_l(input logic [31:0] a, input logic [31:0] v);
  poke_w(a,        v[31:16]);
  poke_w(a + 2,    v[15:0]);
endtask

// ... and back out again, for a test that has to look at what the core wrote --
// a stack frame, say, which is only ever visible as memory.
function automatic logic [15:0] peek_w(input logic [31:0] a);
  case (a[31:28])
    4'h0: peek_w = {s32.mem[a[15:0]], s32.mem[a[15:0] + 1]};
    4'h1: peek_w = {s16.mem[a[15:0]], s16.mem[a[15:0] + 1]};
    4'h2: peek_w = {s8.mem[a[15:0]],  s8.mem[a[15:0] + 1]};
    4'h3: peek_w = {sB.mem[a[15:0]],  sB.mem[a[15:0] + 1]};
    default: peek_w = 16'hXXXX;
  endcase
endfunction

function automatic logic [31:0] peek_l(input logic [31:0] a);
  peek_l = {peek_w(a), peek_w(a + 2)};
endfunction

// ---------------------------------------------------------------------------
// Instruction boundaries, and the pipe invariant
//
// UM 8.2: "when the short format frame applies, the address of the pipe stage
// B word is the value in the program counter plus four, and the address of the
// stage C word is the value in the program counter plus two". That holds at an instruction boundary,
// where the pipe is sequential, and it is exactly what the short fault frame
// relies on -- so it is checked at every boundary rather than assumed.
//
// stg_b_addr is the address of the word in stage B, or of the word destined for
// it when the queue is not yet two deep, so the invariant reads the same whether
// the queue holds one word or two. It is guarded only on the queue not being
// empty: with nothing queued at all -- which happens for a clock or two after a
// flush -- the next word to arrive is the one at PC plus two, not PC plus four.
// ---------------------------------------------------------------------------
wire seq_is_decode =
    (dut.u_seq.uw[rd68031_ucode_pkg::U_SEQ_LSB +: rd68031_ucode_pkg::U_SEQ_W]
     == rd68031_ucode_pkg::U_SEQ_DECODE);
// A microword that retires into a fault commits nothing and ends nothing: the
// sequencer goes to the fault entry, and the pipe is still in the middle of the
// instruction -- its extension words may already be gone. Counting that as a
// boundary made the pipe invariant below fail on every two-word instruction
// whose write faulted, which core_cow_tb was the first to do.
wire boundary = dut.u_seq.retire && seq_is_decode && !dut.u_seq.fault_now;

// When to look at it. A microword normally retires on a clock decided at the
// rising edge, but one the assembler marks `early` retires on the bus unit's
// word that the operand finished cleanly, which is a falling-edge register --
// so `retire` can rise at the falling edge itself. Sampling just after it sees
// both kinds, and both hold until the rising edge.
localparam real SETTLE = `CPERIOD / 8.0;

int unsigned instructions;
int unsigned pipe_checks;
int unsigned pipe_fails;
logic        boundary_q;

initial begin
  instructions = 0;
  pipe_checks  = 0;
  pipe_fails   = 0;
  boundary_q   = 1'b0;
end

always @(negedge `CCLK) begin
  #(SETTLE);
  if (rst_n) begin
    if (boundary) instructions = instructions + 1;
    // One clock after a boundary, stage D holds the new opcode.
    if (boundary_q && dut.u_ifu.pf_dvalid && (dut.u_ifu.cnt_q != 2'd0)) begin
      pipe_checks = pipe_checks + 1;
      if (dut.u_ifu.stg_b_addr !== dut.u_ifu.pc_d + 32'd4) begin
        pipe_fails = pipe_fails + 1;
        // One string: iverilog does not concatenate adjacent string literals.
        $display("  FAIL: at %0t the pipe is not sequential: pc_d=%08h stg_b_addr=%08h, want pc_d+4",
                 $time, dut.u_ifu.pc_d, dut.u_ifu.stg_b_addr);
      end
    end
    boundary_q = boundary;
  end
end

// One instruction. `boundary` is the retirement of a microword that decodes,
// which is what ends an instruction.
//
// The retiring microword's writes are non-blocking and land on the NEXT RISING
// edge, so the caller cannot compare anything until that edge has passed. It
// must not wait a whole falling edge for it: a one-microword instruction
// following this one retires on that very edge, and the next call to this task
// would step straight past its boundary and compare the wrong instruction.
// MOVEQ after a MOVE is what found it, 1652 instructions into a program.
task automatic step_one(input int limit, output bit ok);
  int n;
  ok = 1'b0;
  n  = 0;
  while (!ok && n < limit * `CRATIO) begin
    @(negedge `CCLK);
    #(SETTLE);
    if (boundary) ok = 1'b1;
    n = n + 1;
  end
  @(posedge `CCLK);
  #(`CPERIOD / 4.0);
endtask

// Run until the program counter settles on `spin`, or give up.
// A while loop rather than a for with a return: iverilog rejects `return` in a
// task ("Cannot return from tasks").
// doc/checkpoint.md rule 9: a microword that waits for posted writes never
// runs while one is outstanding -- in every core testbench, all the time. One
// it has posted itself is the exception: that write has its data already.
always @(posedge `CCLK)
  if (rst_n && dut.u_seq.retire && dut.u_seq.uw[rd68031_ucode_pkg::U_SYNC_LSB]
      && dut.u_biu.post_busy && !dut.u_seq.post_own)
    check(1'b0, $sformatf("a sync microword (%0d) retired with a posted write out",
                          dut.u_seq.upc));

// RTE is unwinding a fault frame: from its write of the program counter until
// the microword it resumes at has retired -- or, for a frame that resumes
// nothing (a coprocessor midinstruction frame), until something decodes.
bit rte_walk;
initial rte_walk = 1'b0;
always @(posedge `CCLK)
  if (!rst_n) rte_walk <= 1'b0;
  else if (dut.u_ifu.ckpt_wr && dut.u_ifu.ckpt_sel == rd68031_pkg::CK_PC_D)
    rte_walk <= 1'b1;
  else if (dut.u_seq.retire && (dut.u_seq.resumed_q || dut.u_seq.at_decode))
    rte_walk <= 1'b0;

// RD68032 with its core at N times the bus clock (not the compatibility mode).
`ifdef RD_VARIANT_32
`ifndef RD_COMPAT
`define RD_FULL_RATE
`endif
`endif

task automatic run_until(input logic [31:0] spin, input int limit,
                         output bit reached);
  int n;
`ifdef RD_FULL_RATE
  bit posted, faulted, in_exc;
  int busy_at;
  busy_at = -1000;
  in_exc  = 1'b0;
`endif
  reached = 1'b0;
  n       = 0;
`ifdef RD_FULL_RATE
  // RD68032's core can reach the spin while the posted write is still out, and
  // that write's bus error is then taken after it. A spin reached with a write
  // posted counts only if no fault is taken in the bus clocks after the write
  // ends; if one is, the search goes on.
  do begin
    reached = 1'b0;
`endif
  while (!reached && n < limit * `CRATIO) begin
    @(negedge `CCLK);
    // Not while RTE is unwinding a fault frame: it puts the program counter
    // back first, and a fault on a posted write is often taken at the very
    // spin a test waits for -- doc/checkpoint.md rule 9.
`ifdef RD_FULL_RATE
    // A fault taken as the program steps onto the spin: the program counter
    // stays there while the frame is written, and the spin does not count
    // until the handler has been fetched.
    if (dut.u_seq.fault_now) in_exc = 1'b1;
    else if (dut.u_ifu.pc_d !== spin) in_exc = 1'b0;
    if (dut.u_ifu.pc_d === spin && dut.u_ifu.pf_dvalid && !rte_walk && !in_exc)
      reached = 1'b1;
    if (dut.u_biu.post_busy) busy_at = n;
`else
    if (dut.u_ifu.pc_d === spin && dut.u_ifu.pf_dvalid && !rte_walk)
      reached = 1'b1;
`endif
    n = n + 1;
  end
`ifdef RD_FULL_RATE
    // ... or ended in the last two bus clocks: its bus error has ended it,
    // and the fault is still on its way to the sequencer.
    posted  = reached && (dut.u_biu.post_busy || n - busy_at <= 2 * `CRATIO);
    faulted = 1'b0;
    while (reached && dut.u_biu.post_busy) begin
      @(negedge `CCLK);
      n = n + 1;
      if (dut.u_seq.fault_now) faulted = 1'b1;
    end
`endif
  // A posted write may still be on the bus when the program reaches its spin
  // -- doc/checkpoint.md rule 9 -- and a test then looks at memory.
  while (reached && dut.u_biu.post_busy) @(negedge clk);
`ifdef RD_FULL_RATE
    if (posted && !faulted)
      repeat (4 * `CRATIO) begin
        @(negedge `CCLK);
        n = n + 1;
        if (dut.u_seq.fault_now) faulted = 1'b1;
      end
    // The handler is fetched before the spin can count again.
    while (faulted && dut.u_ifu.pc_d === spin && n < limit * `CRATIO) begin
      @(negedge `CCLK);
      n = n + 1;
    end
  end while (faulted && n < limit * `CRATIO);
  if (faulted) reached = 1'b0;
`endif
endtask

// ---------------------------------------------------------------------------
// Operand accesses, for comparison against an oracle's own list.
//
// An instruction prefetch is not an operand access, and the two cores do not
// fetch alike -- this one reads long words through a holding register and an
// interpreter reads whatever it needs. What both must agree about is the
// accesses an instruction makes because the program said so.
//
// The space is NOT the discriminator. PRM 2: "Data items in the instruction
// stream can be accessed with the program counter relative addressing modes;
// these accesses classify as program references", so a perfectly ordinary
// operand read comes out on the function code pins as program space. What
// separates the two is who asked, and the bus unit already knows -- op_isfetch
// tells its fault path which of its two requesters to report to.
// ---------------------------------------------------------------------------
localparam int MAXACC = 24;
int unsigned nacc;
logic [31:0] acc_addr [0:MAXACC-1];
logic        acc_rw   [0:MAXACC-1];
logic        acc_prog [0:MAXACC-1];
logic  [2:0] acc_bytes[0:MAXACC-1];
logic [31:0] acc_data [0:MAXACC-1];

// The unit recorded is the OPERAND, not the bus cycle. The two are not the same
// on this part: table 5-6 splits one misaligned operand across up to four
// cycles, so a long word read at an address ending in 10 is two cycles and one
// access. An interpreter has no notion of either, and what it reports is the
// operand.
//
// And since M10 an operand need not reach the bus at all, or not all of it: a
// read the data cache holds is answered with no cycle, and one it holds half of
// starts its cycles at the other half (UM 6.1.2). Neither changes what the
// program asked for, which is what an oracle reports, so the recorder takes the
// operand where the bus unit ACCEPTS it -- from the sequencer, from RTE's
// hand-back, or answered by the data cache -- as it was asked for. Before M10
// this sampled OCS, which marks the first bus cycle of an operand (UM 7.1.1)
// and so is the same thing for every operand that reaches the bus whole; it
// also fired again on a retried first cycle, which this does not.
//
// Sampled on the rising edge itself: the request and the bus unit's decision to
// take it are what the edge is about to act on, and nothing they depend on
// changes until the edge's non-blocking updates land.
initial nacc = 0;

logic [31:0] hrec_addr, hrec_data;
logic  [2:0] hrec_bytes, hrec_fc;
logic        hrec_rw, hrec_go;

always @(posedge clk) begin
  hrec_go = 1'b0;
  if (rst_n && dut.u_biu.st_p_nxt == rd68031_pkg::ST_S0 && dut.u_biu.take_rst) begin
    hrec_go    = 1'b1;
    hrec_addr  = dut.u_biu.rst_addr;
    hrec_bytes = dut.u_biu.rst_bytes;
    hrec_fc    = dut.u_biu.rst_fc;
    hrec_rw    = dut.u_biu.rst_rw;
    hrec_data  = dut.u_biu.rst_dob;
  end else if (rst_n && ((dut.u_biu.st_p_nxt == rd68031_pkg::ST_S0 && dut.u_biu.take_req)
                         || dut.u_biu.hit_take)) begin
    hrec_go    = 1'b1;
    hrec_addr  = (dut.u_biu.req_fc == rd68031_pkg::FC_CPU && !dut.u_biu.req_cpuraw)
                ? dut.u_biu.cpu_space_addr : dut.u_biu.req_addr;
    hrec_bytes = dut.u_biu.req_bytes;
    hrec_fc    = dut.u_biu.req_fc;
    hrec_rw    = (dut.u_biu.req_kind != rd68031_pkg::CT_WRITE);
    hrec_data  = dut.u_biu.req_wdata[31:0];
  end
  if (hrec_go) begin
    if (nacc < MAXACC) begin
      acc_addr[nacc]  = hrec_addr;
      acc_rw[nacc]    = hrec_rw;
      acc_prog[nacc]  = (hrec_fc == rd68031_pkg::FC_SUPER_PROG
                         || hrec_fc == rd68031_pkg::FC_USER_PROG);
      acc_bytes[nacc] = hrec_bytes;
      // The written value, right justified; a read records zero, and the
      // oracle sends zero too.
      acc_data[nacc]  = hrec_rw ? 32'd0
                               : (hrec_data & ~(32'hFFFF_FFFF << {hrec_bytes, 3'b000}));
    end
    nacc = nacc + 1;
  end
end
