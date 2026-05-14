# Getting Started

Everything you need to run, simulate, and inspect Mini-GPU from zero.

---

## 1. Prerequisites

### Option A: WSL (recommended for Windows users)

Install WSL Ubuntu if you haven't already:

```powershell
# Run in Windows PowerShell as Administrator
wsl --install -d Ubuntu
```

Then inside WSL, install the tools:

```bash
sudo apt-get update
sudo apt-get install -y verilator iverilog gtkwave python3 make git
```

Verify:

```bash
verilator --version   # should say 5.x
python3 --version     # should say 3.8+
```

### Option B: Native Windows

Install:
- [Verilator for Windows](https://github.com/verilator/verilator) (or via MSYS2: `pacman -S mingw-w64-x86_64-verilator`)
- [Python 3](https://www.python.org/downloads/)
- [GTKWave for Windows](https://gtkwave.sourceforge.net/) for waveform viewing

---

## 2. Clone the Repo

```bash
git clone https://github.com/SanskaarUndale21/mini-Gpu.git
cd mini-Gpu
```

---

## 3. Run the Python Functional Sim (no HDL tools needed)

This runs 136 tests covering every module in pure Python. No Verilator required.

```bash
python3 sim/functional_sim.py
```

Expected output:

```
ALU tests...         PASS (20/20)
FPU tests...         PASS (12/12)
Register file...     PASS (6/6)
SIMD engine...       PASS (10/10)
Warp scheduler...    PASS (8/8)
Shared memory...     PASS (6/6)
Global memory...     PASS (8/8)
Texture cache...     PASS (8/8)
Vertex shader...     PASS (10/10)
Rasterizer...        PASS (12/12)
Framebuffer...       PASS (8/8)
VGA controller...    PASS (6/6)
Ray intersect...     PASS (10/10)
Tensor core...       PASS (12/12)
-----------------------------
Total: 136/136 PASS
```

If any test fails the line will print `FAIL` with the test name and expected vs actual values.

---

## 4. Run RTL Simulation with Verilator (WSL / Linux)

This compiles the actual SystemVerilog RTL and runs all testbenches.

```bash
# From the repo root inside WSL
bash sim/run_all.sh
```

What it does:
1. Compiles each testbench with Verilator (`--binary` mode = no external simulator needed)
2. Runs the compiled binary
3. Prints PASS/FAIL per test assertion
4. Saves logs to `sim/out/<testbench>/results.txt`

Expected final output:

```
=== tb_alu ===           20/20 PASS
=== tb_warp_scheduler === 3/3 PASS
=== tb_gpu_top ===        8/8 PASS
=== ALL TESTS COMPLETE ===
```

### Run a single testbench

```bash
# Edit run_all.sh to only call the run_tb you want, or compile manually:
verilator --binary --timing -sv \
  +incdir+rtl/core \
  -Wno-MULTIDRIVEN -Wno-LATCH -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
  --top tb_alu \
  --Mdir sim/out/tb_alu \
  -o tb_alu \
  rtl/core/gpu_pkg.sv rtl/core/alu.sv tb/core/tb_alu.sv

./sim/out/tb_alu/tb_alu
```

---

## 5. Run RTL Simulation on Windows (PowerShell)

If you have Verilator installed natively on Windows:

```powershell
pwsh sim/run_all.ps1
```

Run only one test:

```powershell
pwsh sim/run_all.ps1 -TestName alu      # just ALU
pwsh sim/run_all.ps1 -TestName simd     # just SIMD engine
pwsh sim/run_all.ps1 -TestName sched    # just warp scheduler
pwsh sim/run_all.ps1 -TestName rast     # just rasterizer
pwsh sim/run_all.ps1 -TestName system   # just full GPU top
```

---

## 6. Generate and View Waveforms (VCD files)

Waveforms let you see every signal changing on every clock cycle -- like a logic analyzer on the simulation.

### Step 1: Enable VCD dump in a testbench

Open any testbench, e.g. `tb/core/tb_alu.sv`, and add these two lines at the start of the `initial` block:

```systemverilog
initial begin
  $dumpfile("alu_wave.vcd");   // output file name
  $dumpvars(0, tb_alu);        // 0 = all hierarchy, tb_alu = top module name
  // ... rest of your test ...
  $finish;
end
```

### Step 2: Compile with `--trace`

Add `--trace` to the Verilator command:

```bash
verilator --binary --timing -sv --trace \
  +incdir+rtl/core \
  -Wno-MULTIDRIVEN -Wno-LATCH -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
  --top tb_alu \
  --Mdir sim/out/tb_alu \
  -o tb_alu \
  rtl/core/gpu_pkg.sv rtl/core/alu.sv tb/core/tb_alu.sv

./sim/out/tb_alu/tb_alu
# This creates alu_wave.vcd in the current directory
```

### Step 3: Open the VCD in GTKWave

**On WSL / Linux:**

```bash
gtkwave alu_wave.vcd &
```

**On Windows (GTKWave installed):**

```powershell
gtkwave.exe alu_wave.vcd
```

Or just double-click the `.vcd` file if GTKWave is associated.

### What you see in GTKWave

```
Left panel: signal tree (expand module hierarchy)
Right panel: waveform timeline

Key signals to watch for tb_alu:
  tb_alu.clk       - clock
  tb_alu.a, .b     - operands
  tb_alu.op        - ALU operation
  tb_alu.result    - output
  tb_alu.zero      - zero flag

Key signals to watch for tb_gpu_top:
  tb_gpu_top.clk
  tb_gpu_top.cmd_valid, .cmd_data
  tb_gpu_top.irq_out
  tb_gpu_top.vga_hsync, .vga_vsync
  tb_gpu_top.vga_r/g/b
```

**GTKWave tips:**
- Drag signals from the left panel to the waveform area
- Use `Ctrl+Scroll` to zoom in/out on the timeline
- Click a signal name, then press `Insert` to add it to the view
- Save your signal layout: `File > Write Save File` (`.gtkw` file) -- open it next time with `gtkwave wave.vcd layout.gtkw`

---

## 7. Read Simulation Logs

After `run_all.sh` or `run_all.ps1`, logs are saved here:

```
sim/out/
  tb_alu/results.txt
  tb_warp_scheduler/results.txt
  tb_gpu_top/results.txt
  ...
```

Each file contains the raw stdout from the testbench binary. Lines starting with `PASS` or `FAIL` are assertion results. Lines with `$display` messages show intermediate values.

---

## 8. Project Layout Quick Reference

```
rtl/core/          ALU, FPU, register file, SIMD engine, warp scheduler
rtl/pipeline/      vertex shader, fragment shader
rtl/rasterizer/    primitive assembly, rasterizer
rtl/memory/        shared memory, global memory (L1 cache), texture cache
rtl/display/       framebuffer, VGA controller
rtl/raytracing/    ray-triangle intersection
rtl/tensor/        tensor core (4x4 INT8)
rtl/top/           gpu_top.sv (full system integration)
tb/core/           testbenches for core modules
tb/pipeline/       testbenches for pipeline modules
tb/system/         full GPU top testbench
sim/               functional_sim.py, run_all.sh, run_all.ps1
docs/              ARCHITECTURE.md, ISA_REFERENCE.md
```

---

## 9. Common Problems

| Problem | Fix |
|---------|-----|
| `verilator: command not found` | `sudo apt-get install verilator` in WSL |
| `make: command not found` | `sudo apt-get install make` |
| `gtkwave: cannot open display` | On WSL, install an X server on Windows (VcXsrv or WSLg) and set `export DISPLAY=:0` |
| VCD file is empty | Make sure you added `--trace` to the Verilator compile command |
| Test says `FAIL` | Check the line above it for `$display` output showing expected vs actual values |
| Python test fails | Check Python version (`python3 --version`), needs 3.8+ |
