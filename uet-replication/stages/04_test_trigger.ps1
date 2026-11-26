Write-Stage 'GIAI DOAN 4 - BO TEST TRIGGER (03_test_triggers.sql: khoi 0, A, B, C, D, D2)'
$ckA = Val 'CHECKSUM TABLE uet_studentdb.ketquahoctap;'
RunSqlFile 'sql\03_test_triggers.sql' 'evidence\4.1_test_triggers.txt' '--table --force'
WaitSync 300
$ckB = Val 'CHECKSUM TABLE uet_studentdb.ketquahoctap;'
if ($ckA -ne $ckB) { Write-Warning 'Bo test da thay doi du lieu ketquahoctap (kiem tra file test co tu hoan lai khong).' }
$lech = Val 'SELECT COUNT(*) FROM uet_studentdb.ketquahoctap WHERE DiemQT IS NOT NULL AND DiemThi IS NOT NULL AND (DiemTongKet IS NULL OR ABS(DiemTongKet-(0.4*DiemQT+0.6*DiemThi))>0.01);'
Write-Host "Sau test: lech_cong_thuc = $lech ; checksum truoc/sau: [$ckA] / [$ckB]" -ForegroundColor Yellow
Show-Paged .\evidence\4.1_test_triggers.txt
Snap '4.1' "Chup TUNG KHOI 0, A, B, C, D, D2 (bam Space de lat trang khi xem lai: Get-Content evidence\4.1_test_triggers.txt -Encoding UTF8 | Out-Host -Paging).`nKhoi 0 phai cho lech_cong_thuc = 0. Neu co khoi bao loi bat thuong hoac checksum bi doi, dan ket qua cho minh truoc khi chay tiep."


