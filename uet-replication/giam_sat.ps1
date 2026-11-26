<#
 giam_sat.ps1 - theo doi trang thai cum theo thoi gian thuc (khong tao nhieu, chi doc).

   powershell -ExecutionPolicy Bypass -File .\giam_sat.ps1                 # lam moi moi 2 giay, den khi Ctrl+C
   powershell -ExecutionPolicy Bypass -File .\giam_sat.ps1 -Interval 5 -Count 12
#>
param([int]$Interval = 2, [int]$Count = 0)
$Root = $PSScriptRoot
. (Join-Path $Root 'lib\common.ps1')
$ErrorActionPreference = 'Continue'
$nodes = @('mysql-master', 'mysql-slave1', 'mysql-slave2', 'mysql-slave3')
$i = 0
while ($true) {
  $i++
  Clear-Host
  Write-Host ("UET Replication - giam sat   {0}   (Ctrl+C de thoat)" -f (Get-Date -Format 'HH:mm:ss')) -ForegroundColor Cyan
  $rows = @()
  foreach ($n in $nodes) {
    if (-not (IsRunning $n)) { if ($n -ne 'mysql-slave3') { $rows += [pscustomobject]@{ Node = $n; VaiTro = 'DUNG'; IO = '-'; SQL = '-'; TreGiay = '-'; ReadOnly = '-'; SemiSync = '-'; ThieuGTID = '-' } }; continue }
    $ro   = QV $n 'SELECT @@super_read_only'
    $semi = QV $n "SELECT IFNULL((SELECT VARIABLE_VALUE FROM performance_schema.global_status WHERE VARIABLE_NAME='Rpl_semi_sync_source_status'),'-')"
    $rs   = ReplicaStatus $n
    if ($rs.ContainsKey('Replica_IO_Running')) {
      $miss = GtidMissing 'mysql-master' $n
      $rows += [pscustomobject]@{ Node = $n; VaiTro = 'SLAVE'; IO = $rs.Replica_IO_Running; SQL = $rs.Replica_SQL_Running; TreGiay = $rs.Seconds_Behind_Source; ReadOnly = $ro; SemiSync = $semi; ThieuGTID = $(if ($miss) { 'CO' } else { 'khong' }) }
    } else {
      $rows += [pscustomobject]@{ Node = $n; VaiTro = 'MASTER'; IO = '-'; SQL = '-'; TreGiay = '-'; ReadOnly = $ro; SemiSync = $semi; ThieuGTID = '-' }
    }
  }
  $rows | Format-Table -AutoSize
  if (IsRunning 'proxysql') {
    Write-Host 'ProxySQL (hostgroup 10 = ghi, 20 = doc):' -ForegroundColor Cyan
    Admin 'SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id, hostname;'
  }
  if (($Count -gt 0) -and ($i -ge $Count)) { break }
  Start-Sleep -Seconds $Interval
}
