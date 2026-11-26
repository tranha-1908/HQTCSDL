# Hướng dẫn chạy dự án nhân bản MySQL UET

Đây là hướng dẫn cài đặt, cấu hình, chạy, kiểm tra và xử lý lỗi. README tổng quan dự án nằm tại [README.md](README.md).

## Ai nên dùng hướng dẫn này

| Đối tượng | Việc cần làm | Điểm bắt đầu |
|---|---|---|
| Người chạy toàn bộ đề tài trên một máy | Cài Docker/Python, chuẩn bị `.env`, chạy stage 0–18, giữ transcript và evidence | Mục 1–7 |
| Người chạy replication trên hai máy thật | Máy A chạy Master, máy B chạy Slave; hai máy cùng cấu hình `.env` và nối qua LAN | Mục 8 |
| Người chạy mô phỏng mạng trên một máy | Tạo Master, Toxiproxy và Slave qua Toxiproxy; chọn độ trễ/băng thông/ngắt mạng | Mục 8b |
| Người chỉ xem kết quả hoặc bảo trì dự án | Đọc kiến trúc, quy tắc dữ liệu, giới hạn và danh mục evidence | [README.md](README.md) |

## Sơ đồ sử dụng nhanh

```text
Toàn bộ đề tài:  cài đặt -> .env -> chay_lai_tu_dau.ps1 -> evidence/
Hai máy thật:    A: Master -> B: Slave -> A: ImportDump -> B: chọn Real khi Test
Giả lập:         Master -> Mang -> Slave -Sim -> ImportDump -> chọn Simulated khi Test
```

Trước khi chạy một stage, xác nhận Docker Desktop đang bật và PowerShell đang ở thư mục dự án. Không chạy đồng thời cụm chính và bài hai máy: cả hai dùng tên container như `mysql-master`. Đọc cảnh báo dữ liệu trước các lệnh `down -v`, stage 1, stage 16 hoặc stage 17.

```
            Phòng đào tạo (ghi)        Sinh viên / Khoa (đọc)
                    │                           │
                    └──────────┬────────────────┘
                          ProxySQL  :6033     (tách đọc/ghi tự động)
                  ghi ┌────────┴────────┐ đọc
                      ▼                 ▼
               ┌────────────┐   ┌──────────────┐  ┌──────────────┐
               │mysql-master│──▶│ mysql-slave1 │  │ mysql-slave2 │
               │ server_id 1│──▶│ server_id 2  │  │ server_id 3  │
               └────────────┘   └──────────────┘  └──────────────┘
                 nhân bản bất đồng bộ, binlog ROW, GTID (auto-position)
                 Slave: super_read_only = ON        (+ mysql-slave3 ở giai đoạn 17)
```

## 1\. Yêu cầu

|Thành phần|Yêu cầu|
|-|-|
|Hệ điều hành|Windows 10/11, **PowerShell 5.1** (có sẵn)|
|Docker Desktop|Có `docker compose` (v2), cấp **≥ 6 GiB RAM** (máy gốc: 16 CPU, 7,6 GiB)|
|Python|3.9+ và `pip install -r requirements.txt`|
|MySQL|image `mysql:8.0` (**cần ≥ 8.0.26 và < 8.4**)|
|Ổ đĩa|\~3 GB trống|
|Cổng trống trên máy|3306, 3307, 3308, 3309, 3310, 3316, 6032, 6033, 8474 (chỉ cổng của chế độ đang dùng; đổi trong `.env` nếu bị trùng)|

## 2\. Cấu trúc thư mục

```
uet-replication/
├── README.md                    mô tả dự án và kiến trúc
├── HUONG_DAN_CHAY.md            (file này)
├── .gitignore                   loại .env và cấu hình ProxySQL sinh tự động khỏi Git
├── .env.example                 mẫu cấu hình  → sao chép thành .env
├── docker-compose.yml           cụm 1 Master + 2 Slave + ProxySQL (+ slave3, pitr theo profile)
├── chay_lai_tu_dau.ps1          CHẠY TOÀN BỘ quy trình (giai đoạn 0–18)
├── cluster.ps1                  cấu hình replication, nạp dữ liệu, tạo tài khoản, thêm slave3
├── giam_sat.ps1                 theo dõi trạng thái cụm theo thời gian thực
├── hai_may.ps1                  kiểm thử trên HAI MÁY thật (mục 8)
├── docker-compose.may-master.yml / docker-compose.may-slave.yml   dùng cho hai_may.ps1
├── docker-compose.mang-gia-lap.yml   Toxiproxy: mạng giả lập khi giả lập 2 máy trên 1 máy
├── dong_goi.ps1                 đóng gói thư mục để gửi người khác
├── requirements.txt
├── lib/common.ps1               hàm dùng chung
├── stages/                      mỗi giai đoạn 1 file (00 … 18)
├── sql/                         trigger, index, procedure, truy vấn
├── docs/MO_HINH_DU_LIEU.md      ERD và mô tả khóa/chính sách điểm
├── test/                        lag_test.py, read_split_test.py, tong_hop.py, files\q1.sql, q2.sql
├── data/uet_studentdb.sql       seed đang chọn; ban đầu ≈ 33 MB, 569.601 dòng điểm
├── data/archive/                các dump cũ được lưu khi thay seed synthetic
├── data/README.md               công thức, kiểm chứng và SHA-256 seed gốc
├── data/synthetic/              bộ sinh dữ liệu giả, schema riêng, requirements, hướng dẫn và CTĐT đầu vào
├── proxysql/proxysql.cnf        TỰ SINH từ .env, không sửa tay
├── bao_cao/                     báo cáo nộp và archive các bản trước
├── backup/                      bản sao lưu tạo ở giai đoạn 17
└── evidence/                    BẰNG CHỨNG: kết quả từng giai đoạn, biểu đồ, nhật ký phiên chạy
```

`data\synthetic\` sinh dữ liệu vào database riêng `uet_studentdb_synthetic`, không tham gia các stage replication. Xem mục 9 bên dưới để thiết lập và lưu minh chứng.

## 3\. Cài đặt (làm một lần)

1. Giải nén vào thư mục **không có dấu cách/tiếng Việt** trong đường dẫn, ví dụ `D:\HQTCSDL\uet-replication`.
2. Mở PowerShell tại thư mục đó:

```powershell
   Copy-Item .env.example .env
   notepad .env                       # điền các mục ở bảng dưới
   python -m pip install -r requirements.txt
   ```

3. Nếu PowerShell chặn script: `Set-ExecutionPolicy -Scope Process Bypass` (chỉ hiệu lực trong cửa sổ đó).

### Những mục PHẢI kiểm tra / điền (các giá trị `CHANGE_ME_` hoặc ghi chú `DIEN` trong `.env.example`)

|Mục|Ở đâu|Cách điền|
|-|-|-|
|Mật khẩu (7 mật khẩu)|`.env`|Thay toàn bộ giá trị mẫu bằng mật khẩu riêng, duy nhất, ít nhất 12 ký tự. Không dùng dấu cách, nháy, `#`, `$`, `%`, `^`, `&`, dấu pipe, `<`, `>`. Không dùng lại mật khẩu mẫu trong `.env.example`.|
|`MYSQL_IMAGE`|`.env`|Giữ `mysql:8.0`, hoặc xem bản bạn từng dùng: `docker exec mysql-master mysql -V`. Cần ≥ 8.0.26 và < 8.4.|
|`PROXYSQL_IMAGE`|`.env`|Giữ `proxysql/proxysql:2.6.2`. Nếu `docker compose pull` báo không có tag đó thì đổi sang tag 2.x khác trên Docker Hub.|
|Cổng `MASTER_PORT`, `SLAVE1_PORT`, `SLAVE2_PORT`|`.env`|Cổng publish lên máy host; các stage tự truyền đúng host/cổng này cho bài đo Python. Mặc định lần lượt là 3306/3307/3308.|
|`PY_EXTRA_ARGS`|`.env`|Để trống theo mặc định. Chỉ dùng khi cần truyền thêm tùy chọn cho hai bài đo Python; host và cổng đã được nạp tự động từ `.env`.|
|`BASE_PARALLEL_WORKERS`|`.env`|`0` = Slave áp dụng đơn luồng (baseline). Nếu số liệu bản cũ của bạn chạy MySQL ≥ 8.0.27 mặc định thì thực ra là `4`; đặt `4` nếu muốn giữ đúng điều kiện cũ.|
|`INNODB_BUFFER_POOL_SIZE` và tham số hiệu năng khác|`.env`, `docker-compose.yml`|Nếu `docker-compose.yml` cũ của bạn có chỉnh (ví dụ `innodb_flush_log_at_trx_commit`, `sync_binlog`, `max_connections`) hãy chép sang `MYSQLD_ARGS` trong `docker-compose.yml` để kết quả đo lag/read scale-out tương đương bản cũ.|
|`data\uet_studentdb.sql`|thư mục `data`|Đây là **dump chuẩn duy nhất** của dự án. Điểm dùng công thức `DiemTongKet = ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)`; dump không có `SET GTID_PURGED`. Không cần chọn hay đổi tên dump khác. Stage 3 tự tạo lại dump chuẩn sau khi cài trigger, index và procedure. Kiểm tra hash bằng `Get-FileHash .\data\uet_studentdb.sql -Algorithm SHA256`.|
|Dùng khi chạy 2 máy: `MASTER_HOST_IP`|`.env`|IPv4 của máy A (mục 8).|
|`MON_PASSWORD`, `PDT_PASSWORD`, `SV_PASSWORD`, `KHOA_PASSWORD`, `PROXY_ADMIN_PASSWORD`|`.env`|Tài khoản monitor, ứng dụng phòng đào tạo, sinh viên/khoa và quản trị ProxySQL. Dùng cùng file `.env` trên hai máy thật.|
|`SLAVE3_PORT`, `PITR_PORT`|`.env`|Cổng publish dành cho stage 17 (mặc định 3309 và 3310).|
|`TZ`, `MYSQL_DATABASE`|`.env`|Múi giờ và tên database; nên giữ mặc định để khớp script và evidence.|
|`TOXIPROXY_IMAGE`, `TOXI_PORT`, `TOXI_API_PORT`|`.env`|Chỉ dùng ở bài giả lập; mặc định cổng proxy 3316 và API 8474.|

> `docker-compose.yml` ở bản này **thay thế** bản cũ. Nếu bản cũ của bạn có cấu hình riêng (cổng, volume, tham số mysqld) hãy so sánh và chuyển sang.

Các chuỗi `CHANGE_ME_` là placeholder và script sẽ dừng nếu còn trong `.env`. Nếu thấy cảnh báo mật khẩu mẫu cũ, không chia sẻ `.env` hoặc mở MySQL ra Internet. Trên volume đã khởi tạo, chỉ sửa `.env` không đổi mật khẩu đang dùng bên trong MySQL/ProxySQL; cần cập nhật tài khoản ở các dịch vụ và cấu hình ProxySQL đồng bộ trước khi thay đổi file.

### Kiểm tra phiên bản và tài nguyên trước khi chạy

Mở PowerShell mới ở thư mục dự án và chạy:

```powershell
$PSVersionTable.PSVersion
docker version
docker compose version
docker context show
docker info --format 'Docker RAM: {{.MemTotal}} bytes; OS: {{.OperatingSystem}}'
python --version
py -0p
python -m pip --version
python -m pip show pymysql cryptography matplotlib pandas
```

Yêu cầu: Docker Desktop đang chạy Linux containers, Compose v2, MySQL 8.0.26 đến dưới 8.4 khi image đã được tải, PowerShell 5.1 trở lên và Python 3.9 trở lên cho bài đo. Kiểm tra MySQL image sau khi cụm đã chạy bằng `docker exec mysql-master mysql -V`; xem image tag bằng `docker inspect mysql-master --format '{{.Config.Image}}'`. Kiểm tra cổng trước khi dựng cụm:

```powershell
Get-NetTCPConnection -State Listen | Where-Object LocalPort -In 3306,3307,3308,3309,3310,6032,6033,8474
```

Nếu một cổng cần dùng đã có tiến trình lắng nghe, đổi cổng host tương ứng trong `.env` trước khi khởi chạy. Cấp ít nhất 6 GiB RAM cho Docker Desktop; stage đo hiệu năng cần thêm thời gian và tài nguyên. Không so sánh thời gian chạy giữa máy có cấu hình khác nhau mà không ghi lại CPU/RAM/image.

### Môi trường Python đề xuất

Python không cần cho hai máy thật hoặc giả lập. Với chạy stage 0–18, có thể cô lập thư viện trong virtual environment:

```powershell
py -3.11 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
python -m pip list
```

Nếu PowerShell chặn activate, chạy `Set-ExecutionPolicy -Scope Process Bypass` trong cửa sổ hiện tại rồi activate lại. Nếu máy không có launcher `py`, tạo môi trường bằng `python -m venv .venv`. Thư viện hiện không khóa phiên bản trong `requirements.txt`; khi cần tái lập môi trường lâu dài, ghi lại đầu ra `python --version` và `python -m pip freeze`.

## 4\. Chạy toàn bộ

```powershell
# Lần đầu: nên chạy từng đoạn để dễ bắt lỗi
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -To 4        # dựng cụm, nạp dữ liệu, trigger/index/procedure
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -From 5 -To 9  # kiểm thử gốc + đo lag + read scale-out (lâu)
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -From 10      # phần mở rộng + tổng hợp

# Hoặc một lệnh duy nhất, chạy liền không dừng chụp ảnh:
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -NoSnap
```

|Tham số|Ý nghĩa|
|-|-|
|`-From n` / `-To m`|Chạy từ giai đoạn n đến m. Khi dùng `-From` lớn hơn 1, cụm phải đang chạy.|
|`-Only 12,13`|Chỉ chạy các giai đoạn liệt kê.|
|`-NoSnap`|Không chờ nhấn Enter ở các điểm “CHỤP ẢNH”.|

**Giai đoạn 1 xoá toàn bộ cụm và dữ liệu cũ** (`docker compose down -v`) rồi dựng lại. Thời gian chạy toàn bộ: khoảng **1,5–2 giờ** (giai đoạn 8, 9, 15 chiếm phần lớn).

Chạy từ stage 1 sẽ xóa volume database của cụm chính rồi tạo lại. Chỉ chạy `-To 4` hoặc `-NoSnap` khi đã chấp nhận bắt đầu lại dữ liệu. Nếu chỉ muốn đọc/kiểm tra cụm hiện có, dùng `cluster.ps1 -CheckOnly`, `giam_sat.ps1` hoặc các lệnh Docker ở mục 5; không cần chạy stage 1.

Mỗi phiên chạy ghi nhật ký đầy đủ vào `evidence\TOAN_BO_PHIEN_CHAY_<ngày giờ>.txt`. **Khi có lỗi, gửi file này (và dòng lỗi) để được hỗ trợ.**

### Các giai đoạn

|#|Nội dung|Bằng chứng chính (thư mục `evidence`)|
|-|-|-|
|0|Kiểm tra Docker, Python, cổng, file cần thiết|–|
|1|Dựng cụm, cấu hình replication GTID, nạp dữ liệu, đối chiếu 3 node|`2.3_*`|
|2|Chuẩn hoá điểm theo công thức 0,4·QT + 0,6·Thi|`3.4_*`|
|3|Cài trigger, index, procedure; tạo mới `data\uet_studentdb.sql` chuẩn (không GTID_PURGED)|`4.1_*`, `4.2_*`, `3.3_*`, `3.3_dump_chuan.txt`, dump chuẩn|
|4|Kiểm thử trigger|`4.1_test_triggers.txt`|
|5|**5.1** DDL/DML/cascade đồng bộ sang Slave|`5.1_transcript.txt`|
|6|**5.2** Trigger/procedure trên cụm, binlog ROW|`5.2_*`|
|7|**5.3** Toàn vẹn dữ liệu, `super_read_only`, SPOF khi Master dừng|–|
|8|**5.4** Đo replication lag (insert 1000/3000/5000, update 3000)|`lag\*.csv`, `charts\*`|
|9|Read scale-out: 1 node so với 3 node, 6 và 32 client|`rs\*`, `charts\*`|
|10|**Phân quyền**: `app_pdt`, `app_khoa`, `app_sv`, `repl`; view ẩn CCCD|`6.1_*`|
|11|**ProxySQL**: tách đọc/ghi, Slave chết vẫn đọc được|`6.3_*`|
|12|**Stale read** và cách khắc phục bằng `WAIT_FOR_EXECUTED_GTID_SET`|–|
|13|**Sự cố Slave**: dừng rồi tự bắt kịp; ghi lệch → lỗi 1062, GTID lạ (errant) và cách sửa|`6.5_gtid_la.txt`|
|14|**Semi-sync** so với bất đồng bộ; tự hạ khi hết timeout|`6.6_semisync_do_tre.txt`|
|15|**Lag với nhân bản song song** (baseline so với 4 luồng)|`6.7_so_sanh_song_song.txt`, `lag_parallel\`|
|16|**Failover/failback** thủ công bằng GTID, có ProxySQL|`6.8_failover.txt`|
|17|**Sao lưu, PITR, thêm Slave thứ 3**|`6.9_pitr.txt`, `backup\`|
|18|Tổng hợp số liệu, biểu đồ, kiểm tra topology cuối|`bang_tong_hop.md`, `charts\`|

Các bước “CHỤP ẢNH” hiện hướng dẫn ngay trên màn hình cần chụp gì cho báo cáo.
Sơ đồ ERD và ghi chú khóa nằm trong [`docs/MO_HINH_DU_LIEU.md`](docs/MO_HINH_DU_LIEU.md); DDL bảng lịch sử ở `sql\02_triggers.sql`, kết quả `SHOW CREATE TABLE` ở `evidence\4.1_lichsudiem_ddl.txt`.

### Phụ thuộc stage và quy tắc chạy lại

Bộ điều phối **không tự chạy stage tiên quyết**. `-Only` chạy đúng các số đã nêu; `-From` chạy một đoạn liên tiếp, không tự quay lại stage 0 hoặc stage 1. Vì vậy hãy dùng bảng sau để chọn điểm bắt đầu. “Cụm sạch” nghĩa là Master/Slave1/Slave2 đang chạy, IO/SQL replication là Yes/Yes, Master ghi được, hai Slave `super_read_only=1`, và schema/trigger cần thiết đã được tạo.

| Stage | Điều kiện tiên quyết thực tế | Chạy lại từ đâu / lưu ý trạng thái |
|---:|---|---|
| 0 | Docker Desktop, Python và file cấu hình có sẵn; không cần cụm | Chạy `-Only 0` để kiểm tra prereq/tạo lại `test\files\q1.sql`, `q2.sql`. Không thay đổi DB. |
| 1 | Stage 0 nên qua trước; `.env` và dump seed hợp lệ | Chạy `-Only 1` để dựng lại từ đầu. **Xóa volume toàn bộ Compose profiles** (`down -v`), rồi nạp lại `data\uet_studentdb.sql`. Đây là recovery chuẩn nếu topology/replication bị hỏng. |
| 2 | Stage 1; dữ liệu đã nạp, cụm khỏe | Chạy `-From 2 -To 18 -NoSnap` nếu cần kết quả downstream nhất quán. Sửa điểm và xóa các dòng `LichSuDiem` hiện có; nếu chỉ chạy `-Only 2`, các bằng chứng stage 3+ trở nên cũ. |
| 3 | Stage 2; schema chính có dữ liệu | Cài trigger/index/procedure và **ghi đè** seed `data\uet_studentdb.sql` bằng dump trạng thái hiện tại. Sau khi sửa/thay seed, chạy `-Only 1` rồi `-From 2 -To 18 -NoSnap`. Sau khi chạy lại 3, chạy lại các stage downstream cần cập nhật. |
| 4 | Stage 3; trigger đã cài; cụm đồng bộ | `-Only 4`. Test giờ hoàn nguyên điểm gốc; stage dọn `LichSuDiem` ở stage sau khi cần. |
| 5 | Stage 1; cụm khỏe và có quyền root | `-Only 5`; bảng thử được drop trước khi dựng lại và dọn khi thành công. Nếu bị ngắt giữa chừng, stage tự drop/recreate ở lượt sau. |
| 6 | Stage 3; có bản ghi điểm B phù hợp. Stage 4 được khuyến nghị | `-Only 6`; xóa fixture sinh viên thử ở đầu và cuối, xóa history khi chạy. Nếu SQL dừng giữa thao tác điểm, chạy stage 6 lại; nếu topology đã lệch thì stage 1. |
| 7 | Stage 1; replication khỏe | `-Only 7`; cần hoàn tất để khởi động lại Master và đồng bộ. Nếu bị ngắt khi Master dừng, khởi động `docker start mysql-master`; nếu trạng thái replication/role không rõ, chạy stage 1. |
| 8 | Stage 3; Master ghi được; 2 Slave Yes/Yes; Python dependencies | `-Only 8`; đo lâu, dọn history đầu vào và chuyển CSV cũ từ thư mục gốc sang `evidence\old`; tạo/ghi dữ liệu benchmark. Chạy lại sẽ thay bằng chứng lag hiện hành. |
| 9 | Stage 0 đã sinh q1/q2; Stage 1 và dữ liệu; cụm khỏe; Python dependencies | `-Only 9`; đo read scale-out, chạy lại để cập nhật `evidence\rs*`. |
| 10 | Stage 3 (procedure, view, role schema); cụm khỏe | `-Only 10`; fixture `99990011` được xóa trước khi tạo và ở cuối. Tài khoản/quyền được thiết lập lại qua `cluster.ps1 -Roles`. |
| 11 | Stage 10; ProxySQL đang chạy; Master `read_only=0`, Slave1/2 `read_only=1`; ba node online | `-Only 11`; cấu hình rules/users/servers và chạy kiểm tra ghi/đọc. Cần hoàn tất để stage 16 có cấu hình ProxySQL. |
| 12 | Stage 1; replication khỏe, không có lag giả cũ | `-Only 12`; stage phải hoàn tất để đặt `SOURCE_DELAY=0` lại và xóa bảng thử. Nếu bị ngắt, khôi phục ngay bằng `mysql-slave1`: `STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_DELAY=0; START REPLICA;`, rồi đợi Yes/Yes và bắt kịp. |
| 13 | Cụm khỏe; Stage 12 hoàn tất, delay Slave1 = 0 | `-Only 13`; stage dừng Slave2 và cố ý tạo drift/GTID lạ trên Slave1 rồi sửa. Nếu bị ngắt trước phần sửa xong, topology có thể không an toàn để tiếp tục: chạy Stage 1 để dựng sạch. |
| 14 | Stage 1; plugin semi-sync có trong image/config; replication khỏe | `-Only 14`; dừng/bật IO thread và đổi cấu hình semi-sync tạm thời. Nếu bị ngắt trước khôi phục, ưu tiên Stage 1 để trả cụm về cấu hình chuẩn. |
| 15 | Stage 3; benchmark schema; replication khỏe; Python dependencies | `-Only 15`; chạy lag test nhiều lượt, thay nội dung `evidence\lag_parallel\thoi_gian_chay.csv`, và đặt workers về `BASE_PARALLEL_WORKERS` khi hoàn tất. Nếu bị ngắt, chạy lại 15 hoặc Stage 1 nếu replica không chạy. |
| 16 | Stage 11; ProxySQL khỏe; topology ban đầu Master/2 Slave đúng; replication khỏe | `-Only 16`; stage tự failover rồi failback. Chỉ xem là ổn định khi kết thúc đã trả vai trò gốc. Nếu bị ngắt ở giữa failover, chạy Stage 1; không chạy tiếp stage 11/18 trên topology không rõ. |
| 17 | Cụm khỏe ở vai trò gốc; đủ dung lượng cho backup/PITR | `-Only 17`; tạo backup mới có timestamp, dọn container/volume PITR và Slave3 tạm ở đầu/cuối. Nếu bị ngắt, có thể chạy lại 17; nếu replication/topology bị ảnh hưởng, Stage 1. Backup trong `backup\` được giữ lại. |
| 18 | Stage 8 và 9 đã hoàn tất với bằng chứng hiện tại; cụm khỏe và role cuối đúng | `-Only 18`; tổng hợp CSV/evidence đang có, không chạy lại thí nghiệm. Chạy lại sau khi cập nhật 8/9 để làm mới báo cáo và kiểm tra cuối. |

#### Lệnh thường dùng để chạy lại

```powershell
# Kiểm tra nhanh prereq, không đụng database
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -Only 0

# Chạy một stage sau khi đã xác nhận đủ điều kiện tiên quyết ở bảng trên
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -Only 9 -NoSnap

# Chạy liên tục một suffix; stage 1/2/3 không tự được gọi nếu From bắt đầu sau đó
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -From 8 -To 18 -NoSnap

# Dựng lại toàn bộ cụm từ dump seed đang chọn, sau đó chạy toàn bộ thí nghiệm
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -NoSnap

# Chỉ dựng lại cụm (xóa volume), sau đó tiếp tục từ xử lý dữ liệu
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -Only 1 -NoSnap
powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -From 2 -To 18 -NoSnap
```

Stage 1 là thao tác phá hủy dữ liệu cụm: nó gọi `docker compose --profile "*" down -v`, xóa volume, gồm cả dữ liệu MySQL và profile phụ đang gắn với Compose. Chỉ dùng lệnh dựng lại khi chấp nhận xóa DB hiện tại; lưu backup/evidence cần giữ trước. Không cần chạy `down -v` riêng trước Stage 1. Nếu chỉ cần dừng cụm mà giữ volume, dùng `docker compose down` (không có `-v`), rồi bật lại bằng `docker compose up -d`.

Stage 3 cập nhật dump canonical; Stage 1 luôn import đúng dump hiện nằm ở `data\uet_studentdb.sql`. Bởi vậy muốn chạy lại từ bộ seed cũ sau khi Stage 3 đã sinh dump mới, cần khôi phục seed cũ từ `data\archive\` trước khi chạy Stage 1. Nếu stage chạy xong một nửa hoặc gặp lỗi, đừng giả định các lệnh dọn cuối đã chạy: xem transcript mới nhất, trạng thái Docker và `SHOW REPLICA STATUS\G`. Các stage 7, 12–14, 16 có thay đổi trạng thái replication/role; nếu không chắc trạng thái hoặc cleanup bị bỏ qua thì dùng Stage 1.

Khi chạy `-Only` hoặc một suffix bỏ qua stage 1, bộ điều phối sẽ cảnh báo rằng stage tiên quyết không được tự chạy. Cảnh báo không chặn chạy; người vận hành chịu trách nhiệm xác nhận dependency, cấu hình và evidence đầu vào trước khi tiếp tục.

## 5\. Lệnh chạy riêng lẻ

```powershell
.\cluster.ps1 -CheckOnly            # trạng thái Slave, số dòng, GTID 3 node
.\giam_sat.ps1                      # bảng theo dõi tự làm mới (Ctrl+C để thoát)
docker compose config --quiet       # kiểm tra compose/.env trước khi tạo container
docker compose pull                 # tải các image theo tag trong .env
docker compose up -d                # tạo/chạy cụm chính (dùng sau cluster.ps1 -Prepare)
docker compose ps                   # trạng thái container của cụm chính
docker compose logs --tail 100 mysql-master
docker compose logs --tail 100 mysql-slave1 mysql-slave2
docker exec mysql-master mysql -uroot -p -e "SHOW MASTER STATUS\G"
docker exec mysql-slave1 mysql -uroot -p -e "SHOW REPLICA STATUS\G"
docker compose down                 # dừng/xóa container và network, giữ volume
```

Chạy lệnh Compose trong thư mục dự án, nơi có `docker-compose.yml` và `.env`. `docker compose logs --follow <service>` xem log trực tiếp; nhấn Ctrl+C chỉ dừng theo dõi log. **Lệnh phá hủy dữ liệu:** `docker compose down -v` xóa volume của cụm chính. Để xóa cả container có profile stage 17, dùng `docker compose --profile "*" down -v`. Trước khi chạy phải xác nhận đúng thư mục và đã lưu dữ liệu cần giữ.

## 6\. Các thiết lập ảnh hưởng khi tái lập thí nghiệm

* **GTID bật** (`gtid_mode=ON`, `SOURCE_AUTO_POSITION=1`) thay cho toạ độ file/vị trí binlog: failover chỉ cần một lệnh `CHANGE REPLICATION SOURCE`.
* Dump chuẩn duy nhất là `data\uet_studentdb.sql`, xuất bằng `--set-gtid-purged=OFF` để nạp được vào Master đang chạy GTID. Dump cũ nằm trong `data\archive` và không được script sử dụng.
* Tất cả script SQL, kiểm tra và dữ liệu dùng thống nhất công thức `ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)`. Không có bước chọn công thức.
* Stage 11 tắt `mysql-monitor_writer_is_also_reader`: ProxySQL mặc định có thể giữ writer đồng thời trong reader hostgroup để dự phòng, khiến SELECT hợp lệ vào nhóm đọc vẫn có thể chọn Master. Theo yêu cầu thí nghiệm, nhóm đọc chỉ chứa Slave; stage nạp lại và lưu setting, server list, query rules, cùng user từ `.env` vào volume. Xem [tài liệu biến monitor của ProxySQL](https://proxysql.com/documentation/backend-monitoring).
* Mật khẩu, cổng, image đọc từ `.env`; đường dẫn không còn cố định theo máy (`$PSScriptRoot`).
* Slave đặt **baseline đơn luồng** (`replica_parallel_workers`) rõ ràng; giai đoạn 15 so sánh với 4 luồng.
* Script dùng tiếng Việt không dấu để tránh lỗi mã hoá của PowerShell 5.1; README và tài liệu dùng tiếng Việt có dấu.

## 7\. Xử lý lỗi thường gặp

|Hiện tượng|Nguyên nhân / cách xử lý|
|-|-|
|`File .env van con mat khau mau`|Thay cả bảy giá trị bắt đầu bằng `CHANGE_ME_` trong `.env`; không dùng nguyên giá trị trong `.env.example`. Mỗi mật khẩu phải khác nhau và được hai máy dùng thống nhất khi chạy bài hai máy.| 
|Script báo mật khẩu ví dụ cũ|Nếu `.env` còn dùng giá trị mật khẩu mẫu từ phiên bản trước, thay bằng bảy mật khẩu riêng rồi dùng cùng giá trị trên các máy của bài thử. Script không in giá trị mật khẩu ra log.| 
|`Docker Desktop chua chay` hoặc Docker daemon unavailable|Mở Docker Desktop, chọn Linux containers/WSL 2, chờ Engine chạy xong, rồi thử `docker info` và `docker compose version`.| 
|`Cong 3306 ... dang bi chuong trinh khac su dung`|MySQL cài trên Windows đang chiếm cổng. Đổi các cổng host trong `.env`; các stage đọc cấu hình này tự động, hoặc tắt dịch vụ đang chiếm cổng.|
|Container không healthy|`docker compose logs mysql-master`. Hay gặp: `.env` có dấu nháy trong mật khẩu; image < 8.0.26 (không nhận tham số `replica_*`); thiếu RAM.|
|`Dump co dong SET GTID_PURGED`|Chạy lại `-Only 3` để tạo dump chuẩn bằng `--set-gtid-purged=OFF`; không dùng bản sao lưu PITR trong `backup` làm dump khởi tạo.|
|Lỗi 3745 / 1786 khi chạy `sql\*.sql`|`enforce_gtid_consistency=ON` cấm `CREATE TABLE … SELECT` và vài câu lệnh khác. Sửa câu lệnh trong file .sql (tách thành CREATE rồi INSERT … SELECT). Gửi nội dung lỗi để được sửa giúp.|
|`ERROR 1146 Table 'uet_studentdb.KetQuaHocTap' doesn't exist`|Tên bảng phân biệt hoa/thường trên Linux. Cụm phải chạy với `--lower-case-table-names=1` (đã có trong `docker-compose.yml`). Tham số này chỉ có hiệu lực khi khởi tạo dữ liệu, nên phải dựng lại cụm: `chay_lai_tu_dau.ps1 -From 1`.|
|Giai đoạn 11: ProxySQL thấy ít hơn 3 node ONLINE|`docker logs proxysql`; kiểm tra tài khoản `proxymon` (`SELECT user FROM mysql.user`); thử chạy lại `-Only 11`.|
|Giai đoạn 8/9/15 không kết nối được MySQL|Xác nhận các cổng trong `.env` đúng với cổng publish trong Docker; stage truyền các cổng này tự động. `PY_EXTRA_ARGS` chỉ dành cho tùy chọn bổ sung.|
|Giai đoạn 11: SELECT có lúc chạy trên Master|ProxySQL mặc định có thể đưa writer vào reader hostgroup để dự phòng. Stage 11 đặt `mysql-monitor_writer_is_also_reader=false`, nạp lại runtime và lưu cấu hình vào volume. Chạy lại `-Only 11`; Master phải vắng khỏi hostgroup 20.|
|Giai đoạn 11 báo `no such function: LEFT`|ProxySQL Admin dùng SQLite; truy vấn thống kê dùng `SUBSTR()`. Chạy lại từ `-Only 11` với mã nguồn mới.|
|Giai đoạn 17: lỗi `mysqlbinlog`|Xem lại `docker exec mysql-master ls /var/lib/mysql` có file `mysql-bin.0*`; kiểm tra tiền tố `--log-bin=mysql-bin` trong `docker-compose.yml`.|
|Muốn chạy lại một giai đoạn sau khi sửa|`-Only n` (cụm đang chạy). Nếu cụm hỏng: chạy lại từ đầu.|

## 8. Thử nghiệm replication giữa hai máy thật

Mục tiêu là kiểm tra Master trên máy A gửi binlog qua LAN tới Slave trên máy B. Dùng hai máy Windows 10/11 cùng mạng LAN có thể kết nối trực tiếp; tránh Wi-Fi khách có AP isolation. Dành riêng hai máy cho thử nghiệm này vì container có tên riêng.

### Yêu cầu cài đặt trên cả hai máy

- Windows 10/11 64-bit, PowerShell 5.1 trở lên, Docker Desktop với Linux containers/WSL 2; `docker compose` phải chạy được.
- Internet lần đầu để tải Docker image MySQL. Python/pip không cần cho `hai_may.ps1` (chỉ cho bộ thử nghiệm toàn dự án ở mục 4).
- Khuyến nghị 5 GB RAM Docker khả dụng và 3 GB đĩa trống trên mỗi máy. Không cần cài MySQL Server trên Windows.
- Giải nén cùng một ZIP vào đường dẫn ngắn, không dấu cách, ví dụ `D:\HQTCSDL\uet-replication`.
- Hai máy dùng cùng giá trị cấu hình và mật khẩu trong `.env`. Mẫu yêu cầu điền đủ bảy mật khẩu do thư viện chung kiểm tra tất cả; giữ đặc biệt nhất quán `MYSQL_ROOT_PASSWORD`, `REPL_PASSWORD`, `PDT_PASSWORD`, `MASTER_PORT`. Dùng mật khẩu chữ/số, tránh dấu cách, nháy, `#`, `$`, `%`, `^`, `&`, `|`.

### Chuẩn bị

1. Trên cả A và B, từ thư mục dự án chạy:

   ```powershell
   Copy-Item .env.example .env
   notepad .env
   ```

2. Điền mật khẩu trên A, rồi chuyển `.env` đó sang B qua kênh an toàn, hoặc nhập cùng giá trị thủ công. Đặt `MASTER_HOST_IP` thành IPv4 LAN của A, ví dụ `192.168.1.25`; cổng `MASTER_PORT` phải giống nhau (mặc định 3306).
3. Nếu PowerShell chặn script, trong cửa sổ đang dùng chạy `Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process`.
4. Trên A, lấy IP bằng `ipconfig`; chọn IPv4 adapter Wi-Fi/Ethernet đang chung mạng với B, bỏ qua loopback, `169.254.*`, WSL, Docker và `vEthernet`.
5. Nếu cụm chính một máy đang chiếm cổng, có thể dừng bằng `docker compose --profile "*" down -v`. Lệnh này xóa volume và dữ liệu cụm chính; chỉ chạy nếu chấp nhận mất dữ liệu.

### Chạy từ đầu đến cuối

**A — khởi động Master.** Mở PowerShell bằng Run as administrator để script mở firewall, rồi chạy:

```powershell
.\hai_may.ps1 -Role Master
```

Chờ MySQL healthy. Trên B xác nhận đường mạng:

```powershell
Test-NetConnection <IP_A> -Port <MASTER_PORT>
```

`TcpTestSucceeded` cần là `True`. Đây là kiểm tra sơ bộ từ Windows host; khi chạy `-Role Slave`, script kiểm tra tiếp từ trong container bằng tài khoản replication. Nếu A không chạy bằng quyền Administrator, tự mở firewall bằng PowerShell Administrator trên A:

```powershell
New-NetFirewallRule -DisplayName 'UET MySQL 3306' -Direction Inbound -Protocol TCP -LocalPort 3306 -Action Allow -Profile Any
```

Thay cổng tương ứng nếu cần. Chỉ mở trong mạng riêng đáng tin cậy, không đưa cổng MySQL ra Internet.

**B — khởi động Slave.** Xác nhận `.env` có IP của A và mật khẩu/cổng trùng khớp, rồi trên B chạy:

```powershell
.\hai_may.ps1 -Role Slave
```

Thành công khi `Replica_IO_Running: Yes` và `Replica_SQL_Running: Yes`.

**A — nạp dữ liệu.** Sau khi Slave đã Yes/Yes, trên A chạy:

```powershell
.\hai_may.ps1 -Role Master -ImportDump
```

Dump `data\uet_studentdb.sql` được nạp trên A và nhân bản sang B. Lần đầu có thể mất vài phút.

**B — đo và đối chiếu.** Chạy trên B (không chạy trên A, vì A không có container Slave):

```powershell
.\hai_may.ps1 -Role Test -Tag binh_thuong
```

T1 kiểm tra replication, T2 ghi từ B tới A rồi đợi dữ liệu về B, T3 đo sáu đợt 1000/3000 dòng, T4 so checksum/GTID. Script kiểm tra kết nối cả từ Windows host và từ container Slave, vì replication thực sự kết nối từ bên trong Docker. Trước khi chạy, script hiện menu chọn Real hoặc Simulated. Có thể bỏ qua menu bằng `-Mode Real` hoặc `-Mode Simulated`; `-Sim` cũ vẫn được chấp nhận cho Test giả lập. Lệnh tạo Slave giả lập vẫn dùng `-Role Slave -Sim`. Bằng chứng Real lưu ở `evidence\hai_may_real`, giả lập lưu ở `evidence\hai_may_gia_lap`. Script tự tạo thư mục evidence nếu chưa có. CSV do script cũ tạo có thể ghi lag `0.00` vì cách chọn overload số nguyên; giữ file cũ làm bằng chứng gốc, chạy lại Test để có CSV tính đúng.

**Tùy chọn: dừng rồi bật Master.** Trên B chạy `.\hai_may.ps1 -Role Status -Watch`; trên A chạy `docker stop mysql-master`. B còn đọc được dữ liệu đã nhận nhưng ghi sẽ lỗi khi A dừng. Bật lại bằng `docker start mysql-master`; Slave tự nối lại và bắt kịp. Ctrl+C để dừng theo dõi. Replication bất đồng bộ nên giao dịch cuối chưa chuyển tới B có thể chưa hiện khi A dừng.

**Dọn dẹp.** Lưu bằng chứng trước, rồi trên từng máy chạy:

```powershell
.\hai_may.ps1 -Role Down
```

Lệnh xóa container và volume riêng của bài thử này, tức dữ liệu thử sẽ mất.

### Xử lý lỗi thường gặp

| Hiện tượng | Cách xử lý |
|---|---|
| Script báo không ký số | Chạy `Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process` trong cửa sổ hiện tại. |
| Không kết nối được / TCP False | Kiểm tra Master, IP LAN, firewall inbound, cùng mạng, VPN/AP isolation và `MASTER_PORT`. |
| `Access denied` hoặc IO lỗi | Đối chiếu `REPL_PASSWORD`; nếu cấu hình cũ còn trong volume, `-Role Down` ở B rồi chạy lại `-Role Slave`. |
| `Test` không thấy `mysql-slave-b` | Chạy `-Role Test` trên B sau `-Role Slave`, không chạy trên A. |
| A không nạp dump | Kiểm tra Master healthy, file `data\uet_studentdb.sql` có trong thư mục và chạy lệnh từ thư mục dự án. |
| Windows báo TCP thành công nhưng Slave không bắt đầu replication | Kiểm tra IP/cổng có thể truy cập từ container Docker Desktop; `-Role Slave` kiểm tra thêm bằng tài khoản replication ngay trong container. |
| Slave báo `Lost connection` khi nạp dump lớn | Xem lỗi bằng `-Role Status -Watch` và `docker logs mysql-slave-b`. Nếu tự nối lại, chờ IO/SQL `Yes/Yes`, lag 0 và không còn GTID thiếu trước khi chạy Test. Nếu lỗi lặp lại, kiểm tra IP Master, firewall, Docker Desktop/WSL và tài nguyên máy. Nhật ký [nhật ký Docker Desktop của Slave](evidence/hai_may_real/Docker_slave_máy_ngân_Minhchung.docx) ghi một lần lỗi 2013 rồi kết nối lại; trạng thái cuối là Yes/Yes. |

## 8b. Giả lập hai máy trên một máy (có mạng giả)

Dùng một máy Windows với ba container riêng: Master A, Slave B và Toxiproxy. Cần Docker Desktop (Linux containers/WSL 2), Internet lần đầu, khuyến nghị 5 GB RAM khả dụng và 3 GB đĩa trống. Python không cần. Đường đi mạng:

```text
mysql-slave-b -> Toxiproxy :3316 -> IPv4 máy host : MASTER_PORT -> mysql-master
```

1. Tạo `.env` như mục 3, điền đủ mật khẩu và đặt `MASTER_HOST_IP` là IPv4 LAN của máy hiện tại. Dùng cùng địa chỉ đó cho proxy và Slave; log đính kèm cho thấy host truy cập được địa chỉ này. Lệnh `Test-NetConnection` chỉ kiểm tra từ Windows; `-Role Slave -Sim` sẽ kiểm tra thêm từ container. Nếu cổng Master mặc định 3306 bị chiếm, đổi `MASTER_PORT` sang cổng trống.
2. Nếu cụm chính đang chạy, dừng nó trước bằng `docker compose --profile "*" down -v` — lệnh này xóa dữ liệu cụm chính.
3. Trong PowerShell tại thư mục dự án chạy lần lượt:

   ```powershell
   Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process
   .\hai_may.ps1 -Role Master
   .\hai_may.ps1 -Role Mang
   .\hai_may.ps1 -Role Slave -Sim
   .\hai_may.ps1 -Role Master -ImportDump
   .\hai_may.ps1 -Role Test -Mode Simulated -Tag binh_thuong
   ```

   `-Role Mang` tự khởi động Toxiproxy; Slave `-Sim` phải được tạo sau proxy để trỏ tới cổng 3316. Chỉ chạy Test sau khi Slave có Yes/Yes và dump đã nạp. Lần đầu có thể thấy Docker báo chưa có container `toxiproxy` trước khi script dựng nó; đó là trạng thái khởi tạo.
4. Đặt hiệu ứng rồi chạy Test với tag khác. Ví dụ:

   ```powershell
   .\hai_may.ps1 -Role Mang -Latency 100 -Jitter 20
   .\hai_may.ps1 -Role Test -Mode Simulated -Tag tre_100ms
   .\hai_may.ps1 -Role Mang -Clear
   .\hai_may.ps1 -Role Mang -Bandwidth 200
   .\hai_may.ps1 -Role Test -Mode Simulated -Tag bang_thong_200
   .\hai_may.ps1 -Role Mang -Clear
   .\hai_may.ps1 -Role Mang -Cut
   .\hai_may.ps1 -Role Mang -Restore
   .\hai_may.ps1 -Role Test -Mode Simulated -Tag sau_khi_noi_lai
   .\hai_may.ps1 -Role Mang -Clear
   ```

   Latency áp dụng hai chiều; bandwidth giới hạn chiều Master → Slave theo KB/s; Cut tắt proxy đến khi Restore. Sau khi nối lại, đợi Slave Yes/Yes và bắt kịp rồi mới Test. Khi thử giả lập, chọn `Simulated` ở menu hoặc dùng `-Mode Simulated` để lưu kết quả vào `evidence\hai_may_gia_lap`.
5. Lưu bằng chứng rồi chạy `.\hai_may.ps1 -Role Down` để xóa các container và volume của bài giả lập.

Toxiproxy tác động TCP (trễ, tốc độ, ngắt kết nối), không tạo mất gói thật. CPU/RAM vẫn dùng chung; kết quả hai máy thật phù hợp hơn để báo cáo đường truyền LAN thực tế.

## 9. Sinh dữ liệu giả và lưu minh chứng

Bộ sinh ở `data\synthetic\` phù hợp với người cần tạo dữ liệu tổng hợp riêng để trình bày quy trình tạo data. File `UET_StudentDB.sql` trong thư mục này là schema 10 bảng, không phải dump seed replication. Schema đã trỏ tới `uet_studentdb_synthetic` để không ghi đè database `uet_studentdb` của dự án. Dùng một MySQL đích riêng hoặc xác nhận rõ instance/cổng trước khi nạp schema; tuyệt đối không trỏ `.env` bộ sinh vào database có dữ liệu cần giữ.

### Môi trường và cài đặt

**Dùng MySQL instance riêng, không dùng container Master của cụm replication.** Dù tên database khác, DDL và dữ liệu ghi vào Master sẽ được nhân bản sang Slave và làm thay đổi kết quả thí nghiệm.

Yêu cầu Python 3.9+ và MySQL 8.0 truy cập được từ máy chạy script. Tại PowerShell ở thư mục gốc dự án:

```powershell
python -m venv .venv-synthetic
.\.venv-synthetic\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r .\data\synthetic\requirements.txt
Copy-Item .\data\synthetic\.env.example .\data\synthetic\.env
notepad .\data\synthetic\.env
```

Điền `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`. Database được cố định trong schema/script là `uet_studentdb_synthetic`; `.env` này độc lập với `.env` cấu hình replication, không chia sẻ mật khẩu. Có thể ghi nhận môi trường trước khi chạy bằng `python --version`, `python -m pip freeze`, `docker exec <mysql-container> mysql -V`.

### Tạo schema, sinh và kiểm tra data

Chọn đúng container MySQL riêng đích, rồi nạp schema và chạy:

```powershell
docker cp .\data\synthetic\UET_StudentDB.sql <mysql-container>:/tmp/UET_StudentDB.sql
docker exec -it <mysql-container> mysql -uroot -p
```

Trong MySQL shell nhập `SOURCE /tmp/UET_StudentDB.sql;`, rồi `exit`. MySQL hỏi mật khẩu tương tác. Nếu MySQL cài trực tiếp trên Windows:

```powershell
mysql -h 127.0.0.1 -P 3306 -u root -p
```

Trong MySQL shell nhập `SOURCE D:/HQTCSDL/uet-replication/data/synthetic/UET_StudentDB.sql;` (đổi đường dẫn theo máy), rồi `exit`. Sau đó trên PowerShell chạy `python .\data\synthetic\generate_data.py`. Script hiển thị số dòng dự kiến rồi hỏi có xóa dữ liệu cũ trước khi chèn. `y` thay dữ liệu trong schema synthetic; `n` dùng khi database trống hoặc chắc chắn không trùng khóa chính. Giao dịch được commit sau khi chèn đủ; lỗi sẽ rollback và trả mã thoát khác 0. Các dòng điểm dùng `DiemTongKet = ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)` với làm tròn half-up tương thích MySQL.

Đối chiếu số dòng:

```powershell
docker exec -it <mysql-container> mysql -uroot -p uet_studentdb_synthetic -e "SELECT 'SinhVien' AS bang, COUNT(*) AS so_dong FROM SinhVien UNION ALL SELECT 'HocPhan', COUNT(*) FROM HocPhan UNION ALL SELECT 'KetQuaHocTap', COUNT(*) FROM KetQuaHocTap;"
Get-FileHash .\data\synthetic\UET_StudentDB.sql -Algorithm SHA256
```

Thu transcript, phiên bản môi trường, thông số sinh (như `STUDENT_SCALE`, cohort), số dòng bảng và hash vào `evidence\data_sinh_gia\`. Không chụp `.env` hoặc mật khẩu. CTĐT đã có ở `data\synthetic\ctdt\`: script hiện dùng trực tiếp CN1, CN2, CN8, CN14, CN15, CN17, CN22; các mã ngành còn lại dùng CTĐT tổng hợp dự phòng. `_base_cntt.txt` được các file CTĐT gọi qua `@include`, nên giữ nguyên. CN23/CN24 là biến thể chương trình chưa được gán vào logic phân bổ sinh viên, hiện chỉ giữ làm tài liệu tham khảo và tránh trùng mã. Xem [`data/synthetic/README.md`](data/synthetic/README.md) để biết chi tiết.

Lỗi thường gặp: `ModuleNotFoundError` thì kích hoạt đúng `.venv-synthetic` và cài `requirements.txt`; `Access denied` thì kiểm tra user/password trong `.env`; `Can't connect` thì kiểm tra MySQL, host và cổng; lỗi bảng không tồn tại thì nạp lại schema đúng database; lỗi duplicate key khi trả lời `n` thì database không trống, chỉ chọn xóa nếu chấp nhận thay dữ liệu synthetic hiện có.

Sau khi sinh thành công, script hỏi có dùng bộ mới làm seed thực nghiệm không. Chọn `y` sẽ sao lưu dump hiện tại vào `data\archive\` rồi tự thay `data\uet_studentdb.sql`; chọn `n` giữ nguyên seed. Nếu chọn `y`, chạy lại từ Stage 1 bằng `powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -NoSnap`. Stage 1 xóa volume cụm MySQL trước khi nạp seed mới; các stage sau tạo bảng lịch sử và trigger theo quy trình. Không cần tự nhập tên dump.

## 10. Hạn chế và hướng phát triển

* Nhân bản **bất đồng bộ** có thể mất các giao dịch cuối khi Master chết; semi-sync (giai đoạn 14) giảm rủi ro nhưng làm tăng độ trễ ghi.
* Failover ở đây là **thủ công** (script). Tự động hoá bằng Orchestrator/MHA, hoặc dùng MySQL InnoDB Cluster / Group Replication (đồng bộ nhóm, tự bầu Master).
* ProxySQL chỉ có một nút (chính nó là điểm lỗi đơn); môi trường thật cần chạy ≥ 2 ProxySQL.
* Chưa mã hoá kênh replication (SSL) và chưa có giám sát dài hạn (Prometheus + Grafana + mysqld_exporter).

## 11. Đóng gói và gửi cho máy Slave

Máy Slave cần ZIP toàn bộ dự án, không chỉ file SQL: script `hai_may.ps1`, các compose file, `lib`, dump và README đều cần. Tạo gói:

```powershell
powershell -ExecutionPolicy Bypass -File .\dong_goi.ps1
```

ZIP mặc định được tạo cạnh thư mục dự án. Có thể chỉ định nơi lưu:

```powershell
.\dong_goi.ps1 -Out D:\ChiaSe\uet-replication.zip
```

Gói giữ `.env.example`, các script/compose cần cho hai máy và dump `data\uet_studentdb.sql`; loại `.env`, evidence, backup, archive, `.bak`, và `proxysql.cnf` sinh tự động. Không gửi mật khẩu bên trong ZIP. Chia sẻ `.env` riêng qua cách an toàn hoặc để cả hai bên tạo `.env` và điền cùng cấu hình.

### Hướng dẫn cài đặt nhanh cho người nhận (máy B)

1. Cài Docker Desktop với Linux containers/WSL 2; bật Docker. Cần Windows 10/11, PowerShell và internet lần đầu để tải MySQL. Python không cần cho bài hai máy.
2. Giải nén vào đường dẫn ngắn, mở PowerShell ở thư mục dự án. Chạy `Copy-Item .env.example .env`, mở `.env`, điền đủ mật khẩu theo README. Đặt `MASTER_HOST_IP` thành IPv4 LAN của A và dùng cùng `MASTER_PORT`, `MYSQL_ROOT_PASSWORD`, `REPL_PASSWORD`, `PDT_PASSWORD` như A.
3. Chạy `Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process`, rồi `Test-NetConnection <IP_A> -Port <MASTER_PORT>`. Đây là kiểm tra sơ bộ trên host; `-Role Slave` cũng kiểm tra kết nối từ container. Nếu TCP chưa thông, A cần bật Master và mở firewall.
4. Chạy `.\hai_may.ps1 -Role Slave`; xác nhận IO/SQL đều Yes. Phối hợp để A chạy `.\hai_may.ps1 -Role Master -ImportDump`.
5. Chạy trên B `.\hai_may.ps1 -Role Test -Mode Real -Tag binh_thuong`. Lưu/gửi thư mục `evidence\hai_may_real`; khi xong lưu bằng chứng rồi chạy `.\hai_may.ps1 -Role Down` trên từng máy.



