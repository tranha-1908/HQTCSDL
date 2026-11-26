Write-Stage 'GIAI DOAN 9 - MUC 5.4: READ SCALE-OUT (6 client va 32 client, moi muc 3 lan)'
$q1 = Get-Content .\test\files\q1.sql -Raw; $q2 = Get-Content .\test\files\q2.sql -Raw
$r1 = @(); $r2 = @()
foreach ($n in 'M','S1','S2') { $r1 += (& $n uet_studentdb -e $q1 | Out-String); $r2 += (& $n uet_studentdb -e $q2 | Out-String) }
$r2[0]
$same1 = ($r1[0] -ceq $r1[1]) -and ($r1[0] -ceq $r1[2])
$same2 = ($r2[0] -ceq $r2[1]) -and ($r2[0] -ceq $r2[2])
Save '5.4_q1_q2_3_node.txt' ("Q1 cho ket qua giong nhau o 3 node: $same1`
Q2 cho ket qua giong nhau o 3 node: $same2`
`
" + $r2[0]) | Out-Null
"Q1 giong nhau 3 node: $same1 ; Q2 giong nhau 3 node: $same2"
Snap '5.4 Q1/Q2' 'Chup ket qua Q2 (cot TB_TinChiNo, SoSVCoNo khac 0) va hai dong "giong nhau o 3 node: True".'

foreach ($q in 'q1','q2') { python .\test\read_split_test.py --password $PW --query-file ".\test\files\$q.sql" --clients 1 --rounds 1 @PyArgs | Out-Null }   # lam nong buffer pool
foreach ($c in 6, 32) {
  foreach ($i in 1..3) {
    foreach ($q in 'q1','q2') {
      Write-Host ">>> $q - $c client - lan $i" -ForegroundColor Cyan
      $stat = ($c -eq 32 -and $i -eq 1)
      if ($stat) { StatsStart }
      python .\test\read_split_test.py --password $PW --query-file ".\test\files\$q.sql" --clients $c --rounds 2 @PyArgs | Tee-Object -FilePath ".\evidence\rs\${q}_c${c}_lan${i}.txt"
      if ($stat) { StatsStop ".\evidence\5.4_docker_stats_${q}_c32.txt" }
    }
  }
}
Snap '5.4 docker stats (32 client)' 'Chup noi dung evidence\5.4_docker_stats_q1_c32.txt: giai doan master_only (CPU Master cao) va slaves_only (CPU 2 Slave cao, Master ~0%).'
