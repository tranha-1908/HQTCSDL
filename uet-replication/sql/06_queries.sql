-- file nay em lam bo truy van bao cao nang (muc 4.3 / 10.4), phuc vu phan tai doc Master/Slave.
-- hai cau duoi day deu aggregate tren toan bo ketquahoctap (~569k dong) nen chay nang ->
-- day la loai truy van nen day sang Slave cho nhe Master.
-- local 3306 bay gio; khi co cum thi chay tren 3 node roi ghi thoi gian tung node (muc 5.4).
-- day la SELECT thuan doc nen chay tren Slave van ok (super_read_only chi chan ghi).

use uet_studentdb;
set names utf8mb4 collate utf8mb4_unicode_ci;

-- ------------------- Q1: xet hoc bong khuyen khich hoc tap -------------------
-- lay SV co CPA >= 3.2, khong co mon nao duoi 4.0 (khong no), va khong bi ky luat.
-- sap xep theo CPA giam dan, lay top 20.

explain
select sv.MSSV, sv.HoTen, ng.TenNganh, lk.KhoaHoc,
       round(agg.CPA, 2) as CPA, agg.TinChiDat, agg.TinChiNo
from sinhvien sv
join lopkhoahoc        lk on lk.MaLop   = sv.MaLop
join chuongtrinhdaotao ct on ct.MaCTDT  = lk.MaCTDT
join nganh             ng on ng.MaNganh = ct.MaNganh
join (
    select kq.MSSV,
           sum(kq.DiemHe4 * hp.SoTinChi) / sum(hp.SoTinChi) as CPA,
           sum(case when kq.DiemTongKet >= 4.0 then hp.SoTinChi else 0 end) as TinChiDat,
           sum(case when kq.DiemTongKet <  4.0 then hp.SoTinChi else 0 end) as TinChiNo
    from ketquahoctap kq
    join lophocphan lhp on lhp.MaLHP = kq.MaLHP
    join hocphan     hp on hp.MaHP   = lhp.MaHP
    where kq.DiemHe4 is not null
    group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
left join (
    select MSSV, count(*) as SoKyLuat
    from khenthuongkyluat where Loai = 'Ky luat' group by MSSV
) kl on kl.MSSV = sv.MSSV
where agg.CPA >= 3.2
  and agg.TinChiNo = 0
  and ifnull(kl.SoKyLuat, 0) = 0
order by agg.CPA desc, agg.TinChiDat desc
limit 20;

-- chay lay ket qua
select sv.MSSV, sv.HoTen, ng.TenNganh, lk.KhoaHoc,
       round(agg.CPA, 2) as CPA, agg.TinChiDat, agg.TinChiNo
from sinhvien sv
join lopkhoahoc        lk on lk.MaLop   = sv.MaLop
join chuongtrinhdaotao ct on ct.MaCTDT  = lk.MaCTDT
join nganh             ng on ng.MaNganh = ct.MaNganh
join (
    select kq.MSSV,
           sum(kq.DiemHe4 * hp.SoTinChi) / sum(hp.SoTinChi) as CPA,
           sum(case when kq.DiemTongKet >= 4.0 then hp.SoTinChi else 0 end) as TinChiDat,
           sum(case when kq.DiemTongKet <  4.0 then hp.SoTinChi else 0 end) as TinChiNo
    from ketquahoctap kq
    join lophocphan lhp on lhp.MaLHP = kq.MaLHP
    join hocphan     hp on hp.MaHP   = lhp.MaHP
    where kq.DiemHe4 is not null
    group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
left join (
    select MSSV, count(*) as SoKyLuat
    from khenthuongkyluat where Loai = 'Ky luat' group by MSSV
) kl on kl.MSSV = sv.MSSV
where agg.CPA >= 3.2
  and agg.TinChiNo = 0
  and ifnull(kl.SoKyLuat, 0) = 0
order by agg.CPA desc, agg.TinChiDat desc
limit 20;

-- ------------------- Q2: thong ke no tin chi toan khoa -------------------
-- dem theo tung khoa hoc: bao nhieu SV, trung binh no bao nhieu tin chi,
-- co bao nhieu SV dang con mon chua dat. phong dao tao dung de biet khoa/lop nao yeu.

explain
select lk.KhoaHoc,
       count(*)                                            as SoSV,
       round(avg(agg.TinChiNo), 1)                         as TB_TinChiNo,
       sum(case when agg.TinChiNo > 0 then 1 else 0 end)   as SoSVCoNo,
       max(agg.TinChiNo)                                   as No_NhieuNhat
from sinhvien sv
join lopkhoahoc lk on lk.MaLop = sv.MaLop
join (
    select kq.MSSV,
           sum(case when kq.DiemTongKet < 4.0 then hp.SoTinChi else 0 end) as TinChiNo
    from ketquahoctap kq
    join lophocphan lhp on lhp.MaLHP = kq.MaLHP
    join hocphan     hp on hp.MaHP   = lhp.MaHP
    group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
group by lk.KhoaHoc
order by TB_TinChiNo desc;

-- chay lay ket qua
select lk.KhoaHoc,
       count(*)                                            as SoSV,
       round(avg(agg.TinChiNo), 1)                         as TB_TinChiNo,
       sum(case when agg.TinChiNo > 0 then 1 else 0 end)   as SoSVCoNo,
       max(agg.TinChiNo)                                   as No_NhieuNhat
from sinhvien sv
join lopkhoahoc lk on lk.MaLop = sv.MaLop
join (
    select kq.MSSV,
           sum(case when kq.DiemTongKet < 4.0 then hp.SoTinChi else 0 end) as TinChiNo
    from ketquahoctap kq
    join lophocphan lhp on lhp.MaLHP = kq.MaLHP
    join hocphan     hp on hp.MaHP   = lhp.MaHP
    group by kq.MSSV
) agg on agg.MSSV = sv.MSSV
group by lk.KhoaHoc
order by TB_TinChiNo desc;

-- khi co cum thi chay y het tren 3 node roi doi chieu:
--   Master: docker exec -it mysql-master mysql -uroot -p --default-character-set=utf8mb4 uet_studentdb
--   Slave 1: docker exec -it mysql-slave1 mysql -uroot -p --default-character-set=utf8mb4 uet_studentdb
--   Slave 2: docker exec -it mysql-slave2 mysql -uroot -p --default-character-set=utf8mb4 uet_studentdb
--   -> 3 node phai ra cung mot ket qua (cung tap du lieu da nhan ban).
--   -> Slave thuong chay nhanh hon vi Master dang phai guc them phan ghi.
--   -> luu y: dum hien tai chua co mon nao duoi 4.0 nen cot no tin chi cua Q2 ra 0 het.
