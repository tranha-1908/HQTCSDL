<#
 cluster.ps1 - cau hinh cum Master/Slave (GTID) tren Docker. Chay trong thu muc chua docker-compose.yml.

   .\cluster.ps1 -Prepare                  # kiem tra .env + sinh proxysql\proxysql.cnf (chay TRUOC docker compose up)
   .\cluster.ps1                           # cau hinh replication (GTID auto-position), tao user repl/proxymon, bat super_read_only o Slave
   .\cluster.ps1 -ImportDump               # nap data\uet_studentdb.sql len Master (tu nhan ban sang Slave)
   .\cluster.ps1 -Roles                    # tao tai khoan theo vai tro (phong dao tao / sinh vien / khoa) + view an CCCD
   .\cluster.ps1 -RunSql sql\02_triggers.sql
   .\cluster.ps1 -CheckOnly                # trang thai replica + so dong + GTID 3 node
   .\cluster.ps1 -AddSlave3 -DumpFile backup\full_xxx.sql   # them Slave3 tu ban sao luu co GTID_PURGED
#>
param(
  [switch]$Prepare,
  [switch]$ImportDump,
  [switch]$CheckOnly,
  [switch]$Roles,
  [switch]$AddSlave3,
  [string]$DumpFile,
  [string]$RunSql
)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\common.ps1')
$ErrorActionPreference = 'Stop'     # common.ps1 dat 'Continue'; cluster.ps1 muon dung ngay khi loi
$slaves = @('mysql-slave1', 'mysql-slave2')

function Invoke-Sql([string]$container, [string]$sql, [string[]]$extra = @()) {
  $sql | docker exec -i -e "MYSQL_PWD=$PW" $container mysql -uroot --default-character-set=utf8mb4 @extra
  if ($LASTEXITCODE -ne 0) { throw "Loi SQL tren $container" }
}

function Set-SlaveSource([string]$container, [string]$sourceHost) {
  Invoke-Sql $container @"
STOP REPLICA;
RESET REPLICA ALL;
CHANGE REPLICATION SOURCE TO SOURCE_HOST='$sourceHost', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1;
START REPLICA;
SET PERSIST super_read_only=ON;
SET PERSIST read_only=ON;
"@
}

function Show-Status([string[]]$nodes = $slaves) {
  foreach ($s in $nodes) {
    Write-Host "=== $s ===" -ForegroundColor Yellow
    Invoke-Sql $s 'SHOW REPLICA STATUS\G' | Select-String 'Source_Host|Replica_IO_Running:|Replica_SQL_Running:|Seconds_Behind_Source|Last_IO_Error:|Last_SQL_Error:|Auto_Position|Retrieved_Gtid_Set|Executed_Gtid_Set'
  }
}

function Show-Counts([string[]]$nodes = (@('mysql-master') + $slaves)) {
  $q = "SELECT 'sinhvien' AS bang, COUNT(*) AS so_dong FROM $Db.sinhvien UNION ALL SELECT 'ketquahoctap', COUNT(*) FROM $Db.ketquahoctap UNION ALL SELECT 'lophocphan', COUNT(*) FROM $Db.lophocphan;"
  foreach ($c in $nodes) {
    Write-Host "--- $c ---" -ForegroundColor Yellow
    Invoke-Sql $c $q
  }
}

function Write-ProxySqlConfig {
  New-Item -ItemType Directory -Force (Join-Path $Root 'proxysql') | Out-Null
  $cnf = @"
datadir="/var/lib/proxysql"

admin_variables=
{
  admin_credentials="admin:admin;radmin:$ProxyAdminPw"
  mysql_ifaces="0.0.0.0:6032"
}

mysql_variables=
{
  threads=4
  max_connections=2048
  interfaces="0.0.0.0:6033"
  default_schema="information_schema"
  monitor_username="proxymon"
  monitor_password="$MonPw"
  monitor_read_only_interval=1500
  monitor_read_only_timeout=500
  monitor_writer_is_also_reader=false
  monitor_ping_interval=2000
  connect_retries_on_failure=10
}

mysql_servers=
(
  { address="mysql-master", port=3306, hostgroup=10, max_connections=300 },
  { address="mysql-slave1", port=3306, hostgroup=20, max_connections=300 },
  { address="mysql-slave2", port=3306, hostgroup=20, max_connections=300 }
)

mysql_replication_hostgroups=
(
  { writer_hostgroup=10, reader_hostgroup=20, comment="uet studentdb" }
)

mysql_users=
(
  { username="app_pdt",  password="$PdtPw",  default_hostgroup=10, transaction_persistent=1, active=1 },
  { username="app_sv",   password="$SvPw",   default_hostgroup=20, transaction_persistent=1, active=1 },
  { username="app_khoa", password="$KhoaPw", default_hostgroup=20, transaction_persistent=1, active=1 }
)

mysql_query_rules=
(
  { rule_id=1, active=1, match_digest="^SELECT .* FOR UPDATE", destination_hostgroup=10, apply=1 },
  { rule_id=2, active=1, match_digest="^SELECT", destination_hostgroup=20, apply=1 }
)
"@
  [IO.File]::WriteAllText((Join-Path $Root 'proxysql\proxysql.cnf'), $cnf, (New-Object Text.UTF8Encoding($false)))
  Write-Host 'Da sinh proxysql\proxysql.cnf tu .env' -ForegroundColor Green
}

# ------------------------------------------------------------------ -Prepare
if ($Prepare) { Write-ProxySqlConfig; return }

# ------------------------------------------------------------------ -CheckOnly
if ($CheckOnly) {
  $nodes = @($slaves)
  if (IsRunning 'mysql-slave3') { $nodes += 'mysql-slave3' }
  Show-Status $nodes
  Show-Counts (@('mysql-master') + $nodes)
  Write-Host '--- GTID da thuc thi ---' -ForegroundColor Yellow
  foreach ($c in (@('mysql-master') + $nodes)) { "{0,-14} {1}" -f $c, (Gtid $c) }
  return
}

# ------------------------------------------------------------------ -RunSql
if ($RunSql) {
  $f = Resolve-Path $RunSql
  docker cp $f.Path mysql-master:/tmp/run.sql
  docker exec -e "MYSQL_PWD=$PW" mysql-master sh -c "mysql -uroot --default-character-set=utf8mb4 $Db < /tmp/run.sql"
  if ($LASTEXITCODE -ne 0) { throw "Chay $RunSql that bai" }
  Write-Host "Da chay xong $RunSql tren Master" -ForegroundColor Green
  return
}

# ------------------------------------------------------------------ -ImportDump
if ($ImportDump) {
  $dump = Join-Path $Root 'data\uet_studentdb.sql'
  if (-not (Test-Path $dump)) { throw "Khong thay $dump (dat file dump vao thu muc data, xem HUONG_DAN_CHAY muc 2)" }
  if (Select-String -Path $dump -Pattern 'GTID_PURGED' -Quiet) {
    throw 'Dump co dong SET GTID_PURGED -> khong nap duoc len Master dang chay GTID. Tao lai dump voi --set-gtid-purged=OFF (xem HUONG_DAN_CHAY, muc xu ly loi).'
  }
  Write-Host "Tao database $Db tren Master (se tu nhan ban sang Slave)" -ForegroundColor Cyan
  Invoke-Sql mysql-master "CREATE DATABASE IF NOT EXISTS $Db CHARACTER SET utf8mb4;"
  Write-Host 'Import dump (vai chuc MB, mat vai phut)...' -ForegroundColor Cyan
  docker cp $dump mysql-master:/tmp/uet.sql
  docker exec -e "MYSQL_PWD=$PW" mysql-master sh -c "mysql -uroot --default-character-set=utf8mb4 $Db < /tmp/uet.sql"
  if ($LASTEXITCODE -ne 0) { throw 'Import dump that bai' }
  Write-Host 'Import xong. Cho Slave bat kip roi chay lai voi -CheckOnly de doi chieu so dong.' -ForegroundColor Green
  Show-Counts
  return
}

# ------------------------------------------------------------------ -Roles
if ($Roles) {
  Write-Host 'Tao tai khoan theo vai tro tren Master (tu nhan ban sang Slave)' -ForegroundColor Cyan
  Invoke-Sql mysql-master @"
-- Phong dao tao: doc + ghi du lieu va goi procedure; KHONG duoc DDL, KHONG quan ly user
CREATE USER IF NOT EXISTS 'app_pdt'@'%' IDENTIFIED WITH mysql_native_password BY '$PdtPw';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON $Db.* TO 'app_pdt'@'%';

-- Khoa / bao cao: chi doc toan bo CSDL (nen tro vao Slave2)
CREATE USER IF NOT EXISTS 'app_khoa'@'%' IDENTIFIED WITH mysql_native_password BY '$KhoaPw';
GRANT SELECT ON $Db.* TO 'app_khoa'@'%';

-- Sinh vien tra cuu: KHONG duoc doc bang goc (co CCCD, SDT); chi doc view cong khai + bang diem hoc ky
CREATE OR REPLACE VIEW $Db.v_sinhvien_cong_khai AS
  SELECT MSSV, HoTen, NgaySinh, GioiTinh, MaLop FROM $Db.sinhvien;
CREATE USER IF NOT EXISTS 'app_sv'@'%' IDENTIFIED WITH mysql_native_password BY '$SvPw';
GRANT SELECT ON $Db.v_sinhvien_cong_khai TO 'app_sv'@'%';
GRANT EXECUTE ON PROCEDURE $Db.sp_xuat_bang_diem_hoc_ky TO 'app_sv'@'%';
"@
  Write-Host 'Xong. Kiem tra bang:  chay giai doan 10 cua chay_lai_tu_dau.ps1' -ForegroundColor Green
  return
}

# ------------------------------------------------------------------ -AddSlave3
if ($AddSlave3) {
  if (-not $DumpFile) { throw 'Thieu -DumpFile (ban sao luu tao bang mysqldump --set-gtid-purged=ON)' }
  if (-not (Test-Path $DumpFile)) { throw "Khong thay $DumpFile" }
  if (-not (IsRunning 'mysql-slave3')) { throw 'mysql-slave3 chua chay: docker compose --profile slave3 up -d mysql-slave3' }
  Invoke-Sql mysql-slave3 'RESET MASTER;'   # GTID_PURGED trong ban sao luu chi nap duoc khi gtid_executed rong
  Write-Host 'Nap ban sao luu vao mysql-slave3 (kem GTID_PURGED)...' -ForegroundColor Cyan
  $full = (Resolve-Path $DumpFile).Path
  cmd /c "docker exec -i -e MYSQL_PWD=$PW mysql-slave3 mysql -uroot --default-character-set=utf8mb4 < `"$full`""
  if ($LASTEXITCODE -ne 0) { throw 'Nap ban sao luu vao Slave3 that bai' }
  Set-SlaveSource 'mysql-slave3' 'mysql-master'
  Start-Sleep -Seconds 3
  Show-Status @('mysql-slave3')
  return
}

# ------------------------------------------------------------------ CAU HINH REPLICATION (mac dinh)
Write-Host '[1/5] Kiem tra 3 container healthy' -ForegroundColor Cyan
foreach ($c in @('mysql-master') + $slaves) {
  $h = docker inspect -f '{{.State.Health.Status}}' $c
  if ($h -ne 'healthy') { throw "$c chua healthy (hien tai: $h). Doi them roi chay lai." }
}

Write-Host '[2/5] Tao tai khoan repl (nhan ban) va proxymon (ProxySQL giam sat) tren Master' -ForegroundColor Cyan
Invoke-Sql mysql-master @"
CREATE USER IF NOT EXISTS 'repl'@'%' IDENTIFIED BY '$ReplPw';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%';
CREATE USER IF NOT EXISTS 'proxymon'@'%' IDENTIFIED WITH mysql_native_password BY '$MonPw';
GRANT USAGE, REPLICATION CLIENT ON *.* TO 'proxymon'@'%';
FLUSH PRIVILEGES;
"@

Write-Host '[3/5] Tro 2 Slave ve Master bang GTID auto-position + bat super_read_only' -ForegroundColor Cyan
foreach ($s in $slaves) {
  Invoke-Sql $s 'RESET MASTER;'          # Slave moi tao: xoa GTID/binlog khoi tao cuc bo de khong co GTID "la"
  Set-SlaveSource $s 'mysql-master'
}
Start-Sleep -Seconds 3
Show-Status

Write-Host '[4/5] Kiem tra GTID "la" (errant) tren Slave: phai rong' -ForegroundColor Cyan
foreach ($s in $slaves) {
  $errant = QV $s ("SELECT REPLACE(GTID_SUBTRACT(@@global.gtid_executed, '" + (Gtid 'mysql-master') + "'), CHAR(10), '')")
  if ($errant) { Write-Warning "$s co GTID khong co tren Master: $errant (nen chay docker compose down -v roi dung lai)" } else { Write-Host "$s : khong co GTID la. OK" -ForegroundColor Green }
}

Write-Host '[5/5] Hoan tat' -ForegroundColor Cyan
Write-Host 'Neu Replica_IO_Running = Yes va Replica_SQL_Running = Yes la thanh cong.' -ForegroundColor Green
