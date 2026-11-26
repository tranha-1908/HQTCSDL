<#
 chay_lai_tu_dau.ps1 - chay TOAN BO quy trinh (dung cum, nap du lieu, kiem thu 1 Master + 2 Slave) tu dau.

   powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1                 # chay giai doan 0..18, dung de chup anh
   powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -NoSnap         # chay lien tuc, khong cho nhan Enter
   powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -From 11        # chay tiep tu giai doan 11 (cum phai dang chay)
   powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -Only 12,13     # chi chay cac giai doan chi dinh

 Giai doan: 0 kiem tra | 1 dung cum+nap data | 2 chuan hoa diem | 3 trigger/index/procedure | 4 test trigger
            5 DDL/DML/cascade | 6 trigger+procedure tren cum | 7 toan ven+san sang | 8 do lag | 9 read scale-out
            10 phan quyen | 11 ProxySQL | 12 stale read | 13 loi slave/drift | 14 semi-sync | 15 lag song song
            16 failover/failback | 17 backup/PITR/slave3 | 18 tong hop

 LUU Y: stage 1 chay docker compose down -v va xoa volume cua cum chinh truoc khi dung lai.
 Khong chay stage 1 neu can giu du lieu cu; dung -From/-Only cho stage khong pha huy.
#>
param(
  [int]$From = 0,
  [int]$To = 99,
  [int[]]$Only,
  [switch]$NoSnap
)
$Root = $PSScriptRoot
. (Join-Path $Root 'lib\common.ps1')
$ErrorActionPreference = 'Continue'

$stages = [ordered]@{
  0  = '00_kiem_tra.ps1';              1  = '01_dung_cum.ps1';               2  = '02_chuan_hoa_du_lieu.ps1'
  3  = '03_trigger_index_procedure.ps1'; 4 = '04_test_trigger.ps1';           5  = '05_muc51_ddl_dml_cascade.ps1'
  6  = '06_muc52_trigger_procedure.ps1'; 7 = '07_muc53_toan_ven_san_sang.ps1'; 8 = '08_do_lag.ps1'
  9  = '09_read_scale_out.ps1';        10 = '10_phan_quyen.ps1';             11 = '11_proxysql.ps1'
  12 = '12_stale_read.ps1';            13 = '13_loi_slave_drift.ps1';        14 = '14_semisync.ps1'
  15 = '15_lag_song_song.ps1';         16 = '16_failover.ps1';               17 = '17_backup_pitr_slave3.ps1'
  18 = '18_tong_hop.ps1'
}

$logFile = Join-Path $Root ("evidence\TOAN_BO_PHIEN_CHAY_{0}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
Start-Transcript -Path $logFile -Append | Out-Null
try {
  $selected = @($stages.Keys | Where-Object {
    if ($Only -and $Only.Count -gt 0) { $Only -contains $_ } else { ($_ -ge $From) -and ($_ -le $To) }
  })
  if ($selected.Count -gt 0 -and $selected -contains 1) {
    Write-Warning 'Stage 1 xoa toan bo volume cua Compose profiles (*), bao gom du lieu MySQL cua cum chinh va cac container/profile tam. Dam bao da luu du lieu can giu.'
  }
  $stagesNeedCluster = @($selected | Where-Object { $_ -gt 1 })
  if ($stagesNeedCluster.Count -gt 0 -and $selected -notcontains 1) {
    Write-Warning ("Chay rieng stage [{0}] khong tu chay cac stage tien quyet. Kiem tra dung cluster/schema/topology va evidence dau vao theo HUONG_DAN_CHAY.md." -f ($stagesNeedCluster -join ','))
  }
  foreach ($n in $stages.Keys) {
    $run = $false
    if ($Only -and $Only.Count -gt 0) { $run = ($Only -contains $n) } else { $run = (($n -ge $From) -and ($n -le $To)) }
    if (-not $run) { continue }
    $file = Join-Path $Root ('stages\' + $stages[$n])
    if (-not (Test-Path $file)) { throw "Thieu file giai doan: $file" }
    . $file
  }
  Write-Host ''
  Write-Host "HOAN TAT. Nhat ky: $logFile" -ForegroundColor Green
}
finally {
  try { Stop-Transcript | Out-Null } catch { }
}
