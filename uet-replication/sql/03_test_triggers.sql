-- ============================================================
-- 03_test_triggers.sql (Ha) - chay TUNG KHOI tren Master (mysql> hoac MySQL Workbench), chup anh ket qua.
-- Sau moi khoi, doi chieu tren Slave1/Slave2 bang cung cau SELECT.
-- ============================================================
USE uet_studentdb;

-- 0. XAC DINH THANG DIEM THAT cua du lieu Ngan (chay TRUOC, tren du lieu chua co trigger).
--    Moi dong cho biet khoang DiemTongKet ung voi tung (DiemChu, DiemHe4). Doi chieu voi fn_diem_chu / fn_diem_he4.
SELECT DiemChu, DiemHe4, MIN(DiemTongKet) AS tu, MAX(DiemTongKet) AS den, COUNT(*) AS so_dong
FROM KetQuaHocTap WHERE DiemTongKet IS NOT NULL
GROUP BY DiemChu, DiemHe4 ORDER BY DiemHe4 DESC;
-- Kiem tra cong thuc DiemTongKet = 0.4*DiemQT + 0.6*DiemThi (ky vong 0 dong lech > 0.01):
SELECT COUNT(*) AS lech_cong_thuc FROM KetQuaHocTap
WHERE DiemTongKet IS NOT NULL AND ABS(DiemTongKet - (0.4*DiemQT + 0.6*DiemThi)) > 0.01;

-- A. Doi chieu du lieu Ngan da sinh voi ham quy doi cua Ha  -> ky vong 0 dong lech
SELECT COUNT(*) AS so_dong_lech
FROM KetQuaHocTap
WHERE DiemTongKet IS NOT NULL
  AND (DiemChu <> fn_diem_chu(DiemTongKet) OR DiemHe4 <> fn_diem_he4(DiemTongKet));

-- B. Kiem tra cac moc bien bang SELECT truc tiep
SELECT d, fn_diem_chu(d) AS chu, fn_diem_he4(d) AS he4
FROM (SELECT 3.99 d UNION ALL SELECT 4.00 UNION ALL SELECT 4.99 UNION ALL SELECT 5.00
      UNION ALL SELECT 7.99 UNION ALL SELECT 8.00 UNION ALL SELECT 8.49 UNION ALL SELECT 8.50 UNION ALL SELECT 8.99 UNION ALL SELECT 9.00 UNION ALL SELECT 10) t;

-- C. Trigger quy doi + nhat ky: sua diem 1 dong, xem diem chu doi theo va LichSuDiem co ban ghi moi
SET @sv  = (SELECT MSSV  FROM KetQuaHocTap WHERE DiemTongKet IS NOT NULL LIMIT 1);
SET @lhp = (SELECT MaLHP FROM KetQuaHocTap WHERE MSSV = @sv AND DiemTongKet IS NOT NULL LIMIT 1);
SET @diem_tong_ket_goc = (SELECT DiemTongKet FROM KetQuaHocTap WHERE MSSV=@sv AND MaLHP=@lhp);
SELECT MSSV, MaLHP, DiemTongKet, DiemChu, DiemHe4 FROM KetQuaHocTap WHERE MSSV=@sv AND MaLHP=@lhp;
UPDATE KetQuaHocTap SET DiemTongKet = 8.7 WHERE MSSV=@sv AND MaLHP=@lhp;
SELECT MSSV, MaLHP, DiemTongKet, DiemChu, DiemHe4 FROM KetQuaHocTap WHERE MSSV=@sv AND MaLHP=@lhp;   -- ky vong A / 3.70
SELECT * FROM LichSuDiem WHERE MSSV=@sv AND MaLHP=@lhp ORDER BY MaLS DESC LIMIT 3;
-- Phuc hoi diem de bo test co the chay lap lai ma khong sua data dau vao.
UPDATE KetQuaHocTap SET DiemTongKet = @diem_tong_ket_goc WHERE MSSV=@sv AND MaLHP=@lhp;
SELECT MSSV, MaLHP, DiemTongKet, DiemChu, DiemHe4 FROM KetQuaHocTap WHERE MSSV=@sv AND MaLHP=@lhp; -- xac nhan diem goc da duoc phuc hoi

-- D. Trigger tien quyet: tim 1 sinh vien CHUA dat mon tien quyet, thu dang ky -> ky vong ERROR 1644 (45000)
SET @mahp = (SELECT MaHP FROM DieuKienTienQuyet LIMIT 1);
SET @lhp2 = (SELECT MaLHP FROM LopHocPhan WHERE MaHP=@mahp LIMIT 1);
SET @sv2  = (SELECT s.MSSV FROM SinhVien s
             WHERE NOT EXISTS (SELECT 1 FROM KetQuaHocTap k
                               JOIN LopHocPhan l ON l.MaLHP=k.MaLHP
                               JOIN DieuKienTienQuyet d ON d.MaHPTienQuyet=l.MaHP AND d.MaHP=@mahp
                               WHERE k.MSSV=s.MSSV AND k.DiemTongKet>=4)
               AND NOT EXISTS (SELECT 1 FROM KetQuaHocTap k2 WHERE k2.MSSV=s.MSSV AND k2.MaLHP=@lhp2)
             LIMIT 1);
SELECT @mahp AS hoc_phan, @lhp2 AS lop_hoc_phan, @sv2 AS sinh_vien;
INSERT INTO KetQuaHocTap (MSSV, MaLHP) VALUES (@sv2, @lhp2);      -- phai bi chan

-- E. Doi chieu tren Slave (chay o mysql-slave1 va mysql-slave2):
--    SELECT MSSV, MaLHP, DiemTongKet, DiemChu, DiemHe4 FROM KetQuaHocTap WHERE MSSV='<@sv>' AND MaLHP='<@lhp>';
--    SELECT COUNT(*) FROM LichSuDiem;
--    SHOW TRIGGERS;   -- Slave co dinh nghia trigger (do DDL nhan ban) nhung KHONG tu kich hoat khi binlog_format=ROW:
--                     -- Slave chi nhan san cac dong da duoc Master tinh xong (gom ca ban ghi LichSuDiem).
