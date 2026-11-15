# UET_StudentDB – Cụm MySQL 1 Master – 2 Slave (Hà bàn giao cho Ngân)

Tài liệu này giúp Ngân **tự dựng lại cụm, nạp dữ liệu, kết nối, kiểm tra** và nêu rõ **việc Ngân cần làm tiếp**.

> Đề tài A3 – Nhóm 15. Hà: hạ tầng + Trigger + đo lag. Ngân: dữ liệu + Index + Stored Procedure + kịch bản DDL/DML Sync, Cascade Delete.

---

## 1. Hà đã làm xong

| Hạng mục | File | Ghi chú |
|---|---|---|
| Cụm 3 node MySQL 8.0 (Docker) | `docker-compose.yml`, `.env.example` | Asynchronous replication, `binlog_format=ROW` |
| Cấu hình replication tự động | `cluster.ps1` | Tạo user `repl`, trỏ 2 Slave về Master, bật `super_read_only` |
| Trigger + bảng nhật ký điểm | `sql/02_triggers.sql` | Quy đổi điểm, kiểm tra tiên quyết, ghi `LichSuDiem` |
| Kịch bản test Trigger | `sql/03_test_triggers.sql` | Chạy từng khối, chụp ảnh |
| Script đo Replication Lag | `test/lag_test.py` | 3.000–5.000 giao dịch đồng thời |

## 2. Thông số cụm

| Node | Container | Cổng từ Windows | server-id | Quyền ghi |
|---|---|---|---|---|
| Master | `mysql-master` | **3307** | 1 | Có |
| Slave 1 | `mysql-slave1` | 3308 | 2 | **Không** (`super_read_only=ON`) |
| Slave 2 | `mysql-slave2` | 3309 | 3 | **Không** (`super_read_only=ON`) |

- User: `root`, mật khẩu lấy từ file `.env` của mỗi người. Không commit `.env` lên Git.
- Database: `uet_studentdb`. Nếu dump của Ngân có tên DB khác thì sửa `MYSQL_DATABASE` trong `.env` và các file `sql/*.sql`.
- Cả 3 node đặt `lower_case_table_names=1`, nên bảng luôn lưu chữ thường (`sinhvien`, `ketquahoctap`…). Viết `SinhVien` hay `sinhvien` đều chạy.

## 3. Quy tắc bắt buộc

1. **Chỉ ghi vào Master (cổng 3307).** `DB_PORT` trong `.env` của `generate_data.py` phải là `3307`. Ghi vào Slave sẽ báo lỗi `--super-read-only`. Đây là hành vi đúng của mục 5.3.
2. **Collation:** các bảng của Ngân dùng `utf8mb4_unicode_ci`. Bảng hoặc hàm mới tạo thêm phải khai báo `COLLATE utf8mb4_unicode_ci`, nếu không sẽ gặp `Error 1267 Illegal mix of collations` khi JOIN hoặc so sánh.
3. **Mọi DDL và thủ tục chạy trên Master**, chúng tự nhân bản sang Slave. Không tạo thủ tục, index hay bảng trực tiếp trên Slave.
4. **Mã hóa:** mở file `.sql` và `.py` bằng UTF-8. Khi nạp file qua Docker dùng `cluster.ps1` (xem mục 4), không dùng `<` hay pipe `Get-Content` trong PowerShell vì dễ lỗi font tiếng Việt.

## 4. Chạy từ đầu (Windows 11 + Docker Desktop)

Yêu cầu: Docker Desktop đang chạy (WSL2), PowerShell, Python 3.10 trở lên (chỉ cần cho `lag_test.py`).

```powershell
cd uet-replication
copy .env.example .env          # sau đó mở .env, đặt mật khẩu (chỉ dùng chữ, số, @ _ -)
docker compose up -d
docker compose ps               # chờ cả 3 container (healthy)
```

**Bước 1. Cấu hình replication**

```powershell
powershell -ExecutionPolicy Bypass -File .\cluster.ps1
```

Cuối script phải thấy `Slave_IO_Running: Yes` và `Slave_SQL_Running: Yes` ở cả hai Slave.

**Bước 2. Nạp dữ liệu.** Bỏ file `uet_studentdb.sql` (22 MB, bản dump đầy đủ) vào thư mục `data/`, rồi chạy:

```powershell
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -ImportDump
```

Lệnh này tạo database trên Master rồi import. Dữ liệu tự nhân bản sang hai Slave, mất vài phút.

> Chỉ dùng file dump (schema + dữ liệu), không chạy `UET_StudentDB.sql` (schema trống) trước đó. Nếu muốn dựng từ schema trống thì chạy `-RunSql` với file đó rồi chạy `generate_data.py` với `DB_PORT=3307`.

**Bước 3. Kiểm tra cụm**

```powershell
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -CheckOnly
```

Số dòng kỳ vọng (cả 3 node phải giống nhau): `sinhvien` 13.000, `ketquahoctap` 379.992, `lophocphan` 8.088.

**Bước 4. Cài Trigger**

```powershell
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -RunSql sql\02_triggers.sql
```

Sau đó chạy `sql/03_test_triggers.sql` từng khối. Khối A phải ra `0` dòng lệch.

## 5. Cách kết nối và chạy SQL

**MySQL Workbench:** Host `127.0.0.1`, Port `3307` (Master), `3308` / `3309` (Slave), User `root`.

**Dòng lệnh vào Master:**

```powershell
docker exec -it mysql-master mysql -uroot -p --default-character-set=utf8mb4 uet_studentdb
```

**Chạy một file `.sql` trên Master:**

```powershell
powershell -ExecutionPolicy Bypass -File .\cluster.ps1 -RunSql sql\ten_file.sql
```

**Chạy một câu lệnh trên Slave** (thay `MẬT_KHẨU`):

```powershell
docker exec -e MYSQL_PWD=MẬT_KHẨU mysql-slave1 mysql -uroot -e "SELECT COUNT(*) FROM uet_studentdb.sinhvien;"
```

**Xem trạng thái replication:**

```powershell
docker exec -e MYSQL_PWD=MẬT_KHẨU mysql-slave1 mysql -uroot -e "SHOW SLAVE STATUS\G"
```

Ba chỉ số cần nhìn: `Slave_IO_Running`, `Slave_SQL_Running`, `Seconds_Behind_Master`.

## 6. Trigger đã có (để Ngân biết khi viết Procedure và Faker)

Trên bảng `KetQuaHocTap`:

| Trigger | Khi nào | Việc làm |
|---|---|---|
| `trg_kqht_bi` | Trước `INSERT` | Chặn đăng ký nếu chưa đạt môn tiên quyết (`DieuKienTienQuyet`, tính đạt khi `DiemTongKet >= 4.0`); quy đổi điểm chữ và hệ 4 nếu có `DiemTongKet` |
| `trg_kqht_bu` | Trước `UPDATE` | Quy đổi lại `DiemChu`, `DiemHe4` theo `DiemTongKet` mới |
| `trg_kqht_au` | Sau `UPDATE` | Ghi `LichSuDiem` nếu `DiemQT`, `DiemThi` hoặc `DiemTongKet` đổi |

Hàm dùng chung: `fn_diem_chu(d)`, `fn_diem_he4(d)`. Bảng quy đổi: ≥8,5 → A/4.0; ≥8,0 → B+/3.5; ≥7,0 → B/3.0; ≥6,5 → C+/2.5; ≥5,5 → C/2.0; ≥5,0 → D+/1.5; ≥4,0 → D/1.0; còn lại F/0.0.

Ba điều cần lưu ý:

- **Trigger không tự tính `DiemTongKet`** từ `DiemQT` và `DiemThi`. Procedure cập nhật điểm của Ngân vẫn phải tự tính `DiemTongKet` rồi ghi vào.
- **Nạp lại dữ liệu hàng loạt:** trigger tiên quyết có thể chặn những dòng sinh ngẫu nhiên không đúng thứ tự môn. Hai cách xử lý: (a) nạp dữ liệu trước rồi mới chạy `02_triggers.sql`; (b) chạy `SET @bypass_tienquyet = 1;` ngay sau khi kết nối (biến này chỉ có hiệu lực trong phiên hiện tại, nên với `generate_data.py` phải gọi lệnh này sau mỗi lần mở kết nối).
- **Bảng `LichSuDiem` không có khóa ngoại**, nên lịch sử còn nguyên khi sinh viên bị xóa. Xóa theo `ON DELETE CASCADE` **không kích hoạt trigger** của bảng con, nên không ghi `LichSuDiem`.

Trên Slave, trigger có tồn tại nhưng **không tự chạy**: binlog dạng ROW chỉ gửi các dòng Master đã tính xong. Ngân đối chiếu bằng cách chạy cùng câu `SELECT` trên Master và hai Slave.

## 7. Đo Replication Lag (script của Hà)

```powershell
pip install pymysql cryptography
python test\lag_test.py --password MẬT_KHẨU --txn 4000 --workers 50 --mode insert
python test\lag_test.py --password MẬT_KHẨU --txn 4000 --workers 50 --mode update
```

- `insert`: ghi vào bảng `bench_lag`, không đụng dữ liệu thật.
- `update`: sửa điểm ngẫu nhiên để kích hoạt trigger, sau đó khôi phục điểm gốc.
- Kết quả in ra màn hình và lưu file `lag_<mode>_<thời gian>.csv`.

Ngân dùng số liệu này cho mục 5.4. Nếu cần so sánh thời gian đáp ứng truy vấn báo cáo trên Master và hai Slave, chạy truy vấn của mục 4.3 qua các cổng 3307, 3308, 3309.

## 8. Làm lại từ đầu

```powershell
docker compose down -v      # XÓA TOÀN BỘ dữ liệu của 3 node
docker compose up -d
```

Sau đó làm lại từ mục 4. Dùng `docker compose down` (không có `-v`) nếu chỉ muốn dừng cụm mà giữ dữ liệu.

## 9. Lỗi thường gặp

| Triệu chứng | Nguyên nhân và cách xử lý |
|---|---|
| `cluster.ps1` báo script bị chặn | Chạy bằng `powershell -ExecutionPolicy Bypass -File .\cluster.ps1` |
| `... chua healthy` | Chờ 30–60 giây rồi chạy lại; xem log bằng `docker compose logs mysql-master` |
| `Slave_IO_Running: Connecting` | Sai mật khẩu `REPL_PASSWORD`, hoặc Master chưa tạo user `repl`; chụp `Last_IO_Error` |
| `Slave_SQL_Running: No` | Xem `Last_SQL_Error`. Thường do có ai đó ghi trực tiếp vào Slave. Nên dựng lại cụm (mục 8) |
| `Error 1267 Illegal mix of collations` | Xem quy tắc 2 ở mục 3 |
| `Table ... doesn't exist` | Sai tên database hoặc import chưa xong; kiểm tra `SHOW DATABASES;` |
| `Error 1290 --super-read-only` | Đang kết nối nhầm vào Slave; đổi cổng về 3307 |
| Cổng 3307/3308/3309 bị chiếm | Đổi cổng bên trái trong `ports:` của `docker-compose.yml` rồi `docker compose up -d` |
| Lỗi `1418 log_bin_trust_function_creators` | Chạy `SET GLOBAL log_bin_trust_function_creators=1;` trên Master |

---

## 10. Việc Ngân cần làm tiếp

Làm tất cả trên **Master (cổng 3307)**. Sau mỗi bước, kiểm tra lại trên Slave 1 và Slave 2.

### 10.1 Cập nhật thiết kế (làm trước, nhanh)

- [ ] Thêm bảng `LichSuDiem` vào ERD (`uet.mwb`) và file DDL `UET_StudentDB.sql`. Nội dung bảng xem trong `sql/02_triggers.sql`.
- [ ] Gửi Hà công thức tính `DiemTongKet` từ `DiemQT` và `DiemThi` (ví dụ 30% và 70%) và xác nhận bảng quy đổi điểm ở mục 6 là bản cuối.
- [ ] Đổi `DB_PORT` trong `.env` của `generate_data.py` về `3307`.

### 10.2 Indexing – mục 3.3 (Tuần 3)

- [ ] B-Tree index cho các khóa ngoại chưa có index (MySQL tự tạo cho khóa ngoại InnoDB, hãy kiểm tra bằng `SHOW INDEX FROM <bảng>`).
- [ ] Index cho trạng thái học vụ (ví dụ `KhenThuongKyLuat(MSSV, Loai)`).
- [ ] Composite index tra cứu bảng điểm theo học kỳ (ví dụ `LopHocPhan(NamHoc, HocKy)`, và index trên `KetQuaHocTap(MaLHP)` nếu cần).
- [ ] Giữ nguyên các index phục vụ trigger tiên quyết: khóa chính `KetQuaHocTap(MSSV, MaLHP)`, `LopHocPhan(MaLHP)`, `DieuKienTienQuyet(MaHP, MaHPTienQuyet)`. Trigger truy vấn theo các index này.
- [ ] Dùng `EXPLAIN` trước và sau khi tạo index, chụp ảnh để đưa vào báo cáo.

### 10.3 Stored Procedure – mục 4.2 (Tuần 3)

- [ ] Tiếp nhận hồ sơ tân sinh viên, có kiểm soát giao dịch (`START TRANSACTION` / `COMMIT` / `ROLLBACK`).
- [ ] Cập nhật điểm thi theo lớp học phần (tự tính `DiemTongKet`, trigger sẽ tự quy đổi điểm chữ, hệ 4 và ghi `LichSuDiem`).
- [ ] Xuất bảng điểm học kỳ kèm GPA và CPA tích lũy.
- [ ] Thống kê danh sách cảnh báo học vụ.
- [ ] Khai báo `COLLATE utf8mb4_unicode_ci` cho tham số kiểu chuỗi để tránh lỗi 1267.
- [ ] Chạy thử từng procedure trên Master rồi đối chiếu kết quả trên hai Slave.

### 10.4 Truy vấn phân tải đọc – mục 4.3

- [ ] Viết bộ truy vấn báo cáo nặng: xét học bổng khuyến khích học tập, thống kê nợ tín chỉ toàn khóa.
- [ ] Tối ưu bằng `EXPLAIN`, lưu file `.sql` để chạy trên cả Master và hai Slave (cổng 3307, 3308, 3309).
- [ ] Ghi thời gian chạy trên từng node cho mục 5.4.

### 10.5 Kiểm thử DDL/DML Sync và Cascade Delete – mục 5.1 (Tuần 4)

- [ ] **DDL Sync:** tạo bảng hoặc thêm cột trên Master, kiểm tra Slave có cùng cấu trúc (`SHOW CREATE TABLE`).
- [ ] **DML Sync:** `INSERT`, `UPDATE`, `DELETE` hồ sơ và điểm trên Master, đối chiếu dữ liệu trên Slave.
- [ ] **Cascade Delete:** xóa 1 sinh viên trên Master, kiểm tra khoảng 30 dòng điểm và dòng kỷ luật của sinh viên đó cũng biến mất trên cả hai Slave. Đếm số dòng trước và sau.
- [ ] Chụp ảnh từng bước để làm "Nhật ký thực nghiệm".

### 10.6 Tuần 4: làm chung với Hà

- [ ] Chạy kiểm thử Trigger và Stored Procedure trên cả Master và Slave (mục 5.2).
- [ ] Cùng chạy `lag_test.py`, ngắt và bật lại SQL Thread, thử ghi vào Slave để thấy `super_read_only` (mục 5.3, 5.4).
- [ ] Thống nhất số liệu cho mục 5.5 (đánh giá tổng hợp).

### 10.7 Nếu gặp vấn đề

Chụp màn hình lệnh đã chạy và thông báo lỗi, gửi cho Hà (kèm kết quả `SHOW SLAVE STATUS\G` nếu liên quan đến replication).
