Write-Stage 'GIAI DOAN 15 - REPLICATION LAG: DON LUONG (baseline) SO VOI NHAN BAN SONG SONG (4 luong)'
Write-Host 'So sanh A/B ngay trong giai doan nay: insert 5000 va update 3000, moi cau hinh 3 lan. Mat khoang 20-30 phut.' -ForegroundColor Yellow
Pause-Ok 'San sang thi nhan Enter'
$baseW = [int](CfgGet 'BASE_PARALLEL_WORKERS' '0')
M -e "TRUNCATE TABLE uet_studentdb.lichsudiem;"
WaitSync 300
Get-ChildItem .\lag_*.csv -ErrorAction SilentlyContinue | Move-Item -Destination .\evidence\old -Force
Set-Content .\evidence\lag_parallel\thoi_gian_chay.csv 'cau_hinh,che_do,so_giao_dich,lan,tong_giay' -Encoding ascii

function SetWorkers([int]$w) {
  foreach ($n in 'S1','S2') { & $n -e "STOP REPLICA; SET GLOBAL replica_parallel_type='LOGICAL_CLOCK'; SET GLOBAL replica_preserve_commit_order=ON; SET GLOBAL replica_parallel_workers=$w; START REPLICA;" }
  Start-Sleep 5
  WaitSync 300
}
function RunLagCfg($tag, $mode, $n, $i) {
  WaitSync 300
  Write-Host ">>> [$tag] $mode $n - lan $i" -ForegroundColor Cyan
  $sw = [Diagnostics.Stopwatch]::StartNew()
  python .\test\lag_test.py --password $PW --mode $mode --txn $n @PyArgs | Tee-Object -FilePath ".\evidence\lag_parallel\${tag}_${mode}_${n}_lan${i}.txt"
  $sec = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  Get-ChildItem ".\lag_${mode}_*.csv" -ErrorAction SilentlyContinue | ForEach-Object { Move-Item $_.FullName ".\evidence\lag_parallel\${tag}_$($_.Name)" -Force }
  Add-Content .\evidence\lag_parallel\thoi_gian_chay.csv "$tag,$mode,$n,$i,$sec" -Encoding ascii
  Start-Sleep 15
}

foreach ($cfg in @(@{ tag = "base$baseW"; w = $baseW }, @{ tag = 'par4'; w = 4 })) {
  SetWorkers $cfg.w
  Write-Host "===== CAU HINH $($cfg.tag): replica_parallel_workers = $($cfg.w) =====" -ForegroundColor Magenta
  python .\test\lag_test.py --password $PW --mode insert --txn 200 @PyArgs | Out-Null      # lam nong
  Get-ChildItem .\lag_*.csv -ErrorAction SilentlyContinue | Remove-Item -Force
  foreach ($i in 1..3) { RunLagCfg $cfg.tag 'insert' 5000 $i }
  foreach ($i in 1..3) { RunLagCfg $cfg.tag 'update' 3000 $i }
}
SetWorkers $baseW      # tra ve cau hinh co so

$rows = Import-Csv .\evidence\lag_parallel\thoi_gian_chay.csv
$sum = $rows | Group-Object cau_hinh, che_do, so_giao_dich | ForEach-Object {
  $v = $_.Group | ForEach-Object { [double]::Parse($_.tong_giay, $inv) }
  [pscustomobject]@{ nhom = $_.Name; so_lan = $v.Count; trung_binh_giay = [math]::Round(($v | Measure-Object -Average).Average, 1) }
}
$txt = ($sum | Format-Table -AutoSize | Out-String)
Save '6.7_so_sanh_song_song.txt' ("Tong thoi gian moi lan chay (bao gom cho Slave bat kip):`n" + $txt) | Out-Null
$txt
Show-Paged .\evidence\lag_parallel\thoi_gian_chay.csv

Assert ([int](Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);') -eq 0) 'Sau test song song co dong lech cong thuc diem'
WaitSync 600
Assert (Same3 'CHECKSUM TABLE uet_studentdb.ketquahoctap, uet_studentdb.lichsudiem, uet_studentdb.bench_lag;') 'Checksum 3 node khac nhau sau test song song'
Snap '6.7 song song' "Chup: bang trung_binh_giay (base$baseW so voi par4) va checksum 3 node giong nhau. Chi tiet: evidence\lag_parallel\*.txt va *.csv (gui test\tong_hop.py de ve bieu do so sanh - xem HUONG_DAN_CHAY)."


