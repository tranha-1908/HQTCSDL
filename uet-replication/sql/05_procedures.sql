-- file nay em lam phan stored procedure (muc 4.2 / 10.4 trong phan cong cua Ngan).
-- dang chay o local cong 3306; khi nao lay duoc cum cua Ha thi day len Master 3307.
-- nho: thu tuc chi tao tren Master thui, no tu nhan ban sang Slave, dung tao tay tren Slave.
--
-- ve thang diem: procedure KHONG tu doi DiemChu/DiemHe4, chi tinh DiemTongKet roi ghi vao.
-- viec quy doi diem + ghi LichSuDiem la cua trigger Ha viet (trg_kqht_bu / trg_kqht_au).
-- o local chua cai trigger nen sau khi cap nhat diem thi 2 cot do van giu nguyen - la dung,
-- day len Master co trigger thi no moi doi.
--
-- Cong thuc chuan cua du an: DiemTongKet = 0.4 * DiemQT + 0.6 * DiemThi.
--
-- chong loi 1267: em dat SET NAMES o dau de ca phien dung utf8mb4_unicode_ci, tham so chuoi
-- tu hieu dung collation, khoi phai ghi CHARACTER SET trong tung tham so (Workbench parse
-- cai do bi cat ngat, du la server van chap nhan). MO file roi chay CA FILE (Execute All),
-- dung chay tung dong bo vi dong delimiter nam o dau se bi bo qua.

use uet_studentdb;
set names utf8mb4 collate utf8mb4_unicode_ci;

delimiter $$

-- (1) them ho so mot tan sinh vien, co giao dich: loi thi rollback, khong luu dong du.
drop procedure if exists sp_thu_ly_ho_so_tan_sv $$
create procedure sp_thu_ly_ho_so_tan_sv (
    in p_MSSV        varchar(20),
    in p_HoTen       varchar(100),
    in p_NgaySinh    date,
    in p_GioiTinh    varchar(10),
    in p_CCCD        varchar(20),
    in p_Email       varchar(100),
    in p_SoDienThoai varchar(15),
    in p_MaLop       varchar(50)
)
begin
    declare exit handler for sqlexception
    begin
        rollback;
        resignal;
    end;

    start transaction;
        insert into sinhvien (MSSV, HoTen, NgaySinh, GioiTinh, CCCD, Email, SoDienThoai, MaLop)
        values (p_MSSV, p_HoTen, p_NgaySinh, p_GioiTinh, p_CCCD, p_Email, p_SoDienThoai, p_MaLop);
    commit;

    select concat('Da tiep nhan ho so tan SV: ', p_MSSV, ' - ', p_HoTen) as ket_luan;
end $$


-- (2) nhap diem thi cho 1 SV o 1 lop hoc phan, tu tinh lai diem tong ket.
drop procedure if exists sp_cap_nhat_diem_thi $$
create procedure sp_cap_nhat_diem_thi (
    in p_MSSV    varchar(20),
    in p_MaLHP   varchar(50),
    in p_DiemThi decimal(4,2)
)
begin
    declare v_DiemQT  decimal(4,2) default 0;
    declare v_TongKet decimal(4,2);
    declare v_Ton     int default 0;

    declare exit handler for sqlexception
    begin
        rollback;
        resignal;
    end;

    -- kiem tra co dong ket qua nay khong, khong co thi bao loi
    select count(*) into v_Ton
    from ketquahoctap
    where MSSV = p_MSSV and MaLHP = p_MaLHP;

    if v_Ton = 0 then
        signal sqlstate '45000'
            set message_text = 'Khong co ghi ket qua hoc tap cho SV + lop hoc phan nay';
    end if;

    select ifnull(DiemQT, 0) into v_DiemQT
    from ketquahoctap
    where MSSV = p_MSSV and MaLHP = p_MaLHP;

    -- 40% qua trinh + 60% thi
    set v_TongKet = round(0.40 * v_DiemQT + 0.60 * p_DiemThi, 2);

    start transaction;
        update ketquahoctap
        set DiemThi = p_DiemThi, DiemTongKet = v_TongKet
        where MSSV = p_MSSV and MaLHP = p_MaLHP;
    commit;

    select p_MSSV as MSSV, p_MaLHP as MaLHP,
           v_DiemQT as DiemQT, p_DiemThi as DiemThi, v_TongKet as DiemTongKet,
           'trigger se tu quy doi + ghi LichSuDiem (neu da cai)' as ghi_chu;
end $$


-- (3) xuat bang diem 1 hoc ky, tra 2 bang: chi tiet mon hoc, va GPA ky + CPA luy ke.
--     GPA/CPA tinh theo trong so tin chi, chi tinh mon da co DiemHe4.
drop procedure if exists sp_xuat_bang_diem_hoc_ky $$
create procedure sp_xuat_bang_diem_hoc_ky (
    in p_MSSV   varchar(20),
    in p_NamHoc varchar(20),
    in p_HocKy  int
)
begin
    -- bang diem chi tiet
    select hp.MaHP, hp.TenHP, hp.SoTinChi,
           kq.DiemQT, kq.DiemThi, kq.DiemTongKet, kq.DiemChu, kq.DiemHe4
    from ketquahoctap kq
    join lophocphan lhp on lhp.MaLHP = kq.MaLHP
    join hocphan     hp on hp.MaHP   = lhp.MaHP
    where kq.MSSV = p_MSSV and lhp.NamHoc = p_NamHoc and lhp.HocKy = p_HocKy
    order by hp.MaHP;

    -- GPA hoc ky + CPA tich luy
    select
        round(
            (select sum(kq.DiemHe4 * hp.SoTinChi) / nullif(sum(hp.SoTinChi), 0)
             from ketquahoctap kq
             join lophocphan lhp on lhp.MaLHP = kq.MaLHP
             join hocphan     hp on hp.MaHP   = lhp.MaHP
             where kq.MSSV = p_MSSV and lhp.NamHoc = p_NamHoc and lhp.HocKy = p_HocKy
               and kq.DiemHe4 is not null), 2) as gpa_hoc_ky,
        round(
            (select sum(kq2.DiemHe4 * hp2.SoTinChi) / nullif(sum(hp2.SoTinChi), 0)
             from ketquahoctap kq2
             join lophocphan lhp2 on lhp2.MaLHP = kq2.MaLHP
             join hocphan     hp2 on hp2.MaHP   = lhp2.MaHP
             where kq2.MSSV = p_MSSV and kq2.DiemHe4 is not null), 2) as cpa_tich_luy;
end $$


-- (4) danh sach canh bao hoc vu: SV co CPA luy ke duoi nguong.
--     truyen p_MaLop = null thi lay toan truong, nguoc lai loc theo lop do.
drop procedure if exists sp_danh_sach_canh_bao_hoc_vu $$
create procedure sp_danh_sach_canh_bao_hoc_vu (
    in p_CPA_Tranh decimal(3,2),
    in p_MaLop     varchar(50)
)
begin
    select sv.MSSV, sv.HoTen, sv.MaLop,
           round(g.CPA, 2) as CPA,
           ifnull(n.TinChiChuaDat, 0) as TinChiChuaDat
    from sinhvien sv
    join (
        select kq.MSSV,
               sum(kq.DiemHe4 * hp.SoTinChi) / sum(hp.SoTinChi) as CPA
        from ketquahoctap kq
        join lophocphan lhp on lhp.MaLHP = kq.MaLHP
        join hocphan     hp on hp.MaHP   = lhp.MaHP
        where kq.DiemHe4 is not null
        group by kq.MSSV
    ) g on g.MSSV = sv.MSSV
    left join (
        select kq.MSSV, sum(hp.SoTinChi) as TinChiChuaDat
        from ketquahoctap kq
        join lophocphan lhp on lhp.MaLHP = kq.MaLHP
        join hocphan     hp on hp.MaHP   = lhp.MaHP
        where kq.DiemTongKet < 4.0
        group by kq.MSSV
    ) n on n.MSSV = sv.MSSV
    where g.CPA < p_CPA_Tranh
      and (p_MaLop is null or sv.MaLop = p_MaLop)
    order by g.CPA;
end $$

delimiter ;


-- ------------------- phan test, chay tung thu tuc roi chup anh -------------------
-- local chua co trigger nen DiemChu/DiemHe4 se khong doi sau TEST 2, dung thiet ke.

-- TEST 1a: them 1 SV vao lop that -> commit, duong doi phai con dong 99999999
delete from sinhvien where MSSV = '99999999';
set @lop = (select MaLop from lopkhoahoc order by MaLop limit 1);
call sp_thu_ly_ho_so_tan_sv('99999999','Nguyen Van Test','2007-05-10','Nam','C00000001','test.tan@example.com','0900000099', @lop);
select * from sinhvien where MSSV = '99999999';

-- TEST 1b: cho MaLop khong ton tai -> FK chan -> rollback -> dem ra phai bang 0
call sp_thu_ly_ho_so_tan_sv('99999998','Test Rollback','2007-05-10','Nam','C00000002','test.rb@example.com','0900000098','LOP_KHONG_TON_TAI');
select count(*) as phai_bang_0 from sinhvien where MSSV = '99999998';

-- don SV test cho sach
delete from sinhvien where MSSV = '99999999';

-- TEST 2: sua diem thi 1 cap that, xem DiemTongKet = 0.4*QT + 0.6*9.5
--   luu gia tri cu lai, chay xong thi tra ve nhu cu, de khoi lam ban du lieu that
set @mssv = (select MSSV from ketquahoctap where DiemQT is not null limit 1);
set @lhp  = (select MaLHP from ketquahoctap where MSSV = @mssv limit 1);
select DiemThi, DiemTongKet, DiemChu, DiemHe4 into @cu_thi, @cu_tk, @cu_chu, @cu_h4
    from ketquahoctap where MSSV = @mssv and MaLHP = @lhp;
select DiemQT, DiemThi, DiemTongKet, DiemChu, DiemHe4 from ketquahoctap where MSSV = @mssv and MaLHP = @lhp;
call sp_cap_nhat_diem_thi(@mssv, @lhp, 9.5);
select DiemQT, DiemThi, DiemTongKet, DiemChu, DiemHe4 from ketquahoctap where MSSV = @mssv and MaLHP = @lhp;
-- tra ve gia tri goc
update ketquahoctap set DiemThi = @cu_thi, DiemTongKet = @cu_tk, DiemChu = @cu_chu, DiemHe4 = @cu_h4
    where MSSV = @mssv and MaLHP = @lhp;
select DiemThi, DiemTongKet from ketquahoctap where MSSV = @mssv and MaLHP = @lhp;

-- TEST 3: xuat bang diem 1 hoc ky cua SV co du lieu that
call sp_xuat_bang_diem_hoc_ky('22020001', '2023-2024', 1);

-- TEST 4: canh bao hoc vu toan truong, lay SV co CPA < 2.0
call sp_danh_sach_canh_bao_hoc_vu(2.00, null);

-- khi co cum: chay tren Slave (cong host 3307/3308) de doi chieu, Slave chi doc nen dung goi thu tuc ghi
--   show procedure status where Db = 'uet_studentdb';   -- 4 thu tuc da nhan ban sang
--   call sp_xuat_bang_diem_hoc_ky('22020001','2023-2024',1);  -- ket qua giong het Master
