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
limit 20