Write-Stage 'GIAI DOAN 2 - KIEM TRA VA CHUAN HOA DU LIEU DIEM (cong thuc 0,4 QT + 0,6 Thi)'
$cnt = "SELECT 'sinhvien' t,COUNT(*) n FROM uet_studentdb.sinhvien UNION ALL SELECT 'lophocphan',COUNT(*) FROM uet_studentdb.lophocphan UNION ALL SELECT 'ketquahoctap',COUNT(*) FROM uet_studentdb.ketquahoctap UNION ALL SELECT 'khenthuongkyluat',COUNT(*) FROM uet_studentdb.khenthuongkyluat;"
Save '3.4_so_dong_3_node_sau_nap.txt' (All3 $cnt | Out-String)
$lech = [int](Val "SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);")
Write-Host "So dong lech cong thuc 0,4/0,6 truoc khi chuan hoa: $lech (ky vong: xap xi so dong diem F cu)" -ForegroundColor Yellow
if ($lech -gt 0) {
  M -e "UPDATE uet_studentdb.ketquahoctap SET DiemTongKet = ROUND(0.4*DiemQT + 0.6*DiemThi, 2) WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi)) > 0.01); SELECT ROW_COUNT() AS so_dong_da_sua;"
}
$hasHistory = [int](Val "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='uet_studentdb' AND table_name='lichsudiem';")
if ($hasHistory -gt 0) { M -e "TRUNCATE TABLE uet_studentdb.lichsudiem;" }
else { Write-Host 'Chua co LichSuDiem trong seed nay; stage 3 se tao bang va trigger.' -ForegroundColor Yellow }
WaitSync 600
$kt = M -e "SELECT COUNT(*) AS lech_cong_thuc_04_06 FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01); SELECT COUNT(*) AS lech_diem_chu FROM uet_studentdb.ketquahoctap WHERE (DiemTongKet<4 AND DiemChu<>'F') OR (DiemChu='F' AND DiemTongKet>=4); SELECT SUM(DiemChu='F') AS so_F, ROUND(100*SUM(DiemChu='F')/COUNT(*),2) AS ty_le_F_pct FROM uet_studentdb.ketquahoctap;" | Out-String
Save '3.4_ra_soat_cong_thuc.txt' $kt | Out-Null
Save '3.4_phan_bo_diem.txt' (M -e "SELECT DiemChu, DiemHe4, MIN(DiemTongKet) AS tu, MAX(DiemTongKet) AS den, COUNT(*) AS so_dong FROM uet_studentdb.ketquahoctap GROUP BY DiemChu, DiemHe4 ORDER BY DiemHe4 DESC;" | Out-String) | Out-Null
Save '3.4_checksum_3_node.txt' (All3 "CHECKSUM TABLE uet_studentdb.ketquahoctap; SELECT COUNT(*) AS so_dong, SUM(DiemChu='F') AS so_F FROM uet_studentdb.ketquahoctap;" | Out-String) | Out-Null
Assert ([int](Val "SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);") -eq 0) 'Van con dong lech cong thuc'
Assert ([int](Val "SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE (DiemTongKet<4 AND DiemChu<>'F') OR (DiemChu='F' AND DiemTongKet>=4);") -eq 0) 'Co dong diem chu sai o ranh gioi F'
Assert (Same3 'CHECKSUM TABLE uet_studentdb.ketquahoctap;') 'Checksum ketquahoctap 3 node khac nhau'
Get-Content .\evidence\3.4_ra_soat_cong_thuc.txt, .\evidence\3.4_phan_bo_diem.txt, .\evidence\3.4_checksum_3_node.txt
if ($hasHistory -gt 0) {
  Save '4.1_lichsudiem_ddl.txt' (M -e "SHOW CREATE TABLE uet_studentdb.lichsudiem\G" | Out-String) | Out-Null
} else {
  Save '4.1_lichsudiem_ddl.txt' 'Seed synthetic chua co bang LichSuDiem; bang duoc tao tai stage 3.' | Out-Null
}
$gradeRows = Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap;'
Snap '3.4' "Chup: so dong 3 node ($gradeRows dong KetQuaHocTap), phan bo diem co F, lech_cong_thuc=0 va lech_diem_chu=0, CHECKSUM 3 node giong nhau.`nThu cong: cap nhat ERD + file DDL cho bang LichSuDiem tu evidence\4.1_lichsudiem_ddl.txt (muc 3.2) va chup ERD moi."

