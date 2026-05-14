"""
Functional simulation of the Mini-GPU architecture.
Tests: ALU, FPU, Register File, SIMD Engine, Warp Scheduler,
       Rasterizer, Framebuffer, VGA timing.
No HDL simulator required.
"""

import struct
import math
import sys

PASS = "\033[92mPASS\033[0m"
FAIL = "\033[91mFAIL\033[0m"

total_pass = 0
total_fail = 0

def check(name, got, expected):
    global total_pass, total_fail
    if got == expected:
        print(f"  {PASS} {name}: {got}")
        total_pass += 1
    else:
        print(f"  {FAIL} {name}: got={got!r} expected={expected!r}")
        total_fail += 1

def check_approx(name, got, expected, tol=1e-4):
    global total_pass, total_fail
    if abs(got - expected) <= tol:
        print(f"  {PASS} {name}: {got:.6f}")
        total_pass += 1
    else:
        print(f"  {FAIL} {name}: got={got:.6f} expected={expected:.6f} tol={tol}")
        total_fail += 1


# ======================================================================
# ALU Model
# ======================================================================
class ALU:
    def run(self, a, b, op):
        a = int(a) & 0xFFFFFFFF
        b = int(b) & 0xFFFFFFFF

        ops = {
            "ADD":  lambda: (a + b) & 0xFFFFFFFF,
            "SUB":  lambda: (a - b) & 0xFFFFFFFF,
            "MUL":  lambda: (a * b) & 0xFFFFFFFF,
            "DIV":  lambda: (a // b) if b != 0 else 0xFFFFFFFF,
            "AND":  lambda: a & b,
            "OR":   lambda: a | b,
            "XOR":  lambda: a ^ b,
            "SHL":  lambda: (a << (b & 0x1F)) & 0xFFFFFFFF,
            "SHR":  lambda: a >> (b & 0x1F),
            "NOT":  lambda: (~a) & 0xFFFFFFFF,
            "CMP":  lambda: int(a == b) | (int(self._signed(a) < self._signed(b)) << 1) |
                             (int(self._signed(a) > self._signed(b)) << 2),
            "PASS": lambda: a,
        }
        result = ops[op]()
        zero     = int(result == 0)
        negative = int(result >> 31)
        return result, zero, negative

    def _signed(self, x):
        return x - 0x100000000 if x >= 0x80000000 else x


# ======================================================================
# FPU Model (IEEE 754 single precision, using Python float)
# ======================================================================
class FPU:
    def f2b(self, f):
        return struct.unpack("I", struct.pack("f", f))[0]

    def b2f(self, b):
        return struct.unpack("f", struct.pack("I", b))[0]

    def run(self, a_bits, b_bits, op):
        a = self.b2f(a_bits)
        b = self.b2f(b_bits)
        ops = {
            "FADD":  lambda: a + b,
            "FSUB":  lambda: a - b,
            "FMUL":  lambda: a * b,
            "FDIV":  lambda: a / b if b != 0 else float("inf"),
            "FSQRT": lambda: math.sqrt(abs(a)),
            "FABS":  lambda: abs(a),
            "FNEG":  lambda: -a,
            "FCMP":  lambda: float(a == b),
        }
        result_f = ops[op]()
        return self.f2b(result_f), result_f


# ======================================================================
# Register File Model
# ======================================================================
class RegisterFile:
    def __init__(self, threads=32, regs=32):
        self.mem = [[0]*regs for _ in range(threads)]

    def read(self, thread, reg):
        if reg == 0:
            return 0
        return self.mem[thread][reg]

    def write(self, thread, reg, val):
        if reg != 0:
            self.mem[thread][reg] = val & 0xFFFFFFFF


# ======================================================================
# SIMD Engine Model (32 lanes)
# ======================================================================
class SIMDEngine:
    def __init__(self):
        self.alu = ALU()
        self.fpu = FPU()
        self.rf  = RegisterFile(threads=32, regs=32)

    def dispatch(self, instr, thread_mask):
        """Returns list of (thread_id, rd, result) for active threads."""
        op, rd, rs1, rs2, imm = instr
        results = []
        imm_ext = imm if imm < 1024 else imm - 2048  # sign extend 11-bit

        for t in range(32):
            if not (thread_mask >> t & 1):
                continue
            a = self.rf.read(t, rs1)
            b = self.rf.read(t, rs2)

            no_result_ops = {"STORE", "NOP", "SYNC", "WARP_X", "LSHR", "SSHR",
                             "LOAD", "TEX2D", "TEXF", "JMP", "BEQ", "BNE",
                             "BLT", "BGT", "CALL", "RET", "WARP_EXIT"}

            if op in no_result_ops:
                result_bits = 0
                has_result = False
            elif op in ("FADD","FSUB","FMUL","FDIV","FSQRT","FABS","FNEG","FCMP"):
                result_bits, _ = self.fpu.run(a, b, op)
                has_result = True
            elif op == "LDIMM":
                result_bits = imm_ext & 0xFFFFFFFF
                has_result = True
            elif op == "MOV":
                result_bits = a
                has_result = True
            elif op == "VADD":
                result_bits = (a + b) & 0xFFFFFFFF
                has_result = True
            elif op == "VMUL":
                result_bits = (a * b) & 0xFFFFFFFF
                has_result = True
            elif op == "I2F":
                sv = a if a < 0x80000000 else a - 0x100000000
                result_bits = struct.unpack("I", struct.pack("f", float(sv)))[0]
                has_result = True
            elif op == "F2I":
                result_bits = int(struct.unpack("f", struct.pack("I", a))[0]) & 0xFFFFFFFF
                has_result = True
            else:
                result_bits, _, _ = self.alu.run(a, b, op)
                has_result = True

            if rd != 0 and has_result:
                self.rf.write(t, rd, result_bits)
                results.append((t, rd, result_bits))

        return results


# ======================================================================
# Warp Scheduler Model
# ======================================================================
class WarpScheduler:
    NUM_WARPS = 8

    def __init__(self):
        self.state  = ["IDLE"] * self.NUM_WARPS
        self.pc     = [0] * self.NUM_WARPS
        self.mask   = [0xFFFFFFFF] * self.NUM_WARPS
        self.stall  = [False] * self.NUM_WARPS
        self.rr_ptr = 0

    def start_warp(self, warp_id, pc, mask=0xFFFFFFFF):
        self.state[warp_id] = "READY"
        self.pc[warp_id]    = pc
        self.mask[warp_id]  = mask

    def schedule(self):
        for i in range(self.NUM_WARPS):
            idx = (self.rr_ptr + i) % self.NUM_WARPS
            if self.state[idx] == "READY" and not self.stall[idx]:
                self.state[idx] = "RUNNING"
                self.rr_ptr     = (idx + 1) % self.NUM_WARPS
                return idx, self.pc[idx], self.mask[idx]
        return None, None, None

    def exec_done(self, warp_id):
        if self.state[warp_id] == "RUNNING":
            self.pc[warp_id]    += 1
            self.state[warp_id]  = "READY"

    def set_stall(self, warp_id, stalled):
        self.stall[warp_id] = stalled
        if stalled and self.state[warp_id] == "RUNNING":
            self.state[warp_id] = "STALLED"
        elif not stalled and self.state[warp_id] == "STALLED":
            self.state[warp_id] = "READY"


# ======================================================================
# Rasterizer Model
# ======================================================================
class Rasterizer:
    def __init__(self, w=640, h=480):
        self.w = w
        self.h = h

    def edge_func(self, px, py, ax, ay, bx, by):
        return (px - ax) * (by - ay) - (py - ay) * (bx - ax)

    def rasterize(self, x0,y0, x1,y1, x2,y2, backface=False):
        if backface:
            return []
        bb_xmin = max(0, min(x0, x1, x2))
        bb_xmax = min(self.w-1, max(x0, x1, x2))
        bb_ymin = max(0, min(y0, y1, y2))
        bb_ymax = min(self.h-1, max(y0, y1, y2))

        area = self.edge_func(x0,y0, x1,y1, x2,y2)
        if area == 0:
            return []

        # Accept both CW and CCW - check all weights same sign as area
        sign = 1 if area > 0 else -1

        fragments = []
        for y in range(bb_ymin, bb_ymax+1):
            for x in range(bb_xmin, bb_xmax+1):
                w0 = self.edge_func(x, y, x1, y1, x2, y2)
                w1 = self.edge_func(x, y, x2, y2, x0, y0)
                w2 = self.edge_func(x, y, x0, y0, x1, y1)
                if (w0 * sign >= 0) and (w1 * sign >= 0) and (w2 * sign >= 0):
                    b0 = w0 / area
                    b1 = w1 / area
                    b2 = w2 / area
                    fragments.append((x, y, b0, b1, b2))
        return fragments


# ======================================================================
# VGA Timing Model
# ======================================================================
class VGATiming:
    H_ACTIVE   = 640; H_TOTAL = 800
    V_ACTIVE   = 480; V_TOTAL = 525
    H_SYNC_START = 656; H_SYNC_END = 752
    V_SYNC_START = 491; V_SYNC_END = 493
    PIXEL_CLK_HZ = 25_175_000

    def pixel_at(self, h_cnt, v_cnt):
        in_active = (h_cnt < self.H_ACTIVE) and (v_cnt < self.V_ACTIVE)
        hsync = not (self.H_SYNC_START <= h_cnt < self.H_SYNC_END)
        vsync = not (self.V_SYNC_START <= v_cnt < self.V_SYNC_END)
        return in_active, hsync, vsync

    def frame_stats(self):
        h_sync_count = self.V_TOTAL  # one per line
        v_sync_count = 1             # one per frame
        active_px    = self.H_ACTIVE * self.V_ACTIVE
        fps          = self.PIXEL_CLK_HZ / (self.H_TOTAL * self.V_TOTAL)
        return h_sync_count, v_sync_count, active_px, fps


# ======================================================================
# Framebuffer Model
# ======================================================================
class Framebuffer:
    def __init__(self, w=640, h=480):
        self.w = w
        self.h = h
        self.fb    = [[[0,0,0]]*w for _ in range(h)]  # front
        self.back  = [[[0,0,0]]*w for _ in range(h)]  # back
        self.zbuf  = [[0xFFFF]*w for _ in range(h)]   # z-buffer

    def write_pixel(self, x, y, r, g, b, z=0):
        if 0 <= x < self.w and 0 <= y < self.h:
            if z < self.zbuf[y][x]:
                self.back[y][x] = [r, g, b]
                self.zbuf[y][x] = z

    def swap(self):
        self.fb, self.back = self.back, self.fb

    def clear(self, r=0, g=0, b=0):
        self.back = [[[r,g,b] for _ in range(self.w)] for _ in range(self.h)]
        self.zbuf = [[0xFFFF]*self.w for _ in range(self.h)]

    def read_pixel(self, x, y):
        return tuple(self.fb[y][x])


# ======================================================================
# TESTS
# ======================================================================

def test_alu():
    print("\n--- ALU Tests ---")
    alu = ALU()
    cases = [
        ("ADD basic",     10, 20, "ADD",  30),
        ("ADD overflow",  0xFFFFFFFF, 1, "ADD", 0),
        ("SUB basic",     100, 55, "SUB", 45),
        ("SUB underflow", 0, 1, "SUB",   0xFFFFFFFF),
        ("MUL",           6, 7,   "MUL",  42),
        ("MUL zero",      0, 999, "MUL",  0),
        ("DIV basic",     100, 4, "DIV",  25),
        ("DIV truncate",  7, 2,   "DIV",  3),
        ("DIV by zero",   5, 0,   "DIV",  0xFFFFFFFF),
        ("AND",           0xFF00FF00, 0x00FF00FF, "AND", 0),
        ("OR",            0xFF000000, 0x00FF0000, "OR",  0xFFFF0000),
        ("XOR",           0xAAAAAAAA, 0x55555555, "XOR", 0xFFFFFFFF),
        ("SHL",           1, 4,   "SHL",  16),
        ("SHR",           256, 4, "SHR",  16),
        ("NOT zero",      0, 0,   "NOT",  0xFFFFFFFF),
        ("NOT ones",      0xFFFFFFFF, 0, "NOT", 0),
        ("PASS",          0xDEAD, 0, "PASS", 0xDEAD),
    ]
    for name, a, b, op, exp in cases:
        result, _, _ = alu.run(a, b, op)
        check(name, result, exp)

    # Flags
    r, z, _ = alu.run(0, 0, "ADD")
    check("zero flag", z, 1)
    r, _, n = alu.run(0xFFFFFFFF, 0, "ADD")
    check("negative flag", n, 1)

    # CMP
    r, _, _ = alu.run(5, 5, "CMP")
    check("CMP equal", r & 1, 1)
    r, _, _ = alu.run(3, 7, "CMP")
    check("CMP less-than", (r >> 1) & 1, 1)
    r, _, _ = alu.run(7, 3, "CMP")
    check("CMP greater-than", (r >> 2) & 1, 1)


def test_fpu():
    print("\n--- FPU Tests ---")
    fpu = FPU()

    def f(v): return fpu.f2b(v)
    def b(v): return fpu.b2f(v)

    cases = [
        ("FADD",  3.14, 2.71, "FADD",  3.14 + 2.71),
        ("FSUB",  10.0, 3.5,  "FSUB",  6.5),
        ("FMUL",  2.5,  4.0,  "FMUL",  10.0),
        ("FDIV",  1.0,  4.0,  "FDIV",  0.25),
        ("FSQRT", 9.0,  0.0,  "FSQRT", 3.0),
        ("FABS",  -5.0, 0.0,  "FABS",  5.0),
        ("FNEG",  3.14, 0.0,  "FNEG",  -3.14),
    ]
    for name, a, bv, op, exp in cases:
        _, result = fpu.run(f(a), f(bv), op)
        check_approx(name, result, exp, tol=1e-3)

    # FP zero
    _, r = fpu.run(f(0.0), f(0.0), "FADD")
    check_approx("FADD zero", r, 0.0)

    # FP NaN check
    _, r = fpu.run(f(float("inf")), f(float("-inf")), "FADD")
    check("FADD inf-inf is NaN", math.isnan(r), True)


def test_register_file():
    print("\n--- Register File Tests ---")
    rf = RegisterFile(threads=32, regs=32)

    # r0 always 0
    rf.write(0, 0, 0xDEAD)
    check("r0 readonly", rf.read(0, 0), 0)

    # Write/read per thread
    rf.write(0,  1, 0x1234)
    rf.write(1,  1, 0x5678)
    check("thread 0 r1", rf.read(0, 1), 0x1234)
    check("thread 1 r1", rf.read(1, 1), 0x5678)
    check("no leak thread 0 r2", rf.read(0, 2), 0)

    # Fill all threads
    for t in range(32):
        rf.write(t, 5, t * 100)
    for t in range(32):
        check(f"thread {t} r5", rf.read(t, 5), t * 100)
    print("  (all 32 threads correct)")


def test_simd_engine():
    print("\n--- SIMD Engine Tests ---")
    simd = SIMDEngine()

    # LDIMM all 32 threads
    results = simd.dispatch(("LDIMM", 1, 0, 0, 42), 0xFFFFFFFF)
    check("LDIMM count", len(results), 32)
    check("LDIMM value t0", simd.rf.read(0, 1), 42)
    check("LDIMM value t31", simd.rf.read(31, 1), 42)

    # Half-mask (even threads only)
    simd2 = SIMDEngine()
    results = simd2.dispatch(("LDIMM", 2, 0, 0, 99), 0x55555555)
    check("half-mask count", len(results), 16)
    check("even thread r2", simd2.rf.read(0, 2), 99)
    check("odd thread r2 unset", simd2.rf.read(1, 2), 0)

    # ADD: first LDIMM r1=10, then r2=r1+r1
    simd3 = SIMDEngine()
    simd3.dispatch(("LDIMM", 1, 0, 0, 10), 0xFFFFFFFF)
    simd3.dispatch(("ADD",   2, 1, 1,  0), 0xFFFFFFFF)
    check("ADD chain", simd3.rf.read(0, 2), 20)
    check("ADD chain t15", simd3.rf.read(15, 2), 20)

    # VADD
    simd4 = SIMDEngine()
    simd4.dispatch(("LDIMM", 1, 0, 0, 5), 0xFFFFFFFF)
    simd4.dispatch(("LDIMM", 2, 0, 0, 7), 0xFFFFFFFF)
    simd4.dispatch(("VADD",  3, 1, 2,  0), 0xFFFFFFFF)
    check("VADD", simd4.rf.read(0, 3), 12)

    # NOP - no writeback
    simd5 = SIMDEngine()
    results = simd5.dispatch(("NOP", 1, 0, 0, 0), 0xFFFFFFFF)
    check("NOP no wb", len(results), 0)

    # Single thread
    simd6 = SIMDEngine()
    results = simd6.dispatch(("LDIMM", 1, 0, 0, 7), 0x00000001)
    check("single thread count", len(results), 1)
    check("single thread t0 r1", simd6.rf.read(0, 1), 7)
    check("single thread t1 unset", simd6.rf.read(1, 1), 0)


def test_warp_scheduler():
    print("\n--- Warp Scheduler Tests ---")
    sched = WarpScheduler()

    # Start all 8 warps
    for i in range(8):
        sched.start_warp(i, pc=i*100)

    # Verify round-robin ordering
    seen = set()
    order = []
    for _ in range(16):
        wid, pc, mask = sched.schedule()
        if wid is not None:
            seen.add(wid)
            order.append(wid)
            sched.exec_done(wid)

    check("all 8 warps seen", len(seen), 8)
    check("round-robin first 8", order[:8], list(range(8)))
    print(f"  Schedule order (16 steps): {order}")

    # Stall test
    sched2 = WarpScheduler()
    for i in range(8):
        sched2.start_warp(i, pc=i)
    sched2.set_stall(0, True)

    wid, _, _ = sched2.schedule()
    check("stall bypass warp0", wid != 0, True)
    check("stall bypass warp1", wid, 1)

    sched2.exec_done(wid)
    sched2.set_stall(0, False)
    # Now warp 0 should be schedulable again
    scheduled = []
    for _ in range(8):
        w, _, _ = sched2.schedule()
        if w is not None:
            scheduled.append(w)
            sched2.exec_done(w)
    check("warp0 re-enabled", 0 in scheduled, True)

    # PC advance
    sched3 = WarpScheduler()
    sched3.start_warp(0, pc=10)
    w, pc, _ = sched3.schedule()
    check("initial PC", pc, 10)
    sched3.exec_done(0)
    w, pc, _ = sched3.schedule()
    check("PC advanced", pc, 11)


def test_rasterizer():
    print("\n--- Rasterizer Tests ---")
    r = Rasterizer(640, 480)

    # Test 1: Basic triangle
    frags = r.rasterize(100,100, 150,100, 100,150)
    check("basic tri frag count > 100", len(frags) > 100, True)
    xs = [f[0] for f in frags]
    ys = [f[1] for f in frags]
    check("x in [100,150]", min(xs) >= 100 and max(xs) <= 150, True)
    check("y in [100,150]", min(ys) >= 100 and max(ys) <= 150, True)
    print(f"  Fragments: {len(frags)}, x=[{min(xs)},{max(xs)}] y=[{min(ys)},{max(ys)}]")

    # Barycentric check: all weights should sum to ~1
    for x, y, b0, b1, b2 in frags[:10]:
        check_approx(f"bary sum ({x},{y})", b0+b1+b2, 1.0, tol=1e-6)

    # Test 2: Large triangle
    frags2 = r.rasterize(0,0, 639,0, 320,479)
    check("large tri > 100k frags", len(frags2) > 100000, True)
    print(f"  Large triangle: {len(frags2)} fragments")

    # Test 3: Back-face cull
    frags3 = r.rasterize(100,100, 100,150, 150,100, backface=True)
    check("backface cull 0 frags", len(frags3), 0)

    # Test 4: Degenerate (collinear)
    frags4 = r.rasterize(10,10, 20,10, 30,10)
    check("collinear 0 frags", len(frags4), 0)

    # Test 5: Screen boundary clamping
    frags5 = r.rasterize(-50,-50, 700,100, 320,530)
    xs5 = [f[0] for f in frags5]
    ys5 = [f[1] for f in frags5]
    if frags5:
        check("clamped x min>=0", min(xs5) >= 0, True)
        check("clamped x max<640", max(xs5) < 640, True)
        check("clamped y min>=0", min(ys5) >= 0, True)
        check("clamped y max<480", max(ys5) < 480, True)
    print(f"  Clamped triangle: {len(frags5)} fragments")


def test_framebuffer():
    print("\n--- Framebuffer Tests ---")
    fb = Framebuffer(640, 480)

    # Write and read pixel
    fb.clear(0, 0, 0)
    fb.write_pixel(100, 200, 255, 128, 0)
    fb.swap()
    check("pixel write R", fb.read_pixel(100, 200)[0], 255)
    check("pixel write G", fb.read_pixel(100, 200)[1], 128)
    check("pixel write B", fb.read_pixel(100, 200)[2], 0)

    # Z-test: closer pixel wins
    fb2 = Framebuffer(640, 480)
    fb2.clear()
    fb2.write_pixel(50, 50, 255, 0, 0, z=1000)  # red, far
    fb2.write_pixel(50, 50, 0, 0, 255, z=500)   # blue, closer
    fb2.write_pixel(50, 50, 0, 255, 0, z=2000)  # green, farther
    fb2.swap()
    check("z-test winner R", fb2.read_pixel(50, 50)[0], 0)   # blue wins
    check("z-test winner B", fb2.read_pixel(50, 50)[2], 255)

    # Boundary: out of screen
    fb3 = Framebuffer(640, 480)
    fb3.clear(10, 20, 30)
    fb3.write_pixel(640, 0, 255, 0, 0)   # out of bounds - no effect
    fb3.write_pixel(-1, 0, 255, 0, 0)
    fb3.swap()
    check("OOB write no effect", fb3.read_pixel(639, 0)[0], 10)

    # Clear color
    fb4 = Framebuffer(10, 10)
    fb4.clear(50, 100, 150)
    fb4.swap()
    check("clear color R", fb4.read_pixel(5, 5)[0], 50)
    check("clear color G", fb4.read_pixel(5, 5)[1], 100)
    check("clear color B", fb4.read_pixel(5, 5)[2], 150)


def test_vga_timing():
    print("\n--- VGA Timing Tests ---")
    vga = VGATiming()

    h_sync_cnt = 0
    v_sync_cnt = 0
    active_px  = 0
    prev_vsync = True

    for v in range(vga.V_TOTAL):
        prev_hsync = True
        for h in range(vga.H_TOTAL):
            active, hsync, vsync = vga.pixel_at(h, v)
            if not hsync and prev_hsync:
                h_sync_cnt += 1
            prev_hsync = hsync
            if active:
                active_px += 1
        if not vsync and prev_vsync:
            v_sync_cnt += 1
        prev_vsync = vsync

    check("h_sync per frame", h_sync_cnt, vga.V_TOTAL)
    check("v_sync per frame", v_sync_cnt, 1)
    check("active pixels", active_px, 640*480)

    _, _, _, fps = vga.frame_stats()
    check_approx("FPS ~60", fps, 59.94, tol=0.1)
    print(f"  FPS: {fps:.2f}, hsync: {h_sync_cnt}, vsync: {v_sync_cnt}, "
          f"active px: {active_px}")


def test_vertex_shader():
    print("\n--- Vertex Shader Tests ---")
    # Q15.16 fixed-point: 1.0 = 0x00010000

    def fp(v): return int(v * 65536)
    def from_fp(b): return b / 65536.0

    # Identity matrix
    mvp = [
        fp(1), fp(0), fp(0), fp(0),
        fp(0), fp(1), fp(0), fp(0),
        fp(0), fp(0), fp(1), fp(0),
        fp(0), fp(0), fp(0), fp(1),
    ]

    def mat_vec(m, v):
        return [
            sum(m[r*4+c] * v[c] for c in range(4)) >> 16
            for r in range(4)
        ]

    # Identity: point (0.5, 0.5, 0.5, 1.0) should map to NDC (0.5, 0.5)
    vtx = [fp(0.5), fp(0.5), fp(0.5), fp(1.0)]
    clip = mat_vec(mvp, vtx)
    x_ndc = from_fp((clip[0] << 16) // clip[3]) if clip[3] else 0
    y_ndc = from_fp((clip[1] << 16) // clip[3]) if clip[3] else 0
    check_approx("identity vtx x_ndc", x_ndc, 0.5, tol=0.01)
    check_approx("identity vtx y_ndc", y_ndc, 0.5, tol=0.01)

    # Viewport: x_ndc=0.5 -> sx = (0.5+1)*0.5*640 = 480
    W, H = 640, 480
    sx = int(((x_ndc + 1.0) * 0.5) * W)
    sy = int(((1.0 - y_ndc) * 0.5) * H)
    check("viewport sx", sx, 480)
    check("viewport sy", sy, 120)

    # Scale matrix: scale by 2
    mvp2 = [
        fp(2), fp(0), fp(0), fp(0),
        fp(0), fp(2), fp(0), fp(0),
        fp(0), fp(0), fp(1), fp(0),
        fp(0), fp(0), fp(0), fp(1),
    ]
    vtx2 = [fp(0.25), fp(0.25), fp(0), fp(1.0)]
    clip2 = mat_vec(mvp2, vtx2)
    x2 = from_fp((clip2[0] << 16) // clip2[3]) if clip2[3] else 0
    check_approx("scale2 x_ndc", x2, 0.5, tol=0.01)


def test_ray_intersect():
    print("\n--- Ray-Triangle Intersection Tests ---")

    def dot3(a, b): return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
    def cross3(a, b):
        return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
    def sub3(a, b): return [a[i]-b[i] for i in range(3)]

    def moller_trumbore(ro, rd, v0, v1, v2, tmin=0, tmax=1e9):
        e1 = sub3(v1, v0)
        e2 = sub3(v2, v0)
        h  = cross3(rd, e2)
        a  = dot3(e1, h)
        if abs(a) < 1e-8:
            return False, None, None, None
        f = 1.0 / a
        s = sub3(ro, v0)
        u = f * dot3(s, h)
        if u < 0 or u > 1:
            return False, None, None, None
        q = cross3(s, e1)
        v = f * dot3(rd, q)
        if v < 0 or u + v > 1:
            return False, None, None, None
        t = f * dot3(e2, q)
        if t < tmin or t > tmax:
            return False, None, None, None
        return True, t, u, v

    # Test 1: ray hits triangle head-on
    ro = [0, 0, -1]; rd = [0, 0, 1]
    v0 = [-1, -1, 0]; v1 = [1, -1, 0]; v2 = [0, 1, 0]
    hit, t, u, v = moller_trumbore(ro, rd, v0, v1, v2)
    check("head-on hit", hit, True)
    check_approx("head-on t", t, 1.0, tol=1e-6)
    print(f"  t={t:.4f} u={u:.4f} v={v:.4f}")

    # Test 2: ray misses (offset)
    ro2 = [5, 0, -1]; rd2 = [0, 0, 1]
    hit2, _, _, _ = moller_trumbore(ro2, rd2, v0, v1, v2)
    check("miss offset", hit2, False)

    # Test 3: ray from behind
    ro3 = [0, 0, 1]; rd3 = [0, 0, -1]
    hit3, t3, _, _ = moller_trumbore(ro3, rd3, v0, v1, v2)
    check("back hit", hit3, True)
    check_approx("back t", t3, 1.0, tol=1e-6)

    # Test 4: parallel ray (no hit)
    ro4 = [0, 0, 0]; rd4 = [1, 0, 0]
    hit4, _, _, _ = moller_trumbore(ro4, rd4, v0, v1, v2)
    check("parallel miss", hit4, False)

    # Test 5: t-range reject
    ro5 = [0, 0, -10]; rd5 = [0, 0, 1]
    hit5, _, _, _ = moller_trumbore(ro5, rd5, v0, v1, v2, tmin=0, tmax=5)
    check("t-range reject (t=10 > tmax=5)", hit5, False)


def test_tensor_core():
    print("\n--- Tensor Core Tests ---")

    def matmul_4x4(A, B):
        C = [[0]*4 for _ in range(4)]
        for i in range(4):
            for j in range(4):
                for k in range(4):
                    C[i][j] += A[i][k] * B[k][j]
        return C

    # Identity
    I = [[1 if i==j else 0 for j in range(4)] for i in range(4)]
    A = [[i*4+j for j in range(4)] for i in range(4)]
    C = matmul_4x4(A, I)
    check("identity mul", C, A)

    # Specific multiply
    A2 = [[1,2,3,4],[5,6,7,8],[9,10,11,12],[13,14,15,16]]
    B2 = [[16,15,14,13],[12,11,10,9],[8,7,6,5],[4,3,2,1]]
    C2 = matmul_4x4(A2, B2)
    exp_c2_00 = 1*16 + 2*12 + 3*8 + 4*4  # 80
    check("mat mul [0][0]", C2[0][0], 80)

    # Accumulate: D = A*B + C
    C_acc = [[10]*4 for _ in range(4)]
    D = [[C2[i][j] + C_acc[i][j] for j in range(4)] for i in range(4)]
    check("accum [0][0]", D[0][0], 90)

    # Zero matrix
    Z = [[0]*4 for _ in range(4)]
    Cz = matmul_4x4(A2, Z)
    check("zero mul", Cz, Z)

    print(f"  4x4 matmul [0][0]={C2[0][0]}, [3][3]={C2[3][3]}")


# ======================================================================
# Main
# ======================================================================
if __name__ == "__main__":
    print("=" * 60)
    print("  Mini-GPU Functional Simulation")
    print("=" * 60)

    test_alu()
    test_fpu()
    test_register_file()
    test_simd_engine()
    test_warp_scheduler()
    test_rasterizer()
    test_framebuffer()
    test_vga_timing()
    test_vertex_shader()
    test_ray_intersect()
    test_tensor_core()

    print("\n" + "=" * 60)
    print(f"  RESULTS: {total_pass} PASSED, {total_fail} FAILED")
    print("=" * 60)

    if total_fail > 0:
        sys.exit(1)
