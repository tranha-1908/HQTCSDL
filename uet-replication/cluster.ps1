<#
 Script ho tro cum Master-Slave (chay trong PowerShell, thu muc chua docker-compose.yml)

   powershell -ExecutionPolicy Bypass -File .\cluster.ps1                      # cau hinh replication
   powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -ImportDump          # tao DB + import data/uet_studentdb.sql tren Master
   powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -RunSql sql\02_triggers.sql   # chay 1 file .sql tren Master
   powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -CheckOnly           # xem trang thai + so dong 3 node
#>
param(
  [switch]$ImportDump,
  [switch]$CheckOnly,
  [string]$RunSql
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$cfg = @{}
Get-Content .env | Where-Object { $_ -match '^\s*[^#\s][^=]*=' } | ForEach-Object {
  $kv = $_ -split '=', 2
  $cfg[$kv[0].Trim()] = $kv[1].Trim()
}
$rootPw = $cfg['MYSQL_ROOT_PASSWORD']; $replPw = $cfg['REPL_PASSWORD']; $db = $cfg['MYSQL_DATABASE']
$slaves = @('mysql-slave1', 'mysql-slave2')

function Invoke-Sql([string]$container, [string]$sql, [string[]]$extra = @()) {
  $sql | docker exec -i -e "MYSQL_PWD=$rootPw" $container mysql -uroot @extra
  if ($LASTEXITCODE -ne 0) { throw "Loi SQL tren $container" }
}

function Show-Status {
  foreach ($s in $slaves) {
    Write-Host "=== $s ===" -ForegroundColor Yellow
    Invoke-Sql $s 'SHOW SLAVE STATUS\G' | Select-String 'Master_Host|Slave_IO_Running:|Slave_SQL_Running:|Seconds_Behind_Master|Last_IO_Error:|Last_SQL_Error:|Exec_Master_Log_Pos|Read_Master_Log_Pos'
  }
}

function Show-Counts {
  $q = "SELECT 'sinhvien' AS bang, COUNT(*) AS so_dong FROM $db.sinhvien UNION ALL SELECT 'ketquahoctap', COUNT(*) FROM $db.ketquahoctap UNION ALL SELECT 'lophocphan', COUNT(*) FROM $db.lophocphan;"
  foreach ($c in @('mysql-master') + $slaves) {
    Write-Host "--- $c ---" -ForegroundColor Yellow
    Invoke-Sql $c $q
  }
}

if ($CheckOnly) { Show-Status; Show-Counts; return }

if ($RunSql) {
  $f = Resolve-Path $RunSql
  docker cp $f.Path mysql-master:/tmp/run.sql
  docker exec -e "MYSQL_PWD=$rootPw" mysql-master sh -c "mysql -uroot --default-character-set=utf8mb4 $db < /tmp/run.sql"
  if ($LASTEXITCODE -ne 0) { throw "Chay $RunSql that bai" }
  Write-Host "Da chay xong $RunSql tren Master" -ForegroundColor Green
  return
}

if ($ImportDump) {
  $dump = Join-Path $PSScriptRoot 'data\uet_studentdb.sql'
  if (-not (Test-Path $dump)) { throw "Khong thay $dump (xin file dump cua Ngan, bo vao thu muc data)" }
  Write-Host "Tao database $db tren Master (se tu nhan ban sang Slave)" -ForegroundColor Cyan
  Invoke-Sql mysql-master "CREATE DATABASE IF NOT EXISTS $db CHARACTER SET utf8mb4;"
  Write-Host "Import dump (22 MB, vai phut)..." -ForegroundColor Cyan
  docker cp $dump mysql-master:/tmp/uet.sql
  docker exec -e "MYSQL_PWD=$rootPw" mysql-master sh -c "mysql -uroot --default-character-set=utf8mb4 $db < /tmp/uet.sql"
  if ($LASTEXITCODE -ne 0) { throw "Import dump that bai" }
  Write-Host "Import xong. Cho Slave bat kip roi chay lai voi -CheckOnly de doi chieu so dong." -ForegroundColor Green
  Show-Counts
  return
}

# ---- Cau hinh replication ----
Write-Host "[1/4] Kiem tra 3 container healthy" -ForegroundColor Cyan
foreach ($c in @('mysql-master') + $slaves) {
  $h = docker inspect -f '{{.State.Health.Status}}' $c
  if ($h -ne 'healthy') { throw "$c chua healthy (hien tai: $h). Doi them roi chay lai." }
}

Write-Host "[2/4] Tao tai khoan repl tren Master" -ForegroundColor Cyan
Invoke-Sql mysql-master "CREATE USER IF NOT EXISTS 'repl'@'%' IDENTIFIED BY '$replPw'; GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%'; FLUSH PRIVILEGES;"

Write-Host "[3/4] Doc vi tri binlog cua Master" -ForegroundColor Cyan
$st = (Invoke-Sql mysql-master 'SHOW MASTER STATUS;' @('-N') | Out-String).Trim() -split '\s+'
$file = $st[0]; $pos = $st[1]
Write-Host "Master: $file @ $pos"

Write-Host "[4/4] Tro 2 Slave ve Master + bat super_read_only" -ForegroundColor Cyan
foreach ($s in $slaves) {
  Invoke-Sql $s @"
STOP REPLICA;
RESET REPLICA ALL;
CHANGE REPLICATION SOURCE TO SOURCE_HOST='mysql-master', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$replPw', SOURCE_LOG_FILE='$file', SOURCE_LOG_POS=$pos, GET_SOURCE_PUBLIC_KEY=1;
START REPLICA;
SET PERSIST super_read_only=ON;
SET PERSIST read_only=ON;
"@
}
Start-Sleep -Seconds 3
Show-Status
Write-Host "Neu Slave_IO_Running = Yes va Slave_SQL_Running = Yes la thanh cong." -ForegroundColor Green
