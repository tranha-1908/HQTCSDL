Write-Stage 'GIAI DOAN 1 - DUNG LAI CUM (1 Master + 2 Slave + ProxySQL, GTID) VA NAP DU LIEU'
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -Prepare
Assert ($LASTEXITCODE -eq 0) 'cluster.ps1 -Prepare that bai (kiem tra .env)'
docker compose --profile "*" down -v
docker compose up -d
Assert (WaitHealthy @('mysql-master','mysql-slave1','mysql-slave2') 300) 'Container chua healthy sau 5 phut (xem: docker compose logs mysql-master)'
powershell -ExecutionPolicy Bypass -File .\cluster.ps1
Assert ($LASTEXITCODE -eq 0) 'Cau hinh replication that bai'
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -ImportDump
Assert ($LASTEXITCODE -eq 0) 'Nap du lieu that bai'
WaitSync 900
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -CheckOnly

docker version | Out-File .\evidence\env_docker.txt -Encoding utf8
docker info | Select-String 'CPUs|Total Memory' | Out-File .\evidence\env_docker_info.txt -Encoding utf8
$t = @()
$t += (docker compose ps | Out-String)
$t += (All3 "SELECT VERSION() AS version; SHOW VARIABLES WHERE Variable_name IN ('server_id','log_bin','binlog_format','gtid_mode','enforce_gtid_consistency','read_only','super_read_only','replica_parallel_workers','replica_parallel_type','replica_preserve_commit_order');" | Out-String)
foreach ($n in 'S1','S2') { $t += "=== TRANG THAI $n ==="; $t += ((& $n -e "SHOW REPLICA STATUS\G") | Select-String 'Source_Host|Source_Log_File|Read_Source_Log_Pos|Exec_Source_Log_Pos|Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind|Last_IO_Error:|Last_SQL_Error:|Auto_Position|Executed_Gtid_Set' | Out-String) }
Save '2.3_trang_thai_cum.txt' ($t -join "`n") | Out-Null
$t
Assert ((Gtid 'mysql-master') -ne '') 'Master chua bat GTID (gtid_executed rong)'
Assert ((QV 'mysql-slave1' 'SELECT @@super_read_only') -eq '1') 'Slave1 chua super_read_only'
Snap '2.x' "Chup: docker compose ps (3 MySQL + proxysql, healthy), binlog_format=ROW, gtid_mode=ON, super_read_only=ON o 2 Slave, trang thai 2 Slave (Yes/Yes, lag 0, Auto_Position=1).`nFile luu: evidence\2.3_trang_thai_cum.txt, env_docker.txt, env_docker_info.txt"
