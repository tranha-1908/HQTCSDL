# Dump dữ liệu chuẩn

`uet_studentdb.sql` là đường dẫn seed mà script của dự án sử dụng. Dump đính kèm ban đầu là seed gốc; người chạy có thể chọn thay bằng dữ liệu synthetic sau khi sinh.

Bảng dưới mô tả seed gốc ban đầu, không phải số liệu cố định cho mọi lần chạy. Khi chọn dùng dữ liệu synthetic, script sao lưu file hiện hành vào `data/archive/` rồi thay `data/uet_studentdb.sql`. Dữ liệu mới có số dòng/hash khác; xem transcript sinh dữ liệu, evidence stage 1–3 và `Get-FileHash` để ghi nhận lần chạy cụ thể. Stage 3 xuất lại dump đầy đủ có các đối tượng thực nghiệm (trigger, procedure, lịch sử) vào đường dẫn seed đó.

| Thuộc tính | Giá trị của bản đang đóng gói |
|---|---|
| Database | `uet_studentdb` |
| Bảng điểm `ketquahoctap` | 569.601 dòng |
| Công thức | `DiemTongKet = ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)` |
| Sai lệch công thức trong 569.601 dòng có đủ điểm | 0 |
| `SET GTID_PURGED` | Không có |
| SHA-256 | `43C9772FE3602FC489A6FABAA4529ACD95B69D7309258615F59355F67334FFC0` |

Stage 1 nạp dump đang chọn vào Master. Stage 2 kiểm tra/chuẩn hóa điểm idempotent. Sau khi cài trigger, index và procedure, stage 3 xuất lại dump từ trạng thái sạch bằng `mysqldump --set-gtid-purged=OFF`; stage chỉ thay file seed khi dump mới xuất thành công, có dữ liệu điểm và không chứa GTID.

Các file dump lịch sử, nếu có trong `archive`, chỉ để đối chiếu thủ công. Chúng không được stage hoặc script đóng gói sử dụng. Bản sao lưu có GTID trong `backup` dành riêng cho PITR và tạo Slave mới, không dùng làm dump khởi tạo.
