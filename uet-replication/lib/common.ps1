# ============================================================================
# lib\common.ps1 - HAM DUNG CHUNG (dot-source: . .\lib\common.ps1)
# Yeu cau: bien $Root (thu muc goc du an) da duoc dat truoc khi goi.
# Toan bo script dung tieng Viet KHONG DAU de tranh loi ma hoa cua PowerShell 5.1.
# ============================================================================
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
if ($null -eq $NoSnap) { $NoSnap = $false }
$ErrorActionPreference = 'Continue'
Set-Location $Root
chcp 65001 | Out-Null
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = New-Object Text.UTF8Encoding($false)     # UTF-8 KHONG BOM (an toan khi pipe vao docker exec)
$env:PYTHONIOENCODING = 'utf-8'
New-Item -ItemType Directory -Force evidence, evidence\lag, evidence\lag_parallel, evidence\rs, evidence\charts, evidence\old, evidence\hai_may_real, evidence\hai_may_gia_lap, backup | Out-Null

# ---------------------------------------------------------------- DOC .env
$Cfg = @{}
$envFile = Join-Path $Root '.env'
if (-not (Test-Path $envFile)) { throw 'Khong thay file .env. Chay: Copy-Item .env.example .env roi dien cac gia tri trong do (xem HUONG_DAN_CHAY muc 3).' }
Get-Content $envFile -Encoding UTF8 | ForEach-Object {
  if ($_ -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') {
    $v = ($Matches[2] -replace '\s+#.*$', '').Trim().Trim('"').Trim("'")
    $Cfg[$Matches[1]] = $v
  }
}
function CfgGet([string]$k, [string]$default = '') { if ($Cfg.ContainsKey($k) -and $Cfg[$k] -ne '') { return $Cfg[$k] } else { return $default } }
$PW           = CfgGet 'MYSQL_ROOT_PASSWORD'
$ReplPw       = CfgGet 'REPL_PASSWORD'
$MonPw        = CfgGet 'MON_PASSWORD'
$PdtPw        = CfgGet 'PDT_PASSWORD'
$SvPw         = CfgGet 'SV_PASSWORD'
$KhoaPw       = CfgGet 'KHOA_PASSWORD'
$ProxyAdminPw = CfgGet 'PROXY_ADMIN_PASSWORD'
$Db           = CfgGet 'MYSQL_DATABASE' 'uet_studentdb'
$PyExtra      = @((CfgGet 'PY_EXTRA_ARGS') -split '\s+' | Where-Object { $_ })    # tham so tuy chon them cho test\*.py
$PyArgs       = @('--host','127.0.0.1','--master-port',(CfgGet 'MASTER_PORT' '3306'),'--slave1-port',(CfgGet 'SLAVE1_PORT' '3307'),'--slave2-port',(CfgGet 'SLAVE2_PORT' '3308')) + $PyExtra # cong tu .env

foreach ($k in 'MYSQL_ROOT_PASSWORD','REPL_PASSWORD','MON_PASSWORD','PDT_PASSWORD','SV_PASSWORD','KHOA_PASSWORD','PROXY_ADMIN_PASSWORD') {
  if (-not (CfgGet $k)) { throw "File .env thieu gia tri: $k (xem .env.example)" }
  if ((CfgGet $k) -like 'CHANGE_ME_*') { throw "File .env van con mat khau mau cho $k. Hay thay bang mat khau rieng truoc khi chay." }
}
$legacyExamples = @{
  MYSQL_ROOT_PASSWORD = 'Root@12345'; REPL_PASSWORD = 'Repl@12345'; MON_PASSWORD = 'Mon@12345'
  PDT_PASSWORD = 'Pdt@12345'; SV_PASSWORD = 'Sv@12345'; KHOA_PASSWORD = 'Khoa@12345'
  PROXY_ADMIN_PASSWORD = 'Radmin@12345'
}
$legacyKeys = @($legacyExamples.Keys | Where-Object { (CfgGet $_) -eq $legacyExamples[$_] })
if ($legacyKeys.Count -gt 0) {
  Write-Warning ("Mot so tai khoan trong .env van dung gia tri vi du cu: {0}. Khong chia se .env; neu can doi mat khau tren cum da tao, cap nhat ca tai khoan MySQL/ProxySQL va cau hinh truoc khi doi file .env." -f ($legacyKeys -join ', '))
}

# ---------------------------------------------------------------- HAM GOC (giu nguyen tu ban v1)
function M  { docker exec -i -e MYSQL_PWD=$PW mysql-master mysql -uroot --default-character-set=utf8mb4 --table @args }
function S1 { docker exec -i -e MYSQL_PWD=$PW mysql-slave1 mysql -uroot --default-character-set=utf8mb4 --table @args }
function S2 { docker exec -i -e MYSQL_PWD=$PW mysql-slave2 mysql -uroot --default-character-set=utf8mb4 --table @args }
function MQ { docker exec -i -e MYSQL_PWD=$PW mysql-master mysql -uroot --default-character-set=utf8mb4 -N -B @args }
function All3($sql) { foreach ($n in 'M','S1','S2') { "=== $n ==="; & $n -e $sql } }
function Same3($sql) {
  $a = (M -e $sql | Out-String); $b = (S1 -e $sql | Out-String); $c = (S2 -e $sql | Out-String)
  return (($a -ceq $b) -and ($a -ceq $c))
}
function Val($sql) { return ([string](MQ -e $sql)).Trim() }
function Write-Stage($t) { Write-Host ''; Write-Host ('=' * 72) -ForegroundColor Cyan; Write-Host $t -ForegroundColor Cyan; Write-Host ('=' * 72) -ForegroundColor Cyan }
function Save($file, $text) { $text | Out-File -FilePath ".\evidence\$file" -Encoding utf8; $text }
function Assert($ok, $msg) { if (-not $ok) { Write-Host "LOI: $msg" -ForegroundColor Red; throw $msg } }
function WaitSync([int]$timeout = 600) {
  Start-Sleep 2; $t = 0
  while ($t -lt $timeout) {
    $ok = $true
    foreach ($n in 'S1','S2') {
      $s = (& $n -e "SHOW REPLICA STATUS\G") | Out-String
      $r = [regex]::Match($s, 'Read_Source_Log_Pos: (\d+)').Groups[1].Value
      $e = [regex]::Match($s, 'Exec_Source_Log_Pos: (\d+)').Groups[1].Value
      if (($s -notmatch 'Replica_IO_Running: Yes') -or ($s -notmatch 'Replica_SQL_Running: Yes') -or ($s -notmatch 'Seconds_Behind_Source: 0') -or ($r -ne $e)) { $ok = $false }
    }
    if ($ok) { return }
    Start-Sleep 3; $t += 3
  }
  Write-Warning "Slave chua bat kip sau $timeout giay"
}
function RunSqlFile($file, $out, $extra = '') {
  cmd /c "docker exec -i -e MYSQL_PWD=$PW mysql-master mysql -uroot --default-character-set=utf8mb4 $extra uet_studentdb < $file > $out 2>&1"
}
$inv = [Globalization.CultureInfo]::InvariantCulture
function Dec($s) { return [decimal]::Parse(([string]$s).Trim(), $inv) }
function ExpTK($qt, $thi) { return ([math]::Round(([decimal]::Parse('0.4', $inv) * (Dec $qt) + [decimal]::Parse('0.6', $inv) * (Dec $thi)), 2, [MidpointRounding]::AwayFromZero)).ToString('0.00', $inv) }
function Grade($x) {
  $v = Dec $x
  if ($v -ge 9) { 'A+ / 4.00' } elseif ($v -ge 8.5) { 'A / 3.70' } elseif ($v -ge 8) { 'B+ / 3.50' }
  elseif ($v -ge 7) { 'B / 3.00' } elseif ($v -ge 6.5) { 'C+ / 2.50' } elseif ($v -ge 5.5) { 'C / 2.00' }
  elseif ($v -ge 5) { 'D+ / 1.50' } elseif ($v -ge 4) { 'D / 1.00' } else { 'F / 0.00' }
}
$script:statsJob = $null
function StatsStart {
  $script:statsJob = Start-Job -ScriptBlock {
    while ($true) { Get-Date -Format 'HH:mm:ss'; docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}'; Start-Sleep -Milliseconds 500 }
  }
}
function StatsStop($file) {
  if ($script:statsJob) {
    Stop-Job $script:statsJob
    Receive-Job $script:statsJob | Out-File -FilePath $file -Encoding utf8
    Remove-Job $script:statsJob -Force; $script:statsJob = $null
  }
}


# ---------------------------------------------------------------- HAM MOI (v2)
function Snap($id, $noidung) {
  Write-Host ''; Write-Host "################ CHUP ANH [$id] ################" -ForegroundColor Yellow
  Write-Host $noidung -ForegroundColor Yellow
  if (-not $NoSnap) { Read-Host 'Chup xong thi nhan Enter de tiep tuc' | Out-Null }
}
function Pause-Ok([string]$prompt) { if (-not $NoSnap) { Read-Host $prompt | Out-Null } }
function Ask-Line([string]$prompt, [string]$default) {
  if ($NoSnap) { Write-Host "$prompt -> tu dong tra loi: $default" -ForegroundColor DarkGray; return $default }
  return (Read-Host $prompt)
}
function Show-Paged([string]$file) {
  if ($NoSnap) { Get-Content $file -Encoding UTF8 | Out-Host } else { Get-Content $file -Encoding UTF8 | Out-Host -Paging }
}

# Chay SQL tren container bat ky (bang ket qua dang --table) / lay 1 gia tri (-N -B)
function Q([string]$c, [string]$sql) {
  docker exec -i -e MYSQL_PWD=$PW $c mysql -uroot --default-character-set=utf8mb4 --table -e $sql
}
function QV([string]$c, [string]$sql) {
  # Do not call Trim() directly on native-command output: a failed `docker`
  # invocation (or a successful query with no rows) can produce $null. Also
  # preserve stderr long enough to report the real Docker/MySQL error instead
  # of hiding it behind a null-method exception. PowerShell 7 may promote
  # native stderr to an error when callers use ErrorActionPreference=Stop.
  $oldErrorActionPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    $raw = @(docker exec -i -e MYSQL_PWD=$PW $c mysql -uroot --default-character-set=utf8mb4 -N -B -e $sql 2>&1)
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $oldErrorActionPreference
  }
  $text = [string]::Join("`n", @($raw | ForEach-Object { "$_" })).Trim()
  if ($exitCode -ne 0) {
    throw "QV truy van tren '$c' that bai (exit $exitCode): $sql`n$text"
  }
  return $text
}
# Chay SQL voi tai khoan bat ky; tra ve @{Code; Text}. Dung de thu quyen (loi la ket qua mong doi).
function MyAs([string]$container, [string]$user, [string]$pw, [string]$sql, [string]$hostName = '', [int]$port = 3306) {
  $a = @('exec', '-i', '-e', "MYSQL_PWD=$pw", $container, 'mysql', "-u$user", '--default-character-set=utf8mb4', '--table')
  if ($hostName) { $a += @('-h', $hostName, '-P', "$port") }
  $a += @('-e', $sql)
  $out = (& docker @a 2>&1 | ForEach-Object { "$_" } | Out-String)
  return @{ Code = $LASTEXITCODE; Text = $out.Trim() }
}

# Trang thai replica (hashtable: Replica_IO_Running, Seconds_Behind_Source, Last_SQL_Error, ...)
function ReplicaStatus([string]$c) {
  $h = @{}
  $txt = docker exec -i -e MYSQL_PWD=$PW $c mysql -uroot -e 'SHOW REPLICA STATUS\G' 2>$null
  foreach ($l in $txt) { if ($l -match '^\s*([A-Za-z_]+):\s?(.*)$') { $h[$Matches[1]] = $Matches[2].Trim() } }
  return $h
}

# ---- GTID
function Gtid([string]$c) { return (QV $c "SELECT REPLACE(@@global.gtid_executed, CHAR(10), '')") }
function GtidMissing([string]$src, [string]$dst) {          # GTID co o $src ma $dst chua co ('' = dst da bat kip)
  $a = Gtid $src; $b = Gtid $dst
  if (-not $a) { return '' }
  if (-not $b) { return $a }
  return (QV $dst "SELECT REPLACE(GTID_SUBTRACT('$a','$b'), CHAR(10), '')")
}
function GtidEqual([string]$a, [string]$b) { return (((GtidMissing $a $b) -eq '') -and ((GtidMissing $b $a) -eq '')) }
function WaitGtid([string]$src, [string[]]$dst, [int]$timeout = 300) {
  $t = 0
  while ($t -lt $timeout) {
    $ok = $true
    foreach ($d in $dst) { if ((GtidMissing $src $d) -ne '') { $ok = $false } }
    if ($ok) { return $true }
    Start-Sleep 2; $t += 2
  }
  Write-Warning "GTID chua dong deu sau $timeout giay"
  return $false
}
function WaitHealthy([string[]]$names, [int]$timeout = 240) {
  $deadline = (Get-Date).AddSeconds($timeout)
  do {
    Start-Sleep 3
    $bad = @($names | Where-Object { (docker inspect -f '{{.State.Health.Status}}' $_ 2>$null) -ne 'healthy' })
  } until (($bad.Count -eq 0) -or ((Get-Date) -gt $deadline))
  return ($bad.Count -eq 0)
}
function IsRunning([string]$c) {
  # `docker inspect` emits an error for a container that does not exist. In
  # PowerShell 7, native stderr can become a terminating error (especially
  # because callers often set ErrorActionPreference=Stop). Listing running
  # names avoids that noisy/error-prone path and naturally returns false.
  $names = @(docker ps --format '{{.Names}}' 2>$null)
  return ($names -contains $c)
}

# ---- ProxySQL (dung mysql client cua 1 container MySQL dang chay)
function ClientNode { foreach ($n in 'mysql-master','mysql-slave1','mysql-slave2') { if (IsRunning $n) { return $n } } return 'mysql-master' }
function Admin([string]$sql) {
  $c = ClientNode
  docker exec -i -e MYSQL_PWD=$ProxyAdminPw $c mysql -h proxysql -P 6032 -uradmin --table -e $sql
}
function AdminV([string]$sql) {
  $c = ClientNode
  return ([string](docker exec -i -e MYSQL_PWD=$ProxyAdminPw $c mysql -h proxysql -P 6032 -uradmin -N -B -e $sql 2>$null)).Trim()
}
function Px([string]$user, [string]$pw, [string]$sql) {       # chay SQL qua ProxySQL (cong 6033) bang tai khoan ung dung
  return (MyAs (ClientNode) $user $pw $sql 'proxysql' 6033)
}
function ExpectFail($res, [string]$pattern, [string]$msg) {
  Assert (($res.Code -ne 0) -and ($res.Text -match $pattern)) "$msg (mong doi loi khop '$pattern', nhan duoc: $($res.Text))"
  Write-Host ("  -> loi nhu mong doi: " + (($res.Text -split "`n")[0])) -ForegroundColor Green
}


