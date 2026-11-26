Write-Stage 'GIAI DOAN 3 - CAI TRIGGER, INDEX, PROCEDURE LEN MASTER (tu nhan ban sang Slave)'
$svBefore = Val 'SELECT COUNT(*) FROM uet_studentdb.sinhvien;'
RunSqlFile 'sql\02_triggers.sql'  'evidence\4.1_cai_trigger_output.txt' '--table'
Save '4.1_lichsudiem_ddl.txt' (M -e "SHOW CREATE TABLE uet_studentdb.lichsudiem\G" | Out-String) | Out-Null
# Dump chuan co san cac index nay; bo tam truoc khi chay file de phan EXPLAIN "truoc"
# van dung du lieu that nhung khong bi huong loi boi index tu lan chay truoc.
foreach ($ix in @(@{ Table = 'lophocphan'; Name = 'idx_lhp_namhoc_hocky' }, @{ Table = 'khenthuongkyluat'; Name = 'idx_ktkl_mssv_loai' }, @{ Table = 'khenthuongkyluat'; Name = 'idx_ktkl_loai' })) {
  $exists = [int](Val "SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='uet_studentdb' AND TABLE_NAME='$($ix.Table)' AND INDEX_NAME='$($ix.Name)';")
  if ($exists -gt 0) { M -e "DROP INDEX $($ix.Name) ON uet_studentdb.$($ix.Table);" }
}
RunSqlFile 'sql\04_indexes.sql'   'evidence\3.3_indexes_output.txt'     '--table'
RunSqlFile 'sql\05_procedures.sql' 'evidence\4.2_procedures_output.txt' '--table'
Get-Content .\evidence\4.1_cai_trigger_output.txt -Encoding UTF8 | Select-Object -First 15
M -e "DELETE FROM uet_studentdb.sinhvien WHERE MSSV='99999999'; TRUNCATE TABLE uet_studentdb.lichsudiem;"
Assert ((Val 'SELECT COUNT(*) FROM uet_studentdb.sinhvien;') -eq $svBefore) 'So sinh vien thay doi sau khi chay 05_procedures.sql (file co the con du lieu thu)'
WaitSync 300
$ok = [int](Val "SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='uet_studentdb' AND ROUTINE_NAME='sp_cap_nhat_diem_thi' AND ROUTINE_DEFINITION LIKE '%0.4%' AND ROUTINE_DEFINITION LIKE '%0.6%' AND ROUTINE_DEFINITION NOT LIKE '%0.3%' AND ROUTINE_DEFINITION NOT LIKE '%0.7%';")
Assert ($ok -eq 1) 'sp_cap_nhat_diem_thi chua dung cong thuc 0,4/0,6 (kiem tra sql\05_procedures.sql)'
$formulaMismatch = [int](Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);')
Assert ($formulaMismatch -eq 0) 'Du lieu Master chua dung cong thuc 0.4/0.6; chay lai stage 2 truoc khi tao dump chuan'
$indexCount = [int](Val "SELECT COUNT(DISTINCT INDEX_NAME) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='uet_studentdb' AND INDEX_NAME IN ('idx_lhp_namhoc_hocky','idx_ktkl_mssv_loai','idx_ktkl_loai');")
Assert ($indexCount -eq 3) 'Thieu index mo rong; kiem tra sql\04_indexes.sql'
$chk = "SELECT COUNT(*) AS so_trigger FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='uet_studentdb'; SELECT COUNT(*) AS so_ham FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='uet_studentdb' AND ROUTINE_TYPE='FUNCTION'; SELECT COUNT(*) AS so_procedure FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='uet_studentdb' AND ROUTINE_TYPE='PROCEDURE'; SELECT COUNT(*) AS so_index_idx FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='uet_studentdb' AND INDEX_NAME LIKE 'idx%';"
Save '4.x_doi_tuong_3_node.txt' (All3 $chk | Out-String)
Assert (Same3 $chk) 'Trigger/ham/procedure/index khong dong deu tren 3 node'
Snap '3.3 / 4.x' "Chup: (1) so trigger=3, ham=2, procedure=4 giong nhau o 3 node.`n(2) Mo evidence\3.3_indexes_output.txt, chup cac doan EXPLAIN TRUOC va SAU khi tao index (cot key, rows).`n(3) Mo evidence\4.2_procedures_output.txt neu can chup ket qua test trong file 05."

# Xuat dump chuan tu trang thai sach (khong chua du lieu kiem thu), sau do thay the
# file canonical chi khi mysqldump thanh cong va dump hop le.
$tmpDump = 'data\uet_studentdb.sql.tmp'
Remove-Item $tmpDump -Force -ErrorAction SilentlyContinue
cmd /c "docker exec -e MYSQL_PWD=$PW mysql-master mysqldump -uroot --single-transaction --set-gtid-purged=OFF --default-character-set=utf8mb4 --routines --triggers --databases uet_studentdb > $tmpDump"
Assert ($LASTEXITCODE -eq 0) 'mysqldump that bai; khong thay the dump chuan'
$len = (Get-Item $tmpDump).Length
$dumpRows = [int64](Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap;')
Assert ($dumpRows -gt 0) 'Dump moi khong co du lieu KetQuaHocTap'
Assert ($len -gt 10000) 'Dump moi qua nho, kiem tra lai schema va du lieu'
Assert (-not (Select-String -Path $tmpDump -Pattern 'GTID_PURGED' -Quiet)) 'Dump moi co SET GTID_PURGED'
Copy-Item $tmpDump data\uet_studentdb.sql -Force
Remove-Item $tmpDump -Force
Write-Host "Da cap nhat dump chuan data\uet_studentdb.sql: $len bytes" -ForegroundColor Green
Get-Content data\uet_studentdb.sql -TotalCount 5
$dumpHash = (Get-FileHash data\uet_studentdb.sql -Algorithm SHA256).Hash
Save '3.3_dump_chuan.txt' ("File: data\uet_studentdb.sql`nKich thuoc (bytes): $len`nSHA256: $dumpHash`nSo dong ketquahoctap tren Master: $dumpRows`nCong thuc: ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)`nGTID_PURGED: khong co") | Out-Null

