# PowerShell simulation runner (Windows / Verilator)
# Usage: .\sim\run_all.ps1
param([string]$TestName = "all")

$Root     = Split-Path -Parent $PSScriptRoot
$RTL      = "$Root\rtl"
$TB       = "$Root\tb"
$Out      = "$Root\sim\out"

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
    "$RTL\core\alu.v",
    "$TB\core\tb_alu.v"
  )
}

# ---- SIMD Engine ----
if ($TestName -in "all","simd") {
  $results["tb_simd_engine"] = Run-TB "tb_simd_engine" "tb_simd_engine" @(
    "$RTL\core\alu.v",
    "$RTL\core\fpu.v",
    "$RTL\core\register_file.v",
    "$RTL\core\simd_lane.v",
    "$RTL\core\simd_engine.v",
    "$TB\core\tb_simd_engine.v"
  )
}

# ---- Warp Scheduler ----
if ($TestName -in "all","sched") {
  $results["tb_warp_scheduler"] = Run-TB "tb_warp_scheduler" "tb_warp_scheduler" @(
    "$RTL\core\warp_scheduler.v",
    "$TB\core\tb_warp_scheduler.v"
  )
}

# ---- Rasterizer ----
if ($TestName -in "all","rast") {
  $results["tb_rasterizer"] = Run-TB "tb_rasterizer" "tb_rasterizer" @(
    "$RTL\rasterizer\rasterizer.v",
    "$TB\pipeline\tb_rasterizer.v"
  )
}

# ---- Full System ----
if ($TestName -in "all","system") {
  $results["tb_gpu_top"] = Run-TB "tb_gpu_top" "tb_gpu_top" @(
    "$RTL\core\alu.v",
    "$RTL\core\fpu.v",
    "$RTL\core\register_file.v",
    "$RTL\core\simd_lane.v",
    "$RTL\core\simd_engine.v",
    "$RTL\core\warp_scheduler.v",
    "$RTL\core\instruction_fetch.v",
    "$RTL\core\command_processor.v",
    "$RTL\memory\shared_memory.v",
    "$RTL\memory\global_memory.v",
    "$RTL\memory\texture_cache.v",
    "$RTL\pipeline\vertex_shader.v",
    "$RTL\rasterizer\primitive_assembly.v",
    "$RTL\rasterizer\rasterizer.v",
    "$RTL\pipeline\fragment_shader.v",
    "$RTL\display\framebuffer.v",
    "$RTL\display\vga_controller.v",
    "$RTL\top\gpu_top.v",
    "$TB\system\tb_gpu_top.v"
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
