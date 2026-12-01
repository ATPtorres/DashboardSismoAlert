param(
  [string]$GatewayId = "esp32-receptor-v3",
  [string]$SectorId = "S01",
  [string]$NodeId = "1",
  [string]$PhpPath = "C:\xampp\php\php.exe"
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$admin = Join-Path $root "backend\bin\admin.php"
if (-not (Test-Path $PhpPath)) { throw "No se encontró PHP en $PhpPath" }
if (-not (Test-Path $admin)) { throw "No se encontró backend\bin\admin.php" }

$token = (& $PhpPath -r "echo bin2hex(random_bytes(32));").Trim()
if ($LASTEXITCODE -ne 0 -or $token -notmatch '^[a-f0-9]{64}$') { throw "No se pudo generar un token seguro." }
$token | & $PhpPath $admin provision-device $GatewayId $SectorId $NodeId REAL
if ($LASTEXITCODE -ne 0) { throw "No se pudo aprovisionar el receptor en MySQL." }

Write-Host ""
Write-Host "Dispositivo REAL aprovisionado: $GatewayId / nodo $NodeId / sector $SectorId"
Write-Host "Copia este token únicamente en backend/config/xampp.local.php:"
Write-Host "'DEVICE_TOKEN' => '$token',"
Write-Host "No lo subas a GitHub ni lo compartas."
