Write-Stage 'GIAI DOAN 13 - SU CO SLAVE: MAT KET NOI, BAT KIP, GHI LECH (DRIFT) VA GTID "LA"'
M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_chaos, t_drift; CREATE TABLE t_chaos (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(40)) ENGINE=InnoDB; CREATE TABLE t_drift (id INT PRIMARY KEY, ghi_chu VARCHAR(60)) ENGINE=InnoDB;"
WaitSync 120

# ---------- A. Slave2 ngung 1 luc roi tu bat kip (GTID auto-position)
'##### A. DUNG SLAVE2, GHI 1000 DONG LEN MASTER'
docker stop mysql-slave2 | Out-Null
M -e "USE uet_studentdb; INSERT INTO t_chaos(ghi_chu) SELECT CONCAT('dong ', n) FROM (WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n < 1000) SELECT n FROM s) x;"
Start-Sleep 3
S1 -e "SELECT COUNT(*) AS so_dong_slave1 FROM uet_studentdb.t_chaos;"
M  -e "SELECT COUNT(*) AS so_dong_master FROM uet_studentdb.t_chaos;"
'Slave2: dang dung (khong truy van duoc)'
Snap '6.5a slave dung' 'Chup: Master va Slave1 co 1000 dong; Slave2 dang dung.'
docker start mysql-slave2 | Out-Null
Assert (WaitHealthy @('mysql-slave2') 180) 'Slave2 khong healthy lai'
Assert (WaitGtid 'mysql-master' @('mysql-slave2') 300) 'Slave2 khong bat kip sau khi bat lai'
WaitSync 300
All3 "SELECT COUNT(*) AS so_dong FROM uet_studentdb.t_chaos;"
Assert (Same3 'CHECKSUM TABLE uet_studentdb.t_chaos;') 'Checksum t_chaos khac nhau sau khi Slave2 bat kip'
Snap '6.5b tu bat kip' 'Chup: sau khi bat lai Slave2 tu tai du 1000 dong (khong can can thiep), CHECKSUM 3 node giong nhau.'

# ---------- B. Ghi truc tiep len Slave -> GTID la (errant) + loi 1062 lam dung SQL thread
'##### B. GHI TRUC TIEP LEN SLAVE1 (tam tat super_read_only) ROI GHI TRUNG KHOA TREN MASTER'
S1 -e "SET GLOBAL super_read_only=OFF; SET GLOBAL read_only=OFF;"
S1 -e "INSERT INTO uet_studentdb.t_drift(id, ghi_chu) VALUES (100, 'ghi lech truc tiep tren slave1');"
S1 -e "SET GLOBAL read_only=ON; SET GLOBAL super_read_only=ON;"
M  -e "INSERT INTO uet_studentdb.t_drift(id, ghi_chu) VALUES (100, 'ghi tren master');"
Start-Sleep 6
$rs = ReplicaStatus 'mysql-slave1'
Write-Host "Slave1: Replica_SQL_Running = $($rs.Replica_SQL_Running) ; Last_SQL_Errno = $($rs.Last_SQL_Errno)" -ForegroundColor Yellow
S1 -e "SHOW REPLICA STATUS\G" | Select-String 'Replica_IO_Running|Replica_SQL_Running:|Last_SQL_Errno|Last_SQL_Error:'
Assert ($rs.Replica_SQL_Running -eq 'No' -and $rs.Last_SQL_Errno -eq '1062') 'Khong tai hien duoc loi 1062 lam dung SQL thread'
$errant = QV 'mysql-slave1' ("SELECT REPLACE(GTID_SUBTRACT(@@global.gtid_executed, '" + (Gtid 'mysql-master') + "'), CHAR(10), '')")
Write-Host "GTID la (co tren Slave1, khong co tren Master): $errant" -ForegroundColor Yellow
Assert ($errant -ne '') 'Khong thay GTID la tren Slave1'
Save '6.5_gtid_la.txt' ("GTID la tren Slave1: $errant`nLoi SQL thread: " + $rs.Last_SQL_Error) | Out-Null
Snap '6.5c drift' 'Chup: Replica_SQL_Running = No, Last_SQL_Errno = 1062 (trung khoa 100), va dong "GTID la" (errant) -> Slave1 da lech khoi Master.'

'##### C. SUA LOI: xoa dong lech (khong ghi binlog), cho SQL thread chay lai, vo hieu GTID la bang giao dich rong tren Master'
S1 -e "SET GLOBAL super_read_only=OFF; SET GLOBAL read_only=OFF; SET SESSION sql_log_bin=0; DELETE FROM uet_studentdb.t_drift WHERE id=100; SET SESSION sql_log_bin=1; SET GLOBAL read_only=ON; SET GLOBAL super_read_only=ON; START REPLICA SQL_THREAD;"
Assert (WaitGtid 'mysql-master' @('mysql-slave1') 120) 'Slave1 khong bat kip sau khi xoa dong lech'
M -e "SET GTID_NEXT='$errant'; BEGIN; COMMIT; SET GTID_NEXT='AUTOMATIC';"
WaitSync 300
All3 "SELECT id, ghi_chu FROM uet_studentdb.t_drift;"
$g1 = Gtid 'mysql-master'; $g2 = Gtid 'mysql-slave1'; $g3 = Gtid 'mysql-slave2'
Write-Host "GTID Master : $g1`nGTID Slave1 : $g2`nGTID Slave2 : $g3"
Assert ((GtidEqual 'mysql-master' 'mysql-slave1') -and (GtidEqual 'mysql-master' 'mysql-slave2')) 'Tap GTID 3 node chua bang nhau sau khi xu ly GTID la'
Assert (Same3 'CHECKSUM TABLE uet_studentdb.t_drift;') 'Checksum t_drift khac nhau'
Snap '6.5d sua loi' 'Chup: SQL thread chay lai (Yes/Yes), t_drift giong nhau o 3 node (dong 100 = "ghi tren master"), tap GTID cua 3 node BANG NHAU.'

M -e "DROP TABLE uet_studentdb.t_chaos, uet_studentdb.t_drift;"
WaitSync 120
