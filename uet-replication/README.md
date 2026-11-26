# Dự án nhân bản MySQL cho CSDL quản lý hồ sơ sinh viên UET

> Dự án môn Hệ quản trị cơ sở dữ liệu. Hướng dẫn cài đặt và chạy nằm ở [HUONG_DAN_CHAY.md](HUONG_DAN_CHAY.md); tài liệu mô hình dữ liệu ở [docs/MO_HINH_DU_LIEU.md](docs/MO_HINH_DU_LIEU.md).

## Mục tiêu

Dự án xây dựng và đo kiểm một hệ thống MySQL gồm một máy ghi chính (Master), hai máy đọc (Slave), cùng ProxySQL để định tuyến đọc/ghi. Các script tạo cấu hình, nạp dữ liệu, cấu hình replication, chạy bài kiểm thử, mô phỏng sự cố, sao lưu/PITR và tổng hợp bằng chứng.

Phạm vi này phục vụ học tập và tái lập thí nghiệm. Cấu hình chưa phải thiết kế sẵn sàng cho môi trường sản xuất: failover làm thủ công, ProxySQL chỉ có một nút và replication chưa bật TLS.

## Kiến trúc

```mermaid
flowchart LR
  App[Ứng dụng]
  Proxy[ProxySQL<br/>6033]
  M[mysql-master<br/>server_id 1]
  S1[mysql-slave1<br/>server_id 2]
  S2[mysql-slave2<br/>server_id 3]
  App --> Proxy
  Proxy -->|ghi / SELECT FOR UPDATE| M
  Proxy -->|SELECT| S1
  Proxy -->|SELECT| S2
  M -->|binlog ROW, GTID| S1
  M -->|binlog ROW, GTID| S2
```

Replication dùng GTID và auto-position, mặc định bất đồng bộ. Slave bật `read_only` và `super_read_only`. Dự án còn có hai cách thử replication qua mạng:

- **Hai máy thật:** Master và Slave chạy trên hai máy Windows/Docker Desktop riêng, nối qua LAN.
- **Giả lập hai máy:** Master, Slave và Toxiproxy chạy trên một máy; Toxiproxy thêm độ trễ, giới hạn băng thông hoặc ngắt kết nối vào luồng replication.

ProxySQL dùng hostgroup 10 làm writer và hostgroup 20 làm reader. `INSERT` và `SELECT ... FOR UPDATE` hướng tới Master; truy vấn `SELECT` thông thường tới Slave. Stage 11 cố định `mysql-monitor_writer_is_also_reader=false` để Master không bị xếp thêm vào nhóm đọc. Tài khoản ứng dụng gồm `app_pdt`, `app_sv` và `app_khoa`; thông tin đăng nhập lấy từ `.env`.

Compose chính luôn có Master, hai Slave và ProxySQL. `mysql-slave3` (profile `slave3`) chỉ được bật ở stage 17 để kiểm tra thêm replica. `mysql-pitr` (profile `pitr`) là máy độc lập tạm thời dùng phục hồi về một GTID trước giao dịch lỗi; nó không phải node replica thường trực. Plugin semi-sync được nạp để stage 14 bật/tắt cơ chế trong thí nghiệm.

## Luồng dữ liệu và quy tắc nghiệp vụ

Seed thực nghiệm lấy từ [`data/uet_studentdb.sql`](data/uet_studentdb.sql), database `uet_studentdb`. File đóng gói ban đầu có 569.601 dòng trong `ketquahoctap`, SHA-256 `43C9772FE3602FC489A6FABAA4529ACD95B69D7309258615F59355F67334FFC0`, không có `SET GTID_PURGED`, và dùng công thức:

```text
DiemTongKet = ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)
```

Các con số trên mô tả seed ban đầu; người chạy có thể chọn thay file seed bằng bộ synthetic sau khi sinh. Dump cũ được lưu trong `data/archive/`. Stage 2 chuẩn hóa dữ liệu điểm. Stage 3 cài trigger, index, stored procedure rồi xuất lại dump đầy đủ vào cùng đường dẫn. Trigger cập nhật điểm chữ, điểm hệ 4 và ghi lịch sử khi điểm thay đổi. Bảng `LichSuDiem` cố ý không có khóa ngoại để lưu dấu vết sau khi hồ sơ nguồn bị xóa. Chi tiết bảng/khóa nằm trong [mô hình dữ liệu](docs/MO_HINH_DU_LIEU.md).

### Bộ sinh dữ liệu giả

[`data/synthetic/`](data/synthetic/README.md) là phần độc lập để tạo dữ liệu giả bằng Faker cho mục đích minh chứng và thử nghiệm. Script kết nối MySQL và ghi vào database riêng `uet_studentdb_synthetic`; schema đính kèm chỉ có 10 bảng và **không thay thế** dump seed, trigger hay bảng lịch sử dùng trong replication. Bộ CTĐT đầu vào được lưu trong `data/synthetic/ctdt/`; script hiện dùng trực tiếp các mã CN1, CN2, CN8, CN14, CN15, CN17 và CN22, còn các ngành khác dùng CTĐT dự phòng. Điểm tổng kết theo công thức 0,4/0,6 đã chốt; xem hướng dẫn riêng để cài thư viện, cấu hình kết nối, tạo schema, đối chiếu số dòng và lưu bằng chứng tại `evidence/data_sinh_gia/`.

Chạy bộ sinh trên một MySQL instance riêng, không phải Master của cụm replication; các thay đổi trên Master sẽ được nhân bản sang Slave.

## Các phần thí nghiệm

| Stage | Chủ đề | Kết quả hoặc bằng chứng chính |
|---:|---|---|
| 0 | Preflight Docker, Python, cổng, dump và script cần thiết | transcript phiên chạy |
| 1 | Dựng 1 Master + 2 Slave + ProxySQL, bật GTID, nạp dump, so ba node | `evidence/2.3_*` |
| 2 | Chuẩn hóa điểm theo công thức 0,4 × QT + 0,6 × thi | `evidence/3.4_*` |
| 3 | Tạo trigger, index, procedure và dump chuẩn mới | `evidence/3.3_*`, `4.1_*`, `4.2_*`, `data/uet_studentdb.sql` |
| 4 | Kiểm thử trigger trước khi đưa lên cụm | `evidence/4.1_test_triggers.txt` |
| 5 | DDL/DML/cascade và đồng bộ sang Slave | `evidence/5.1_transcript.txt` |
| 6 | Trigger, procedure, binlog ROW và dấu vết điểm trên cụm | `evidence/5.2_*` |
| 7 | Toàn vẹn dữ liệu, `super_read_only` và sự cố Master dừng | trạng thái cụm trong transcript |
| 8 | Đo lag các tải insert/update | `evidence/lag/`, `evidence/charts/` |
| 9 | Đo read scale-out trên 1 node so với 3 node, 6/32 client | `evidence/rs/`, `evidence/charts/` |
| 10 | Tạo quyền `app_pdt`, `app_khoa`, `app_sv`, `repl`; ẩn CCCD bằng view | `evidence/6.1_*` |
| 11 | ProxySQL định tuyến writer/reader và chịu lỗi Slave | `evidence/6.3_*` |
| 12 | Stale read và đồng bộ đọc bằng `WAIT_FOR_EXECUTED_GTID_SET` | transcript stage/chụp ảnh |
| 13 | Slave ngừng/bắt kịp; tạo drift, errant GTID và khôi phục | `evidence/6.5_gtid_la.txt` |
| 14 | Semi-sync so với async, kể cả trường hợp timeout | `evidence/6.6_semisync_do_tre.txt` |
| 15 | So baseline replication với bốn applier worker | `evidence/6.7_*`, `evidence/lag_parallel/` |
| 16 | Failover và failback thủ công bằng GTID/ProxySQL | `evidence/6.8_failover.txt` |
| 17 | Backup có GTID, phục hồi PITR và dựng Slave 3 từ backup | `evidence/6.9_pitr.txt`, `backup/` |
| 18 | Tổng hợp bảng, biểu đồ và topology cuối | `evidence/bang_tong_hop.md`, `evidence/charts/` |

Các stage được gọi theo thứ tự bởi [`chay_lai_tu_dau.ps1`](chay_lai_tu_dau.ps1); từng stage nằm ở `stages/`. Một số stage dừng để chụp ảnh khi chạy tương tác. Dùng `-NoSnap` để chạy không chờ thao tác chụp ảnh. Bộ điều phối không tự chạy stage tiên quyết khi dùng `-Only` hoặc `-From`; xem bảng dependency, lệnh chạy lại và hướng dẫn dựng lại cụm trong [HUONG_DAN_CHAY.md](HUONG_DAN_CHAY.md#phu-thuoc-stage-va-quy-tac-chay-lai).

## Thành phần mã nguồn

| Thành phần | Trách nhiệm |
|---|---|
| `chay_lai_tu_dau.ps1` | Điều phối stage 0–18 và ghi transcript phiên chạy. |
| `cluster.ps1` | Sinh cấu hình ProxySQL, cấu hình replication, nạp dump, kiểm tra node và thêm Slave 3. |
| `hai_may.ps1` | Chạy Master/Slave hai máy, chọn Test Real/Simulated, theo dõi và dọn phiên thử hai máy. |
| `giam_sat.ps1` | Theo dõi topology của cụm chính. |
| `lib/common.ps1` | Đọc `.env`, khởi tạo evidence, hàm SQL/replication dùng chung. |
| `docker-compose*.yml` | Cấu hình cụm chính, bài hai máy và Toxiproxy. |
| `stages/` | Cài đặt và chạy từng thí nghiệm theo stage. |
| `sql/` | Trigger, truy vấn kiểm thử, index, stored procedure và truy vấn đọc. |
| `test/` | Đo lag, kiểm thử read split và tạo biểu đồ/tổng hợp. |
| `data/` | Dump seed replication chuẩn, ghi chú kiểm chứng và bộ sinh dữ liệu giả độc lập (`synthetic/`). |
| `evidence/` | Transcript, kết quả, CSV và biểu đồ được tạo/thu thập trong các lần chạy. |
| `backup/` | Dump backup có GTID do stage 17 tạo; không dùng làm seed ban đầu. |

### Vai trò các script chính

- `chay_lai_tu_dau.ps1` ánh xạ số stage tới file `stages/NN_*.ps1`, ghi transcript và hỗ trợ `-From`, `-To`, `-Only`, `-NoSnap`.
- `cluster.ps1 -Prepare` đọc `.env` và sinh `proxysql/proxysql.cnf`; lệnh mặc định cấu hình GTID replication; `-ImportDump`, `-Roles`, `-CheckOnly`, `-AddSlave3` là các thao tác riêng.
- `hai_may.ps1` có các role `Master`, `Slave`, `Test`, `Status`, `Down`, `Mang`. Khi chạy `Test` có menu chọn Real/Simulated; cờ `-Mode` dùng cho chạy không tương tác. `Down` xóa container/volume riêng của bài hai máy.
- `dong_goi.ps1` tạo ZIP phát hành, bỏ `.env`, evidence, backup, file cấu hình ProxySQL đã sinh và các thư mục `archive`.
- `giam_sat.ps1` chỉ đọc trạng thái của cụm chính, Ctrl+C để thoát.

Stage 1 khởi tạo lại cụm bằng `docker compose down -v`, vì vậy xóa dữ liệu cũ. Stage 16 dừng/nâng vai trò node để mô phỏng failover/failback. Stage 17 dùng profile tạm, tạo file backup, chạy PITR, thử Slave 3 rồi dọn các container/volume tạm. Đây là các thao tác thí nghiệm có ảnh hưởng dữ liệu; xem chi tiết trước khi chạy lại.

## Cấu hình và phiên bản

Thông số máy cụ thể được đặt trong `.env`, tạo từ `.env.example`. Các biến quan trọng gồm mật khẩu MySQL/ứng dụng/ProxySQL, `MYSQL_IMAGE`, `PROXYSQL_IMAGE`, cổng publish, dung lượng buffer pool, số applier worker, `MASTER_HOST_IP` và cấu hình Toxiproxy. Script từ chối placeholder `CHANGE_ME_` và các mật khẩu ví dụ cũ. Không đưa `.env` hoặc `proxysql/proxysql.cnf` đã sinh ra vào kho chia sẻ.

Yêu cầu ở phiên bản dự án hiện tại:

- Windows 10/11, PowerShell 5.1 trở lên, Docker Desktop chạy Linux containers qua WSL 2.
- Docker Compose v2 (`docker compose`), khoảng 6 GiB RAM được cấp cho Docker và khoảng 3 GB đĩa trống.
- MySQL 8.0.26 trở lên nhưng thấp hơn 8.4; compose mặc định dùng `mysql:8.0`.
- ProxySQL 2.x; mặc định `proxysql/proxysql:2.6.2`.
- Python 3.9 trở lên cho các bài đo và biểu đồ; thư viện liệt kê trong `requirements.txt`.

Tag image và phần mềm có thể được cập nhật theo thời gian. Khi tái lập số liệu, hãy lưu lại đầu ra `docker image inspect`, `docker compose version`, `python --version` và nội dung cấu hình không chứa bí mật để báo cáo đúng môi trường đã chạy.

## Evidence và báo cáo

- Hai máy thật: `evidence/hai_may_real/`.
- Giả lập mạng: `evidence/hai_may_gia_lap/`.
- Lag và read scale-out của cụm chính: `evidence/lag/`, `evidence/lag_parallel/`, `evidence/rs/`.
- Log toàn phiên: `evidence/TOAN_BO_PHIEN_CHAY_*.txt`.
- Báo cáo nộp hiện tại: `bao_cao/BAO_CAO_THUC_NGHIEM_NHAN_BAN_MYSQL_UET_BAN_NOP_FINAL.docx`; các bản trước được giữ trong `bao_cao/archive/`.
- Nhật ký Docker Desktop của Slave thật: `evidence/hai_may_real/Docker_slave_máy_ngân_Minhchung.docx`.

Evidence được thu ở các thời điểm khác nhau. Khi trích số liệu, đọc timestamp và transcript tương ứng; không gộp các lượt thử thành một lượt duy nhất. CSV hai máy từ phiên bản script cũ có thể có cột lag làm tròn sai thành `0.00`; giữ nguyên evidence gốc và chạy lại để tạo số liệu bằng thuật toán đã sửa.

### Cách đọc kết quả đo

- Stage 8 tạo tải ghi insert/update và đo thời gian Master xác nhận so với lúc Slave bắt kịp.
- Stage 9 so đọc một node với đọc nhiều node ở các mức client concurrency đã ghi trong transcript.
- Stage 15 so baseline applier với bốn worker; thay đổi throughput cần được so cùng tải, số lượt và tài nguyên máy.
- Bài hai máy tạo sáu lượt cho 1.000/3.000 giao dịch. CSV lưu thời gian ghi, thời gian bắt kịp và độ trễ phần dư; các file cũ ghi 0 không phải kết luận rằng mạng có độ trễ bằng không.
- Stage 18 sinh bảng tổng hợp và biểu đồ từ evidence đầu vào. Nếu dữ liệu đầu vào thay đổi, chạy lại bước tổng hợp để tránh bảng và file CSV lệch nhau.

## Giới hạn

- Async có thể mất các giao dịch cuối chưa chuyển tới Slave nếu Master hỏng; semi-sync giảm rủi ro nhưng không biến hệ thống thành đồng bộ hoàn toàn.
- Failover/failback phải thao tác thủ công; ProxySQL là một điểm lỗi đơn.
- Kênh replication chưa bật TLS; thiết lập firewall chỉ nên giới hạn trong mạng riêng của bài thử.
- Mô phỏng Toxiproxy làm trễ/giới hạn/ngắt TCP, không tạo mất gói thực. CPU và RAM vẫn dùng chung trong bài giả lập.
- Stage 1 và một số stage sự cố làm mới dữ liệu hoặc dừng/xóa container/volume có chủ đích. Đọc cảnh báo trong hướng dẫn trước khi chạy lại trên máy đang có dữ liệu.

## Tài liệu liên quan

- [Hướng dẫn cài đặt, cấu hình, chạy và xử lý lỗi](HUONG_DAN_CHAY.md)
- [Mô hình dữ liệu](docs/MO_HINH_DU_LIEU.md)
- [Nguồn gốc, số dòng và SHA-256 dump](data/README.md)
