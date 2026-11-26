# Mô hình dữ liệu `uet_studentdb`

Sơ đồ dưới đây được đối chiếu với cấu trúc trong `data/uet_studentdb.sql`. Các đường nối biểu thị khóa ngoại thật trong dump. `LichSuDiem` giữ dấu vết thay đổi theo nghiệp vụ nhưng cố ý không có khóa ngoại, để lịch sử vẫn còn khi hồ sơ nguồn bị xóa.

```mermaid
erDiagram
    KHOA ||--o{ NGANH : quan_ly
    NGANH ||--o{ CHUONGTRINHDAOTAO : co
    CHUONGTRINHDAOTAO ||--o{ LOPKHOAHOC : ap_dung
    LOPKHOAHOC ||--o{ SINHVIEN : gom
    HOCPHAN ||--o{ LOPHOCPHAN : mo_lop
    HOCPHAN ||--o{ DIEUKIENTIENQUYET : hoc_phan
    HOCPHAN ||--o{ DIEUKIENTIENQUYET : mon_tien_quyet
    SINHVIEN ||--o{ KETQUAHOCTAP : co_diem
    LOPHOCPHAN ||--o{ KETQUAHOCTAP : ghi_nhan
    SINHVIEN ||--o{ KHENTHUONGKYLUAT : co_quyet_dinh

    KHOA {
        varchar MaKhoa PK
        varchar TenKhoa
    }
    NGANH {
        varchar MaNganh PK
        varchar TenNganh
        varchar MaKhoa FK
    }
    CHUONGTRINHDAOTAO {
        varchar MaCTDT PK
        varchar TenCTDT
        int TongTinChi
        varchar MaNganh FK
    }
    LOPKHOAHOC {
        varchar MaLop PK
        varchar TenLop
        varchar KhoaHoc
        varchar MaCTDT FK
    }
    SINHVIEN {
        varchar MSSV PK
        varchar HoTen
        date NgaySinh
        varchar GioiTinh
        varchar CCCD
        varchar Email
        varchar SoDienThoai
        varchar MaLop FK
    }
    HOCPHAN {
        varchar MaHP PK
        varchar TenHP
        int SoTinChi
    }
    LOPHOCPHAN {
        varchar MaLHP PK
        varchar MaHP FK
        int HocKy
        varchar NamHoc
        varchar Nhom
        varchar GiangVien
    }
    DIEUKIENTIENQUYET {
        varchar MaHP PK
        varchar MaHPTienQuyet PK
    }
    KETQUAHOCTAP {
        varchar MSSV PK, FK
        varchar MaLHP PK, FK
        decimal DiemQT
        decimal DiemThi
        decimal DiemTongKet
        varchar DiemChu
        decimal DiemHe4
    }
    KHENTHUONGKYLUAT {
        int MaKTKL PK
        varchar MSSV FK
        varchar Loai
        varchar NoiDung
        date NgayQuyetDinh
        varchar QuyetDinh
    }
    LICHSUDIEM {
        bigint MaLS PK
        varchar MSSV
        varchar MaLHP
        decimal DiemTongKet_Cu
        decimal DiemTongKet_Moi
        varchar NguoiSua
        datetime ThoiGian
    }
```

`DIEUKIENTIENQUYET` có khóa chính ghép `(MaHP, MaHPTienQuyet)` và hai khóa ngoại về `HOCPHAN`. `KETQUAHOCTAP` có khóa chính ghép `(MSSV, MaLHP)`. `LICHSUDIEM` còn lưu các cột `DiemQT_Cu/Moi`, `DiemThi_Cu/Moi` và `DiemChu_Cu/Moi`.

Điểm tổng kết dùng thống nhất `ROUND(0.4 * DiemQT + 0.6 * DiemThi, 2)`. Trigger cập nhật `DiemChu`, `DiemHe4` và ghi lịch sử khi điểm thay đổi; stored procedure `sp_cap_nhat_diem_thi` dùng cùng công thức.
