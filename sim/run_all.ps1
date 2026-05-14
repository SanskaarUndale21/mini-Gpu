# PowerShell simulation runner (Windows / Verilator)
# Usage: .\sim\run_all.ps1
param([string]$TestName = "all")

$Root     = Split-Path -Parent $PSScriptRoot
$RTL      = "$Root\rtl"
$TB       = "$Root\tb"
$Out      = "$Root\sim\out"
$PKG      = "$RTL\core\gpu_pkg.sv"

New-Item -ItemType Directory -Force $Out | Out-Null

function Run-TB {
  param([string]$Name, [string]$Top, [string[]]$Sources)
  $Build = "$Out\$Name"
  New-Item -ItemType Directory -Force $Build | Out-Null

  Write-Host "`n=== Building $Name ===" -ForegroundColor Cyan

  $args = @(
    "--binary", "--timing", "-sv",
    "+incdir+$RTL\core",
    "-Wno-MULTIDRIVEN", "-Wno-LATCH", "-Wno-WIDTHEXPAND", "-Wno-WIDTHTRUNC",
    "--top", $Top,
    "--Mdir", $Build,
    "-o", $Name
  ) + $Sources

  & verilator @args 2>&1 | Select-Object -Last 20

  if ($LASTEXITCODE -ne 0) {
    Write-Host "BUILD FAILED for $Name" -ForegroundColor Red
    return $false
  }

  Write-Host "=== Running $Name ===" -ForegroundColor Yellow
  $exe = "$Build\$Name"
  if (Test-Path "$exe.exe") { $exe = "$exe.exe" }
  & $exe 2>&1 | Tee-Object "$Build\results.txt"

  if ($LASTEXITCODE -eq 0) {
    Write-Host "PASSED $Name" -ForegroundColor Green
    return $true
  } else {
    Write-Host "FAILED $Name (exit $LASTEXITCODE)" -ForegroundColor Red
    return $false
  }
}

$results = @{}

# ---- ALU ----
if ($TestName -in "all","alu") {
  $results["tb_alu"] = Run-TB "tb_alu" "tb_alu" @(
    $PKG,
    "$RTL\core\alu.sv",
    "$TB\core\tb_alu.sv"
  )
}

# ---- SIMD Engine ----
if ($TestName -in "all","simd") {
  $results["tb_simd_engine"] = Run-TB "tb_simd_engine" "tb_simd_engine" @(
    $PKG,
    "$RTL\core\alu.sv",
    "$RTL\core\fpu.sv",
    "$RTL\core\register_file.sv",
    "$RTL\core\simd_lane.sv",
    "$RTL\core\simd_engine.sv",
    "$TB\core\tb_simd_engine.sv"
  )
}

# ---- Warp Scheduler ----
if ($TestName -in "all","sched") {
  $results["tb_warp_scheduler"] = Run-TB "tb_warp_scheduler" "tb_warp_scheduler" @(
    $PKG,
    "$RTL\core\warp_scheduler.sv",
    "$TB\core\tb_warp_scheduler.sv"
  )
}

# ---- Rasterizer ----
if ($TestName -in "all","rast") {
  $results["tb_rasterizer"] = Run-TB "tb_rasterizer" "tb_rasterizer" @(
    "$RTL\rasterizer\rasterizer.sv",
    "$TB\pipeline\tb_rasterizer.sv"
  )
}

# ---- Full System ----
if ($TestName -in "all","system") {
  $results["tb_gpu_top"] = Run-TB "tb_gpu_top" "tb_gpu_top" @(
    $PKG,
    "$RTL\core\alu.sv",
    "$RTL\core\fpu.sv",
    "$RTL\core\register_file.sv",
    "$RTL\core\simd_lane.sv",
    "$RTL\core\simd_engine.sv",
    "$RTL\core\warp_scheduler.sv",
    "$RTL\core\instruction_fetch.sv",
    "$RTL\core\command_processor.sv",
    "$RTL\memory\shared_memory.sv",
    "$RTL\memory\global_memory.sv",
    "$RTL\memory\texture_cache.sv",
    "$RTL\pipeline\vertex_shader.sv",
    "$RTL\rasterizer\primitive_assembly.sv",
    "$RTL\rasterizer\rasterizer.sv",
    "$RTL\pipeline\fragment_shader.sv",
    "$RTL\display\framebuffer.sv",
    "$RTL\display\vga_controller.sv",
    "$RTL\top\gpu_top.sv",
    "$TB\system\tb_gpu_top.sv"
  )
}

# Summary
Write-Host "`n=== SUMMARY ===" -ForegroundColor White
$pass = 0; $fail = 0
foreach ($r in $results.GetEnumerator()) {
  $status = if ($r.Value) { "PASS" } else { "FAIL" }
  $color  = if ($r.Value) { "Green" } else { "Red" }
  Write-Host "  $($r.Key): $status" -ForegroundColor $color
  if ($r.Value) { $pass++ } else { $fail++ }
}
Write-Host "Passed: $pass / $($results.Count)" -ForegroundColor $(if ($fail -eq 0) {"Green"} else {"Yellow"})
