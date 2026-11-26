-- file nay em lam phan index (muc 3.3). dang chay o local 3306, khi co cum thi len Master 3307.
-- index la DDL nen chi tao tren Master, no tu nhan ban sang Slave (DDL Sync), dung tao tay tren Slave.
-- so lieu duoi day la seed goc; neu chon seed synthetic, dung COUNT(*) va EXPLAIN cua lan chay de bao cao.
-- chay tung khoi roi chup anh ket qua, truoc va sau khi tao index, de dua vao bao cao tuan 3.

use uet_studentdb;

-- ------------------- khoi 0: xem index dang co -------------------
-- InnoDB tu sinh index cho cac khoa ngoai (MaLHP, MaLop, MSSV...) nen nhieu cho da co san.
show index from ketquahoctap;
show index from lophocphan;
show index from sinhvien;
show index from khenthuongkyluat;
show index from dieukientienquyet;

-- cap nhat thong ke de duong ke EXPLAIN uoc luong dung dan
analyze table ketquahoctap, lophocphan, sinhvien, khenthuongkyluat, hocphan;

-- ------------------- khoi 1: EXPLAIN truoc khi tao index -------------------
-- chu y cot type (ALL la quet toan bang, rat cham) va rows (so dong se doc).

-- Q1: lay lop hoc phan mo trong 1 hoc ky. chua co index thi quet het bang.
explain select MaLHP, MaHP, Nhom, GiangVien
from lophocphan
where NamHoc = '2024-2025' and HocKy = 1;

-- Q2: GPA hoc ky 1 nam 2024-2025 theo tung SV (cau nang, join 3 bang).
--     AVG o day chi de demo index, GPA that tinh theo tin chi lam ben 05_procedures.
explain select kq.MSSV, sum(hp.SoTinChi) as tin_chi, round(avg(kq.DiemHe4), 2) as gpa_ky
from lophocphan lhp
join ketquahoctap kq on kq.MaLHP = lhp.MaLHP
join hocphan hp on hp.MaHP = lhp.MaHP
where lhp.NamHoc = '2024-2025' and lhp.HocKy = 1
group by kq.MSSV;

-- Q3: bang diem cua 1 SV trong 1 hoc ky (MSSV that 22020001, co du lieu).
explain select hp.MaHP, hp.TenHP, hp.SoTinChi, kq.DiemTongKet, kq.DiemChu, kq.DiemHe4
from ketquahoctap kq
join lophocphan lhp on lhp.MaLHP = kq.MaLHP
join hocphan hp on hp.MaHP = lhp.MaHP
where kq.MSSV = '22020001' and lhp.NamHoc = '2023-2024' and lhp.HocKy = 1;

-- Q4: dem ky luat cua 1 SV (MSSV that co ky luat; bang nho co 200 dong).
explain select count(*) from khenthuongkyluat
where MSSV = '25021796' and Loai = 'Ky luat';

-- Q5: liet ke danh sach ky luat (loc theo Loai).
explain select MSSV, NoiDung from khenthuongkyluat where Loai = 'Ky luat';

-- ------------------- khoi 2: tao index -------------------

-- (1) cai chinh: tim lop hoc phan / bang diem theo hoc ky (Q1, Q2).
create index idx_lhp_namhoc_hocky on lophocphan (NamHoc, HocKy);

-- (2) tra trang thai hoc vu cua mot SV (Q4).
create index idx_ktkl_mssv_loai on khenthuongkyluat (MSSV, Loai);

-- (3) loc theo Loai (Q5). cai nay it hieu qua vi Loai chi co 2 gia tri,
--     88/200 = 44% bang thuoc 1 loai -> optimizer co khi van chon quet bang.
--     giu lai de co dan chung ve selectivity khi trinh bay.
create index idx_ktkl_loai on khenthuongkyluat (Loai);

-- (4) tuy chon - covering index cho Q2, doc thang tu index khong can mo bang:
-- create index idx_kqht_malhp_mssv_he4 on ketquahoctap (MaLHP, MSSV, DiemHe4);

-- khong dong vao cac index ma trigger tien quyet cua Ha dang dung:
--   PK ketquahoctap(MSSV, MaLHP), PK lophocphan(MaLHP), PK dieukientienquyet(MaHP, MaHPTienQuyet).

analyze table lophocphan, khenthuongkyluat;

-- ------------------- khoi 3: EXPLAIN sau khi tao index -------------------
-- so voi khoi 1: Q1 chuyen tu ALL sang ref, key=idx_lhp_namhoc_hocky, rows tu ~12283 xuong ~1803.
-- Q2 dung idx_lhp thay vi quet ca bang; Q5 co khi van ALL do selectivity thap.
explain select MaLHP, MaHP, Nhom, GiangVien
from lophocphan
where NamHoc = '2024-2025' and HocKy = 1;

explain select kq.MSSV, sum(hp.SoTinChi) as tin_chi, round(avg(kq.DiemHe4), 2) as gpa_ky
from lophocphan lhp
join ketquahoctap kq on kq.MaLHP = lhp.MaLHP
join hocphan hp on hp.MaHP = lhp.MaHP
where lhp.NamHoc = '2024-2025' and lhp.HocKy = 1
group by kq.MSSV;

explain select hp.MaHP, hp.TenHP, hp.SoTinChi, kq.DiemTongKet, kq.DiemChu, kq.DiemHe4
from ketquahoctap kq
join lophocphan lhp on lhp.MaLHP = kq.MaLHP
join hocphan hp on hp.MaHP = lhp.MaHP
where kq.MSSV = '22020001' and lhp.NamHoc = '2023-2024' and lhp.HocKy = 1;

explain select count(*) from khenthuongkyluat
where MSSV = '25021796' and Loai = 'Ky luat';

explain select MSSV, NoiDung from khenthuongkyluat where Loai = 'Ky luat';

-- ------------------- khoi 3b: EXPLAIN ANALYZE do thoi gian that -------------------
-- lenh nay chay that query (khong chi lap ke hoach) -> co actual time de so sanh. MySQL 8.0.18+
explain analyze select MaLHP, MaHP, Nhom, GiangVien
from lophocphan
where NamHoc = '2024-2025' and HocKy = 1;

explain analyze select kq.MSSV, sum(hp.SoTinChi) as tin_chi, round(avg(kq.DiemHe4), 2) as gpa_ky
from lophocphan lhp
join ketquahoctap kq on kq.MaLHP = lhp.MaLHP
join hocphan hp on hp.MaHP = lhp.MaHP
where lhp.NamHoc = '2024-2025' and lhp.HocKy = 1
group by kq.MSSV;

-- ------------------- khoi 4: kiem tra nhan ban sang Slave (khi co cum) -------------------
-- chay tren Slave 1 (cong host 3307) / Slave 2 (cong host 3308), phai thay du 3 index moi:
-- show index from lophocphan;
-- show index from khenthuongkyluat;

-- ------------------- rollback (neu muon do lai trang thai "truoc") -------------------
-- drop index idx_lhp_namhoc_hocky on lophocphan;
-- drop index idx_ktkl_mssv_loai on khenthuongkyluat;
-- drop index idx_ktkl_loai on khenthuongkyluat;
