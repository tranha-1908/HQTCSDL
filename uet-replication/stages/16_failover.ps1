Write-Stage 'GIAI DOAN 16 - FAILOVER / FAILBACK THU CONG BANG GTID (kem kiem tra ProxySQL)'
M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_fail; CREATE TABLE t_fail (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(80), ts TIMESTAMP DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB; INSERT INTO t_fail(ghi_chu) VALUES ('truoc su co 1'),('truoc su co 2'),('truoc su co 3');"
WaitSync 120
$log = @()
'##### TRUOC SU CO'
All3 "SELECT @@server_id AS server_id, @@read_only AS read_only, (SELECT COUNT(*) FROM uet_studentdb.t_fail) AS so_dong_t_fail;"
Admin "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;"
Snap '6.8a truoc su co' 'Chup: Master (read_only=0) va 2 Slave (read_only=1), t_fail 3 dong o ca 3 node; ProxySQL hostgroup 10 = mysql-master.'

# ---- 1. su co: Master dung dot ngot
docker stop mysql-master | Out-Null
$t = 0; do { Start-Sleep 3; $t += 3; $st1 = ReplicaStatus 'mysql-slave1' } until (($st1.Replica_IO_Running -ne 'Yes') -or ($t -ge 90))
"##### MASTER DA DUNG: Slave1 IO = $($st1.Replica_IO_Running) ; loi: $($st1.Last_IO_Error)"
# ---- 2. cho 2 Slave ap dung not phan relay log da nhan
foreach ($s in 'mysql-slave1','mysql-slave2') {
  $t = 0
  do {
    $left = QV $s "SELECT REPLACE(GTID_SUBTRACT(IFNULL(RECEIVED_TRANSACTION_SET,''), @@global.gtid_executed), CHAR(10), '') FROM performance_schema.replication_connection_status LIMIT 1;"
    if ($left) { Start-Sleep 2; $t += 2 }
  } while ($left -and ($t -lt 60))
}
# ---- 3. chon ung vien: Slave nao co tap GTID day du hon
$g1 = Gtid 'mysql-slave1'; $g2 = Gtid 'mysql-slave2'
$miss = QV 'mysql-slave1' "SELECT REPLACE(GTID_SUBTRACT('$g2','$g1'), CHAR(10), '')"     # GTID co o Slave2 ma Slave1 chua co
if ($miss -eq '') { $cand = 'mysql-slave1'; $other = 'mysql-slave2' } else { $cand = 'mysql-slave2'; $other = 'mysql-slave1' }
$log += "GTID Slave1: $g1"; $log += "GTID Slave2: $g2"; $log += "Ung vien thang cap: $cand ; Slave con lai: $other"
$log
# ---- 4. thang cap ung vien thanh Master moi, tro Slave con lai sang Master moi (khong can toa do binlog nho GTID)
Q $cand "STOP REPLICA; RESET REPLICA ALL; SET PERSIST super_read_only=OFF; SET PERSIST read_only=OFF;"
Q $other "STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_HOST='$cand', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA;"
Q $cand "INSERT INTO uet_studentdb.t_fail(ghi_chu) VALUES ('sau failover - ghi truc tiep vao $cand');"
Assert (WaitGtid $cand @($other) 120) 'Slave con lai khong bat kip Master moi'
Q $other "SELECT id, ghi_chu FROM uet_studentdb.t_fail;"
Q $cand  "SELECT @@server_id AS server_id, @@read_only AS read_only;"
Snap '6.8b thang cap' "Chup: $cand da thanh Master moi (read_only=0) va nhan lenh ghi; $other nhan ban tu $cand (t_fail co 4 dong)."

# ---- 5. ProxySQL tu chuyen nhom ghi sang Master moi
$t = 0; do { Start-Sleep 3; $t += 3; $w = AdminV "SELECT hostname FROM runtime_mysql_servers WHERE hostgroup_id=10 AND status='ONLINE';" } until (($w -match $cand) -or ($t -ge 60))
Admin "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;"
# Thu ghi qua ProxySQL toi da 10 lan (ProxySQL can vai giay de doi nhom ghi). Luu y: KHONG dat ten bien $pw vi trung $PW (mat khau root).
$wr = $null
for ($i = 1; $i -le 10; $i++) {
  $wr = Px 'app_pdt' $PdtPw "INSERT INTO uet_studentdb.t_fail(ghi_chu) VALUES ('ghi qua proxysql sau failover');"
  if ($wr.Code -eq 0) { break }
  Write-Host "Lan $i ghi qua ProxySQL that bai: $($wr.Text)" -ForegroundColor Yellow
  Start-Sleep 3
}
if ($wr.Code -ne 0) {
  Write-Host '=== CHAN DOAN (gui doan nay neu van loi) ===' -ForegroundColor Magenta
  Admin "SELECT username, active, default_hostgroup, transaction_persistent FROM runtime_mysql_users;"
  Admin "SELECT * FROM stats_mysql_connection_pool;"
  Admin "SELECT hostname, port, time_start_us, connect_success_time_us, connect_error FROM monitor.mysql_server_connect_log ORDER BY time_start_us DESC LIMIT 8;"
  Q $cand "SELECT user, host, plugin, LEFT(authentication_string, 12) AS hash FROM mysql.user WHERE user LIKE 'app_%'; SELECT @@server_id, @@read_only, @@super_read_only;"
  $d = MyAs $cand 'app_pdt' $PdtPw 'SELECT CURRENT_USER() AS nguoi_dung;' $cand 3306
  Write-Host ("Ket noi TRUC TIEP app_pdt vao {0}: ma thoat {1} {2}" -f $cand, $d.Code, $d.Text) -ForegroundColor Yellow
  docker logs proxysql --tail 30
}
Assert ($wr.Code -eq 0) "Ghi qua ProxySQL sau failover that bai: $($wr.Text)"
Assert (WaitGtid $cand @($other) 60) 'Slave con lai khong bat kip'
Assert ((QV $cand "SELECT COUNT(*) FROM uet_studentdb.t_fail WHERE ghi_chu LIKE 'ghi qua proxysql%'") -eq '1') 'Lenh ghi qua ProxySQL khong vao Master moi'
Snap '6.8c proxysql' "Chup: hostgroup 10 (ghi) da chuyen sang $cand, ung dung van ghi duoc qua cong 6033 ma khong doi cau hinh."

# ---- 6. Master cu song lai -> thanh Slave cua Master moi (khong mat, khong xung dot nho GTID)
docker start mysql-master | Out-Null
Assert (WaitHealthy @('mysql-master') 180) 'Master cu khong healthy lai'
Q mysql-master "SET PERSIST super_read_only=ON; SET PERSIST read_only=ON; CHANGE REPLICATION SOURCE TO SOURCE_HOST='$cand', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA;"
Assert (WaitGtid $cand @('mysql-master') 180) 'Master cu khong bat kip Master moi'
Q mysql-master "SELECT id, ghi_chu FROM uet_studentdb.t_fail; SELECT @@read_only AS read_only;"
Snap '6.8d failback' 'Chup: Master cu da tro thanh Slave (read_only=1) va co du 5 dong t_fail, gom ca dong ghi sau failover.'

# ---- 7. chuyen vai tro tro lai nhu ban dau (switchover co ke hoach)
Q $cand "SET PERSIST super_read_only=ON; SET PERSIST read_only=ON;"
Assert (WaitGtid $cand @('mysql-master') 120) 'Master cu khong bat kip truoc khi chuyen vai tro'
Q mysql-master "STOP REPLICA; RESET REPLICA ALL; SET PERSIST super_read_only=OFF; SET PERSIST read_only=OFF;"
Q $cand  "STOP REPLICA; RESET REPLICA ALL; CHANGE REPLICATION SOURCE TO SOURCE_HOST='mysql-master', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA;"
Q $other "STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_HOST='mysql-master', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA;"
Start-Sleep 5
WaitSync 300
M -e "INSERT INTO uet_studentdb.t_fail(ghi_chu) VALUES ('sau khi tra lai Master goc');"
WaitSync 300
All3 "SELECT @@server_id AS server_id, @@read_only AS read_only, @@super_read_only AS super_ro, (SELECT COUNT(*) FROM uet_studentdb.t_fail) AS so_dong_t_fail;"
Assert (Same3 'CHECKSUM TABLE uet_studentdb.t_fail;') 'Checksum t_fail khac nhau sau khi tra lai topology goc'
Assert ((QV 'mysql-master' 'SELECT @@read_only') -eq '0') 'Master goc chua ghi duoc'
foreach ($s in 'mysql-slave1','mysql-slave2') {
  $r = ReplicaStatus $s
  Assert (($r.Replica_IO_Running -eq 'Yes') -and ($r.Replica_SQL_Running -eq 'Yes')) "$s chua Yes/Yes sau khi tra lai topology"
}
$t = 0; do { Start-Sleep 3; $t += 3; $w = AdminV "SELECT hostname FROM runtime_mysql_servers WHERE hostgroup_id=10 AND status='ONLINE';" } until (($w -match 'mysql-master') -or ($t -ge 60))
Admin "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;"
Save '6.8_failover.txt' (($log -join "`n") + "`n" + (All3 'SELECT @@server_id AS server_id, @@read_only AS read_only;' | Out-String)) | Out-Null
Snap '6.8e tra lai' 'Chup: topology tro ve ban dau (Master goc ghi duoc, 2 Slave read_only=1, Yes/Yes), t_fail giong nhau 3 node, ProxySQL hostgroup 10 = mysql-master.'
M -e "DROP TABLE uet_studentdb.t_fail;"
WaitSync 120
