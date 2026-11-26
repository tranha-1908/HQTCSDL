Write-Stage 'GIAI DOAN 14 - SEMI-SYNCHRONOUS REPLICATION (SO VOI BAT DONG BO)'
$ins = { param($tag, $n) ((1..$n | ForEach-Object { "INSERT INTO uet_studentdb.t_semi(ghi_chu) VALUES ('$tag $_');" }) -join "`n") }
M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_semi; CREATE TABLE t_semi (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(40)) ENGINE=InnoDB;"
WaitSync 120

# ---- 1) bat dong bo (mac dinh): do thoi gian 300 giao dich tu dong xac nhan
$sql = & $ins 'async' 300
$sw = [Diagnostics.Stopwatch]::StartNew(); $null = $sql | docker exec -i -e MYSQL_PWD=$PW mysql-master mysql -uroot; $tAsync = $sw.Elapsed.TotalMilliseconds
WaitSync 120

# ---- 2) bat semi-sync: Master doi >= 1 Slave xac nhan DA NHAN binlog truoc khi bao COMMIT thanh cong
M -e "SET GLOBAL rpl_semi_sync_source_enabled=1; SET GLOBAL rpl_semi_sync_source_wait_for_replica_count=1; SET GLOBAL rpl_semi_sync_source_timeout=2000;"
foreach ($n in 'S1','S2') { & $n -e "STOP REPLICA IO_THREAD; SET GLOBAL rpl_semi_sync_replica_enabled=1; START REPLICA IO_THREAD;" }
Start-Sleep 4
M -e "SHOW STATUS WHERE Variable_name IN ('Rpl_semi_sync_source_status','Rpl_semi_sync_source_clients','Rpl_semi_sync_source_yes_tx','Rpl_semi_sync_source_no_tx'); SHOW VARIABLES LIKE 'rpl_semi_sync_source_wait_point';"
Assert ((QV 'mysql-master' "SELECT VARIABLE_VALUE FROM performance_schema.global_status WHERE VARIABLE_NAME='Rpl_semi_sync_source_clients'") -eq '2') 'Semi-sync: Master chua thay du 2 Slave dang ky'
$sql = & $ins 'semi' 300
$sw.Restart(); $null = $sql | docker exec -i -e MYSQL_PWD=$PW mysql-master mysql -uroot; $tSemi = $sw.Elapsed.TotalMilliseconds
WaitSync 120
$res = "300 giao dich tu dong xac nhan:`n  Bat dong bo : {0:N0} ms ({1:N2} ms/giao dich)`n  Semi-sync   : {2:N0} ms ({3:N2} ms/giao dich)" -f $tAsync, ($tAsync/300), $tSemi, ($tSemi/300)
$res
Save '6.6_semisync_do_tre.txt' ($res + "`n" + (M -e "SHOW STATUS LIKE 'Rpl_semi_sync_source_yes_tx';" | Out-String)) | Out-Null
Snap '6.6a semi-sync' 'Chup: Rpl_semi_sync_source_status = ON, clients = 2, yes_tx tang; thoi gian/giao dich semi-sync CAO HON bat dong bo (danh doi do tre lay do ben du lieu).'

# ---- 3) Slave mat ket noi -> Master cho het timeout roi TU HA xuong bat dong bo
'##### Dung IO thread ca 2 Slave: lenh ghi dau tien phai cho het timeout (2 giay)'
foreach ($n in 'S1','S2') { & $n -e "STOP REPLICA IO_THREAD;" }
Start-Sleep 2
$sw.Restart(); M -e "INSERT INTO uet_studentdb.t_semi(ghi_chu) VALUES ('khong co slave xac nhan');"; $tTimeout = $sw.Elapsed.TotalMilliseconds
Write-Host ("Lenh ghi bi giu {0:N0} ms (timeout 2000 ms)" -f $tTimeout) -ForegroundColor Yellow
M -e "SHOW STATUS WHERE Variable_name IN ('Rpl_semi_sync_source_status','Rpl_semi_sync_source_clients','Rpl_semi_sync_source_no_tx');"
Assert ($tTimeout -gt 1500) 'Lenh ghi khong bi giu theo timeout semi-sync'
Snap '6.6b ha xuong async' 'Chup: lenh ghi bi giu ~2000 ms, sau do Rpl_semi_sync_source_status = OFF (Master tu ha xuong bat dong bo de khong tre nua).'
foreach ($n in 'S1','S2') { & $n -e "START REPLICA IO_THREAD;" }
WaitSync 300

# ---- 4) tra ve bat dong bo
foreach ($n in 'S1','S2') { & $n -e "STOP REPLICA IO_THREAD; SET GLOBAL rpl_semi_sync_replica_enabled=0; START REPLICA IO_THREAD;" }
M -e "SET GLOBAL rpl_semi_sync_source_enabled=0;"
WaitSync 300
M -e "DROP TABLE uet_studentdb.t_semi;"
WaitSync 120
