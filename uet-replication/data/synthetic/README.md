# Bộ sinh dữ liệu giả

## Mục đích và ranh giới

Thư mục này chứa bộ sinh dữ liệu nhận từ nhóm, dùng Faker và dữ liệu CTĐT đầu vào tùy chọn để tạo dữ liệu học tập giả rồi ghi trực tiếp vào MySQL. Đây là nguồn minh chứng riêng cho việc sinh dữ liệu tổng hợp; **không phải** nguồn seed cho các stage replication.

- `generate_data.py`: sinh dữ liệu và chèn vào database.
- `UET_StudentDB.sql`: chỉ tạo schema 10 bảng; database đích là `uet_studentdb_synthetic` để tách biệt với database replication `uet_studentdb`.
- `requirements.txt`: thư viện Python riêng của bộ sinh.
- `.env.example`: cấu hình kết nối riêng. Không dùng hoặc chia sẻ `.env` thật.
- `ctdt/`: các CTĐT được cung cấp, cùng file nền `_base_cntt.txt` dùng qua `@include`.

File dump chuẩn duy nhất của replication vẫn là [`../uet_studentdb.sql`](../uet_studentdb.sql), có trigger và bảng lịch sử riêng. Không nạp schema trong thư mục này vào cụm đang dùng cho thí nghiệm replication.

## Công thức điểm

Script tính `DiemTongKet = ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)`, thống nhất với dump chuẩn. Hàm dùng `Decimal` và `ROUND_HALF_UP` để khớp cách MySQL làm tròn ở nửa cent, tránh sai khác do `round()` kiểu bankers rounding của Python. `DiemChu` và `DiemHe4` được suy ra từ điểm tổng kết.

## Yêu cầu và thiết lập

- Windows/PowerShell, Python 3.9 trở lên và một MySQL 8.0 đang chạy.
- Dùng một MySQL instance riêng, không phải container Master của cụm replication. Dù database có tên riêng, thao tác trên Master vẫn được nhân bản sang Slave và làm thay đổi thí nghiệm.
- Cổng MySQL phải truy cập được từ máy chạy Python. Với MySQL trong Docker, dùng cổng host đã publish.

Tại thư mục gốc dự án:

```powershell
python -m venv .venv-synthetic
.\.venv-synthetic\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r .\data\synthetic\requirements.txt
Copy-Item .\data\synthetic\.env.example .\data\synthetic\.env
notepad .\data\synthetic\.env
```

Điền đúng `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`. Database được cố định là `uet_studentdb_synthetic` trong script và schema để ngăn ghi nhầm vào seed replication. Không đặt bí mật vào lệnh hoặc ảnh chụp.

## Tạo schema và sinh dữ liệu

Nạp schema vào **máy MySQL đích riêng cho dữ liệu giả**. Với MySQL trong container, từ thư mục gốc chạy:

```powershell
docker cp .\data\synthetic\UET_StudentDB.sql <mysql-container>:/tmp/UET_StudentDB.sql
docker exec -it <mysql-container> mysql -uroot -p
```

Thay `<mysql-container>` bằng tên container. Trong MySQL shell nhập `SOURCE /tmp/UET_StudentDB.sql;` rồi `exit`. Nhập mật khẩu tại prompt, không thêm mật khẩu vào câu lệnh. Nếu MySQL chạy cục bộ trên Windows, mở client tương tác:

```powershell
mysql -h 127.0.0.1 -P 3306 -u root -p
```

Trong shell nhập `SOURCE D:/HQTCSDL/uet-replication/data/synthetic/UET_StudentDB.sql;` (đổi theo đường dẫn thực tế), rồi `exit`. Sau đó chạy `python .\data\synthetic\generate_data.py` từ PowerShell. Script đọc kết nối từ `data\synthetic\.env`, sinh dữ liệu rồi hỏi có xóa dữ liệu cũ trước khi chèn không. Trả lời `y` để thay toàn bộ dữ liệu bảng của schema này; giao dịch xóa/chèn được commit cùng nhau và rollback nếu lỗi. Trả lời `n` chỉ phù hợp khi database trống hoặc khóa không xung đột; khóa trùng sẽ báo lỗi. Không chạy trên database quan trọng.

## Đối chiếu và lưu minh chứng

Sau khi hoàn tất, kiểm tra số dòng trên đúng database:

```powershell
docker exec -it <mysql-container> mysql -uroot -p uet_studentdb_synthetic -e "SELECT 'SinhVien' AS bang, COUNT(*) AS so_dong FROM SinhVien UNION ALL SELECT 'HocPhan', COUNT(*) FROM HocPhan UNION ALL SELECT 'KetQuaHocTap', COUNT(*) FROM KetQuaHocTap;"
```

Lưu transcript terminal, đầu ra phiên bản Python/thư viện, thông số không bí mật, kết quả đếm bảng và hash schema vào `evidence/data_sinh_gia/`. Không lưu `.env`, password, hoặc dữ liệu cá nhân thật. Có thể ghi lại:

```powershell
python --version
python -m pip freeze
Get-FileHash .\data\synthetic\UET_StudentDB.sql -Algorithm SHA256
```

Sau khi chèn thành công, script hỏi có dùng bộ dữ liệu mới làm seed thực nghiệm hay không:

- Chọn `y`: script xuất schema 10 bảng và dữ liệu vào file tạm, sao lưu dump hiện hành thành `data/archive/uet_studentdb_before_synthetic_<thời-điểm>.sql`, rồi thay `data/uet_studentdb.sql`. Script in ra cả đường dẫn backup và SHA-256 dump mới.
- Chọn `n`: giữ nguyên dump hiện hành; dữ liệu mới chỉ ở database synthetic.

Để chạy thực nghiệm với seed mới, từ thư mục gốc chạy `powershell -ExecutionPolicy Bypass -File .\chay_lai_tu_dau.ps1 -NoSnap`. Stage 1 nạp `data/uet_studentdb.sql` vào cụm, nhưng lệnh này xóa volume MySQL hiện tại trước khi dựng lại. Nếu cần giữ cụm đang chạy, sao lưu dữ liệu phù hợp trước. Stage 2 chuẩn hóa điểm; stage 3 tạo `LichSuDiem`, trigger, index và procedure rồi xuất lại dump đầy đủ vào cùng đường dẫn. Các lượt chạy hai máy cũng dùng dump ở đường dẫn đó.

`evidence/data_sinh_gia/README.md` ghi danh sách minh chứng nên thu. Không tạo sẵn minh chứng giả; thư mục chỉ nhận kết quả sau khi người dùng tự chạy bộ sinh.

## Tùy chỉnh và giới hạn

Các tham số như `STUDENT_SCALE`, cohort, snapshot năm học và số lượng khen thưởng được khai báo đầu file. Khi thay đổi, ghi lại giá trị đã dùng cùng minh chứng. Hiện script dùng trực tiếp CTĐT cho `CN1`, `CN2`, `CN8`, `CN14`, `CN15`, `CN17`, `CN22`; các ngành còn lại dùng CTĐT tự sinh dự phòng. `_base_cntt.txt` là file include bắt buộc cho một số CTĐT họ CNTT, nên giữ cùng thư mục. `CN23.txt` (CNTT chất lượng cao) và `CN24.txt` (CNTT định hướng Nhật Bản) được giữ làm nguồn tham khảo và để tránh trùng mã học phần, nhưng chưa được gán vào danh sách ngành/phân bổ sinh viên trong code. Muốn tạo sinh viên thuộc hai chương trình này cần xác định cách phân bổ riêng trước khi sửa cấu hình. Tên/mã và dữ liệu Faker chỉ phục vụ kiểm thử, không đại diện hồ sơ người học thật.
