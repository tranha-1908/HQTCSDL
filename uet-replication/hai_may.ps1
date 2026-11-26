<#
 hai_may.ps1 - kiem thu replication tren HAI MAY THAT trong cung mang LAN.
   MAY A (Master)  : docker-compose.may-master.yml     MAY B (Slave) : docker-compose.may-slave.yml
 Ca hai may dung CUNG thu muc du an va CUNG file .env (dien MASTER_HOST_IP = IPv4 cua may A).

   Tren may A:  .\hai_may.ps1 -Role Master            # dung Master, tao user repl, mo firewall, in dia chi IP
   Tren may B:  .\hai_may.ps1 -Role Slave             # dung Slave, tro ve Master o may A (GTID)
   Tren may A:  .\hai_may.ps1 -Role Master -ImportDump  # nap data\uet_studentdb.sql (tu chay sang may B qua mang)
   Tren may B:  .\hai_may.ps1 -Role Test              # chon Real/Gia lap, sau do kiem tra replication va checksum
   Tren may B:  .\hai_may.ps1 -Role Status [-Watch]   # xem trang thai (dung khi tat/bat Master o may A)
   Tren moi may: .\hai_may.ps1 -Role Down             # go container + du lieu cua phien kiem thu

 GIA LAP 2 MAY TREN 1 MAY, CO MANG GIA (Toxiproxy dung giua Slave va Master):
   .\hai_may.ps1 -Role Master                          # "may A"
   .\hai_may.ps1 -Role Mang                            # bat Toxiproxy (cong 3316 -> Master)
   .\hai_may.ps1 -Role Slave -Sim                      # "may B" di qua Toxiproxy
   .\hai_may.ps1 -Role Mang -Latency 100 -Jitter 20    # them tre 100ms (+-20) moi chieu
   .\hai_may.ps1 -Role Mang -Bandwidth 200             # gioi han 200 KB/s (Master -> Slave)
   .\hai_may.ps1 -Role Mang -Cut                       # dut mang;  -Restore de noi lai;  -Clear de bo moi gia lap
   .\hai_may.ps1 -Role Test -Mode Simulated -Tag lat100 # chay khong can menu, luu vao evidence\hai_may_gia_lap
#>
param(
  [Parameter(Mandatory = $true)][ValidateSet('Master', 'Slave', 'Test', 'Status', 'Down', 'Mang')][string]$Role,
  [string]$MasterIP,
  [switch]$ImportDump,
  [switch]$Watch,
  [switch]$Sim,                    # Slave ket noi qua Toxiproxy; Test luu evidence vao thu muc gia lap
  [ValidateSet('Real', 'Simulated')][string]$Mode, # -Role Test: bo qua menu va chon che do truc tiep
  [int]$Latency = -1,              # -Role Mang: tre (ms) moi chieu
  [int]$Jitter = 0,
  [int]$Bandwidth = -1,            # -Role Mang: KB/s theo chieu Master -> Slave
  [switch]$Cut, [switch]$Restore, [switch]$Clear,
  [string]$Tag = 'khong_gia_lap'   # -Role Test: ten hau to file CSV
)
$ErrorActionPreference = 'Stop'
if ($Mode -and $Role -ne 'Test') { throw '-Mode chi dung voi -Role Test; khi tao Slave gia lap hay dung -Role Slave -Sim.' }
$Root = $PSScriptRoot
. (Join-Path $Root 'lib\common.ps1')
$ErrorActionPreference = 'Stop'
$masterPort = [int](CfgGet 'MASTER_PORT' '3306')
if (-not $MasterIP) { $MasterIP = CfgGet 'MASTER_HOST_IP' }
$composeM = 'docker-compose.may-master.yml'
$composeS = 'docker-compose.may-slave.yml'
$slaveC = 'mysql-slave-b'
$evidenceSet = if ($Sim) { 'hai_may_gia_lap' } else { 'hai_may_real' }
$evidenceDir = Join-Path $Root "evidence\$evidenceSet"
New-Item -ItemType Directory -Force $evidenceDir | Out-Null

function Remote([string]$sql, [string[]]$opt = @('--table')) {      # chay SQL tren Master o may A, tu container Slave (may B)
  docker exec -i -e MYSQL_PWD=$PW $slaveC mysql -h $MasterIP -P $masterPort -uroot --default-character-set=utf8mb4 @opt -e $sql
}
function RemoteV([string]$sql) { $ErrorActionPreference = 'Continue'; return ([string](Remote $sql @('-N', '-B') 2>$null)).Trim() }
function Local([string]$sql, [string[]]$opt = @('--table')) {
  docker exec -i -e MYSQL_PWD=$PW $slaveC mysql -uroot --default-character-set=utf8mb4 @opt -e $sql
}
function LocalV([string]$sql) { $ErrorActionPreference = 'Continue'; return ([string](Local $sql @('-N', '-B') 2>$null)).Trim() }
function GtidMissingRemote {      # GTID co o Master (may A) ma Slave (may B) chua co; '' = da bat kip
  $a = (RemoteV "SELECT REPLACE(@@global.gtid_executed, CHAR(10), '')")
  if (-not $a) { return '' }
  return (LocalV ("SELECT REPLACE(GTID_SUBTRACT('" + $a + "', @@global.gtid_executed), CHAR(10), '')"))
}
function Save-HaiMay([string]$file, [string]$text) { $text | Out-File -FilePath (Join-Path $evidenceDir $file) -Encoding utf8 }
$toxiPort = [int](CfgGet 'TOXI_PORT' '3316')
$toxiApi = 'http://localhost:' + (CfgGet 'TOXI_API_PORT' '8474')
$composeT = 'docker-compose.mang-gia-lap.yml'
function Toxi([string]$method, [string]$path, $body = $null) {
  $p = @{ Uri = ($toxiApi + $path); Method = $method; ContentType = 'application/json' }
  if ($null -ne $body) { $p.Body = ($body | ConvertTo-Json -Depth 5 -Compress) }
  return (Invoke-RestMethod @p)
}
function Toxi-Del([string]$name) { try { Toxi 'DELETE' ('/proxies/mysql_master/toxics/' + $name) | Out-Null } catch { } }
function Need-Ip { if (-not $MasterIP) { throw 'Chua co dia chi may A. Dien MASTER_HOST_IP trong .env hoac chay: .\hai_may.ps1 -Role ... -MasterIP 192.168.x.x' } }
function Test-SourceFromSlave([int]$port, [string]$hostName = '') {
  # Kiem tra ket noi tu container Slave, cung duong ma replication se su dung.
  $target = if ($hostName) { $hostName } else { $MasterIP }
  $oldPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $null = docker exec -i -e "MYSQL_PWD=$ReplPw" $slaveC mysql --connect-timeout=5 -h $target -P $port -urepl -N -B -e 'SELECT 1' 2>&1
    $exitCode = $LASTEXITCODE
  } finally { $ErrorActionPreference = $oldPreference }
  return ($exitCode -eq 0)
}

switch ($Role) {

  'Master' {
    if ($ImportDump) {
      Assert (IsRunning 'mysql-master') 'Master chua chay: chay .\hai_may.ps1 -Role Master truoc'
      $dump = Join-Path $Root 'data\uet_studentdb.sql'
      Assert (Test-Path $dump) "Khong thay $dump"
      Assert (-not (Select-String -Path $dump -Pattern 'GTID_PURGED' -Quiet)) 'Dump co SET GTID_PURGED: tao lai bang --set-gtid-purged=OFF'
      Q mysql-master "CREATE DATABASE IF NOT EXISTS $Db CHARACTER SET utf8mb4;"
      docker cp $dump mysql-master:/tmp/uet.sql
      docker exec -e "MYSQL_PWD=$PW" mysql-master sh -c "mysql -uroot --default-character-set=utf8mb4 $Db < /tmp/uet.sql"
      Assert ($LASTEXITCODE -eq 0) 'Nap dump that bai'
      Write-Host 'Nap xong tren may A. May B se tu nhan ban qua mang; chay Test tren may B de doi chieu.' -ForegroundColor Green
      Q mysql-master "SELECT COUNT(*) AS sinhvien FROM $Db.sinhvien; SELECT COUNT(*) AS ketquahoctap FROM $Db.ketquahoctap;"
      return
    }
    docker compose -f $composeM up -d
    Assert (WaitHealthy @('mysql-master') 240) 'Master khong healthy (xem: docker logs mysql-master)'
    Q mysql-master "CREATE USER IF NOT EXISTS 'repl'@'%' IDENTIFIED BY '$ReplPw'; GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%'; FLUSH PRIVILEGES;"
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $ruleName = "UET MySQL $masterPort"
    if ($isAdmin) {
      if (-not (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol TCP -LocalPort $masterPort -Action Allow -Profile Any | Out-Null
      }
      Write-Host "Da mo firewall cong $masterPort (quy tac '$ruleName')." -ForegroundColor Green
    } else {
      Write-Warning "Chua mo firewall (can quyen Administrator). Mo PowerShell bang 'Run as administrator' roi chay lai, hoac chay lenh:`n  New-NetFirewallRule -DisplayName '$ruleName' -Direction Inbound -Protocol TCP -LocalPort $masterPort -Action Allow"
    }
    Write-Host "`nDia chi IPv4 cua may A (chon dia chi cung mang voi may B, thuong dang 192.168.x.x hoac 10.x.x.x):" -ForegroundColor Yellow
    Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.InterfaceAlias -notmatch 'vEthernet|WSL|Loopback|Docker' } |
      ForEach-Object { '  {0,-16} ({1})' -f $_.IPAddress, $_.InterfaceAlias }
    Write-Host "`nBuoc tiep: dien MASTER_HOST_IP vao .env cua may B, roi tren may B chay:  .\hai_may.ps1 -Role Slave" -ForegroundColor Cyan
  }

  'Slave' {
    Need-Ip
    $srcPort = $masterPort
    if ($Sim) {
      Assert (IsRunning 'toxiproxy') 'Chua bat mang gia lap: chay .\hai_may.ps1 -Role Mang truoc (sau -Role Master)'
      $srcPort = $toxiPort
      Write-Host "Che do -Sim: Slave se ket noi qua Toxiproxy ($MasterIP`:$srcPort), khong toi thang Master." -ForegroundColor Yellow
    }
    Write-Host "Kiem tra ket noi toi may A ($MasterIP`:$srcPort)..." -ForegroundColor Cyan
    $tcp = Test-NetConnection -ComputerName $MasterIP -Port $srcPort -WarningAction SilentlyContinue
    Assert $tcp.TcpTestSucceeded "Khong ket noi duoc $MasterIP`:$srcPort. Kiem tra: may A da chay -Role Master chua; firewall cong $masterPort; hai may cung mang; IP dung chua."
    docker compose -f $composeS up -d
    Assert (WaitHealthy @($slaveC) 240) 'Slave khong healthy (xem: docker logs mysql-slave-b)'
    Assert (Test-SourceFromSlave $srcPort) "Windows host ket noi duoc nhung container Slave khong truy cap duoc Master $MasterIP`:$srcPort (hoac REPL_PASSWORD khong dung). Kiem tra Docker Desktop, firewall va .env."
    Q $slaveC @"
STOP REPLICA;
RESET REPLICA ALL;
RESET MASTER;
CHANGE REPLICATION SOURCE TO SOURCE_HOST='$MasterIP', SOURCE_PORT=$srcPort, SOURCE_USER='repl', SOURCE_PASSWORD='$ReplPw', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1;
START REPLICA;
SET PERSIST super_read_only=ON;
SET PERSIST read_only=ON;
"@
    Start-Sleep 4
    Local 'SHOW REPLICA STATUS\G' | Select-String 'Source_Host|Replica_IO_Running:|Replica_SQL_Running:|Seconds_Behind_Source|Last_IO_Error:|Last_SQL_Error:|Auto_Position'
    Write-Host 'Neu IO = Yes va SQL = Yes la thanh cong. Roi tren may A chay: .\hai_may.ps1 -Role Master -ImportDump' -ForegroundColor Green
  }

  'Status' {
    Need-Ip
    do {
      if ($Watch) { Clear-Host }
      Write-Host ("Trang thai Slave (may B) - {0}" -f (Get-Date -Format 'HH:mm:ss')) -ForegroundColor Cyan
      $rs = ReplicaStatus $slaveC
      "IO thread        : {0}" -f $rs.Replica_IO_Running
      "SQL thread       : {0}" -f $rs.Replica_SQL_Running
      "Do tre (giay)    : {0}" -f $rs.Seconds_Behind_Source
      "Loi IO gan nhat  : {0}" -f $rs.Last_IO_Error
      $src = [int]$rs.Source_Port
      $containerCanReach = Test-SourceFromSlave $src ([string]$rs.Source_Host)
      "Container Slave truy cap duoc nguon $($rs.Source_Host):${src}: {0}" -f $containerCanReach
      if ($containerCanReach) { "So giao dich Slave con thieu so voi Master: " + $(if ((GtidMissingRemote)) { 'CO' } else { 'khong' }) }
      if ($Watch) { Start-Sleep 2 }
    } while ($Watch)
  }

  'Test' {
    if ($Sim -and $Mode -eq 'Real') { throw 'Khong the dung dong thoi -Sim va -Mode Real.' }
    if (-not $Mode) {
      if ($Sim) { $Mode = 'Simulated' }
      else {
        do {
          Write-Host "`nChon kieu kiem thu hai may:" -ForegroundColor Cyan
          Write-Host '  1. Real      - hai may Windows, Slave noi thang toi Master'
          Write-Host '  2. Simulated - mot may, Slave noi qua Toxiproxy'
          $choice = (Read-Host 'Nhap 1/2 (hoac R/G)')
          switch -Regex ($choice.Trim()) {
            '^(1|R|r|Real|real)$' { $Mode = 'Real' }
            '^(2|G|g|Simulated|simulated|GiaLap|gialap)$' { $Mode = 'Simulated' }
            default { $Mode = $null; Write-Host 'Lua chon khong hop le, hay nhap 1 hoac 2.' -ForegroundColor Yellow }
          }
        } while (-not $Mode)
      }
    }
    $isSimMode = ($Mode -eq 'Simulated')
    $evidenceSet = if ($isSimMode) { 'hai_may_gia_lap' } else { 'hai_may_real' }
    $evidenceDir = Join-Path $Root "evidence\$evidenceSet"
    New-Item -ItemType Directory -Force $evidenceDir | Out-Null
    Write-Host "Che do chay: $Mode. Evidence: evidence\$evidenceSet" -ForegroundColor Green
    Need-Ip
    $out = @()
    function Log($s) { $script:out += $s; Write-Host $s }
    Write-Host '=== T1. Ket noi va trang thai ===' -ForegroundColor Cyan
    $t = 0
    do {
      $rs = ReplicaStatus $slaveC
      if (($rs.Replica_IO_Running -eq 'Yes') -and ($rs.Replica_SQL_Running -eq 'Yes')) { break }
      Start-Sleep 3; $t += 3
    } while ($t -lt 30)
    if (-not (($rs.Replica_IO_Running -eq 'Yes') -and ($rs.Replica_SQL_Running -eq 'Yes'))) {
      Write-Host '--- CHAN DOAN: trang thai Slave o may B ---' -ForegroundColor Magenta
      "Nguon (Source)    : {0}:{1}" -f $rs.Source_Host, $rs.Source_Port
      "IO thread         : {0}  ({1})" -f $rs.Replica_IO_Running, $rs.Replica_IO_State
      "SQL thread        : {0}" -f $rs.Replica_SQL_Running
      "Loi IO gan nhat   : {0}" -f $rs.Last_IO_Error
      "Loi SQL gan nhat  : {0}" -f $rs.Last_SQL_Error
      if ($rs.Source_Host) {
        $tc = Test-NetConnection -ComputerName $rs.Source_Host -Port ([int]$rs.Source_Port) -WarningAction SilentlyContinue
        "Ket noi TCP toi nguon hien tai: {0}" -f $tc.TcpTestSucceeded
      }
      "IP may A trong .env (MASTER_HOST_IP) : $MasterIP   (neu IP may A da doi, sua .env roi chay lai -Role Slave)"
    }
    Assert (($rs.Replica_IO_Running -eq 'Yes') -and ($rs.Replica_SQL_Running -eq 'Yes')) 'Slave o may B chua Yes/Yes - xem muc CHAN DOAN o tren'
    if ($isSimMode) { Assert ([int]$rs.Source_Port -eq $toxiPort) "Dang chon Simulated nhung Slave khong tro qua Toxiproxy port $toxiPort. Tao lai Slave bang -Role Down, sau do chay -Role Mang va -Role Slave -Sim." }
    else { Assert ([int]$rs.Source_Port -ne $toxiPort) "Slave dang tro qua Toxiproxy port $toxiPort. Hay chon -Mode Simulated (hoac -Sim cu) de luu dung thu muc evidence." }
    Assert (Test-SourceFromSlave ([int]$rs.Source_Port)) 'Container Slave khong ket noi duoc toi Source_Port hien tai. Kiem tra log va firewall.'
    Log "T1 OK: IO=$($rs.Replica_IO_Running) SQL=$($rs.Replica_SQL_Running) lag=$($rs.Seconds_Behind_Source)"
    $okSrc = (RemoteV 'SELECT @@server_id, @@hostname')
    Log "Master (may A) tra loi: $okSrc"

    Write-Host '=== T2. Ghi 1 dong tu may B vao Master (may A), cho no xuat hien o may B ===' -ForegroundColor Cyan
    $null = Remote "CREATE DATABASE IF NOT EXISTS $Db CHARACTER SET utf8mb4; CREATE TABLE IF NOT EXISTS $Db.hai_may (id INT AUTO_INCREMENT PRIMARY KEY, ghi_chu VARCHAR(40), ts TIMESTAMP(3) DEFAULT CURRENT_TIMESTAMP(3)) ENGINE=InnoDB; TRUNCATE TABLE $Db.hai_may;"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $null = Remote "INSERT INTO $Db.hai_may(ghi_chu) VALUES ('t2');"
    do { Start-Sleep -Milliseconds 20 } until (((LocalV "SELECT COUNT(*) FROM $Db.hai_may;") -eq '1') -or ($sw.Elapsed.TotalSeconds -gt 30))
    Assert ($sw.Elapsed.TotalSeconds -le 30) 'Dong ghi o may A khong den may B sau 30 giay'
    Log ("T2 OK: dong ghi o may A xuat hien o may B sau {0:N0} ms (gom ca thoi gian goi lenh)" -f $sw.Elapsed.TotalMilliseconds)

    Write-Host '=== T3. Do tre nhan ban qua mang: N giao dich tu dong xac nhan ===' -ForegroundColor Cyan
    $csv = Join-Path $evidenceDir "lag_hai_may_$Tag.csv"
    Set-Content $csv 'so_giao_dich,lan,giay_ghi_xong,giay_slave_bat_kip,tre_sau_khi_ghi_xong_giay' -Encoding ascii
    foreach ($n in 1000, 3000) {
      foreach ($i in 1..3) {
        $null = Remote "TRUNCATE TABLE $Db.hai_may;"
        Start-Sleep 2
        $sql = ((1..$n | ForEach-Object { "INSERT INTO $Db.hai_may(ghi_chu) VALUES ('n$n-$_');" }) -join "`n")
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $null = $sql | docker exec -i -e MYSQL_PWD=$PW $slaveC mysql -h $MasterIP -P $masterPort -uroot
        Assert ($LASTEXITCODE -eq 0) "Lenh ghi $n giao dich len Master that bai (docker/mysql exit code $LASTEXITCODE)"
        $tWrite = [double]$sw.Elapsed.TotalSeconds
        do { Start-Sleep -Milliseconds 100 } until (([int](LocalV "SELECT COUNT(*) FROM $Db.hai_may;") -ge $n) -or ($sw.Elapsed.TotalSeconds -gt 300))
        $tCatch = [double]$sw.Elapsed.TotalSeconds
        # Dung 0.0 de ep overload double, tranh Math.Max(int,int) lam tron mat lag nho.
        $lag = [math]::Max(0.0, ($tCatch - $tWrite))
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $row = '{0},{1},{2},{3},{4}' -f $n, $i, $tWrite.ToString('0.00', $inv), $tCatch.ToString('0.00', $inv), $lag.ToString('0.00', $inv)
        Add-Content $csv $row -Encoding ascii
        Log ("T3 {0} giao dich, lan {1}: ghi xong sau {2}s, Slave bat kip sau {3}s (tre them {4}s)" -f $n, $i, $tWrite.ToString('0.0', $inv), $tCatch.ToString('0.0', $inv), $lag.ToString('0.0', $inv))
      }
    }

    Write-Host '=== T4. Doi chieu du lieu hai may (checksum + GTID) ===' -ForegroundColor Cyan
    $t = 0; while (((GtidMissingRemote)) -and ($t -lt 120)) { Start-Sleep 2; $t += 2 }
    Assert (-not (GtidMissingRemote)) 'Slave van con GTID thieu sau 120 giay cho bat kip Master'
    $cA = RemoteV "CHECKSUM TABLE $Db.hai_may"
    $cB = LocalV "CHECKSUM TABLE $Db.hai_may"
    Assert ($cA -eq $cB) "Checksum khac nhau: A=[$cA] B=[$cB]"
    Log "T4 OK: checksum hai_may giong nhau o hai may ($cB)"
    if ((RemoteV "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$Db' AND table_name='ketquahoctap'") -eq '1') {
      $kA = RemoteV "CHECKSUM TABLE $Db.ketquahoctap"; $kB = LocalV "CHECKSUM TABLE $Db.ketquahoctap"
      Assert ($kA -eq $kB) "Checksum ketquahoctap khac nhau: A=[$kA] B=[$kB]"
      Log 'T4 OK: checksum ketquahoctap giong nhau o hai may'
    }
    Save-HaiMay "ket_qua_kiem_thu_$Tag.txt" ($out -join "`n")
    Write-Host "`nKet qua luu o evidence\$evidenceSet\ (ket_qua_kiem_thu_$Tag.txt, lag_hai_may_$Tag.csv)." -ForegroundColor Green
    Write-Host 'Kich ban thu cong tiep theo (xem HUONG_DAN_CHAY muc 8): tat Master o may A (docker stop mysql-master), ghi/doc tren B, bat lai, xem B tu bat kip.' -ForegroundColor Yellow
  }

  'Mang' {
    $up = $(if ($MasterIP) { $MasterIP } else { 'host.docker.internal' })
    if (-not (IsRunning 'toxiproxy')) {
      docker compose -f $composeT up -d
      $t = 0; $ready = $false
      while (-not $ready -and $t -lt 30) { try { Toxi 'GET' '/version' | Out-Null; $ready = $true } catch { Start-Sleep 1; $t++ } }
      Assert $ready 'Toxiproxy khong len (xem: docker logs toxiproxy; kiem tra TOXIPROXY_IMAGE trong .env)'
    }
    try { Toxi 'POST' '/proxies' @{ name = 'mysql_master'; listen = '0.0.0.0:3316'; upstream = ($up + ':' + $masterPort); enabled = $true } | Out-Null } catch { }   # da ton tai thi bo qua
    if ($Clear) {
      foreach ($tx in @(Toxi 'GET' '/proxies/mysql_master/toxics')) { Toxi-Del $tx.name }
      Toxi 'POST' '/proxies/mysql_master' @{ enabled = $true } | Out-Null
      Write-Host 'Da bo moi gia lap, mang binh thuong.' -ForegroundColor Green
    }
    if ($Latency -ge 0) {
      foreach ($s in 'downstream', 'upstream') {
        Toxi-Del "lat_$s"
        Toxi 'POST' '/proxies/mysql_master/toxics' @{ name = "lat_$s"; type = 'latency'; stream = $s; toxicity = 1; attributes = @{ latency = $Latency; jitter = $Jitter } } | Out-Null
      }
      Write-Host "Da them tre $Latency ms (+-$Jitter) moi chieu." -ForegroundColor Green
    }
    if ($Bandwidth -ge 0) {
      Toxi-Del 'bw_down'
      Toxi 'POST' '/proxies/mysql_master/toxics' @{ name = 'bw_down'; type = 'bandwidth'; stream = 'downstream'; toxicity = 1; attributes = @{ rate = $Bandwidth } } | Out-Null
      Write-Host "Da gioi han bang thong Master -> Slave: $Bandwidth KB/s." -ForegroundColor Green
    }
    if ($Cut)     { Toxi 'POST' '/proxies/mysql_master' @{ enabled = $false } | Out-Null; Write-Host 'DA DUT MANG giua Slave va Master (ket noi dang co bi ngat).' -ForegroundColor Red }
    if ($Restore) { Toxi 'POST' '/proxies/mysql_master' @{ enabled = $true } | Out-Null;  Write-Host 'Da noi lai mang.' -ForegroundColor Green }
    $st = Toxi 'GET' '/proxies/mysql_master'
    Write-Host ("Trang thai mang gia lap: proxy {0} -> {1}, enabled = {2}" -f $st.listen, $st.upstream, $st.enabled) -ForegroundColor Cyan
    foreach ($tx in @($st.toxics)) { if ($tx) { '  toxic {0,-10} {1,-10} {2,-11} {3}' -f $tx.name, $tx.type, $tx.stream, ($tx.attributes | ConvertTo-Json -Compress) } }
  }

  'Down' {
    foreach ($f in $composeM, $composeS, $composeT) { docker compose -f $f down -v 2>&1 | Out-Null }
    Write-Host 'Da go container va du lieu cua phien kiem thu hai may tren may nay.' -ForegroundColor Green
  }
}
