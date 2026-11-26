Write-Stage 'GIAI DOAN 10 - PHAN QUYEN THEO VAI TRO (phong dao tao / khoa / sinh vien / repl)'
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -Roles
Assert ($LASTEXITCODE -eq 0) 'Tao tai khoan vai tro that bai'
WaitSync 120
Save '6.1_tai_khoan_3_node.txt' (All3 "SELECT user, host, plugin FROM mysql.user WHERE user IN ('repl','proxymon','app_pdt','app_khoa','app_sv') ORDER BY user;" | Out-String) | Out-Null
Assert (Same3 "SELECT user, host, plugin FROM mysql.user WHERE user IN ('repl','proxymon','app_pdt','app_khoa','app_sv') ORDER BY user;") 'Tai khoan khong dong deu tren 3 node'
Get-Content .\evidence\6.1_tai_khoan_3_node.txt
Snap '6.1 tai khoan' 'Chup: 5 tai khoan (repl, proxymon, app_pdt, app_khoa, app_sv) co mat O CA 3 NODE (quyen tu nhan ban qua binlog).'

# ---- Sinh vien: chi doc view + goi procedure, khong doc bang goc, khong ghi
$sv = 'SELECT MSSV, HoTen, MaLop FROM uet_studentdb.v_sinhvien_cong_khai LIMIT 3;'
$r = MyAs 'mysql-slave1' 'app_sv' $SvPw $sv 'mysql-slave1'
Assert ($r.Code -eq 0) "app_sv doc view tren Slave1 that bai: $($r.Text)"
$r.Text
ExpectFail (MyAs 'mysql-slave1' 'app_sv' $SvPw 'SELECT CCCD FROM uet_studentdb.sinhvien LIMIT 1;' 'mysql-slave1') 'ERROR 1142|ERROR 1143' 'app_sv khong duoc doc bang goc sinhvien (co CCCD)'
ExpectFail (MyAs 'mysql-master' 'app_sv' $SvPw "INSERT INTO uet_studentdb.t_khong_ton_tai VALUES (1);" 'mysql-master') 'ERROR 1142|ERROR 1044|ERROR 1146' 'app_sv khong duoc ghi'
$bd = (MQ -e "SELECT kq.MSSV, lhp.NamHoc, lhp.HocKy FROM uet_studentdb.ketquahoctap kq JOIN uet_studentdb.lophocphan lhp ON lhp.MaLHP = kq.MaLHP ORDER BY kq.MSSV LIMIT 1;") -split "`t"
$rb = MyAs 'mysql-slave2' 'app_sv' $SvPw ("CALL uet_studentdb.sp_xuat_bang_diem_hoc_ky('$($bd[0].Trim())', '$($bd[1].Trim())', $($bd[2].Trim()));") 'mysql-slave2'
Write-Host "app_sv goi sp_xuat_bang_diem_hoc_ky tren Slave2 -> ma thoat $($rb.Code)" -ForegroundColor Yellow
($rb.Text -split "`n" | Select-Object -First 8) -join "`n"

# ---- Phong dao tao: DML + procedure duoc, DDL va quan ly user thi khong
$malop = Val 'SELECT MaLop FROM uet_studentdb.lopkhoahoc ORDER BY MaLop LIMIT 1;'
# Don dep fixture neu lan chay truoc bi dung giua chung sau khi tao sinh vien thu.
M -e "DELETE FROM uet_studentdb.sinhvien WHERE MSSV='99990011' OR CCCD='099999999011'; TRUNCATE TABLE uet_studentdb.lichsudiem;"
WaitSync 120
$ok = MyAs 'mysql-master' 'app_pdt' $PdtPw "CALL uet_studentdb.sp_thu_ly_ho_so_tan_sv('99990011','Nguyen Van Quyen','2005-01-15','Nam','099999999011','99990011@vnu.edu.vn','0900000011','$malop');" 'mysql-master'
Assert ($ok.Code -eq 0) "app_pdt goi sp_thu_ly_ho_so_tan_sv that bai: $($ok.Text)"
ExpectFail (MyAs 'mysql-master' 'app_pdt' $PdtPw 'DROP TABLE uet_studentdb.sinhvien;' 'mysql-master') 'ERROR 1142' 'app_pdt khong duoc DROP TABLE'
ExpectFail (MyAs 'mysql-master' 'app_pdt' $PdtPw "CREATE USER 'hacker'@'%' IDENTIFIED BY 'x';" 'mysql-master') 'ERROR 1227' 'app_pdt khong duoc tao user'
# ---- Khoa: chi doc
ExpectFail (MyAs 'mysql-master' 'app_khoa' $KhoaPw "DELETE FROM uet_studentdb.sinhvien WHERE MSSV='99990011';" 'mysql-master') 'ERROR 1142' 'app_khoa chi duoc doc'
# ---- repl: khong doc duoc du lieu
ExpectFail (MyAs 'mysql-master' 'repl' $ReplPw 'SELECT COUNT(*) FROM uet_studentdb.sinhvien;' 'mysql-master') 'ERROR 1142|ERROR 1044' 'repl khong duoc doc du lieu'

WaitSync 120
All3 "SELECT MSSV, HoTen FROM uet_studentdb.sinhvien WHERE MSSV='99990011';"
Snap '6.2 phan quyen' 'Chup: app_sv doc view duoc nhung bi ERROR 1142 khi doc bang goc/ghi; app_pdt goi procedure OK nhung bi ERROR 1142/1227 khi DROP/CREATE USER; app_khoa bi ERROR 1142 khi DELETE; repl bi tu choi SELECT; sinh vien 99990011 co o 3 node.'
M -e "DELETE FROM uet_studentdb.sinhvien WHERE MSSV='99990011'; TRUNCATE TABLE uet_studentdb.lichsudiem;"
WaitSync 120
