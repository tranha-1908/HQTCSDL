Write-Stage 'GIAI DOAN 7 - MUC 5.3: TINH TOAN VEN VA DO SAN SANG'
$f = 'Source_Log_File|Read_Source_Log_Pos|Exec_Source_Log_Pos|Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind'
M -e "USE uet_studentdb; DROP TABLE IF EXISTS t_avail; CREATE TABLE t_avail (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(50));"
WaitSync 120
'##### MOC 1: truoc khi dung SQL thread (Slave1)'
S1 -e "SHOW REPLICA STATUS\G" | Select-String $f
S1 -e "STOP REPLICA SQL_THREAD;"
1..5 | ForEach-Object { M -e "INSERT INTO uet_studentdb.t_avail(ghi_chu) VALUES ('khi sql thread dung $_');"; Start-Sleep 1 }
Start-Sleep 2
'##### MOC 2: SQL thread dang dung'
S1 -e "SHOW REPLICA STATUS\G" | Select-String $f
S1 -e "SELECT COUNT(*) AS so_dong_slave1 FROM uet_studentdb.t_avail;"
S2 -e "SELECT COUNT(*) AS so_dong_slave2 FROM uet_studentdb.t_avail;"
M  -e "SELECT COUNT(*) AS so_dong_master FROM uet_studentdb.t_avail;"
Snap '5.3-a moc 1+2' 'Chup MOC 1 va MOC 2: khi dung, Read_Source_Log_Pos TANG con Exec_Source_Log_Pos DUNG YEN, Replica_SQL_Running=No, Slave1 co 0 dong, Slave2 va Master co 5 dong.'
S1 -e "START REPLICA SQL_THREAD;"
WaitSync 120
'##### MOC 3: sau khi bat lai'
S1 -e "SHOW REPLICA STATUS\G" | Select-String $f
S1 -e "SELECT COUNT(*) AS so_dong_slave1 FROM uet_studentdb.t_avail;"
Snap '5.3-a moc 3' 'Chup MOC 3: Exec_Source_Log_Pos = Read_Source_Log_Pos, lag 0, Slave1 bat kip du 5 dong.'

S1 -e "SHOW VARIABLES LIKE '%read_only';"
S1 -e "INSERT INTO uet_studentdb.t_avail(ghi_chu) VALUES ('ghi truc tiep len slave');"
S2 -e "INSERT INTO uet_studentdb.t_avail(ghi_chu) VALUES ('ghi truc tiep len slave');"
Snap '5.3-b super_read_only' 'Chup: read_only=ON, super_read_only=ON va hai loi ERROR 1290 o Slave1, Slave2.'

try {
  docker stop mysql-master
  $w = 0
  do { Start-Sleep 5; $w += 5; $s = (S1 -e "SHOW REPLICA STATUS\G") | Out-String } until (($s -match 'Replica_IO_Running: Connecting') -or ($w -ge 120))
  '##### MASTER DA DUNG'
  S1 -e "SELECT COUNT(*) AS doc_duoc FROM uet_studentdb.t_avail;"
  S1 -e "SHOW REPLICA STATUS\G" | Select-String 'Replica_IO_Running|Replica_SQL_Running:|Last_IO_Error:|Seconds_Behind'
  S1 -e "INSERT INTO uet_studentdb.t_avail(ghi_chu) VALUES ('thu ghi khi master chet');"
  Snap '5.3-c SPOF (Master dung)' 'Chup: Slave van SELECT duoc (5 dong); Replica_IO_Running=Connecting + Last_IO_Error mat ket noi; INSERT vao Slave van loi 1290 => khong con node nao ghi duoc (SPOF).'
} finally {
  docker start mysql-master | Out-Null
}
Start-Sleep 20
WaitSync 300
'##### MASTER DA BAT LAI'
S1 -e "SHOW REPLICA STATUS\G" | Select-String 'Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind'
S2 -e "SHOW REPLICA STATUS\G" | Select-String 'Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind'
M -e "SELECT COUNT(*) AS so_dong_master FROM uet_studentdb.t_avail;"
Snap '5.3-c Master bat lai' 'Chup: 2 Slave tro lai Yes/Yes, lag 0; du lieu khong mat (5 dong).'
M -e "DROP TABLE uet_studentdb.t_avail;"
WaitSync 120
