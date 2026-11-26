-- Schema riêng cho dữ liệu giả; không phải dump seed replication.
CREATE DATABASE IF NOT EXISTS uet_studentdb_synthetic
CHARACTER SET utf8mb4
COLLATE utf8mb4_unicode_ci;

USE uet_studentdb_synthetic;

-- =====================================================
-- 1. KHOA
-- =====================================================
CREATE TABLE Khoa (
    MaKhoa VARCHAR(20) PRIMARY KEY,
    TenKhoa VARCHAR(100) NOT NULL
) ENGINE = InnoDB;


-- =====================================================
-- 2. NGANH
-- =====================================================
CREATE TABLE Nganh (
    MaNganh VARCHAR(20) PRIMARY KEY,
    TenNganh VARCHAR(150) NOT NULL,
    MaKhoa VARCHAR(20) NOT NULL,

    CONSTRAINT FK_Nganh_Khoa
        FOREIGN KEY (MaKhoa)
        REFERENCES Khoa(MaKhoa)
) ENGINE = InnoDB;


-- =====================================================
-- 3. CHUONG_TRINH_DAO_TAO
-- =====================================================
CREATE TABLE ChuongTrinhDaoTao (
    MaCTDT VARCHAR(30) PRIMARY KEY,
    TenCTDT VARCHAR(150) NOT NULL,
    TongTinChi INT NOT NULL,
    MaNganh VARCHAR(20) NOT NULL,

    CONSTRAINT CK_CTDT_TinChi
        CHECK (TongTinChi > 0),

    CONSTRAINT FK_CTDT_Nganh
        FOREIGN KEY (MaNganh)
        REFERENCES Nganh(MaNganh)
) ENGINE = InnoDB;


-- =====================================================
-- 4. LOP_KHOA_HOC
-- =====================================================
CREATE TABLE LopKhoaHoc (
    MaLop VARCHAR(50) PRIMARY KEY,
    TenLop VARCHAR(100) NOT NULL,
    KhoaHoc VARCHAR(20) NOT NULL,
    MaCTDT VARCHAR(30) NOT NULL,

    CONSTRAINT FK_LopKhoaHoc_CTDT
        FOREIGN KEY (MaCTDT)
        REFERENCES ChuongTrinhDaoTao(MaCTDT)
) ENGINE = InnoDB;


-- =====================================================
-- 5. SINH_VIEN
-- =====================================================
CREATE TABLE SinhVien (
    MSSV VARCHAR(20) PRIMARY KEY,
    HoTen VARCHAR(100) NOT NULL,
    NgaySinh DATE NOT NULL,
    GioiTinh VARCHAR(10),
    CCCD VARCHAR(20) NOT NULL UNIQUE,
    Email VARCHAR(100) NOT NULL UNIQUE,
    SoDienThoai VARCHAR(15),
    MaLop VARCHAR(50) NOT NULL,

    CONSTRAINT CK_SinhVien_GioiTinh
        CHECK (GioiTinh IN ('Nam', 'Nu', 'Khac')),

    CONSTRAINT FK_SinhVien_Lop
        FOREIGN KEY (MaLop)
        REFERENCES LopKhoaHoc(MaLop)
) ENGINE = InnoDB;


-- =====================================================
-- 6. HOC_PHAN
-- =====================================================
CREATE TABLE HocPhan (
    MaHP VARCHAR(20) PRIMARY KEY,
    TenHP VARCHAR(200) NOT NULL,
    SoTinChi INT NOT NULL,

    CONSTRAINT CK_HocPhan_TinChi
        CHECK (SoTinChi > 0)
) ENGINE = InnoDB;


-- =====================================================
-- 7. DIEU_KIEN_TIEN_QUYET
-- =====================================================
CREATE TABLE DieuKienTienQuyet (
    MaHP VARCHAR(20) NOT NULL,
    MaHPTienQuyet VARCHAR(20) NOT NULL,

    PRIMARY KEY (MaHP, MaHPTienQuyet),

    CONSTRAINT FK_TienQuyet_HocPhan
        FOREIGN KEY (MaHP)
        REFERENCES HocPhan(MaHP),

    CONSTRAINT FK_TienQuyet_HocPhan_TienQuyet
        FOREIGN KEY (MaHPTienQuyet)
        REFERENCES HocPhan(MaHP),

    CONSTRAINT CK_TienQuyet_KhacNhau
        CHECK (MaHP <> MaHPTienQuyet)
) ENGINE = InnoDB;


-- =====================================================
-- 8. LOP_HOC_PHAN
-- =====================================================
CREATE TABLE LopHocPhan (
    MaLHP VARCHAR(50) PRIMARY KEY,
    MaHP VARCHAR(20) NOT NULL,
    HocKy INT NOT NULL,
    NamHoc VARCHAR(20) NOT NULL,
    Nhom VARCHAR(20),
    GiangVien VARCHAR(100),

    CONSTRAINT CK_LHP_HocKy
        CHECK (HocKy IN (1, 2, 3)),

    CONSTRAINT FK_LHP_HocPhan
        FOREIGN KEY (MaHP)
        REFERENCES HocPhan(MaHP)
) ENGINE = InnoDB;


-- =====================================================
-- 9. KET_QUA_HOC_TAP
-- =====================================================
CREATE TABLE KetQuaHocTap (
    MSSV VARCHAR(20) NOT NULL,
    MaLHP VARCHAR(50) NOT NULL,

    DiemQT DECIMAL(4,2),
    DiemThi DECIMAL(4,2),
    DiemTongKet DECIMAL(4,2),
    DiemChu VARCHAR(2),
    DiemHe4 DECIMAL(3,2),

    PRIMARY KEY (MSSV, MaLHP),

    CONSTRAINT FK_KQHT_SinhVien
        FOREIGN KEY (MSSV)
        REFERENCES SinhVien(MSSV)
        ON DELETE CASCADE,

    CONSTRAINT FK_KQHT_LopHocPhan
        FOREIGN KEY (MaLHP)
        REFERENCES LopHocPhan(MaLHP)
        ON DELETE CASCADE,

    CONSTRAINT CK_KQHT_DiemQT
        CHECK (DiemQT IS NULL OR (DiemQT >= 0 AND DiemQT <= 10)),

    CONSTRAINT CK_KQHT_DiemThi
        CHECK (DiemThi IS NULL OR (DiemThi >= 0 AND DiemThi <= 10)),

    CONSTRAINT CK_KQHT_DiemTongKet
        CHECK (
            DiemTongKet IS NULL
            OR (DiemTongKet >= 0 AND DiemTongKet <= 10)
        ),

    CONSTRAINT CK_KQHT_DiemHe4
        CHECK (
            DiemHe4 IS NULL
            OR (DiemHe4 >= 0 AND DiemHe4 <= 4)
        )
) ENGINE = InnoDB;


-- =====================================================
-- 10. KHEN_THUONG_KY_LUAT
-- =====================================================
CREATE TABLE KhenThuongKyLuat (
    MaKTKL INT AUTO_INCREMENT PRIMARY KEY,
    MSSV VARCHAR(20) NOT NULL,
    Loai VARCHAR(20) NOT NULL,
    NoiDung VARCHAR(500) NOT NULL,
    NgayQuyetDinh DATE,
    QuyetDinh VARCHAR(100),

    CONSTRAINT CK_KTKL_Loai
        CHECK (Loai IN ('Khen thuong', 'Ky luat')),

    CONSTRAINT FK_KTKL_SinhVien
        FOREIGN KEY (MSSV)
        REFERENCES SinhVien(MSSV)
        ON DELETE CASCADE
) ENGINE = InnoDB;
