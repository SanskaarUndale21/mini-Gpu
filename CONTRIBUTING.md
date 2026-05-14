# Contributing to Mini-GPU

Thanks for your interest in contributing. This is a custom GPU RTL project targeting FPGA/ASIC. Contributions must maintain synthesis-clean, simulation-verified SystemVerilog.

## What you can contribute

- New RTL modules (pipeline stages, memory controllers, shader units)
- Bug fixes in existing modules
- Testbench coverage improvements
- Python functional sim extensions
- Documentation and ISA extensions
- Synthesis scripts for new FPGA targets

## Ground rules

- All RTL must be synthesizable (no `#delay`, no `$display` outside testbenches)
- All RTL must pass Verilator 5.x with `-Wall` (no new warnings)
- Every new module needs a corresponding testbench in `tb/`
- Every new feature needs coverage in `sim/functional_sim.py`
- Keep modules self-contained; use `gpu_pkg.sv` for shared types
- No third-party IP with incompatible licenses

## Coding style

- Indent: 2 spaces
- Signal names: `snake_case`
- Module names: `snake_case`
- Parameters: `UPPER_CASE`
- Registered outputs: suffix `_r` is optional but consistent within a module
- Combinational outputs: use `always_comb` or continuous `assign`
- State machines: explicit `typedef enum logic` with named states
- No implicit nets; always declare widths explicitly

## Workflow

1. Fork the repository and create a feature branch: `git checkout -b feature/your-feature`
2. Write the RTL module in the appropriate `rtl/` subdirectory
3. Write a testbench in the matching `tb/` subdirectory
4. Add coverage to `sim/functional_sim.py`
5. Verify locally:
   ```bash
   # Linux/WSL
   bash sim/run_all.sh

   # Windows
   pwsh sim/run_all.ps1
   ```
6. Confirm all existing tests still pass (zero regressions)
7. Open a pull request with a clear description of what changed and why

## Pull request checklist

- [ ] RTL compiles cleanly with Verilator (`-Wall`, no new warnings)
- [ ] New testbench included, all assertions pass
- [ ] `functional_sim.py` updated and all tests pass
- [ ] `CHANGELOG.md` updated under `[Unreleased]`
- [ ] No `.vcd`, `obj_dir/`, or synthesis artifacts committed

## Reporting bugs

Open a GitHub issue with:
- Which module is affected
- Minimal reproduction (waveform excerpt or failing test)
- Expected vs. actual behavior
- Tool version (Verilator, Python)
