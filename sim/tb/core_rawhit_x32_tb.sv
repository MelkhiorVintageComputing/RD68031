// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68032 -- a read of the long word a posted write has just changed, answered
// by the data cache.
//
// The data cache takes a write in on the bus edge the bus unit takes it, and
// puts it in its array one bus clock later. RD68031's sequencer never has its
// next read looked up before then; RD68032's core, at N times the bus clock,
// does: a posted write is acknowledged within the bus clock, and the next
// microword can be a read of the same long word. Found by `make fpu-mmu` at
// N=4 with the data cache on: a bus error handler's `MOVE.L BERRH,-(SP); RTS`
// returned through the address the stack held before the push.
//
// The program does that twice, with the stack's long word in the data cache
// holding a wrong address each time: PEA then RTS, and MOVE.L abs,-(SP) then
// RTS. A stale hit lands on MOVEQ #-1,D7.
//
// An RD68032 testbench only (`*_x32_tb`, mk/rd68032.mk): RD68031's `make sim`
// does not run it.

`timescale 1ns / 1ps

module core_rawhit_x32_tb;

`undef  TB_DCACHE_ENTRIES
`define TB_DCACHE_ENTRIES 64
`include "rd68031_core_harness.svh"

  localparam logic [31:0] SPIN = 32'h0000_0442;
  bit reached;

  task automatic load();
    poke_l(32'h0000_0000, 32'h0000_1000);      // ISP
    poke_l(32'h0000_0004, 32'h0000_0400);      // PC
    poke_l(32'h0000_0800, 32'h0000_0440);      // the second return address
    poke_l(32'h0000_0FFC, 32'h0000_0600);      // the stack's long word: wrong

    poke_w(32'h0000_0400, 16'h203C);           // MOVE.L #$100,D0
    poke_l(32'h0000_0402, 32'h0000_0100);
    poke_w(32'h0000_0406, 16'h4E7B);           // MOVEC D0,CACR -- ED
    poke_w(32'h0000_0408, 16'h0002);
    poke_w(32'h0000_040A, 16'h7E00);           // MOVEQ #0,D7
    poke_w(32'h0000_040C, 16'h4AAF);           // TST.L -4(SP): $FFC into the cache
    poke_w(32'h0000_040E, 16'hFFFC);
    poke_w(32'h0000_0410, 16'h4879);           // PEA $420
    poke_l(32'h0000_0412, 32'h0000_0420);
    poke_w(32'h0000_0416, 16'h4E75);           // RTS
    poke_w(32'h0000_0418, 16'h60E6);           // BRA $400 -- not reached

    poke_w(32'h0000_0420, 16'h5287);           // ADDQ.L #1,D7
    poke_w(32'h0000_0422, 16'h4AAF);           // TST.L -4(SP): $420, cached
    poke_w(32'h0000_0424, 16'hFFFC);
    poke_w(32'h0000_0426, 16'h2F39);           // MOVE.L $800,-(SP)
    poke_l(32'h0000_0428, 32'h0000_0800);
    poke_w(32'h0000_042C, 16'h4E75);           // RTS

    poke_w(32'h0000_0440, 16'h5287);           // ADDQ.L #1,D7
    poke_w(32'h0000_0442, 16'h60FE);           // BRA * -- the end

    poke_w(32'h0000_0600, 16'h7EFF);           // $600: MOVEQ #-1,D7
    poke_w(32'h0000_0602, 16'h60FE);
  endtask

  initial begin
    $display("core_rawhit_x32_tb: a data cache hit on the long word a posted write changed");
    load();
    reset_dut();
    run_until(SPIN, 4000, reached);
    check(reached, "the program reaches its end through both returns");
    check(dut.u_seq.dreg[7] === 32'd2,
          $sformatf("both RTSs returned where the push said (D7 = %08h, want 2)",
                    dut.u_seq.dreg[7]));
    check(dut.u_seq.cacr_q[8] === 1'b1, "the data cache was on");
    $display("core_rawhit_x32_tb: %0d checks, %0d failures", checks, fails);
    if (fails == 0) $display("PASS: core_rawhit_x32_tb");
    else            $display("FAIL: core_rawhit_x32_tb");
    $finish;
  end

  initial begin
    #500_000;
    $display("FAIL: core_rawhit_x32_tb timed out");
    $finish;
  end

endmodule
