<#
 dong_goi.ps1 - dong goi thu muc de GUI cho nguoi khac (loai bo evidence/backup, mat khau .env, dump cu, file tam).
   powershell -ExecutionPolicy Bypass -File .\dong_goi.ps1
 Ket qua: file .zip nam cung cap voi thu muc du an. Nguoi nhan doc README.md va HUONG_DAN_CHAY.md, tao .env tu .env.example.
#>
param([string]$Out)
$Root = $PSScriptRoot
if (-not $Out) { $Out = Join-Path (Split-Path $Root -Parent) ("uet-replication_goi_{0}.zip" -f (Get-Date -Format 'yyyyMMdd_HHmm')) }
$stage = Join-Path $env:TEMP ('uet-pack-' + [guid]::NewGuid().ToString('N'))
$dst = Join-Path $stage 'uet-replication'
New-Item -ItemType Directory -Force $dst | Out-Null

$xd = @('evidence', 'backup', '__pycache__', '.git', 'old', 'archive')
$xf = @('.env', 'data\synthetic\.env', 'uet_studentdb.sql.synthetic.tmp', '*.bak', '*.csv', 'proxysql.cnf', '*.zip')
robocopy $Root $dst /E /XD @xd /XF @xf /NFL /NDL /NJH /NJS | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy loi ($LASTEXITCODE)" }

foreach ($need in '.env.example', 'docker-compose.yml', 'docker-compose.may-master.yml', 'docker-compose.may-slave.yml', 'docker-compose.mang-gia-lap.yml', 'README.md', 'HUONG_DAN_CHAY.md', 'hai_may.ps1', 'dong_goi.ps1', 'chay_lai_tu_dau.ps1', 'cluster.ps1', 'lib\common.ps1', 'data\uet_studentdb.sql', 'data\README.md', 'data\synthetic\generate_data.py', 'data\synthetic\UET_StudentDB.sql', 'data\synthetic\README.md', 'data\synthetic\requirements.txt', 'data\synthetic\.env.example', 'data\synthetic\ctdt\_base_cntt.txt', 'data\synthetic\ctdt\CN1.txt', 'data\synthetic\ctdt\CN2.txt', 'data\synthetic\ctdt\CN8.txt', 'data\synthetic\ctdt\CN14.txt', 'data\synthetic\ctdt\CN15.txt', 'data\synthetic\ctdt\CN17.txt', 'data\synthetic\ctdt\CN22.txt', 'data\synthetic\ctdt\CN23.txt', 'data\synthetic\ctdt\CN24.txt', 'docs\MO_HINH_DU_LIEU.md') {
  if (-not (Test-Path (Join-Path $dst $need))) { throw "Goi thieu file bat buoc: $need" }
}
if (Test-Path $Out) { Remove-Item $Out -Force }
Compress-Archive -Path $dst -DestinationPath $Out -CompressionLevel Optimal
Remove-Item $stage -Recurse -Force
Write-Host ("Da tao {0} ({1:N1} MB)" -f $Out, ((Get-Item $Out).Length / 1MB)) -ForegroundColor Green
Write-Host 'Khong kem theo: cac file .env (mat khau), evidence, backup, cac thu muc archive, proxysql.cnf (se tu sinh).' -ForegroundColor Yellow
Write-Host 'Dump chuan replication: data\uet_studentdb.sql (0.4/0.6); bo sinh du lieu gia rieng: data\synthetic\.' -ForegroundColor Green
