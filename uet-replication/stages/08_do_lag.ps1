Write-Stage 'GIAI DOAN 8 - MUC 5.4: DO REPLICATION LAG (insert 1000/3000/5000 va update 3000, moi muc 3 lan)'
Write-Host 'Dong trinh duyet nhieu tab / IDE nang truoc khi do. Giai doan nay mat khoang 15-25 phut.' -ForegroundColor Yellow
Pause-Ok 'San sang thi nhan Enter'
M -e "TRUNCATE TABLE uet_studentdb.lichsudiem;"
WaitSync 300
Get-ChildItem .\lag_*.csv -ErrorAction SilentlyContinue | Move-Item -Destination .\evidence\old -Force
python .\test\lag_test.py --password $PW --mode insert --txn 200 @PyArgs | Out-Null      # chay lam nong, KHONG tinh vao bao cao
Get-ChildItem .\lag_*.csv -ErrorAction SilentlyContinue | Move-Item -Destination .\evidence\old -Force
WaitSync 300

function RunLag($mode, $n, $i) {
  WaitSync 300
  Write-Host ">>> $mode $n - lan $i" -ForegroundColor Cyan
  $stat = ($mode -eq 'insert' -and $n -eq 5000 -and $i -eq 1)
  if ($stat) { StatsStart }
  python .\test\lag_test.py --password $PW --mode $mode --txn $n @PyArgs | Tee-Object -FilePath ".\evidence\lag\${mode}_${n}_lan${i}.txt"
  if ($stat) { StatsStop '.\evidence\5.4_docker_stats_insert5000.txt' }
  Get-ChildItem ".\lag_${mode}_*.csv" -ErrorAction SilentlyContinue | Move-Item -Destination .\evidence\lag\ -Force
  Start-Sleep 15
}
foreach ($i in 1..3) { foreach ($n in 1000, 3000, 5000) { RunLag 'insert' $n $i } }
foreach ($i in 1..3) { RunLag 'update' 3000 $i }
WaitSync 600

$tc = @()
$tc += "bench_lag       : " + (Val 'SELECT COUNT(*) FROM uet_studentdb.bench_lag;') + ' dong (ky vong 27.000 = 3 x (1.000+3.000+5.000))'
$tc += "lichsudiem      : " + (Val 'SELECT COUNT(*) FROM uet_studentdb.lichsudiem;') + ' dong (do 3 lan update 3.000: moi lan sua + khoi phuc, ~18.000)'
$tc += "lech cong thuc  : " + (Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);') + ' (ky vong 0)'
$tc += (All3 'CHECKSUM TABLE uet_studentdb.ketquahoctap, uet_studentdb.lichsudiem, uet_studentdb.bench_lag;' | Out-String)
Save '5.4_toan_ven_sau_do.txt' ($tc -join "`n") | Out-Null
Get-Content .\evidence\5.4_toan_ven_sau_do.txt -Encoding UTF8
Snap '5.4 toan ven' "Chup: so dong bench_lag/lichsudiem, lech_cong_thuc=0, CHECKSUM 3 node giong nhau.`nAnh docker stats: mo evidence\5.4_docker_stats_insert5000.txt, chup dong co CPU cao nhat (hoac chup truc tiep cua so docker stats)."


