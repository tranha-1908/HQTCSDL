Write-Stage 'GIAI DOAN 18 - TONG HOP SO LIEU, BIEU DO VA KIEM TRA CUOI'
python .\test\tong_hop.py
Snap '5.5 tong hop' 'Chup bang tong hop (Bang 1 lag, Bang 2 read scale-out). File: evidence\bang_tong_hop.md; bieu do: evidence\charts\*.png (dua vao bao cao).'
foreach ($n in 'S1','S2') { "=== $n ==="; & $n -e "SHOW REPLICA STATUS\G" | Select-String 'Replica_IO_Running|Replica_SQL_Running:|Seconds_Behind|Last_Error:' }
Assert (Same3 'CHECKSUM TABLE uet_studentdb.ketquahoctap, uet_studentdb.lichsudiem;') 'Checksum cuoi cung 3 node khac nhau'
Write-Host 'Checksum cuoi cung 3 node giong nhau.' -ForegroundColor Green
Assert (Test-Path 'data\uet_studentdb.sql') 'Thieu dump chuan data\uet_studentdb.sql'
Assert (-not (Select-String -Path 'data\uet_studentdb.sql' -Pattern 'GTID_PURGED' -Quiet)) 'Dump chuan khong duoc co SET GTID_PURGED'
Get-ChildItem .\evidence -Recurse -File | Select-Object @{n='File';e={$_.FullName.Replace("$Root\",'')}}, Length | Format-Table -AutoSize
Write-Host 'GTID da thuc thi cua 3 node:' -ForegroundColor Yellow
foreach ($c in 'mysql-master','mysql-slave1','mysql-slave2') { '{0,-14} {1}' -f $c, (Gtid $c) }
Assert ((GtidMissing 'mysql-master' 'mysql-slave1') -eq '' -and (GtidMissing 'mysql-master' 'mysql-slave2') -eq '') 'GTID Slave chua bat kip Master'
Assert ((QV 'mysql-master' 'SELECT @@read_only') -eq '0' -and (QV 'mysql-slave1' 'SELECT @@super_read_only') -eq '1' -and (QV 'mysql-slave2' 'SELECT @@super_read_only') -eq '1') 'Topology cuoi cung sai (Master phai ghi duoc, 2 Slave phai super_read_only)'
Write-Host 'XONG. Cong thuc chuan: 0.4*DiemQT + 0.6*DiemThi. ERD: docs\MO_HINH_DU_LIEU.md; so lieu viet muc 5.5: evidence\bang_tong_hop.md.' -ForegroundColor Green
