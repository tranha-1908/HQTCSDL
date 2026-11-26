Write-Stage 'GIAI DOAN 11 - PROXYSQL: TACH DOC/GHI TU DONG VA CHIU LOI SLAVE'
Assert (IsRunning 'proxysql') 'Container proxysql chua chay (docker compose up -d proxysql)'
# ProxySQL mac dinh co the them writer vao reader hostgroup lam du phong. Du lieu
# volume proxysql-data cung co the giu rules cu, nen stage nay chot lai ca hai lop.
Assert ((QV 'mysql-master' 'SELECT @@global.read_only') -eq '0') 'Master dang read_only=ON; hay chay stage 16 de tra topology ve Master/Slave truoc stage 11'
Assert ((QV 'mysql-slave1' 'SELECT @@global.read_only') -eq '1' -and (QV 'mysql-slave2' 'SELECT @@global.read_only') -eq '1') 'Hai Slave phai read_only=ON truoc stage 11'
Admin @"
DELETE FROM mysql_servers;
INSERT INTO mysql_servers (hostgroup_id, hostname, port, max_connections) VALUES
  (10, 'mysql-master', 3306, 300),
  (20, 'mysql-slave1', 3306, 300),
  (20, 'mysql-slave2', 3306, 300);
DELETE FROM mysql_replication_hostgroups;
INSERT INTO mysql_replication_hostgroups (writer_hostgroup, reader_hostgroup, comment)
VALUES (10, 20, 'uet studentdb');
DELETE FROM mysql_query_rules;
INSERT INTO mysql_query_rules (rule_id, active, match_digest, destination_hostgroup, apply) VALUES
  (1, 1, '^SELECT .* FOR UPDATE', 10, 1),
  (2, 1, '^SELECT', 20, 1);
DELETE FROM mysql_users;
INSERT INTO mysql_users (username, password, default_hostgroup, transaction_persistent, active) VALUES
  ('app_pdt', '$PdtPw', 10, 1, 1),
  ('app_sv', '$SvPw', 20, 1, 1),
  ('app_khoa', '$KhoaPw', 20, 1, 1);
UPDATE global_variables SET variable_value='false' WHERE variable_name='mysql-monitor_writer_is_also_reader';
LOAD MYSQL VARIABLES TO RUNTIME;
SAVE MYSQL VARIABLES TO DISK;
LOAD MYSQL SERVERS TO RUNTIME;
LOAD MYSQL QUERY RULES TO RUNTIME;
LOAD MYSQL USERS TO RUNTIME;
SAVE MYSQL SERVERS TO DISK;
SAVE MYSQL QUERY RULES TO DISK;
SAVE MYSQL USERS TO DISK;
"@ | Out-Null
Start-Sleep 8      # cho monitor doc read_only va xep hostgroup
$writerAsReader = AdminV "SELECT variable_value FROM runtime_global_variables WHERE variable_name='mysql-monitor_writer_is_also_reader';"
Assert ($writerAsReader -eq 'false') 'ProxySQL chua tat mysql-monitor_writer_is_also_reader'
$users = [int](AdminV "SELECT COUNT(DISTINCT username) FROM runtime_mysql_users WHERE username IN ('app_pdt','app_sv','app_khoa') AND active=1;")
Assert ($users -eq 3) 'ProxySQL chua nap du 3 tai khoan ung dung'
$masterReader = AdminV "SELECT COUNT(*) FROM runtime_mysql_servers WHERE hostname='mysql-master' AND hostgroup_id=20;"
Assert ([int]$masterReader -eq 0) 'ProxySQL van xep mysql-master vao reader hostgroup; kiem tra proxymon va read_only'
$sv = AdminV "SELECT COUNT(*) FROM runtime_mysql_servers WHERE status='ONLINE';"
Assert ([int]$sv -ge 3) "ProxySQL chi thay $sv node ONLINE (xem: docker logs proxysql; kiem tra user proxymon)"
Save '6.3_proxysql_servers.txt' ((Admin "SELECT hostgroup_id, hostname, port, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname; SELECT rule_id, match_digest, destination_hostgroup FROM runtime_mysql_query_rules; SELECT variable_name, variable_value FROM runtime_global_variables WHERE variable_name='mysql-monitor_writer_is_also_reader'; SELECT username, default_hostgroup, active FROM runtime_mysql_users ORDER BY username;") | Out-String) | Out-Null
Get-Content .\evidence\6.3_proxysql_servers.txt
Snap '6.3 proxysql' 'Chup: hostgroup 10 chi co mysql-master; hostgroup 20 chi co 2 Slave; writer_is_also_reader=false; 2 query rule (SELECT -> 20, SELECT FOR UPDATE -> 10).'

M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_proxy; CREATE TABLE t_proxy (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(60), ts DATETIME DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB;"
WaitSync 120
Admin "SELECT * FROM stats_mysql_query_digest_reset;" | Out-Null      # doc-va-xoa de thong ke bat dau tu 0

# 1) SELECT qua proxy -> chia deu cho 2 Slave (server_id 2, 3), khong bao gio vao Master (server_id 1)
$ids = @()
1..12 | ForEach-Object { $ids += (([string](docker exec -i -e MYSQL_PWD=$PdtPw (ClientNode) mysql -h proxysql -P 6033 -uapp_pdt -N -B -e 'SELECT @@server_id;' 2>$null)).Trim()) }
$ids | Group-Object | ForEach-Object { 'SELECT xu ly boi server_id = {0}: {1} lan' -f $_.Name, $_.Count }
Assert (-not ($ids -contains '1')) 'Co SELECT bi chuyen vao Master (query rule khong hoat dong)'
Assert (@($ids | Where-Object { $_ -match '^[0-9]+$' }).Count -eq 12) 'Co truy van SELECT qua ProxySQL khong tra ket qua'

# 2) INSERT qua proxy -> di vao Master (hostgroup 10), nhan ban sang 2 Slave
$w = Px 'app_pdt' $PdtPw "INSERT INTO uet_studentdb.t_proxy(ghi_chu) VALUES ('ghi qua proxysql');"
Assert ($w.Code -eq 0) "INSERT qua proxy that bai: $($w.Text)"
WaitSync 120
All3 "SELECT id, ghi_chu FROM uet_studentdb.t_proxy;"
Admin "SELECT hostgroup, username, SUBSTR(digest_text, 1, 60) AS cau_lenh, count_star FROM stats_mysql_query_digest WHERE username='app_pdt' AND (digest_text LIKE 'INSERT INTO uet_studentdb.t_proxy%' OR digest_text LIKE 'SELECT @@server_id%') ORDER BY hostgroup;"
Snap '6.3b tach doc/ghi' 'Chup: SELECT chia cho server_id 2 va 3 (khong co 1); bang stats_mysql_query_digest: INSERT o hostgroup 10, SELECT o hostgroup 20; dong ghi qua proxy co o 3 node.'

# 3) Slave doc ghi: app_sv qua proxy (vao Slave) khong ghi duoc
$bad = Px 'app_sv' $SvPw "INSERT INTO uet_studentdb.t_proxy(ghi_chu) VALUES ('sv ghi thu');"
ExpectFail $bad 'ERROR 1142|ERROR 1290|ERROR 1044' 'app_sv qua proxy khong duoc ghi'

# 4) Slave2 chet: truy van qua proxy van thanh cong
docker stop mysql-slave2 | Out-Null
Start-Sleep 6
$loi = 0
1..15 | ForEach-Object {
  $x = Px 'app_pdt' $PdtPw 'SELECT @@server_id AS s;'
  if ($x.Code -ne 0) { $loi++ }
}
Admin "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;"
Write-Host "So truy van loi khi Slave2 chet: $loi / 15" -ForegroundColor Yellow
Snap '6.3c slave chet' 'Chup: Slave2 o trang thai SHUNNED/OFFLINE trong runtime_mysql_servers, 15 truy van SELECT qua proxy van chay (so loi = 0 hoac rat it).'
docker start mysql-slave2 | Out-Null
Assert (WaitHealthy @('mysql-slave2') 180) 'Slave2 khong healthy lai'
WaitSync 300
Start-Sleep 8
Admin "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;"
Assert ($loi -le 3) "Qua nhieu truy van loi ($loi) khi 1 Slave chet"
M -e "DROP TABLE uet_studentdb.t_proxy;"
WaitSync 120
