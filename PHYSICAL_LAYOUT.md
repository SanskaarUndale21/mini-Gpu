# Physical Layout (ASIC Backend)

Full RTL-to-GDS flow using OpenLane 2 on the SkyWater 130nm open PDK.
You get a real chip layout you can view down to individual standard cells.

---

## What happens in the flow

```
SystemVerilog RTL
      |
   sv2v          <-- converts SV to Verilog 2005
      |
  Yosys          <-- logic synthesis -> gate-level netlist
      |
  OpenROAD       <-- floorplan -> place -> CTS -> route -> IR drop
      |
  Magic / KLayout <-- DRC, LVS, GDS stream out
      |
   gpu_top.gds   <-- final chip layout file
```

---

## 1. Install Tools (WSL Ubuntu)

### sv2v

```bash
sudo apt-get install sv2v
# or manually:
wget https://github.com/zachjs/sv2v/releases/latest/download/sv2v-Linux.zip
unzip sv2v-Linux.zip && sudo mv sv2v /usr/local/bin/
```

### OpenLane 2 (Python package -- easiest)

```bash
pip install openlane
```

### PDK (sky130B)

```bash
pip install volare
export PDK_ROOT=$HOME/pdk
volare fetch --pdk sky130 bdc9412b3e468c102d01b7cf6337be06ec6e9c9a
volare enable --pdk sky130 bdc9412b3e468c102d01b7cf6337be06ec6e9c9a
```

This downloads ~1GB of standard cell libraries, SPICE models, and DRC rules.

### KLayout (to view the GDS)

```bash
sudo apt-get install klayout
```

On Windows: download installer from https://www.klayout.de/build.html

---

## 2. Run the Full Flow

```bash
# From the repo root in WSL:
bash openlane/run.sh
```

This does two things automatically:
1. Runs `scripts/sv2v_convert.sh` -- converts all `.sv` to `build/verilog/*.v`
2. Runs OpenLane 2 with `openlane/gpu_top/config.json`

Runtime: **30 to 90 minutes** depending on your machine. It is parallel-heavy so more cores helps.

Output lands in `runs/RUN_<timestamp>/`.

---

## 3. What Gets Built

### ASIC target

| Parameter        | ASIC config value  | Full design value |
|------------------|--------------------|-------------------|
| PDK              | sky130B (130nm)    | --                |
| Target frequency | 50 MHz (20ns)      | --                |
| Die area         | 2000 x 2000 um     | --                |
| Core utilization | 40%                | --                |
| MEM_WORDS        | 256 (1KB)          | 262144 (1MB)      |
| CACHE_SIZE       | 64 bytes           | 16KB              |
| TEX_WIDTH/HEIGHT | 16 x 16            | 256 x 256         |
| FB_WIDTH/HEIGHT  | 64 x 48            | 640 x 480         |

Memory is shrunk for the ASIC config because 1MB of SRAM implemented as flip-flops would not fit on a single die in sky130. A real tapeout would use SRAM macros (sky130_sram compiler).

WARP_SIZE (32) and NUM_WARPS (8) stay at full design values -- these are register-file and logic area, not SRAM.

---

## 4. View the GDS in KLayout

After the flow completes:

```bash
klayout runs/RUN_*/final/gds/gpu_top.gds
```

### What you see

- **Yellow/orange wires**: metal layers (met1 through met4)
- **Green shapes**: diffusion, poly (transistors)
- **Purple/blue**: contacts and vias
- **Gray blocks**: standard cells placed by OpenROAD

### Layer visibility tips

In KLayout:
- `F`: fit view to chip
- Scroll to zoom in
- Left panel: uncheck layers to hide metal clutter and see cells underneath
- Right-click a cell -> `Select` -> see its properties

### Load the sky130 layer colors (makes it readable)

```bash
klayout -e runs/RUN_*/final/gds/gpu_top.gds \
  -l $PDK_ROOT/sky130B/libs.tech/klayout/tech/sky130B.lyt
```

---

## 5. View Individual Flow Stage Outputs

Every stage saves its output. You can look at:

```bash
runs/RUN_<timestamp>/
  01-Yosys.Synthesis/          <- gate-level netlist (.v)
  02-OpenROAD.Floorplan/       <- floorplan DEF
  03-OpenROAD.GeneratePDN/     <- power grid
  04-OpenROAD.GlobalPlacement/ <- rough cell placement
  05-OpenROAD.CTS/             <- clock tree synthesis
  06-OpenROAD.GlobalRouting/   <- routing
  07-OpenROAD.DetailedRouting/ <- final routes
  08-Magic.DRC/                <- design rule check results
  09-Magic.SpiceExtraction/    <- extracted SPICE
  10-Magic.StreamOut/          <- GDS
  final/
    gds/gpu_top.gds            <- FINAL GDS (open this)
    nl/gpu_top.v               <- final netlist
    pnl/gpu_top.pnl.v          <- post-route netlist
    sdf/gpu_top.nom.sdf        <- timing annotations
```

### View synthesis netlist

```bash
cat runs/RUN_*/01-Yosys.Synthesis/gpu_top.nl.v | head -100
```

### Check DRC

```bash
cat runs/RUN_*/08-Magic.DRC/gpu_top.drc
# Should say: No DRC errors
```

### Open interactive OpenROAD for timing analysis

```bash
cd runs/RUN_*/
openroad -gui
# In Tcl console:
read_lef *.lef
read_def final/def/gpu_top.def
report_checks -path_delay max
```

---

## 6. View Synthesized Netlist as a Schematic (Yosys)

If you want to see the logic gates before place and route:

```bash
# In WSL:
yosys
# Inside yosys shell:
read_verilog -sv rtl/core/gpu_pkg.sv rtl/core/alu.sv
synth -top alu
show
```

This opens a graphical schematic of the gate-level design.

---

## 7. Run Only sv2v (to inspect converted Verilog)

```bash
bash scripts/sv2v_convert.sh
# Output in build/verilog/
cat build/verilog/alu.v
```

This is the exact Verilog OpenLane sees. Good for debugging synthesis issues.

---

## 8. Harden Individual Blocks

For a cleaner flow (standard practice for large designs), harden each block separately then integrate:

```bash
# Example: just synthesize + layout the ALU
openlane openlane/alu/config.json
```

Add `openlane/alu/config.json`, `openlane/simd_engine/config.json`, etc. with just that block's source files. Then the top-level config references them as macros (black boxes with LEF+GDS).

---

## 9. Estimate Area and Timing

After synthesis (step 01), check:

```bash
cat runs/RUN_*/01-Yosys.Synthesis/gpu_top.stat.rpt
```

After routing, check timing:

```bash
cat runs/RUN_*/final/logs/openroad/gpu_top.timing.rpt
```

Look for `Worst Negative Slack (WNS)` -- must be >= 0 for timing closure at 50MHz.

---

## 10. Docker Alternative (no local install needed)

If you don't want to install OpenLane natively:

```bash
export PDK_ROOT=$HOME/pdk
docker pull efabless/openlane2:latest

bash scripts/sv2v_convert.sh   # still need sv2v locally

docker run --rm -it \
  -v $(pwd):/work \
  -v $PDK_ROOT:/pdk \
  -e PDK_ROOT=/pdk \
  efabless/openlane2:latest \
  python3 -m openlane --pdk-root /pdk /work/openlane/gpu_top/config.json
```
