# Minh chứng sinh dữ liệu giả

Lưu minh chứng sau mỗi lần tự chạy bộ sinh tại `data/synthetic/`:

- transcript từ lúc kết nối database đến thông báo hoàn tất;
- phiên bản Python, MySQL và thư viện Faker/mysql-connector-python;
- giá trị cấu hình không nhạy cảm (host có thể ẩn nếu cần), `STUDENT_SCALE`, cohort và snapshot năm học;
- kết quả `COUNT(*)` của các bảng chính, tối thiểu `SinhVien`, `HocPhan`, `KetQuaHocTap`;
- SHA-256 của schema và thời điểm chạy.

Không lưu file `.env`, mật khẩu, dữ liệu cá nhân thật, hoặc ảnh chụp có thông tin xác thực. Chưa có kết quả nào được tạo sẵn trong thư mục này.
