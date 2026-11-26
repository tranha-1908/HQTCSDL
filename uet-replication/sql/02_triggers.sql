-- ============================================================
-- 02_triggers.sql  (Ha - muc 4.1)  Chay tren MASTER, sau khi da import du lieu.
-- Noi dung: bang LichSuDiem, 2 ham quy doi diem, 3 trigger tren KetQuaHocTap
-- File viet khong dau (ASCII) de tranh loi ma hoa khi chay qua Windows.
-- Thang diem (khop du lieu + thu tuc cua Ngan, co A+):
--   >=9.0 A+/4.0, >=8.5 A/3.7, >=8.0 B+/3.5, >=7.0 B/3.0, >=6.5 C+/2.5,
--   >=5.5 C/2.0,  >=5.0 D+/1.5, >=4.0 D/1.0, <4.0 F/0.0
-- LUU Y: truoc khi chay, doi chieu bang cau GROUP BY trong 03_test_triggers.sql (khoi 0) voi du lieu that.
-- ============================================================

CREATE TABLE IF NOT EXISTS LichSuDiem (
  MaLS           BIGINT AUTO_INCREMENT PRIMARY KEY,
  MSSV           VARCHAR(20) NOT NULL,
  MaLHP          VARCHAR(50) NOT NULL,
  DiemQT_Cu      DECIMAL(4,2), DiemQT_Moi      DECIMAL(4,2),
  DiemThi_Cu     DECIMAL(4,2), DiemThi_Moi     DECIMAL(4,2),
  DiemTongKet_Cu DECIMAL(4,2), DiemTongKet_Moi DECIMAL(4,2),
  DiemChu_Cu     VARCHAR(2),   DiemChu_Moi     VARCHAR(2),
  NguoiSua       VARCHAR(100),
  ThoiGian       DATETIME DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_lsd_sv_lhp (MSSV, MaLHP)      -- khong co FK: lich su van con khi sinh vien bi xoa (CASCADE)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Dong bo collation voi cac bang trong file dump cua Ngan (utf8mb4_unicode_ci).
-- Neu bang LichSuDiem da tao truoc do voi collation khac, lenh nay chuyen lai (chay nhieu lan van an toan).
ALTER TABLE LichSuDiem CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER DATABASE CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP TRIGGER  IF EXISTS trg_kqht_bi;
DROP TRIGGER  IF EXISTS trg_kqht_bu;
DROP TRIGGER  IF EXISTS trg_kqht_au;
DROP FUNCTION IF EXISTS fn_diem_chu;
DROP FUNCTION IF EXISTS fn_diem_he4;

DELIMITER $$

CREATE FUNCTION fn_diem_chu(d DECIMAL(4,2)) RETURNS VARCHAR(2) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci
DETERMINISTIC NO SQL
BEGIN
  IF d IS NULL THEN RETURN NULL; END IF;
  RETURN CASE
    WHEN d >= 9.0 THEN 'A+'
    WHEN d >= 8.5 THEN 'A'
    WHEN d >= 8.0 THEN 'B+'
    WHEN d >= 7.0 THEN 'B'
    WHEN d >= 6.5 THEN 'C+'
    WHEN d >= 5.5 THEN 'C'
    WHEN d >= 5.0 THEN 'D+'
    WHEN d >= 4.0 THEN 'D'
    ELSE 'F' END;
END$$

CREATE FUNCTION fn_diem_he4(d DECIMAL(4,2)) RETURNS DECIMAL(3,2)
DETERMINISTIC NO SQL
BEGIN
  IF d IS NULL THEN RETURN NULL; END IF;
  RETURN CASE
    WHEN d >= 9.0 THEN 4.0
    WHEN d >= 8.5 THEN 3.7
    WHEN d >= 8.0 THEN 3.5
    WHEN d >= 7.0 THEN 3.0
    WHEN d >= 6.5 THEN 2.5
    WHEN d >= 5.5 THEN 2.0
    WHEN d >= 5.0 THEN 1.5
    WHEN d >= 4.0 THEN 1.0
    ELSE 0.0 END;
END$$

-- (1) Truoc khi them dong: kiem tra tien quyet + quy doi diem
CREATE TRIGGER trg_kqht_bi BEFORE INSERT ON KetQuaHocTap FOR EACH ROW
BEGIN
  DECLARE v_mahp VARCHAR(20);
  DECLARE v_thieu INT DEFAULT 0;
  DECLARE v_msg VARCHAR(128);

  -- Dat @bypass_tienquyet = 1 trong phien lam viec neu can nap lai du lieu hang loat
  IF COALESCE(@bypass_tienquyet, 0) = 0 THEN
    SELECT MaHP INTO v_mahp FROM LopHocPhan WHERE MaLHP = NEW.MaLHP;

    SELECT COUNT(*) INTO v_thieu
    FROM DieuKienTienQuyet d
    WHERE d.MaHP = v_mahp
      AND NOT EXISTS (
        SELECT 1
        FROM KetQuaHocTap k JOIN LopHocPhan l ON l.MaLHP = k.MaLHP
        WHERE k.MSSV = NEW.MSSV
          AND l.MaHP = d.MaHPTienQuyet
          AND k.DiemTongKet >= 4.0);        -- da dat (>= D)

    IF v_thieu > 0 THEN
      SET v_msg = CONCAT('Chua dat mon tien quyet cua hoc phan ', v_mahp);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
  END IF;

  IF NEW.DiemTongKet IS NOT NULL THEN
    SET NEW.DiemChu = fn_diem_chu(NEW.DiemTongKet);
    SET NEW.DiemHe4 = fn_diem_he4(NEW.DiemTongKet);
  END IF;
END$$

-- (2) Truoc khi sua dong: quy doi lai diem chu / he 4
CREATE TRIGGER trg_kqht_bu BEFORE UPDATE ON KetQuaHocTap FOR EACH ROW
BEGIN
  IF NEW.DiemTongKet IS NULL THEN
    SET NEW.DiemChu = NULL;
    SET NEW.DiemHe4 = NULL;
  ELSE
    SET NEW.DiemChu = fn_diem_chu(NEW.DiemTongKet);
    SET NEW.DiemHe4 = fn_diem_he4(NEW.DiemTongKet);
  END IF;
END$$

-- (3) Sau khi sua: ghi nhat ky bien dong diem
CREATE TRIGGER trg_kqht_au AFTER UPDATE ON KetQuaHocTap FOR EACH ROW
BEGIN
  IF NOT (OLD.DiemQT <=> NEW.DiemQT AND OLD.DiemThi <=> NEW.DiemThi
          AND OLD.DiemTongKet <=> NEW.DiemTongKet) THEN
    INSERT INTO LichSuDiem (MSSV, MaLHP,
        DiemQT_Cu, DiemQT_Moi, DiemThi_Cu, DiemThi_Moi,
        DiemTongKet_Cu, DiemTongKet_Moi, DiemChu_Cu, DiemChu_Moi, NguoiSua)
    VALUES (NEW.MSSV, NEW.MaLHP,
        OLD.DiemQT, NEW.DiemQT, OLD.DiemThi, NEW.DiemThi,
        OLD.DiemTongKet, NEW.DiemTongKet, OLD.DiemChu, NEW.DiemChu, CURRENT_USER());
  END IF;
END$$

DELIMITER ;
