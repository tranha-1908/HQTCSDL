Write-Stage 'GIAI DOAN 6 - MUC 5.2: TRIGGER VA STORED PROCEDURE TREN CUM'
M -e "TRUNCATE TABLE uet_studentdb.lichsudiem;"   # bo test trigger o giai doan 4 co ghi log, xoa de dem tu 0
WaitSync 120
$row = (MQ -e "SELECT MSSV, MaLHP, DiemQT, DiemThi FROM uet_studentdb.ketquahoctap WHERE DiemChu='B' AND DiemQT IS NOT NULL AND DiemThi IS NOT NULL ORDER BY MSSV, MaLHP LIMIT 1;") -split "`t"
$mssv = $row[0].Trim(); $malhp = $row[1].Trim(); $qt = $row[2].Trim(); $thiCu = $row[3].Trim()
Write-Host "Ban ghi mau: $mssv | $malhp | QT=$qt | Thi goc=$thiCu" -ForegroundColor Yellow
$ct = "SELECT MSSV, MaLHP, DiemQT, DiemThi, DiemTongKet, DiemChu, DiemHe4 FROM uet_studentdb.ketquahoctap WHERE MSSV='$mssv' AND MaLHP='$malhp'; SELECT COUNT(*) AS so_dong_log FROM uet_studentdb.lichsudiem;"
$orig = Val "SELECT DiemThi, DiemTongKet, DiemChu, DiemHe4 FROM uet_studentdb.ketquahoctap WHERE MSSV='$mssv' AND MaLHP='$malhp';"
$tk0 = ExpTK $qt 0; $tk10 = ExpTK $qt 10
Write-Host "KY VONG: Thi=0 -> TongKet $tk0 ($(Grade $tk0)) | Thi=10 -> TongKet $tk10 ($(Grade $tk10)) | Thi goc -> $(ExpTK $qt $thiCu)" -ForegroundColor Yellow
'##### TRUOC KHI CALL'; All3 $ct

$ms = (MQ -e "SHOW MASTER STATUS;") -split "`t"; $binFile = $ms[0].Trim(); $binPos = $ms[1].Trim()
M -e "CALL uet_studentdb.sp_cap_nhat_diem_thi('$mssv', '$malhp', 0);"
WaitSync 120
'##### SAU CALL (Thi=0)'; All3 $ct
M -e "SELECT MaLS, MSSV, MaLHP, DiemThi_Cu, DiemThi_Moi, DiemTongKet_Cu, DiemTongKet_Moi, DiemChu_Cu, DiemChu_Moi, NguoiSua FROM uet_studentdb.lichsudiem ORDER BY MaLS DESC LIMIT 3;"
Snap '5.2.1-a' "Chup: TRUOC va SAU CALL (Thi=0): DiemTongKet=$tk0, DiemChu F, DiemHe4 0.00, so_dong_log tang dung 1 va BANG NHAU o 3 node; dong lichsudiem moi."

Save '5.2_binlog.txt' ((M -e "SHOW BINLOG EVENTS IN '$binFile' FROM $binPos LIMIT 8;" | Out-String) + (M -e "SHOW VARIABLES LIKE 'binlog_format';" | Out-String)) | Out-Null
Get-Content .\evidence\5.2_binlog.txt -Encoding UTF8
S1 -e "SELECT TRIGGER_NAME, EVENT_OBJECT_TABLE, ACTION_TIMING, EVENT_MANIPULATION FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='uet_studentdb' AND EVENT_OBJECT_TABLE='ketquahoctap';"
Snap '5.2.2 binlog' 'Chup: chuoi su kien Gtid, Query(BEGIN), Table_map ketquahoctap, Table_map lichsudiem, Update_rows, Write_rows, Xid COMMIT (khong co lenh CALL), binlog_format=ROW, va Slave1 van CO trigger nhung log khong bi nhan doi.'

M -e "CALL uet_studentdb.sp_cap_nhat_diem_thi('$mssv', '$malhp', 10);"
WaitSync 120
'##### SAU CALL (Thi=10)'; All3 $ct
Snap '5.2.1-b' "Chup: SAU CALL (Thi=10): DiemTongKet=$tk10 ($(Grade $tk10)); so_dong_log = 2, bang nhau o 3 node."

M -e "CALL uet_studentdb.sp_cap_nhat_diem_thi('KHONG_TON_TAI', 'XXX', 5);"
M -e "CALL uet_studentdb.sp_cap_nhat_diem_thi('$mssv', '$malhp', $thiCu);"
WaitSync 120
'##### SAU KHI HOAN LAI DIEM GOC'; All3 $ct
$after = Val "SELECT DiemThi, DiemTongKet, DiemChu, DiemHe4 FROM uet_studentdb.ketquahoctap WHERE MSSV='$mssv' AND MaLHP='$malhp';"
if ($after -ne $orig) { Write-Warning "Diem sau hoan lai [$after] khac diem goc [$orig]" } else { Write-Host 'Da hoan lai dung diem goc.' -ForegroundColor Green }
Snap '5.2.1-c' 'Chup: loi ERROR 1644 (45000) "Khong co ghi ket qua..." va ket qua sau khi hoan lai diem goc (so_dong_log = 3, giong nhau o 3 node).'

# sp_thu_ly_ho_so_tan_sv
$malop = Val 'SELECT MaLop FROM uet_studentdb.lopkhoahoc ORDER BY MaLop LIMIT 1;'
Assert ([int](Val "SELECT COUNT(*) FROM uet_studentdb.sinhvien WHERE MSSV IN ('99990001','99990002') OR CCCD IN ('099999999001','099999999002');") -eq 0) 'MSSV/CCCD thu da ton tai'
$callOk = "CALL uet_studentdb.sp_thu_ly_ho_so_tan_sv('99990001','Nguyen Van Test','2005-01-15','Nam','099999999001','99990001@vnu.edu.vn','0900000001','$malop');"
M -e $callOk
WaitSync 120
All3 "SELECT MSSV, HoTen, NgaySinh, GioiTinh, CCCD, Email, MaLop FROM uet_studentdb.sinhvien WHERE MSSV='99990001';"
M -e $callOk
All3 "SELECT COUNT(*) AS so_dong FROM uet_studentdb.sinhvien WHERE MSSV='99990001';"
M -e "CALL uet_studentdb.sp_thu_ly_ho_so_tan_sv('99990002','Nguyen Van Test2','2005-01-15','Nam','099999999002','99990002@vnu.edu.vn','0900000002','LOP-KHONG-CO');"
Snap '5.2.3 tan SV' 'Chup: CALL thanh cong + sinh vien co o 3 node; goi lan 2 bao ERROR 1062 (so_dong van = 1 o 3 node); lop khong ton tai bao ERROR 1452.'
M -e "DELETE FROM uet_studentdb.sinhvien WHERE MSSV IN ('99990001','99990002');"
WaitSync 120
All3 "SELECT COUNT(*) AS con_lai FROM uet_studentdb.sinhvien WHERE MSSV IN ('99990001','99990002');"

# sp_xuat_bang_diem_hoc_ky (chi doc: chay duoc tren Slave)
$r = (MQ -e "SELECT kq.MSSV, lhp.NamHoc, lhp.HocKy FROM uet_studentdb.ketquahoctap kq JOIN uet_studentdb.lophocphan lhp ON lhp.MaLHP = kq.MaLHP ORDER BY kq.MSSV LIMIT 1;") -split "`t"
$sql = "CALL uet_studentdb.sp_xuat_bang_diem_hoc_ky('$($r[0].Trim())', '$($r[1].Trim())', $($r[2].Trim()));"
$om = M -e $sql | Out-String; $o1 = S1 -e $sql | Out-String; $o2 = S2 -e $sql | Out-String
$om
"Master = Slave1 ? " + ($om -ceq $o1)
"Master = Slave2 ? " + ($om -ceq $o2)
Snap '5.2.4 bang diem' 'Chup: bang diem hoc ky + GPA/CPA va hai dong "Master = Slave1/2 ? True".'

# sp_danh_sach_canh_bao_hoc_vu
$cb = 'CALL uet_studentdb.sp_danh_sach_canh_bao_hoc_vu(2.00, NULL);'
$sw = [Diagnostics.Stopwatch]::StartNew(); $cM = M  -e $cb | Out-String; $tM = $sw.Elapsed.TotalSeconds
$sw.Restart();                              $c1 = S1 -e $cb | Out-String; $t1 = $sw.Elapsed.TotalSeconds
$sw.Restart();                              $c2 = S2 -e $cb | Out-String; $t2 = $sw.Elapsed.TotalSeconds
($cM -split "`r?`n" | Select-Object -First 14) -join "`n"
$res = "So dong ket qua: Master $(($cM -split '\r?\n').Count) | Slave1 $(($c1 -split '\r?\n').Count) | Slave2 $(($c2 -split '\r?\n').Count)`nGiong nhau: M=S1 $($cM -ceq $c1) ; M=S2 $($cM -ceq $c2)`nThoi gian (s): Master {0:N2} | Slave1 {1:N2} | Slave2 {2:N2}" -f $tM, $t1, $t2
Save '5.2_canh_bao_hoc_vu.txt' ((($cM -split "`r?`n" | Select-Object -First 14) -join "`n") + "`n" + $res) | Out-Null
$res
Snap '5.2.5 canh bao' 'Chup: 14 dong dau danh sach canh bao (TinChiChuaDat khac 0), so dong + giong nhau o 3 node + thoi gian chay.'

Save '5.2_so_dong_lichsudiem.txt' ("So dong lichsudiem sau 5.2 (ky vong 3): " + (Val 'SELECT COUNT(*) FROM uet_studentdb.lichsudiem;')) | Out-Null
M -e "TRUNCATE TABLE uet_studentdb.lichsudiem;"
WaitSync 120
