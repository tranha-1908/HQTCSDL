Write-Stage 'GIAI DOAN 17 - SAO LUU, KHOI PHUC TAI THOI DIEM (PITR) VA THEM SLAVE THU 3'
# don dep neu chay lai giai doan nay
docker compose --profile pitr --profile slave3 rm -sf mysql-pitr mysql-slave3 2>&1 | Out-Null
docker volume rm -f uet-replication_pitr-data uet-replication_slave3-data 2>&1 | Out-Null

M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_pitr; CREATE TABLE t_pitr (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(60)) ENGINE=InnoDB; INSERT INTO t_pitr(ghi_chu) VALUES ('truoc backup 1'),('truoc backup 2'),('truoc backup 3'),('truoc backup 4'),('truoc backup 5');"
WaitSync 120

# ---- 1. sao luu day du co GTID_PURGED (dung de dung Slave moi)
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$bk = Join-Path $Root "backup\full_$ts.sql"
cmd /c "docker exec -e MYSQL_PWD=$PW mysql-master mysqldump -uroot --single-transaction --default-character-set=utf8mb4 --routines --triggers --events --set-gtid-purged=ON --databases uet_studentdb > `"$bk`""
Assert ((Get-Item $bk).Length -gt 1000000) 'Ban sao luu qua nho'
$head = (Get-Content $bk -TotalCount 80) -join "`n"
$m = [regex]::Match($head, "GTID_PURGED\s*=\s*(?:/\*![0-9]+ '\+'\*/\s*)?'([^']+)'")
Assert $m.Success 'Khong tim thay GTID_PURGED trong ban sao luu'
$gBackup = ($m.Groups[1].Value -replace '\s', '')
Write-Host "Ban sao luu: $bk ($([math]::Round((Get-Item $bk).Length/1MB,1)) MB)`nGTID tai thoi diem sao luu: $gBackup" -ForegroundColor Yellow

# ---- 2. thay doi sau sao luu, roi tai nan: xoa nham toan bo bang
M -e "INSERT INTO uet_studentdb.t_pitr(ghi_chu) VALUES ('sau backup 1'),('sau backup 2'),('sau backup 3'),('sau backup 4'),('sau backup 5');"
WaitSync 120
$gBefore = Gtid 'mysql-master'
M -e "DELETE FROM uet_studentdb.t_pitr;"
$gAfter = Gtid 'mysql-master'
$accident = QV 'mysql-master' "SELECT REPLACE(GTID_SUBTRACT('$gAfter','$gBefore'), CHAR(10), '')"
Assert ($accident -match '^[0-9a-f\-]{36}:[0-9]+$') "Khong xac dinh duoc GTID cua lenh xoa nham: [$accident]"
WaitSync 120
All3 "SELECT COUNT(*) AS so_dong_t_pitr FROM uet_studentdb.t_pitr;"
Write-Host "GTID cua lenh xoa nham: $accident" -ForegroundColor Yellow
Snap '6.9a tai nan' 'Chup: t_pitr = 0 dong o CA 3 NODE -> nhan ban KHONG phai la sao luu (lenh xoa nham da lan sang Slave). Can ban sao luu + binlog.'

# ---- 3. PITR: nap ban sao luu vao may rieng, phat lai cac giao dich sau sao luu NHUNG DUNG TRUOC lenh xoa nham
docker compose --profile pitr up -d mysql-pitr
Assert (WaitHealthy @('mysql-pitr') 240) 'mysql-pitr khong healthy'
Q mysql-pitr 'RESET MASTER;'     # gtid_executed phai rong truoc khi nap ban sao luu co GTID_PURGED
cmd /c "docker exec -i -e MYSQL_PWD=$PW mysql-pitr mysql -uroot --default-character-set=utf8mb4 < `"$bk`""
Assert ($LASTEXITCODE -eq 0) 'Nap ban sao luu vao mysql-pitr that bai'
# PITR khong can mysqlbinlog (image mysql khong co san): mysql-pitr tam thoi lam replica cua Master,
# GTID auto-position se keo ve moi giao dich SAU ban sao luu, va dung ngay TRUOC lenh xoa nham.
Q mysql-pitr "CHANGE REPLICATION SOURCE TO SOURCE_HOST='mysql-master', SOURCE_PORT=3306, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA UNTIL SQL_BEFORE_GTIDS='$accident';"
$t = 0
do { Start-Sleep 2; $t += 2; $rp = ReplicaStatus 'mysql-pitr' } until (($rp.Replica_SQL_Running -eq 'No') -or ($t -ge 180))
Assert (($rp.Replica_SQL_Running -eq 'No') -and (-not $rp.Last_SQL_Error) -and (-not $rp.Last_IO_Error)) "PITR khong dung dung diem. Loi SQL: [$($rp.Last_SQL_Error)] Loi IO: [$($rp.Last_IO_Error)]"
Q mysql-pitr "STOP REPLICA; RESET REPLICA ALL;"      # ngat khoi Master de may PITR dung yen o thoi diem da chon
Q mysql-pitr "SELECT id, ghi_chu FROM uet_studentdb.t_pitr ORDER BY id;"
Assert ((QV 'mysql-pitr' 'SELECT COUNT(*) FROM uet_studentdb.t_pitr') -eq '10') 'PITR khong khoi phuc du 10 dong (5 truoc + 5 sau backup, tru lenh xoa nham)'
Assert ((QV 'mysql-pitr' 'CHECKSUM TABLE uet_studentdb.ketquahoctap') -eq (QV 'mysql-master' 'CHECKSUM TABLE uet_studentdb.ketquahoctap')) 'ketquahoctap tren may PITR khac Master'
Save '6.9_pitr.txt' ("Ban sao luu: $bk`nGTID tai sao luu: $gBackup`nGTID lenh xoa nham: $accident`nSo dong t_pitr sau PITR: 10 (Master hien: 0)") | Out-Null
Snap '6.9b pitr' 'Chup: mysql-pitr co 10 dong t_pitr (5 truoc + 5 sau backup, KHONG co lenh xoa nham) nho START REPLICA UNTIL SQL_BEFORE_GTIDS, ketquahoctap cung checksum voi Master.'
docker compose --profile pitr rm -sf mysql-pitr | Out-Null
docker volume rm -f uet-replication_pitr-data | Out-Null

# ---- 4. them Slave thu 3 tu chinh ban sao luu (GTID tu bat kip phan con thieu)
docker compose --profile slave3 up -d mysql-slave3
Assert (WaitHealthy @('mysql-slave3') 240) 'mysql-slave3 khong healthy'
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -AddSlave3 -DumpFile $bk
Assert ($LASTEXITCODE -eq 0) 'Them Slave3 that bai'
Assert (WaitGtid 'mysql-master' @('mysql-slave3') 600) 'Slave3 khong bat kip Master'
$cs = @('mysql-master','mysql-slave1','mysql-slave2','mysql-slave3') | ForEach-Object { QV $_ 'CHECKSUM TABLE uet_studentdb.ketquahoctap' }
$cs
Assert (@($cs | Select-Object -Unique).Count -eq 1) 'Checksum ketquahoctap 4 node khac nhau'
foreach ($c in 'mysql-slave1','mysql-slave2','mysql-slave3') { $r = ReplicaStatus $c; "{0,-14} IO={1} SQL={2} lag={3}" -f $c, $r.Replica_IO_Running, $r.Replica_SQL_Running, $r.Seconds_Behind_Source }
Q mysql-slave3 "SELECT @@server_id AS server_id, @@super_read_only AS super_read_only, (SELECT COUNT(*) FROM uet_studentdb.sinhvien) AS so_sinh_vien, (SELECT COUNT(*) FROM uet_studentdb.t_pitr) AS t_pitr;"
Snap '6.9c slave3' 'Chup: Slave3 (server_id 4) Yes/Yes, super_read_only=1, so_sinh_vien bang Master, CHECKSUM ketquahoctap giong nhau o 4 node.'

# ---- 5. don dep: tra cum ve 1 Master + 2 Slave
docker compose --profile slave3 rm -sf mysql-slave3 | Out-Null
docker volume rm -f uet-replication_slave3-data | Out-Null
M -e "DROP TABLE uet_studentdb.t_pitr;"
WaitSync 120
Write-Host "Ban sao luu giu tai: $bk" -ForegroundColor Green
