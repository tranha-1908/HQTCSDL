Write-Stage 'GIAI DOAN 0 - KIEM TRA TRUOC KHI CHAY'
$null = docker info 2>&1
Assert ($LASTEXITCODE -eq 0) 'Docker Desktop chua chay'
python -c "import pymysql, matplotlib, pandas; print('python + thu vien: OK')"
Assert ($LASTEXITCODE -eq 0) 'Thieu thu vien: pip install -r requirements.txt'
docker compose version | Out-Null
Assert ($LASTEXITCODE -eq 0) 'Can Docker Compose v2 (lenh: docker compose). Cap nhat Docker Desktop.'
$memGiB = [math]::Round([double](docker info --format '{{.MemTotal}}') / 1GB, 1)
Write-Host "Docker dang duoc cap $memGiB GiB RAM (khuyen nghi >= 6 GiB)" -ForegroundColor Yellow
if ($memGiB -lt 6) { Write-Warning 'RAM cap cho Docker thap: tang trong Docker Desktop > Settings > Resources (WSL2: file .wslconfig).' }
$mine = IsRunning 'mysql-master'
foreach ($k in 'MASTER_PORT','SLAVE1_PORT','SLAVE2_PORT','PROXY_PORT','PROXY_ADMIN_PORT') {
  $p = [int](CfgGet $k)
  $busy = @(Get-NetTCPConnection -State Listen -LocalPort $p -ErrorAction SilentlyContinue)
  if (($busy.Count -gt 0) -and (-not $mine)) { Assert $false "Cong $p ($k) dang bi chuong trinh khac su dung (MySQL cai tren Windows?). Doi cong trong .env hoac tat chuong trinh do." }
}
Write-Host 'Cong host: OK' -ForegroundColor Green
foreach ($f in 'cluster.ps1','docker-compose.yml','.env','lib\common.ps1','data\uet_studentdb.sql','data\README.md','docs\MO_HINH_DU_LIEU.md','sql\02_triggers.sql','sql\03_test_triggers.sql','sql\04_indexes.sql','sql\05_procedures.sql','test\lag_test.py','test\read_split_test.py','test\tong_hop.py') {
  Assert (Test-Path $f) "Thieu file: $f"
}

# tao file truy van Q1, Q2 cho read_split_test (UTF-8 khong BOM)
New-Item -ItemType Directory -Force test\files | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$q1 = @'
select sv.MSSV, sv.HoTen, ng.TenNganh, lk.KhoaHoc,
     round(agg.CPA, 2) as CPA, agg.TinChiDat, agg.TinChiNo
from sinhvien sv
join lopkhoahoc        lk on lk.MaLop   = sv.MaLop
join chuongtrinhdaotao ct on ct.MaCTDT  = lk.MaCTDT
join nganh             ng on ng.MaNganh = ct.MaNganh
join (
  select kq.MSSV,
         sum(kq.DiemHe4 * hp.SoTinChi) / sum(hp.SoTinChi) as CPA,
         sum(case when kq.DiemTongKet >= 4.0 then hp.SoTinChi else 0 end) as TinChiDat,
         sum(case when kq.DiemTongKet <  4.0 then hp.SoTinChi else 0 end) as TinChiNo
  from ketquahoctap kq
  join lophocphan lhp on lhp.MaLHP = kq.MaLHP
  join hocphan     hp on hp.MaHP   = lhp.MaHP
  where kq.DiemHe4 is not null
  group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
left join (
  select MSSV, count(*) as SoKyLuat
  from khenthuongkyluat where Loai = 'Ky luat' group by MSSV
) kl on kl.MSSV = sv.MSSV
where agg.CPA >= 3.2
and agg.TinChiNo = 0
and ifnull(kl.SoKyLuat, 0) = 0
order by agg.CPA desc, agg.TinChiDat desc
limit 20
'@
$q2 = @'
select lk.KhoaHoc,
     count(*)                                            as SoSV,
     round(avg(agg.TinChiNo), 1)                         as TB_TinChiNo,
     sum(case when agg.TinChiNo > 0 then 1 else 0 end)   as SoSVCoNo,
     max(agg.TinChiNo)                                   as No_NhieuNhat
from sinhvien sv
join lopkhoahoc lk on lk.MaLop = sv.MaLop
join (
  select kq.MSSV,
         sum(case when kq.DiemTongKet < 4.0 then hp.SoTinChi else 0 end) as TinChiNo
  from ketquahoctap kq
  join lophocphan lhp on lhp.MaLHP = kq.MaLHP
  join hocphan     hp on hp.MaHP   = lhp.MaHP
  group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
group by lk.KhoaHoc
order by TB_TinChiNo desc
'@
[IO.File]::WriteAllText("$Root\test\files\q1.sql", $q1, $utf8)
[IO.File]::WriteAllText("$Root\test\files\q2.sql", $q2, $utf8)

# Cong thuc diem da chot: DiemTongKet = 0.4 * DiemQT + 0.6 * DiemThi.
$triggerSql = Get-Content sql\03_test_triggers.sql -Raw -Encoding UTF8
$procedureSql = Get-Content sql\05_procedures.sql -Raw -Encoding UTF8
Assert ($triggerSql -match '0\.4\s*\*\s*DiemQT\s*\+\s*0\.6\s*\*\s*DiemThi') 'sql\03_test_triggers.sql phai kiem tra cong thuc 0.4*DiemQT + 0.6*DiemThi'
Assert ($procedureSql -match '0\.40\s*\*\s*v_DiemQT\s*\+\s*0\.60\s*\*\s*p_DiemThi') 'sql\05_procedures.sql phai dung cong thuc 0.40*v_DiemQT + 0.60*p_DiemThi'
Write-Host 'Cong thuc diem 0.4/0.6: OK.' -ForegroundColor Green

Get-ChildItem .\lag_*.csv -ErrorAction SilentlyContinue | Move-Item -Destination .\evidence\old -Force
Write-Host 'Giai doan 0 xong.' -ForegroundColor Green
