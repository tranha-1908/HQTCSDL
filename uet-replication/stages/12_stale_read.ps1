Write-Stage 'GIAI DOAN 12 - STALE READ (DOC DU LIEU CU TREN SLAVE) VA CACH KHAC PHUC BANG GTID'
M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_stale; CREATE TABLE t_stale (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(60)) ENGINE=InnoDB;"
WaitSync 120
# Gay tre co chu dich 5 giay tren Slave1 (SOURCE_DELAY) de hien tuong on dinh, de chup anh
S1 -e "STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_DELAY=5; START REPLICA;"
Start-Sleep 2
M -e "INSERT INTO uet_studentdb.t_stale(ghi_chu) VALUES ('vua ghi tren master');"
$g = Gtid 'mysql-master'
'##### DOC NGAY SAU KHI GHI (Slave1 dang tre 5 giay)'
M  -e "SELECT COUNT(*) AS so_dong_master FROM uet_studentdb.t_stale;"
S1 -e "SELECT COUNT(*) AS so_dong_slave1 FROM uet_studentdb.t_stale;"
$stale = [int](QV 'mysql-slave1' 'SELECT COUNT(*) FROM uet_studentdb.t_stale;')
Assert ($stale -eq 0) 'Khong tai hien duoc stale read (Slave1 da co du lieu qua som)'
Snap '6.4a stale read' 'Chup: Master co 1 dong, Slave1 co 0 dong ngay sau khi ghi -> doc phai Slave co the thay du lieu CU.'

'##### CACH 1: cho Slave bat kip GTID cua giao dich vua ghi (WAIT_FOR_EXECUTED_GTID_SET)'
$sw = [Diagnostics.Stopwatch]::StartNew()
S1 -e "SELECT WAIT_FOR_EXECUTED_GTID_SET('$g', 30) AS ket_qua_0_la_thanh_cong; SELECT COUNT(*) AS so_dong_slave1_sau_khi_cho FROM uet_studentdb.t_stale;"
$ms = [math]::Round($sw.Elapsed.TotalSeconds, 1)
Write-Host "Thoi gian cho: $ms giay (xap xi do tre da cai)" -ForegroundColor Yellow
Assert ([int](QV 'mysql-slave1' 'SELECT COUNT(*) FROM uet_studentdb.t_stale;') -eq 1) 'Sau WAIT_FOR_EXECUTED_GTID_SET Slave1 van chua co du lieu'
'##### CACH 2: sau khi ghi, doc tu Master (hoac qua ProxySQL: SELECT ... FOR UPDATE / trong giao dich -> hostgroup 10)'
M -e "SELECT COUNT(*) AS so_dong_doc_tu_master FROM uet_studentdb.t_stale;"
Snap '6.4b khac phuc' 'Chup: WAIT_FOR_EXECUTED_GTID_SET tra 0 sau ~5 giay roi Slave1 doc thay 1 dong; hoac doc tu Master thay ngay. Day la 2 cach dam bao doc-sau-khi-ghi (read-your-writes).'

S1 -e "STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_DELAY=0; START REPLICA;"
WaitSync 120
M -e "DROP TABLE uet_studentdb.t_stale;"
WaitSync 120
