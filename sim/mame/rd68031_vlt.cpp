// SPDX-License-Identifier: CERN-OHL-S-2.0
// Copyright 2026 Romain Dolbeau
// Source location: https://github.com/MelkhiorVintageComputing/RD68031

// RD68031 in MAME (M14) -- rd68031_top under Verilator, and a pin-level bus
// agent that turns its bus cycles into the machine's accesses. Built into a
// shared object (sim/mame/build.sh vlt) that MAME's rd68031_device loads; the
// interface is sim/mame/rd68031_vlt.h.
//
// THE AGENT answers every cycle as a 32-bit asynchronous port (UM 7.2-7.3),
// like sim/models/rd68031_slave.sv and rd-virt's (sim/virt/cpu_rtl.cpp), but
// with the machine's accesses made at the moment a board would make them:
//   - a read is made once, when AS is asserted (the address, FC, SIZ and R/W
//     are valid then, UM 7.2.1), so a device register with a side effect on
//     read sees exactly one read per bus cycle. Where the machine says the
//     address is cachable, the whole aligned long word is read, as a cachable
//     read on a 32-bit port must supply it (UM 6.1); elsewhere only the bytes
//     the cycle asks for, and CIIN is asserted (UM 5.7.1).
//   - a write is made once, when the core drives the data bus.
//   - the cycle is then terminated, `waits` rising edges later: DSACK1/0, or
//     BERR when the machine signalled a bus error during the access -- this
//     is how MAME's bus-error input, pulsed from a read or write handler,
//     reaches the core on the cycle in flight.
//   - CPU space: an interrupt acknowledge asks the machine for the vector and
//     ends with AVEC (an autovector), the vector on the data bus with DSACK,
//     or BERR (spurious, UM 8.1.9). A coprocessor cycle for CpID 1 is the
//     FPU's (M14 phase B: RD68884 beside the core, sim/mame/rd68031_fpu.sv),
//     and the agent leaves it alone; every other CPU-space cycle -- a
//     breakpoint acknowledge, another coprocessor -- ends with BERR.
//
// A BOUNDARY is the core harness's: a microword that decodes retires without a
// fault (`retire && at_decode && !fault_now`), sampled after the falling edge.
//
// Each half clock: the agent's registered state moves on the PRE-edge pins,
// the edge is evaluated, then the agent's combinational outputs are
// recomputed from the new pins and evaluated again (as in cpu_rtl.cpp).
//
// RD68032 (-DRD68032 -DRD_N=N; doc/rd68032.md, X7): the same model with
// rd68032_top inside, and clk_core N times the bus clock `clk`. The model steps
// one core half period at a time, the two clocks generated as rd-virt's
// (sim/virt/cpu_rtl.cpp) and the testbenches' are: clk_core starts high, the bus
// clock toggles on every Nth core half period, each bus edge a rising core
// edge. A clock() is still one bus clock -- MAME's clock for the device is the
// board's -- and so N core clocks: the agent acts on bus edges only, a boundary
// is sampled after each falling core edge, and clock() returns how many there
// were. clocks() counts bus clocks.

#include "rd68031_vlt.h"

// The model is the core with RD68884 (sim/mame/rd68031_fpu.sv).
#include "Vrd68031_fpu.h"
#include "Vrd68031_fpu___024root.h"
#include "verilated.h"

#include <cstdio>
#include <cstdlib>
#include <string>

typedef Vrd68031_fpu Vtop;
#define SEQ(x) top->rootp->rd68031_fpu__DOT__u_cpu__DOT__u_seq__DOT__##x
#define MMU(x) top->rootp->rd68031_fpu__DOT__u_cpu__DOT__u_mmu__DOT__##x
#define IFU(x) top->rootp->rd68031_fpu__DOT__u_cpu__DOT__u_ifu__DOT__##x

namespace {

class Agent : public rd68031_vlt {
 public:
  explicit Agent(rd68031_vlt_bus *b) : bus(b) {
    top = new Vtop{&ctx};
    top->clk = 0;
#ifdef RD68032
    top->clk_core = 1;
#endif
    top->rst_n = 0;
    top->d_i = 0;
    top->dsack_n_i = 3;
    top->sterm_n_i = 1;
    top->ciin_n_i = 1;
    top->cback_n_i = 1;
    top->ipl_n_i = 7;
    top->avec_n_i = 1;
    top->br_n_i = 1;
    top->bgack_n_i = 1;
    top->berr_n_i = 1;
    top->reset_n_i = 1;
    top->halt_n_i = 1;
    top->cdis_n_i = 1;
    top->mmudis_n_i = 1;
    top->eval();
    // RD68031_TRACE=<hex logical PC>: keep the last RING boundaries and bus
    // cycles, and print them to stderr, with TAIL more, once the core's PC
    // first reaches that address (a debugging aid; costs nothing otherwise).
    // RD68031_TRACE=halt: print them when a double bus fault halts the core.
    if (const char *t = getenv("RD68031_TRACE")) {
      tracing = true;
      if (std::string(t) == "halt") on_pc = false;
      else trig = strtoul(t, nullptr, 16);
    }
  }
  ~Agent() override {
    top->final();
    delete top;
  }

  void power_on(int n) override {
    top->rst_n = 0;
    active = false;
    for (int i = 0; i < n; i++) {
      half(false);
      half(true);
    }
    top->rst_n = 1;
    top->eval();
  }

  void set_ipl(int level) override {
    top->ipl_n_i = ~level & 7;
    ipl_chg = true;
    if (tracing) note('I', unsigned(level), 0, 0);
  }

  int clock() override {
#ifdef RD68032
    // N core clocks, falling core edge then rising: the bus clock's falling
    // edge is the rising core edge after N/2 of them, its rising edge the last.
    int nb = 0;
    for (int i = 0; i < RD_N; i++) {
      core_half();
      bool b = SEQ(retire) && SEQ(at_decode) && !SEQ(fault_now);
      core_half();
      if (b) {
        nb++;
        if (tracing) traced_boundary();
      }
    }
#else
    half(false);
    bool b = SEQ(retire) && SEQ(at_decode) && !SEQ(fault_now);
    half(true);
    int nb = b ? 1 : 0;
#endif
    if (bool(top->reset_n_oe) != reset_out) {
      reset_out = top->reset_n_oe;
      bus->reset_out(reset_out);
    }
    if (tracing) {
#ifndef RD68032
      if (b) traced_boundary();
#endif
      if (!fired && !on_pc && SEQ(dbf_q)) {
        fired = true;
        fprintf(stderr, "rd68031: trace: double bus fault at clock %llu, PC %08x\n",
                (unsigned long long)nclk, unsigned(IFU(pc_d)));
        dump();
        rd68031_vlt_regs r;
        regs(r);
        fprintf(stderr, "rd68031: halt: sr=%04x usp=%08x isp=%08x msp=%08x vbr=%08x tc=%08x crp=%016llx "
                "srp=%016llx tt0=%08x tt1=%08x mmusr=%04x cacr=%08x\n", r.sr, r.usp, r.isp, r.msp, r.vbr,
                r.tc, (unsigned long long)r.crp, (unsigned long long)r.srp, r.tt0, r.tt1, r.mmusr, r.cacr);
        for (int i = 0; i < 8; i++)
          fprintf(stderr, "rd68031: halt: d%d=%08x a%d=%08x\n", i, r.d[i], i, r.a[i]);
      } else if (!fired && on_pc && IFU(pc_d) == trig) {
        fired = true;
        tail = 400;
        fprintf(stderr, "rd68031: trace: PC %08x reached at clock %llu\n", trig,
                (unsigned long long)nclk);
      }
    }
    return nb;
  }

  bool stopped() const override { return SEQ(stopped_q) && !active; }
  bool halted() const override { return SEQ(dbf_q); }
  uint32_t pc() const override { return IFU(pc_d); }
  uint64_t clocks() const override { return nclk; }
  void set_waits(int w) override { waits = unsigned(w < 0 ? 0 : w); }

  void regs(rd68031_vlt_regs &r) const override {
    for (int i = 0; i < 8; i++) r.d[i] = SEQ(dreg)[i];
    for (int i = 0; i < 7; i++) r.a[i] = SEQ(areg)[i];
    r.usp = SEQ(usp_q);
    r.isp = SEQ(isp_q);
    r.msp = SEQ(msp_q);
    r.sr = SEQ(sr_q);
    r.a[7] = (r.sr & 0x2000) ? ((r.sr & 0x1000) ? r.msp : r.isp) : r.usp;
    r.vbr = SEQ(vbr_q);
    r.sfc = SEQ(sfc_q);
    r.dfc = SEQ(dfc_q);
    r.cacr = SEQ(cacr_q);
    r.caar = SEQ(caar_q);
    r.pc = IFU(pc_d);
    r.tc = MMU(tc_q);
    r.crp = MMU(crp_q);
    r.srp = MMU(srp_q);
    r.tt0 = MMU(tt0_q);
    r.tt1 = MMU(tt1_q);
    r.mmusr = MMU(mmusr_q);
  }

 private:
  VerilatedContext ctx;
  Vtop *top;
  rd68031_vlt_bus *bus;
  uint64_t nclk = 0;
  unsigned waits = 0;
  bool reset_out = false;  // the RESET pin as last reported

  void traced_boundary() {
    note('B', IFU(pc_d), SEQ(sr_q), (SEQ(sr_q) & 0x2000) ? SEQ(isp_q) : SEQ(usp_q));
  }

  // The trace ring (RD68031_TRACE).
  struct Ev { uint64_t clk; char k; uint32_t a, b, c; };
  static const unsigned RING = 8192;
  Ev ring[RING];
  unsigned rpos = 0, rcount = 0, tail = 0;
  bool tracing = false, fired = false, on_pc = true;
  uint32_t trig = 0;
  void note(char k, uint32_t a, uint32_t b, uint32_t c) {
    ring[rpos] = Ev{nclk, k, a, b, c};
    rpos = (rpos + 1) % RING;
    if (rcount < RING) rcount++;
    if (fired && --tail == 0) dump();
  }
  void dump() {
    for (unsigned i = 0; i < rcount; i++) {
      const Ev &e = ring[(rpos + RING - rcount + i) % RING];
      if (e.k == 'I')
        fprintf(stderr, "T %llu I level=%u\n", (unsigned long long)e.clk, e.a);
      else if (e.k == 'B')
        fprintf(stderr, "T %llu B pc=%08x sr=%04x sp=%08x\n", (unsigned long long)e.clk, e.a, e.b, e.c);
      else
        fprintf(stderr, "T %llu %c a=%08x fc=%u siz=%u d=%08x\n", (unsigned long long)e.clk, e.k,
                e.a, e.b >> 4, e.b & 15, e.c);
    }
    fflush(stderr);
    tracing = false;
  }
  bool ipl_chg = false;

  // The cycle in flight.
  enum Kind { MEM, IACK, CPUX, FPU };
  bool active = false, rd = true, done = false, answering = false;
  bool berr = false, avec = false, ciin = false;
  Kind kind = MEM;
  uint32_t addr = 0, mask = 0, rdata = 0;
  int fc = 0;
  unsigned wait_cnt = 0;

  bool sel() const { return top->as_oe && !top->as_n_o; }

  void start_cycle() {
    active = true;
    addr = top->a_o;
    fc = top->fc_o;
    rd = top->rw_o;
    done = answering = berr = avec = ciin = false;
    wait_cnt = 0;
    rdata = 0;
    unsigned off = addr & 3u, n = top->siz_o ? top->siz_o : 4u;
    if (n > 4 - off) n = 4 - off;
    mask = 0;
    for (unsigned j = off; j < off + n; j++) mask |= 0xFFu << (8 * (3 - j));
    if (fc == 7) {
      done = true;
      if (((addr >> 16) & 0xF) == 0xF) {
        kind = IACK;
        int v = bus->iack((addr >> 1) & 7);
        if (tracing && !fired && (((addr >> 1) & 7) == 0 || v >= 0)) {
          fired = true;
          tail = 400;
          fprintf(stderr, "rd68031: trace: interrupt acknowledge, level %u, answer %d, clock %llu\n",
                  (addr >> 1) & 7, v, (unsigned long long)nclk);
        }
        if (v == -1) avec = true;
        else if (v < 0) berr = true;
        else rdata = uint32_t(v & 0xFF) * 0x01010101u;  // whichever lane SIZ/A1:A0 pick
      } else if (top->fpu_cs) {
        kind = FPU;     // the FPU answers it
        done = false;
      } else {
        kind = CPUX;
        berr = true;
      }
      if (tracing) note('C', addr, unsigned(fc) << 4 | top->siz_o, rdata);
      return;
    }
    kind = MEM;
    if (rd) {
      ciin = !bus->cacheable(addr);
      rdata = bus->read(addr, fc, ciin ? mask : 0xFFFFFFFFu, &berr);
      done = true;
      if (tracing) note(berr ? 'E' : 'R', addr, unsigned(fc) << 4 | top->siz_o, rdata);
    }
  }

  void pre_posedge() {
    if (!sel()) {
      answering = false;
      wait_cnt = 0;
      return;
    }
    if (done && !answering) {
      if (wait_cnt >= waits) answering = true;
      else wait_cnt++;
    }
  }

  bool comb() {
    bool s = sel();
    if (s && !active) start_cycle();
    else if (!s && active) active = false;
    if (s && kind == MEM && !rd && !done && top->d_oe) {
      bus->write(addr, fc, top->d_o, mask, &berr);
      done = true;
      if (tracing) note(berr ? 'X' : 'W', addr, unsigned(fc) << 4 | top->siz_o, top->d_o);
    }
    unsigned dsack = 3;
    bool b = true, av = true, ci = true;
    if (s && answering) {
      if (berr) b = false;
      else if (avec) av = false;
      else dsack = 0;
    }
    if (s && rd && ciin) ci = false;
    // Only a change of an input needs the model evaluated again.
    bool chg = top->dsack_n_i != dsack || top->berr_n_i != b || top->avec_n_i != av ||
               top->ciin_n_i != ci || top->d_i != rdata;
    top->dsack_n_i = dsack;
    top->berr_n_i = b;
    top->avec_n_i = av;
    top->ciin_n_i = ci;
    top->d_i = rdata;
    return chg;
  }

#ifndef RD68032
  void half(bool rising) {
    if (rising) pre_posedge();
    top->clk = rising;
    top->eval();
    if (comb() || ipl_chg) top->eval();
    ipl_chg = false;
    if (rising) nclk++;
  }
#else
  // One core half period. kph counts them; the bus clock toggles on every
  // RD_N-th, which is a rising core edge, and the agent acts only there.
  unsigned kph = 0;
  void core_half() {
    kph++;
    bool bus_edge = (kph % RD_N) == 0;
    bool rising = bus_edge && !top->clk;
    if (rising) pre_posedge();
    top->clk_core = !top->clk_core;
    if (bus_edge) top->clk = !top->clk;
    top->eval();
    if (comb() || ipl_chg) top->eval();
    ipl_chg = false;
    if (rising) nclk++;
  }
  // To the next bus edge of that kind.
  void half(bool rising) {
    do core_half(); while (bool(top->clk) != rising || (kph % RD_N) != 0);
  }
#endif
};

}  // namespace

extern "C" int rd68031_vlt_abi() { return RD68031_VLT_ABI; }
extern "C" rd68031_vlt *rd68031_vlt_create(rd68031_vlt_bus *bus) { return new Agent(bus); }
