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
order by TB_TinChiNo desc