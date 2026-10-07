param(
  [string]$Tb = "tb_izh_core",
  [string]$G = "",
  [switch]$Gui
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$sim  = $PSScriptRoot
Push-Location $sim
try {
  $rtl = Get-Content (Join-Path $sim "files.txt") | Where-Object { $_.Trim() -ne "" } | ForEach-Object { Join-Path $root $_ }
  if (-not (Test-Path work)) { vlib work | Out-Null }
  vlog -sv -quiet -svinputport=var -work work @rtl
  if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
  $gen = @($G.Split(",", [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { "-g$($_.Trim())" })
  if ($Gui) {
    vsim -voptargs=+acc @gen work.$Tb -do "add wave -r /$Tb/*; run -all"
  } else {
    vsim -c @gen work.$Tb -do "run -all; quit -f"
    if ($LASTEXITCODE -ne 0) { throw "vsim failed" }
  }
} finally {
  Pop-Location
}
