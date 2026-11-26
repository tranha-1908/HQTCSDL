"""
generate_data.py
Sinh dữ liệu giả lập cho UET_StudentDB.

LOGIC CHÍNH
-----------
- Danh mục ngành dùng các mã CN1..CN21; đây là dữ liệu mô phỏng, không phải hồ sơ chính thức.
- Đọc CTĐT từ file văn bản trong ctdt/<MaNganh>.txt khi có; hiện có CN1, CN2,
  CN8, CN14, CN15, CN17 và CN22. Ngành khác dùng CTĐT tự sinh dự phòng.
- CN23/CN24 là CTĐT biến thể chưa được nối vào phân bổ sinh viên; mã học phần
  trong file vẫn được giữ để tránh cấp trùng mã cho học phần tự sinh.
- Mỗi khóa có mã CTĐT riêng, dạng 24I/CQ-CNTT (24 = khóa nhập học 2024).
- LỚP KHÓA HỌC = lớp sinh hoạt cố định suốt đại học, mã dạng QH-2024-I/CQ-I-IT1;
  số lớp và sĩ số dựa trên cấu hình CLASS_PLAN khai báo trong script.
- Mã học phần theo định dạng mẫu (PHI1006, UET.CS2043...). Ngành chưa có file ctdt/ cũng
  dùng mã dạng UET.<nhóm><4 số>; môn đại cương dùng chung mã với CTĐT CNTT.
- MÃ LỚP HỌC PHẦN = mã học phần + số nhóm, ví dụ "UET.CS2043 3".
- LỚP HỌC PHẦN = lớp của 1 môn trong 1 học kỳ, sinh viên tự đăng ký (không gắn
  với lớp khóa học).
- Học 4 năm = 8 học kỳ. Mỗi học kỳ sinh viên đăng ký 12 - 26 tín chỉ.
- Học phần bắt buộc được xếp vào học kỳ theo quan hệ tiên quyết; phần tự chọn
  (ví dụ "Lựa chọn 34 tín") mỗi sinh viên tự chọn khác nhau ở các kỳ cuối.
- Giáo dục thể chất và các môn bổ trợ không tính vào 136 tín nên không đăng ký;
  Giáo dục quốc phòng - an ninh (8 tín) được tính và xếp vào HK1.
- MSSV dạng YY02NNNN (YY = 2 số cuối năm nhập học, 02 = Trường ĐH Công nghệ,
  NNNN = số thứ tự trong khóa, 0001-5000).
- Dữ liệu là ảnh chụp KẾT THÚC năm học 2025-2026: K2022 đủ 8 kỳ, K2023 6 kỳ,
  K2024 4 kỳ, K2025 2 kỳ.

Cài thư viện (khuyến nghị tạo virtual environment riêng; xem README.md trong thư mục này):
    python -m pip install -r requirements.txt

Khai báo tài khoản MySQL trong file .env cùng thư mục (tạo từ .env.example).
Mặc định database đích là uet_studentdb_synthetic, tách khỏi seed replication.

Chạy:
    python generate_data.py
"""

from collections import defaultdict
from datetime import date, datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
import hashlib
import math
import os
import random
import re
import shutil

import mysql.connector
from faker import Faker


# ============================================================
# CẤU HÌNH
# ============================================================

def _load_env_file(path=Path(__file__).resolve().parent / ".env"):
    """Nạp .env (KEY=VALUE) vào môi trường; biến đã set sẵn ngoài shell được ưu tiên."""
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            key, _, value = line.partition("=")
            os.environ.setdefault(key.strip(), value.strip().strip("\"'"))


_load_env_file()

DB_CONFIG = {
    "host": os.getenv("DB_HOST", "127.0.0.1"),
    "port": int(os.getenv("DB_PORT", "3306")),
    "user": os.getenv("DB_USER", "root"),
    "password": os.getenv("DB_PASSWORD", ""),
    # Cố định để script không vô tình ghi vào database seed của replication.
    "database": "uet_studentdb_synthetic",
}

DIEM_QT_WEIGHT = Decimal("0.4")
DIEM_THI_WEIGHT = Decimal("0.6")
DIEM_QUANTUM = Decimal("0.01")


def calculate_final_score(diem_qt, diem_thi):
    """Áp dụng đúng công thức MySQL ROUND: 0,4 QT + 0,6 thi, làm tròn half-up."""
    total = Decimal(str(diem_qt)) * DIEM_QT_WEIGHT + Decimal(str(diem_thi)) * DIEM_THI_WEIGHT
    return float(total.quantize(DIEM_QUANTUM, rounding=ROUND_HALF_UP))

CTDT_DIR = Path(__file__).resolve().parent / "ctdt"

STUDENT_SCALE = 1.5                 # nhân sĩ số lớp khóa học (0.25 để sinh ít dữ liệu hơn)
NUM_KHEN_THUONG_KY_LUAT = 200

SEED_EXPORT_TABLES = (
    "Khoa",
    "Nganh",
    "ChuongTrinhDaoTao",
    "LopKhoaHoc",
    "SinhVien",
    "HocPhan",
    "DieuKienTienQuyet",
    "LopHocPhan",
    "KetQuaHocTap",
    "KhenThuongKyLuat",
)
SEED_EXPORT_BATCH_SIZE = 500

COHORTS = [2022, 2023, 2024, 2025]   # các khóa đang có dữ liệu
SNAPSHOT_END_YEAR = 2026             # dữ liệu đến hết năm học 2025-2026
NUM_SEMESTERS = 8                    # 4 năm x 2 học kỳ
MIN_CREDITS = 12                     # tối thiểu / kỳ
MAX_CREDITS = 26                     # tối đa / kỳ

ELECTIVE_TARGETS = [15, 16, 17, 18]  # CTĐT dạng bảng tiến trình: tổng tín mỗi kỳ SV nhắm tới
ALT_GROUP_WEIGHTS = [0.6, 0.4]       # học kỳ cuối: 60% làm khóa luận, 40% làm dự án + tự chọn

SYN_TARGET = 17                      # CTĐT tự sinh: điền môn đến mức này
SYN_MAX = 20                         # CTĐT tự sinh: tối đa / kỳ

SECTION_SIZE = 60                    # sĩ số tối đa lớp học phần (SV tự đăng ký)

FIXED_SEM = {"GDQPAN": 1}            # môn bắt buộc xếp cố định học kỳ
MIN_SEM_KEYWORDS = {"Thực tập": 7, "Các vấn đề hiện đại": 6}
FORCE_LAST_SEM_KEYWORDS = ("Khóa luận",)
IGNORED_BLOCKS = ("thể chất", "Kỹ năng bổ trợ")   # không tính vào tổng tín chỉ
ALWAYS_REQUIRED_BLOCKS = ("Quốc phòng",)          # luôn đăng ký dù đánh dấu "-"

random.seed(2026)
Faker.seed(2026)
fake = Faker("vi_VN")   # chỉ dùng để sinh ngày


# ============================================================
# DỮ LIỆU CỐ ĐỊNH: KHOA / NGÀNH
# ============================================================

KHOA_DATA = [
    ("CNTT", "Khoa Công nghệ thông tin"),
    ("DTVT", "Khoa Điện tử - Viễn thông"),
    ("VLKT", "Khoa Vật lý kỹ thuật và Công nghệ nano"),
    ("CKTD", "Khoa Cơ học kỹ thuật và Tự động hóa"),
    ("VAI", "Viện Trí tuệ nhân tạo"),
    ("HKVT", "Viện Công nghệ hàng không vũ trụ"),
    ("NN", "Khoa Công nghệ nông nghiệp"),
]

# (MaNganh = mã tuyển sinh, TenNganh, MaKhoa, nhóm kiến thức cơ sở,
#  trọng số tuyển sinh, học phí 2025-2026 (VNĐ/năm, chỉ để tham khảo,
#  schema hiện tại chưa có cột học phí))
MAJORS = [
    ("CN1",  "Công nghệ thông tin",                       "CNTT", "IT",   12, 40_000_000),
    ("CN2",  "Kỹ thuật máy tính",                         "CNTT", "IT",    6, 40_000_000),
    ("CN3",  "Vật lý kỹ thuật",                           "VLKT", "PHYS",  2, 40_000_000),
    ("CN4",  "Cơ kỹ thuật",                               "CKTD", "MECH",  2, 40_000_000),
    ("CN5",  "Công nghệ kỹ thuật xây dựng",               "CKTD", "MECH",  3, 40_000_000),
    ("CN6",  "Công nghệ kỹ thuật cơ điện tử",             "CKTD", "MECH",  4, 40_000_000),
    ("CN7",  "Công nghệ hàng không vũ trụ",               "HKVT", "MECH",  2, 40_000_000),
    ("CN8",  "Khoa học máy tính",                         "CNTT", "IT",    8, 40_000_000),
    ("CN9",  "Công nghệ kỹ thuật điện tử - viễn thông",   "DTVT", "ELEC",  6, 40_000_000),
    ("CN13", "Kỹ thuật năng lượng",                       "VLKT", "PHYS",  2, 40_000_000),
    ("CN14", "Hệ thống thông tin",                        "CNTT", "IT",    5, 40_000_000),
    ("CN15", "Mạng máy tính và truyền thông dữ liệu",     "CNTT", "IT",    4, 40_000_000),
    ("CN17", "Kỹ thuật Robot",                            "CKTD", "MECH",  3, 40_000_000),
    ("CN10", "Công nghệ nông nghiệp",                     "NN",   "BIO",   2, 40_000_000),
    ("CN11", "Kỹ thuật điều khiển và tự động hóa",        "CKTD", "MECH",  4, 40_000_000),
    ("CN12", "Trí tuệ nhân tạo",                          "VAI",  "IT",    8, 34_000_000),
    ("CN18", "Thiết kế công nghiệp và đồ họa",            "CNTT", "IT",    3, 34_000_000),
    ("CN19", "Công nghệ vật liệu và Vi điện tử",          "DTVT", "ELEC",  3, 34_000_000),
    ("CN20", "Khoa học và Kỹ thuật dữ liệu",              "CNTT", "IT",    4, 34_000_000),
    ("CN21", "Công nghệ kỹ thuật sinh học",               "NN",   "BIO",   2, 34_000_000),
    # Mã tuyển sinh CN22 và học phí là GIẢ ĐỊNH (chưa có trong bảng học phí) - sửa nếu khác
    ("CN22", "An toàn thông tin",                         "CNTT", "IT",    4, None),
]

MAJOR_INFO = {m[0]: m for m in MAJORS}

# Ký hiệu ngành dùng trong mã CTĐT / mã lớp (ví dụ 24I/CQ-CNTT)
ABBR = {
    "CN1": "CNTT", "CN2": "KTMT", "CN3": "VLKT", "CN4": "CKT",
    "CN5": "CNKTXD", "CN6": "CNKTCDT", "CN7": "CNHKVT", "CN8": "KHMT",
    "CN9": "CNKTDTVT", "CN13": "KTNL", "CN14": "HTTT", "CN15": "MMTTTDL",
    "CN17": "KTRB", "CN10": "CNNN", "CN11": "KTDKTDH", "CN12": "TTNT",
    "CN18": "TKCNDH", "CN19": "CNVLVVDT", "CN20": "KHKTDL", "CN21": "CNKTSH",
    "CN22": "ATTT",
}


def ma_ctdt_of(cohort, ma_nganh):
    return f"{cohort % 100:02d}I/CQ-{ABBR[ma_nganh]}"


# LỚP KHÓA HỌC (lớp sinh hoạt, gắn với sinh viên suốt 4 năm đại học).
# Theo dữ liệu thật K2024 sau điều chỉnh sĩ số:
#   MaNganh -> (chữ cái đơn vị, ký hiệu lớp, [sĩ số từng lớp])
# Mã lớp: QH-2024-I/CQ-I-IT1 = QH-<khóa>-I/CQ-<đơn vị>-<ký hiệu><số lớp>.
# Ngành chỉ có 1 lớp thì không có số (QH-2024-I/CQ-G-AT).
# Các lớp "Hủy lớp khóa học" đã loại. Dùng lại cùng cấu trúc cho các khóa khác.
CLASS_PLAN = {
    "CN1":  ("I", "IT", [60, 59, 61, 59, 60, 60]),
    "CN14": ("I", "IS", [52, 52, 53]),
    "CN8":  ("I", "CS", [60, 60, 60, 60, 79]),
    "CN15": ("I", "CN", [42, 42]),
    "CN9":  ("E", "EC", [54, 54, 55, 55, 55, 55]),
    "CN2":  ("E", "CE", [53, 53, 54, 54, 54, 54]),
    "CN17": ("E", "RE", [39, 41]),
    "CN6":  ("M", "MT", [55, 54, 54]),
    "CN4":  ("M", "EM", [40, 37]),
    "CN11": ("M", "AT", [55, 55, 60]),
    "CN10": ("G", "AT", [49]),
    "CN13": ("P", "EE", [50, 47]),
    "CN3":  ("P", "EP", [60, 66]),
    "CN12": ("A", "AI", [60, 60, 60, 60]),
    "CN7":  ("S", "AE", [59, 58]),
    "CN5":  ("C", "CE", [60, 77]),
    "CN18": ("C", "ID", [50, 55]),   # dòng ID4 trong bảng bị cắt: giả định đã hủy
    # Các ngành sau KHÔNG có trong bảng K2024: ký hiệu và sĩ số là GIẢ ĐỊNH
    "CN19": ("E", "MS", [50]),
    "CN20": ("I", "DS", [55, 55]),
    "CN21": ("G", "BT", [40]),
    "CN22": ("I", "IA", [60, 60]),
}


def class_sizes(ma_nganh):
    return [max(1, round(n * STUDENT_SCALE)) for n in CLASS_PLAN[ma_nganh][2]]


def ma_lop_of(cohort, ma_nganh, j):
    grp, code, sizes = CLASS_PLAN[ma_nganh]
    suffix = "" if len(sizes) == 1 else str(j)
    return f"QH-{cohort}-I/CQ-{grp}-{code}{suffix}"


# ============================================================
# DỮ LIỆU CỐ ĐỊNH: HỌC PHẦN
# ============================================================

# Học phần đại cương: chung cho mọi ngành, cùng học kỳ ở mọi ngành.
# (mã, tên, số tín chỉ)
#
# Dùng MÃ THẬT, tên và số tín chỉ đúng như CTĐT CNTT (ctdt/CN1.txt) để một môn
# chung (Giải tích 1, Triết học...) có cùng 1 mã ở mọi ngành.
COMMON_SCHEDULE = {
    1: [("UET.MAT1050", "Giải tích 1", 5),
        ("UET.MAT1053", "Đại số tuyến tính cho kỹ thuật", 5),
        ("PHI1006", "Triết học Mác Lênin", 3)],
    2: [("UET.MAT1051", "Giải tích 2", 5),
        ("UET.PHY1095", "Vật lý đại cương 1", 3),
        ("PEC1008", "Kinh tế chính trị Mác Lênin", 2),
        ("THL1057", "Nhà nước và pháp luật đại cương", 2)],
    3: [("UET.MAT1052", "Xác suất thống kê", 3),
        ("PHI1002", "Chủ nghĩa xã hội khoa học", 2),
        ("FLF1107", "Tiếng Anh B1", 5),
        ("UET.PHY1096", "Vật lý đại cương 2", 3)],
    4: [("POL1001", "Tư tưởng Hồ Chí Minh", 2),
        ("HIS1001", "Lịch sử Đảng Cộng sản Việt Nam", 2)],
}

# (môn sau, môn tiên quyết)
COMMON_PREREQ = [
    ("UET.MAT1051", "UET.MAT1050"), ("UET.MAT1052", "UET.MAT1050"),
    ("PEC1008", "PHI1006"), ("UET.PHY1096", "UET.PHY1095"),
]

# Kiến thức cơ sở theo nhóm ngành (3 tín chỉ mỗi môn, học theo thứ tự).
CLUSTER_COURSES = {
    "IT": ["Nhập môn lập trình", "Toán rời rạc", "Lập trình hướng đối tượng",
           "Cấu trúc dữ liệu và giải thuật", "Kiến trúc máy tính",
           "Cơ sở dữ liệu", "Hệ điều hành", "Mạng máy tính",
           "Công nghệ phần mềm", "Nhập môn trí tuệ nhân tạo"],
    "ELEC": ["Mạch điện", "Điện tử tương tự", "Tín hiệu và hệ thống",
             "Điện tử số", "Trường điện từ", "Lập trình cho kỹ thuật",
             "Kỹ thuật vi xử lý", "Vật lý bán dẫn",
             "Thực hành điện tử cơ bản", "Kỹ thuật đo lường điện tử"],
    "PHYS": ["Cơ học lượng tử", "Nhiệt động lực học và vật lý thống kê",
             "Điện động lực học", "Vật lý chất rắn", "Quang học",
             "Phương pháp toán cho vật lý", "Thí nghiệm vật lý",
             "Khoa học vật liệu đại cương", "Nhập môn công nghệ nano",
             "Kỹ thuật đo lường"],
    "MECH": ["Cơ học vật rắn", "Cơ học chất lỏng", "Vẽ kỹ thuật và CAD",
             "Nguyên lý máy", "Sức bền vật liệu", "Mạch điện cho kỹ thuật",
             "Kỹ thuật đo lường và cảm biến", "Lập trình MATLAB cho kỹ thuật",
             "Phương pháp phần tử hữu hạn", "Lý thuyết điều khiển tự động"],
    "BIO": ["Hóa học đại cương", "Sinh học đại cương", "Hóa hữu cơ",
            "Sinh hóa", "Vi sinh vật học", "Di truyền học",
            "Sinh học phân tử", "Kỹ thuật phân tích sinh học",
            "Tin sinh học cơ bản", "Công nghệ sinh học đại cương"],
}

# Học phần chuyên ngành (3 tín chỉ mỗi môn, học theo thứ tự).
MAJOR_COURSES = {
    "CN1": ["Lập trình web", "Lập trình Java", "An toàn thông tin",
            "Phát triển ứng dụng di động", "Học máy", "Điện toán đám mây"],
    "CN2": ["Thiết kế mạch số", "Lập trình hệ thống", "Thiết kế hệ thống nhúng",
            "Hệ thống thời gian thực", "Internet vạn vật", "Kỹ thuật vi xử lý nâng cao"],
    "CN3": ["Vật lý laser", "Vật lý hạt nhân", "Vật lý màng mỏng",
            "Cảm biến và đo lường vật lý", "Quang điện tử", "Vật lý tính toán"],
    "CN4": ["Cơ học môi trường liên tục", "Dao động kỹ thuật", "Cơ học tính toán",
            "Động lực học công trình", "Cơ học vật liệu composite",
            "Mô phỏng số trong cơ học"],
    "CN5": ["Vật liệu xây dựng", "Kết cấu bê tông cốt thép", "Kết cấu thép",
            "Cơ học đất và nền móng", "Công nghệ thi công",
            "Quản lý dự án xây dựng"],
    "CN6": ["Cơ cấu chấp hành", "Thiết bị điều khiển lập trình PLC",
            "Điều khiển động cơ", "Thiết kế hệ thống cơ điện tử",
            "Kỹ thuật robot cơ bản", "Mô hình hóa hệ cơ điện tử"],
    "CN7": ["Khí động lực học", "Cơ học bay", "Kết cấu hàng không",
            "Động cơ phản lực", "Hệ thống điều khiển bay",
            "Vệ tinh và công nghệ vũ trụ"],
    "CN8": ["Phân tích và thiết kế thuật toán", "Lý thuyết đồ thị",
            "Ngôn ngữ hình thức và ôtômat", "Trình biên dịch",
            "Khai phá dữ liệu", "Xử lý ngôn ngữ tự nhiên"],
    "CN9": ["Thông tin số", "Xử lý tín hiệu số", "Truyền thông không dây",
            "Thông tin quang", "Anten và truyền sóng", "Xử lý ảnh và video"],
    "CN13": ["Năng lượng mặt trời", "Hệ thống điện", "Điện tử công suất",
             "Năng lượng gió và thủy điện", "Pin và ắc quy",
             "Quản lý và tiết kiệm năng lượng"],
    "CN14": ["Quản trị cơ sở dữ liệu", "Hệ thống thông tin quản lý",
             "Kho dữ liệu và OLAP", "Hệ hoạch định nguồn lực doanh nghiệp",
             "Thương mại điện tử", "Phân tích kinh doanh thông minh"],
    "CN15": ["Quản trị mạng", "Lập trình mạng", "Mạng không dây và di động",
             "An ninh mạng", "Điện toán biên", "Truyền thông dữ liệu nâng cao"],
    "CN17": ["Động học và động lực học robot", "Lập trình robot ROS",
             "Điều khiển robot", "Thị giác máy tính cho robot",
             "Robot di động tự hành", "Cảm biến và xử lý tín hiệu robot"],
    "CN10": ["Sinh lý thực vật", "Nông nghiệp thông minh",
             "Cảm biến trong nông nghiệp", "Canh tác công nghệ cao",
             "Quản lý dịch hại tổng hợp", "Công nghệ sau thu hoạch"],
    "CN11": ["Điều khiển số", "Điều khiển tối ưu", "Hệ thống SCADA",
             "Điều khiển quá trình", "Điều khiển thích nghi",
             "Tự động hóa công nghiệp"],
    "CN12": ["Học máy", "Học sâu", "Thị giác máy tính",
             "Xử lý ngôn ngữ tự nhiên", "Học tăng cường",
             "Đạo đức và quản trị AI"],
    "CN18": ["Đồ họa máy tính", "Mỹ thuật cơ bản", "Thiết kế giao diện UI/UX",
             "Dựng hình 3D", "Thiết kế sản phẩm công nghiệp",
             "Hoạt hình và hiệu ứng"],
    "CN19": ["Vật liệu bán dẫn", "Linh kiện vi điện tử", "Công nghệ chế tạo vi mạch",
             "Thiết kế vi mạch tích hợp", "Vật liệu nano", "Phân tích vật liệu"],
    "CN20": ["Học máy thống kê", "Kỹ thuật dữ liệu", "Dữ liệu lớn",
             "Khai phá dữ liệu", "Trực quan hóa dữ liệu", "Tối ưu hóa"],
    "CN21": ["Công nghệ tế bào", "Kỹ thuật di truyền", "Công nghệ enzyme",
             "Công nghệ lên men", "Kỹ thuật sinh học y dược",
             "Quá trình và thiết bị sinh học"],
}


# ------------------------------------------------------------
# MÃ HỌC PHẦN CHO CTĐT TỰ SINH: dạng thật "UET.<nhóm><4 số>" (vd UET.CS2043).
# Bên trong code vẫn dùng mã tạm "IT-01", "CN3-02", "CN3-TT"...; hàm cc() đổi
# sang mã thật. Cùng tên môn thì cùng mã (Học máy ở CN8, CN12... là 1 mã).
# ------------------------------------------------------------
KNOWN_CODES = {          # môn đã có mã thật trong CTĐT CNTT
    "Nhập môn lập trình": "INT1008",
    "Lập trình hướng đối tượng": "INT2204",
    "Toán rời rạc": "UET.MAT1057",
    "Cấu trúc dữ liệu và giải thuật": "UET.CS1058",
    "Kiến trúc máy tính": "UET.CE2021",
    "Cơ sở dữ liệu": "UET.IS2099",
    "Hệ điều hành": "UET.IS2100",
    "Mạng máy tính": "UET.CN2042",
    "Công nghệ phần mềm": "UET.CS2045",
    "Nhập môn trí tuệ nhân tạo": "UET.CS2046",
    "Học máy": "UET.CS3136",
    "Học sâu": "UET.AI3056",
    "Thị giác máy tính": "UET.CS3150",
    "Xử lý ngôn ngữ tự nhiên": "UET.CS3142",
    "Khai phá dữ liệu": "UET.IS3278",
    "Dữ liệu lớn": "UET.IS3276",
    "Điện toán đám mây": "UET.CN3134",
    "An ninh mạng": "UET.CN3124",
    "Quản trị mạng": "UET.CN3125",
    "Lập trình hệ thống": "UET.CE2020",
    "Trình biên dịch": "UET.CS2047",
    "Tối ưu hóa": "UET.MAT2044",
}
CLUSTER_PREFIX = {"IT": "UET.CS", "ELEC": "UET.ELT", "PHYS": "UET.EPN",
                  "MECH": "UET.EMA", "BIO": "UET.AGT"}
MAJOR_PREFIX = {
    "CN1": "UET.CS", "CN2": "UET.CE", "CN3": "UET.EPN", "CN4": "UET.EMA",
    "CN5": "UET.CIE", "CN6": "UET.MEC", "CN7": "UET.AEE", "CN8": "UET.CS",
    "CN9": "UET.ELT", "CN13": "UET.ENE", "CN14": "UET.IS", "CN15": "UET.CN",
    "CN17": "UET.ROB", "CN10": "UET.AGT", "CN11": "UET.AUT", "CN12": "UET.AI",
    "CN18": "UET.ID", "CN19": "UET.MSE", "CN20": "UET.DS", "CN21": "UET.BIO",
    "CN22": "UET.IT",
}
_SYN = {"memo": {}, "name_code": {}, "used": None, "count": defaultdict(int)}


def _reserved_codes():
    """Mã đang dùng trong các file ctdt/ và bảng KNOWN_CODES (để không trùng)."""
    if _SYN["used"] is None:
        used = set(KNOWN_CODES.values())
        for _, hps in COMMON_SCHEDULE.items():
            used.update(h[0] for h in hps)
        if CTDT_DIR.exists():
            for f in CTDT_DIR.glob("*.txt"):
                text = f.read_text(encoding="utf-8")
                used.update(re.findall(r"^([A-Z][A-Za-z0-9.]*\d{4})\|", text, re.M))
                used.update(re.findall(r"\t([A-Z][A-Za-z0-9.]*\d{4})\t", text))
        _SYN["used"] = used
    return _SYN["used"]


def _alloc_code(prefix, level):
    used = _reserved_codes()
    while True:
        _SYN["count"][(prefix, level)] += 1
        code = f"{prefix}{level * 1000 + 20 + 3 * _SYN['count'][(prefix, level)]}"
        if code not in used:
            used.add(code)
            return code


def cc(ph):
    """Đổi mã tạm ('IT-01', 'CN3-02', 'CN3-TT', 'CN3-TC01') sang mã học phần thật."""
    memo = _SYN["memo"]
    if ph in memo:
        return memo[ph]
    head, tail = ph.rsplit("-", 1)
    name = None
    if head in CLUSTER_PREFIX and tail.isdigit():
        name, prefix, level = CLUSTER_COURSES[head][int(tail) - 1], CLUSTER_PREFIX[head], 2
    elif head in MAJOR_COURSES and tail.isdigit():
        name, prefix, level = MAJOR_COURSES[head][int(tail) - 1], MAJOR_PREFIX[head], 3
    elif tail in ("TT", "KL", "TCKL"):
        prefix, level = MAJOR_PREFIX[head], 4
    else:                                   # chuyên đề tự chọn
        prefix, level = MAJOR_PREFIX[head], 3
    if name is not None and name in KNOWN_CODES:
        code = KNOWN_CODES[name]
    elif name is not None and name in _SYN["name_code"]:
        code = _SYN["name_code"][name]
    else:
        code = _alloc_code(prefix, level)
        if name is not None:
            _SYN["name_code"][name] = code
    memo[ph] = code
    return code


# ============================================================
# HÀM TIỆN ÍCH
# ============================================================

def clamp(x, lo, hi):
    return max(lo, min(hi, x))


def random_date(start_year, end_year):
    """Sinh ngày sinh trong khoảng năm cho trước."""
    start = date(start_year, 1, 1)
    end = date(end_year, 12, 31)
    return start + timedelta(days=random.randint(0, (end - start).days))


def score_to_letter(score):
    """Quy đổi điểm hệ 10 sang điểm chữ (khớp với thang hệ 4 bên dưới)."""
    if score >= 9.0:
        return "A+"
    if score >= 8.5:
        return "A"
    if score >= 8.0:
        return "B+"
    if score >= 7.0:
        return "B"
    if score >= 6.5:
        return "C+"
    if score >= 5.5:
        return "C"
    if score >= 5.0:
        return "D+"
    if score >= 4.0:
        return "D"
    return "F"


def score_to_gpa4(score):
    """Quy đổi điểm hệ 10 sang hệ 4."""
    if score >= 9.0:
        return 4.0
    if score >= 8.5:
        return 3.7
    if score >= 8.0:
        return 3.5
    if score >= 7.0:
        return 3.0
    if score >= 6.5:
        return 2.5
    if score >= 5.5:
        return 2.0
    if score >= 5.0:
        return 1.5
    if score >= 4.0:
        return 1.0
    return 0.0


def generate_phone(index):
    """Tạo số điện thoại 10 chữ số, duy nhất theo index."""
    prefixes = ["032", "033", "034", "035", "036", "037", "038", "039",
                "070", "076", "077", "078", "079", "081", "082", "083",
                "084", "085", "086", "088", "089", "090", "091", "094",
                "096", "097", "098", "099"]
    prefix = prefixes[index % len(prefixes)]
    return prefix + f"{1000000 + index:07d}"


def semester_label(cohort, k):
    """Học kỳ thứ k (1..8) của khóa -> (năm học, học kỳ)."""
    year = cohort + (k - 1) // 2
    return f"{year}-{year + 1}", (k - 1) % 2 + 1


# ============================================================
# TÊN NGƯỜI VIỆT (họ + tên đệm + tên, đúng giới tính)
# ============================================================

HO = ["Nguyễn", "Trần", "Lê", "Phạm", "Hoàng", "Huỳnh", "Phan", "Vũ", "Võ",
      "Đặng", "Bùi", "Đỗ", "Hồ", "Ngô", "Dương", "Lý", "Đinh", "Trịnh", "Mai", "Tạ"]
HO_W = [30, 12, 10, 8, 5, 3, 4, 5, 3, 3, 4, 3, 2, 3, 2, 1, 1, 1, 1, 1]

DEM_NAM = ["Văn", "Đức", "Minh", "Quang", "Hữu", "Công", "Thành", "Tuấn", "Gia",
           "Xuân", "Hoàng", "Đình", "Trung", "Quốc", "Bá"]
DEM_NU = ["Thị", "Ngọc", "Thu", "Phương", "Khánh", "Mai", "Thùy", "Hồng", "Bảo",
          "Diễm", "Hoài", "Kim", "Lan", "Quỳnh", "Thanh"]
TEN_NAM = ["Anh", "Bảo", "Cường", "Dũng", "Đạt", "Hải", "Hiếu", "Hoàng", "Hùng",
           "Huy", "Khánh", "Khoa", "Long", "Minh", "Nam", "Phong", "Quân", "Sơn",
           "Thắng", "Tuấn", "Việt", "Vinh", "Kiên", "Đức", "Trung", "Nghĩa",
           "Lâm", "Tùng", "Dương", "Bách", "Hưng", "Phúc", "Thành", "Toàn"]
TEN_NU = ["Anh", "Châu", "Chi", "Dung", "Hà", "Hạnh", "Hằng", "Hoa", "Hương",
          "Lan", "Linh", "Mai", "My", "Ngân", "Nhung", "Phương", "Quỳnh", "Thảo",
          "Trang", "Trinh", "Vân", "Yến", "Thủy", "Huyền", "Ly", "Ngọc", "Nga",
          "Oanh", "Liên", "Diệp", "Giang", "Hiền", "Thu", "Uyên"]


def vn_name(gender):
    """Họ tên đầy đủ, 3 hoặc 4 chữ (có thể có 2 tên đệm)."""
    ho = random.choices(HO, weights=HO_W)[0]
    dems, tens = (DEM_NAM, TEN_NAM) if gender == "Nam" else (DEM_NU, TEN_NU)
    base = "Văn" if gender == "Nam" else "Thị"
    ten = random.choice(tens)
    r = random.random()
    if r < 0.12:
        mid = f"{random.choice(dems)} {random.choice(dems)}"
    elif r < 0.55:
        mid = base
    else:
        mid = random.choice(dems)
    return f"{ho} {mid} {ten}"


def lecturer_name():
    title = random.choice(["ThS.", "ThS.", "TS.", "TS.", "PGS.TS."])
    return f"{title} {vn_name(random.choice(['Nam', 'Nu']))}"


# ============================================================
# ĐỌC CTĐT TỪ FILE ctdt/<MaNganh>.txt
# ============================================================

def _norm(code):
    return re.sub(r"\s+", "", code)


def _parse_custom_ctdt(path, include_stack=()):
    """Đọc CTĐT dạng pipe-delimited có chỉ thị @include/@block/@group."""
    path = Path(path).resolve()
    if path in include_stack:
        chain = " -> ".join(str(p) for p in (*include_stack, path))
        raise ValueError(f"Vòng lặp @include trong CTĐT: {chain}")

    meta, courses, quota = {}, [], {}
    block, optional = None, False
    stack = (*include_stack, path)

    for line_no, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        s = raw.strip()
        if not s or s.startswith("#"):
            continue
        if s.startswith("ten:"):
            meta["ten"] = s.partition(":")[2].strip()
            continue
        if s.startswith("tong:"):
            meta["tong"] = s.partition(":")[2].strip()
            continue
        if s.startswith("@include "):
            include_name = s.removeprefix("@include").strip()
            include_path = path.parent / include_name
            if not include_path.suffix:
                include_path = include_path.with_suffix(".txt")
            included = _parse_custom_ctdt(include_path, stack)
            courses.extend(included["courses"])
            quota.update(included["quota"])
            continue
        if s.startswith("@drop "):
            dropped = {_norm(code) for code in s.removeprefix("@drop").split(",")}
            courses = [c for c in courses if c["ma"] not in dropped]
            continue
        if s.startswith("@block "):
            block, optional = s.removeprefix("@block").strip(), False
            continue
        if s.startswith("@group "):
            group = s.removeprefix("@group").strip()
            if "|" not in group:
                raise ValueError(f"{path}:{line_no}: @group thiếu số tín chỉ")
            block, credits = (part.strip() for part in group.split("|", 1))
            try:
                quota[block] = int(credits)
            except ValueError as err:
                raise ValueError(
                    f"{path}:{line_no}: số tín chỉ @group không hợp lệ: {credits!r}"
                ) from err
            optional = True
            continue
        if s == "@thesis":
            block, optional = "Khối khóa luận", False
            continue
        thesis_alt = re.fullmatch(r"@thesis_alt\s+(\d+)", s)
        if thesis_alt:
            block, optional = "Tự chọn thay thế khóa luận", True
            quota[block] = int(thesis_alt.group(1))
            continue
        if s.startswith("@"):
            raise ValueError(f"{path}:{line_no}: chỉ thị CTĐT không hỗ trợ: {s}")

        fields = [part.strip() for part in s.split("|")]
        if len(fields) != 4 or not block:
            raise ValueError(f"{path}:{line_no}: dòng học phần không hợp lệ: {s}")
        code, name, credits, prereq_text = fields
        try:
            credits = int(credits)
        except ValueError as err:
            raise ValueError(
                f"{path}:{line_no}: số tín chỉ không hợp lệ: {credits!r}"
            ) from err
        courses.append({
            "ma": _norm(code), "ten": name, "tc": credits,
            "prereqs": {_norm(p) for p in prereq_text.split(",") if p.strip()},
            "optional": optional, "block": block,
        })

    return {"meta": meta, "courses": courses, "quota": quota}


def parse_ctdt(path):
    """
    Đọc bảng CTĐT dạng text (copy từ cổng thông tin).
    Trả về dict: meta (ma, tong, ten, gpa) và courses
    [{ma, ten, tc, prereqs, optional, block}], quota {tên khối: tín chỉ}.
    """
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    if any(re.match(r"^(?:ten|tong):|^@(?:include|block|group|drop|thesis)\b",
                    line.strip()) for line in lines):
        return _parse_custom_ctdt(path)

    keys = {"Mã chương trình": "ma", "Tổng tín chỉ": "tong",
            "Tên chương trình": "ten", "GPA tối thiểu": "gpa"}
    meta, courses, quota, block = {}, [], {}, None

    i = 0
    while i < len(lines):
        s = lines[i].strip()
        if s in keys and i + 1 < len(lines):
            meta[keys[s]] = lines[i + 1].strip()
            i += 2
            continue
        if s.startswith("Khối"):
            block = s
        else:
            m = re.match(r"Lựa chọn\s+(\d+)\s+tín", s)
            if m and block:
                quota[block] = int(m.group(1))
            else:
                tok = [t.strip() for t in re.split(r"\t+|\s{2,}", s) if t.strip()]
                if len(tok) >= 4 and tok[0].isdigit() and block:
                    tail = tok[3:]
                    digit_idx = [j for j, t in enumerate(tail) if t.isdigit()]
                    if digit_idx:
                        k = digit_idx[-1]
                        prereqs = {_norm(p) for t in tail[:k]
                                   for p in re.split(r"[,;]", t) if p.strip()}
                        courses.append({
                            "ma": _norm(tok[1]), "ten": tok[2], "tc": int(tail[k]),
                            "prereqs": prereqs,
                            "optional": any(t == "-" for t in tail[k + 1:]),
                            "block": block,
                        })
        i += 1
    return {"meta": meta, "courses": courses, "quota": quota}


def schedule_required(req, quota_credits):
    """
    Xếp học phần bắt buộc vào 8 học kỳ: đúng tiên quyết (môn tiên quyết học
    kỳ trước), môn dài chuỗi tiên quyết xếp trước, cân bằng tín chỉ mỗi kỳ.
    """
    codes = {c["ma"] for c in req}
    pre = {c["ma"]: {p for p in c["prereqs"] if p in codes and p != c["ma"]}
           for c in req}
    dependents = defaultdict(list)
    for a, ps in pre.items():
        for p in ps:
            dependents[p].append(a)

    memo = {}

    def crit(ma):
        if ma not in memo:
            memo[ma] = 0 if not dependents[ma] else 1 + max(crit(d) for d in dependents[ma])
        return memo[ma]

    order = {c["ma"]: i for i, c in enumerate(req)}
    by_ma = {c["ma"]: c for c in req}

    def min_sem(c):
        for kw, s in MIN_SEM_KEYWORDS.items():
            if kw in c["ten"]:
                return s
        return 1

    def block_rank(c):
        """Kiến thức nền học trước, chuyên ngành học sau."""
        b = c["block"].lower()
        for r, kw in enumerate(["lĩnh vực", "chung", "nhóm ngành", "khối ngành"]):
            if kw in b:
                return r
        return 4

    total_req = sum(c["tc"] for c in req)
    avg = (total_req + quota_credits) / NUM_SEMESTERS
    placed = {}

    for s in range(1, NUM_SEMESTERS + 1):
        remaining = [c for c in req if c["ma"] not in placed]
        rem_credits = sum(c["tc"] for c in remaining)
        target = avg if s <= 4 else rem_credits / (NUM_SEMESTERS - s + 1)
        total = 0

        for c in remaining:                      # môn cố định học kỳ
            if FIXED_SEM.get(c["ma"]) == s:
                placed[c["ma"]] = s
                total += c["tc"]

        cands = [c for c in remaining
                 if c["ma"] not in placed
                 and c["ma"] not in FIXED_SEM
                 and min_sem(c) <= s
                 and all(p in placed and placed[p] < s for p in pre[c["ma"]])]
        cands.sort(key=lambda c: (0 if block_rank(c) in (0, 3) else 1,
                                  -crit(c["ma"]), block_rank(c), order[c["ma"]]))
        for c in cands:
            if total >= target:
                break
            placed[c["ma"]] = s
            total += c["tc"]

    missing = [m for m in codes if m not in placed]
    if missing:
        raise RuntimeError(f"Không xếp được học phần bắt buộc: {missing}")
    return placed, by_ma



CODE_RE = re.compile(r"^[A-Z][A-Za-z0-9\.]*\d{3,4}$")


def is_table_format(path):
    text = Path(path).read_text(encoding="utf-8")
    return re.search(r"Học kỳ\s+1\b", text) is not None


def parse_semester_table(path):
    """
    Đọc "Bảng tiến trình đào tạo dự kiến": từng học kỳ, cột Ghi chú là
    Bắt buộc / Tự chọn. Dòng "NN tín chỉ tự chọn thay thế X" mô tả phương án
    thay thế khóa luận. Môn "Không tính tín chỉ" (GDQP-AN, GDTC) bị bỏ qua.
    """
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    ten, sems, current, replace = None, defaultdict(list), None, None
    for raw in lines:
        s = raw.strip()
        if not s:
            continue
        m = re.match(r"Chương trình đào tạo ngành\s+(.+)", s)
        if m and ten is None:
            ten = m.group(1).strip()
            continue
        tok = [t.strip() for t in re.split(r"\t+|\s{2,}", s) if t.strip()]
        m = re.search(r"Học kỳ\s+(\d+)", s)
        if m and not tok[0].isdigit():
            current = int(m.group(1))
            continue
        m = re.match(r"(\d+)\s+tín chỉ tự chọn thay thế\s+(.+)", tok[0])
        if m:
            replace = (int(m.group(1)), m.group(2).strip())
            continue
        if current and len(tok) >= 4 and tok[0].isdigit():
            has_code = bool(CODE_RE.match(tok[1]))
            if not has_code:
                continue                      # không mã / không tính tín chỉ
            digits = [t for t in tok[3:] if t.isdigit()]
            if not digits:
                continue
            sems[current].append({
                "ma": _norm(tok[1]), "ten": tok[2], "tc": int(digits[0]),
                "optional": "Tự chọn" in s, "no_credit": "Không tính" in s,
            })
    return {"ten": ten, "sems": dict(sems), "replace": replace}


def build_table_program(ma_nganh, parsed, registry):
    """CTĐT dạng bảng tiến trình: học kỳ đã cố định, môn tự chọn do SV chọn."""
    by_sem, sem_of, elec_by_sem, elec_sem = {}, {}, {}, {}
    alt_groups = {}
    for k, items in parsed["sems"].items():
        req = [c for c in items if not c["optional"] and not c["no_credit"]]
        opt = [c for c in items if c["optional"]]
        by_sem[k] = [c["ma"] for c in req]
        for c in req:
            sem_of[c["ma"]] = k
            registry.setdefault(c["ma"], (c["ten"], c["tc"]))
        if opt:
            elec_by_sem[k] = [c["ma"] for c in opt]
            for c in opt:
                elec_sem[c["ma"]] = k
                registry.setdefault(c["ma"], (c["ten"], c["tc"]))

    # Phương án thay thế khóa luận: A = khóa luận; B = dự án + học phần tự chọn thay thế
    if parsed["replace"] and NUM_SEMESTERS in elec_by_sem:
        qty, name = parsed["replace"]
        last = elec_by_sem[NUM_SEMESTERS]
        key = name.lower().replace("khóa", "khoá")
        a = [h for h in last if key in registry[h][0].lower().replace("khóa", "khoá")]
        b = [h for h in last if h not in a]
        if a and b:
            extra = cc(f"{ma_nganh}-TCKL")
            registry.setdefault(extra, (f"Tự chọn thay thế {name}", qty))
            b = b + [extra]
            elec_sem[extra] = NUM_SEMESTERS
            elec_by_sem[NUM_SEMESTERS] = last + [extra]
            alt_groups[NUM_SEMESTERS] = [a, b]

    # Tổng tín tối thiểu: môn bắt buộc + số môn tự chọn ít nhất để mỗi kỳ đạt ELECTIVE_TARGETS[0]
    total = 0
    for k in range(1, NUM_SEMESTERS + 1):
        base = sum(registry[h][1] for h in by_sem.get(k, []))
        total += base
        if k in alt_groups:
            total += min(sum(registry[h][1] for h in g) for g in alt_groups[k])
        else:
            need = max(ELECTIVE_TARGETS[0] - base, MIN_CREDITS - base, 0)
            got = 0
            for tc in sorted(registry[h][1] for h in elec_by_sem.get(k, [])):
                if got >= need:
                    break
                got += tc
            total += got

    return {
        "source": "file", "mode": "table",
        "ten_ctdt": parsed["ten"] or MAJOR_INFO[ma_nganh][1],
        "tong": total, "min_total": total, "quota": 0,
        "by_sem": by_sem, "sem_of": sem_of,
        "elec_by_sem": elec_by_sem, "elec_sem": elec_sem,
        "alt_groups": alt_groups,
    }


def build_real_program(ma_nganh, parsed, registry, prereq_rows):
    """CTĐT thật từ file: môn bắt buộc + danh sách môn tự chọn."""
    courses = {}
    for c in parsed["courses"]:
        courses.setdefault(c["ma"], c)
    quota_blocks = parsed["quota"]

    def ignored(c):
        return any(k.lower() in c["block"].lower() for k in IGNORED_BLOCKS)

    required, pool = [], []
    for c in courses.values():
        if ignored(c):
            continue
        always = any(k.lower() in c["block"].lower() for k in ALWAYS_REQUIRED_BLOCKS)
        if always or not c["optional"]:
            required.append(c)
        elif c["block"] in quota_blocks:
            pool.append(c)

    quota = sum(quota_blocks.values())
    sem_of, by_ma = schedule_required(required, quota)

    by_sem = defaultdict(list)
    for ma, k in sem_of.items():
        by_sem[k].append(ma)

    # Học phần tự chọn: chỉ nhận môn có tiên quyết là môn bắt buộc,
    # xếp vào học kỳ >= 5 và sau môn tiên quyết.
    elec_sem, elec_by_sem, cnt = {}, defaultdict(list), 0
    for c in pool:
        if not all(p in sem_of for p in c["prereqs"] if p in courses):
            continue
        lb = max([5] + [sem_of[p] + 1 for p in c["prereqs"] if p in sem_of])
        if any(kw in c["ten"] for kw in FORCE_LAST_SEM_KEYWORDS):
            s = NUM_SEMESTERS
        else:
            allowed = list(range(lb, NUM_SEMESTERS + 1))
            if not allowed:
                continue
            s = allowed[cnt % len(allowed)]
            cnt += 1
        elec_sem[c["ma"]] = s
        elec_by_sem[s].append(c["ma"])

    for c in courses.values():
        registry.setdefault(c["ma"], (c["ten"], c["tc"]))
    for c in courses.values():
        for p in c["prereqs"]:
            if p in courses and p != c["ma"] and (c["ma"], p) not in prereq_rows:
                prereq_rows.append((c["ma"], p))

    return {
        "source": "file", "mode": "quota", "alt_groups": {},
        "ten_ctdt": parsed["meta"].get("ten") or MAJOR_INFO[ma_nganh][1],
        "tong": int(parsed["meta"]["tong"]),
        "min_total": sum(c["tc"] for c in required) + quota,
        "quota": quota,
        "by_sem": dict(by_sem),
        "sem_of": sem_of,
        "elec_by_sem": dict(elec_by_sem),
        "elec_sem": elec_sem,
    }


# ============================================================
# CTĐT TỰ SINH (cho ngành chưa có file ctdt/<MaNganh>.txt)
# ============================================================

def build_synthetic_program(ma_nganh, registry):
    _, ten_nganh, _, cluster, _, _ = MAJOR_INFO[ma_nganh]

    queue = []
    for i, ten in enumerate(CLUSTER_COURSES[cluster], start=1):
        queue.append((cc(f"{cluster}-{i:02d}"), ten, 3))
    for i, ten in enumerate(MAJOR_COURSES.get(ma_nganh, []), start=1):
        queue.append((cc(f"{ma_nganh}-{i:02d}"), ten, 3))

    extra = [0]

    def make_elective():
        extra[0] += 1
        return (cc(f"{ma_nganh}-TC{extra[0]:02d}"),
                f"Chuyên đề tự chọn {extra[0]} - {ten_nganh}",
                random.choice([2, 3, 3, 4]))

    by_sem, sem_of = {}, {}
    for k in range(1, NUM_SEMESTERS + 1):
        items = list(COMMON_SCHEDULE.get(k, []))
        if k == NUM_SEMESTERS - 1:
            items.append((cc(f"{ma_nganh}-TT"), f"Thực tập chuyên ngành - {ten_nganh}", 3))
        if k == NUM_SEMESTERS:
            items.append((cc(f"{ma_nganh}-KL"), f"Khóa luận tốt nghiệp - {ten_nganh}", 9))

        total = sum(c[2] for c in items)
        while total < SYN_TARGET:
            if not queue:
                queue.append(make_elective())
            pick = next((i for i, c in enumerate(queue)
                         if total + c[2] <= SYN_MAX), None)
            if pick is None:
                break
            course = queue.pop(pick)
            items.append(course)
            total += course[2]

        assert MIN_CREDITS <= total <= MAX_CREDITS, (ma_nganh, k, total)
        by_sem[k] = [c[0] for c in items]
        for ma_hp, ten, tc in items:
            registry.setdefault(ma_hp, (ten, tc))
            sem_of[ma_hp] = k

    tong = sum(registry[h][1] for h in sem_of)
    return {
        "source": "synthetic", "mode": "fixed", "alt_groups": {},
        "ten_ctdt": ten_nganh,
        "tong": tong, "min_total": tong,
        "quota": 0,
        "by_sem": by_sem,
        "sem_of": sem_of,
        "elec_by_sem": {},
        "elec_sem": {},
    }


def build_prerequisites(programs):
    """
    Tiên quyết cho CTĐT tự sinh. Chỉ nhận cặp (môn sau, môn tiên quyết) nếu ở
    MỌI chương trình có môn sau, môn tiên quyết cũng có và học kỳ sớm hơn.
    """
    def valid(after, before):
        progs = [p for p in programs.values() if after in p]
        return bool(progs) and all(
            before in p and p[before] < p[after] for p in progs
        )

    candidates = list(COMMON_PREREQ)

    for cluster, names in CLUSTER_COURSES.items():
        codes = [cc(f"{cluster}-{i:02d}") for i in range(1, len(names) + 1)]
        for i in range(1, len(codes)):
            if random.random() < 0.5:
                candidates.append((codes[i], codes[i - 1]))

    for ma_nganh, names in MAJOR_COURSES.items():
        cluster = MAJOR_INFO[ma_nganh][3]
        n_cluster = len(CLUSTER_COURSES[cluster])
        codes = [cc(f"{ma_nganh}-{i:02d}") for i in range(1, len(names) + 1)]
        for i in range(1, len(codes)):
            if random.random() < 0.5:
                candidates.append((codes[i], codes[i - 1]))
        for code in codes:
            if random.random() < 0.4:
                candidates.append((code, cc(f"{cluster}-{random.randint(1, n_cluster):02d}")))

    result = []
    for after, before in candidates:
        if after != before and (after, before) not in result and valid(after, before):
            result.append((after, before))
    return result


# ============================================================
# SINH VIÊN CHỌN HỌC PHẦN TỰ CHỌN
# ============================================================

def pick_electives(prog, sems_done, registry):
    if prog["mode"] == "table":
        return pick_electives_table(prog, sems_done, registry)
    return pick_electives_quota(prog, sems_done, registry)


def pick_electives_table(prog, sems_done, registry):
    """
    CTĐT dạng bảng tiến trình: mỗi kỳ SV chọn thêm môn tự chọn của kỳ đó để
    tổng tín chỉ đạt khoảng 15-18 (không dưới 12, không quá 26). Học kỳ cuối
    chọn 1 trong các phương án (khóa luận, hoặc dự án + tự chọn thay thế).
    """
    chosen = defaultdict(list)
    for s in sorted(prog["elec_by_sem"]):
        if s > sems_done:
            break
        base = sum(registry[h][1] for h in prog["by_sem"].get(s, []))
        if s in prog["alt_groups"]:
            chosen[s] = list(random.choices(prog["alt_groups"][s], weights=ALT_GROUP_WEIGHTS)[0])
            continue
        target = random.choice(ELECTIVE_TARGETS)
        want = min(max(target - base, MIN_CREDITS - base, 0), MAX_CREDITS - base)
        pool = prog["elec_by_sem"][s][:]
        random.shuffle(pool)
        got = 0
        for hp in pool:
            if got >= want:
                break
            if base + got + registry[hp][1] > MAX_CREDITS:
                continue
            chosen[s].append(hp)
            got += registry[hp][1]
    return chosen


def pick_electives_quota(prog, sems_done, registry):
    """
    Chọn học phần tự chọn cho 1 sinh viên: chia đều phần quota còn lại cho các
    học kỳ có môn tự chọn, bảo đảm mỗi kỳ tổng tín chỉ nằm trong 12-26.
    """
    chosen = defaultdict(list)
    offers = prog["elec_by_sem"]
    if not prog["quota"] or not offers:
        return chosen

    req_credits = {k: sum(registry[h][1] for h in prog["by_sem"].get(k, []))
                   for k in range(1, NUM_SEMESTERS + 1)}
    qrem = prog["quota"]
    sems = sorted(offers)

    for idx, s in enumerate(sems):
        if s > sems_done:
            break
        want = math.ceil(qrem / (len(sems) - idx))
        base = req_credits[s]
        want = min(max(want, MIN_CREDITS - base, 0), MAX_CREDITS - base)

        pool = offers[s][:]
        random.shuffle(pool)
        got = 0
        for hp in pool:
            if got >= want:
                break
            tc = registry[hp][1]
            if base + got + tc > MAX_CREDITS:
                continue
            chosen[s].append(hp)
            got += tc
        qrem -= got
    return chosen


# ============================================================
# TẠO DỮ LIỆU
# ============================================================

def build_data():
    # 1-2. KHOA, NGANH
    khoa = KHOA_DATA.copy()
    nganh = [(m[0], m[1], m[2]) for m in MAJORS]

    # 3. CTĐT từng ngành: đọc file nếu có, không thì tự sinh
    registry = {}              # ma_hp -> (ten, tin_chi)
    real_prereqs = []
    programs = {}
    for ma_nganh, *_ in MAJORS:
        f = CTDT_DIR / f"{ma_nganh}.txt"
        if f.exists() and is_table_format(f):
            programs[ma_nganh] = build_table_program(
                ma_nganh, parse_semester_table(f), registry)
        elif f.exists():
            programs[ma_nganh] = build_real_program(
                ma_nganh, parse_ctdt(f), registry, real_prereqs)
        else:
            programs[ma_nganh] = build_synthetic_program(ma_nganh, registry)

    def globally_consistent_prerequisite(row):
        after, before = row
        for program in programs.values():
            semesters = {**program["sem_of"], **program["elec_sem"]}
            if after not in semesters or before not in semesters:
                continue
            if (before not in program["sem_of"]
                    or semesters[before] >= semesters[after]):
                return False
        return True

    # DieuKienTienQuyet is global per MaHP, but the same course can differ
    # between CTDTs. Keep only prerequisites satisfiable in every program.
    real_prereqs = [row for row in real_prereqs
                    if globally_consistent_prerequisite(row)]

    # Mỗi khóa có 1 mã CTĐT riêng (24I/CQ-CNTT, 23I/CQ-CNTT, ...)
    ctdt = []
    for c in COHORTS:
        for ma_nganh, *_ in MAJORS:
            p = programs[ma_nganh]
            ctdt.append((ma_ctdt_of(c, ma_nganh), p["ten_ctdt"], p["tong"], ma_nganh))

    # 6-7. HỌC PHẦN + TIÊN QUYẾT
    hoc_phan = [(ma, ten, tc) for ma, (ten, tc) in registry.items()]
    synth = {m: p["sem_of"] for m, p in programs.items() if p["source"] == "synthetic"}
    # Môn dùng chung với CTĐT thật (cùng mã) phải thỏa tiên quyết ở mọi ngành
    synth_prereqs = [row for row in build_prerequisites(synth)
                     if globally_consistent_prerequisite(row)]
    # Cùng một tiên quyết có thể có ở cả file CTĐT thật lẫn COMMON_PREREQ
    dieu_kien_tien_quyet = list(dict.fromkeys(real_prereqs + synth_prereqs))

    # 4-5. SINH VIÊN + LỚP KHÓA HỌC
    # Lớp khóa học: mỗi (khóa, ngành) có các lớp theo CLASS_PLAN, sĩ số đúng
    # như bảng sau điều chỉnh. Sinh viên thuộc 1 lớp suốt cả khóa học.
    lop_khoa_hoc = []
    plan = []                  # (cohort, ma_nganh, số thứ tự lớp) cho từng sinh viên
    for c in COHORTS:
        slots = []
        for ma_nganh, ten_nganh, *_ in MAJORS:
            for j, size in enumerate(class_sizes(ma_nganh), start=1):
                lop_khoa_hoc.append((
                    ma_lop_of(c, ma_nganh, j),
                    f"{ten_nganh} - Khóa {c} - Lớp {j}",
                    str(c),
                    ma_ctdt_of(c, ma_nganh),
                ))
                slots.extend([(c, ma_nganh, j)] * size)
        random.shuffle(slots)  # MSSV không xếp theo ngành
        assert len(slots) <= 5000, f"Khóa {c} vượt 5000 MSSV"
        plan.extend(slots)

    sinh_vien = []
    sv_meta = {}               # mssv -> (cohort, ma_nganh)
    used_cccd = set()
    seq_in_cohort = defaultdict(int)

    for i, (c, ma_nganh, j) in enumerate(plan, start=1):
        # MSSV: YY + 02 (ĐH Công nghệ) + 4 số thứ tự trong khóa
        seq_in_cohort[c] += 1
        mssv = f"{c % 100:02d}02{seq_in_cohort[c]:04d}"

        gioi_tinh = random.choices(["Nam", "Nu"], weights=[68, 32])[0]
        ho_ten = vn_name(gioi_tinh)
        ngay_sinh = random_date(c - 19, c - 17)

        cccd = str(random.randint(100000000000, 999999999999))
        while cccd in used_cccd:
            cccd = str(random.randint(100000000000, 999999999999))
        used_cccd.add(cccd)

        sinh_vien.append((
            mssv, ho_ten, ngay_sinh, gioi_tinh, cccd,
            f"{mssv}@vnu.edu.vn", generate_phone(i), ma_lop_of(c, ma_nganh, j),
        ))
        sv_meta[mssv] = (c, ma_nganh)

    # 8. Đăng ký học phần: môn bắt buộc theo kỳ + môn tự chọn của từng sinh viên
    enroll = defaultdict(list)    # (ma_hp, nam_hoc, hoc_ky) -> [mssv]
    for mssv, (c, ma_nganh) in sv_meta.items():
        prog = programs[ma_nganh]
        done = min(NUM_SEMESTERS, (SNAPSHOT_END_YEAR - c) * 2)
        chosen = pick_electives(prog, done, registry)
        for k in range(1, done + 1):
            nam_hoc, hoc_ky = semester_label(c, k)
            for ma_hp in prog["by_sem"].get(k, []) + chosen.get(k, []):
                enroll[(ma_hp, nam_hoc, hoc_ky)].append(mssv)

    # 8. LỚP HỌC PHẦN: lớp của 1 môn trong 1 học kỳ. Sinh viên TỰ ĐĂNG KÝ nên
    # không phụ thuộc lớp khóa học / ngành: mỗi sinh viên chọn ngẫu nhiên một
    # nhóm còn chỗ (tối đa SECTION_SIZE), sĩ số các nhóm vì thế không đều nhau.
    # Mã lớp học phần = mã học phần + số nhóm, ví dụ "UET.CS2043 3" (đúng như
    # hệ thống đăng ký thật). Vì MaLHP là khóa chính nên số nhóm được đánh liên
    # tục theo từng môn qua các học kỳ; học kỳ / năm học nằm ở cột HocKy, NamHoc.
    lop_hoc_phan = []
    section_of = {}
    next_group = defaultdict(int)          # ma_hp -> số nhóm đã dùng
    for (ma_hp, nam_hoc, hoc_ky), students in sorted(
            enroll.items(), key=lambda kv: (kv[0][0], kv[0][1], kv[0][2])):
        n_sec = math.ceil(len(students) / (SECTION_SIZE * 0.85))
        free = [SECTION_SIZE] * n_sec
        codes = []
        for _ in range(n_sec):
            next_group[ma_hp] += 1
            g = next_group[ma_hp]
            codes.append(f"{ma_hp} {g}")
            lop_hoc_phan.append((
                f"{ma_hp} {g}", ma_hp, hoc_ky, nam_hoc, str(g), lecturer_name(),
            ))
        for mssv in students:
            open_secs = [i for i in range(n_sec) if free[i] > 0]
            i = random.choice(open_secs)
            free[i] -= 1
            section_of[(mssv, ma_hp, nam_hoc, hoc_ky)] = codes[i]

    # 9. KẾT QUẢ HỌC TẬP
    ket_qua_hoc_tap = []
    ability = {m: clamp(random.gauss(7.3, 0.9), 5.5, 9.3) for m in sv_meta}
    for (mssv, ma_hp, nam_hoc, hoc_ky), ma_lhp in section_of.items():
        a = ability[mssv]
        diem_qt = round(clamp(random.gauss(a + 0.3, 0.8), 5.0, 10.0), 2)
        diem_thi = round(clamp(random.gauss(a, 1.1), 4.0, 10.0), 2)
        diem_tong_ket = calculate_final_score(diem_qt, diem_thi)
        ket_qua_hoc_tap.append((
            mssv, ma_lhp, diem_qt, diem_thi, diem_tong_ket,
            score_to_letter(diem_tong_ket), score_to_gpa4(diem_tong_ket),
        ))

    # 10. KHEN THƯỞNG / KỶ LUẬT
    khen_thuong_ky_luat = []
    mssv_list = [s[0] for s in sinh_vien]
    for _ in range(NUM_KHEN_THUONG_KY_LUAT):
        mssv = random.choice(mssv_list)
        loai = random.choice(["Khen thuong", "Ky luat"])
        if loai == "Khen thuong":
            noi_dung = random.choice([
                "Đạt thành tích học tập xuất sắc",
                "Đạt thành tích trong nghiên cứu khoa học",
                "Đạt giải trong cuộc thi học thuật",
                "Có đóng góp tích cực cho hoạt động sinh viên",
            ])
        else:
            noi_dung = random.choice([
                "Vi phạm quy chế học tập",
                "Vi phạm nội quy nhà trường",
                "Vi phạm quy định thi cử",
            ])
        khen_thuong_ky_luat.append((
            mssv, loai, noi_dung,
            fake.date_between(start_date="-2y", end_date="today"),
            f"QD-{random.randint(1000, 9999)}",
        ))

    return {
        "khoa": khoa,
        "nganh": nganh,
        "ctdt": ctdt,
        "lop_khoa_hoc": lop_khoa_hoc,
        "sinh_vien": sinh_vien,
        "hoc_phan": hoc_phan,
        "dieu_kien_tien_quyet": dieu_kien_tien_quyet,
        "lop_hoc_phan": lop_hoc_phan,
        "ket_qua_hoc_tap": ket_qua_hoc_tap,
        "khen_thuong_ky_luat": khen_thuong_ky_luat,
        # chỉ dùng để kiểm tra, không INSERT
        "_programs": programs,
        "_sv_meta": sv_meta,
    }


# ============================================================
# KIỂM TRA RÀNG BUỘC LOGIC
# ============================================================

def verify(data):
    """Kiểm tra: 12-26 tín/kỳ, đúng ngành, đúng kỳ, đủ tiên quyết, đủ tín tốt nghiệp."""
    tc_of = {hp[0]: hp[2] for hp in data["hoc_phan"]}
    lhp_info = {l[0]: (l[1], l[3], l[2]) for l in data["lop_hoc_phan"]}
    programs, sv_meta = data["_programs"], data["_sv_meta"]

    per_term = defaultdict(int)
    by_sv = defaultdict(list)
    for kq in data["ket_qua_hoc_tap"]:
        mssv, ma_lhp = kq[0], kq[1]
        ma_hp, nam_hoc, hoc_ky = lhp_info[ma_lhp]
        c, ma_nganh = sv_meta[mssv]
        p = programs[ma_nganh]
        hp_sem = {**p["sem_of"], **p["elec_sem"]}

        assert ma_hp in hp_sem, f"{mssv} học môn ngoài CTĐT ngành: {ma_hp}"
        k = hp_sem[ma_hp]
        assert semester_label(c, k) == (nam_hoc, hoc_ky), f"{mssv} sai kỳ: {ma_lhp}"

        per_term[(mssv, k)] += tc_of[ma_hp]
        by_sv[mssv].append((k, ma_hp))

    # HK8 của CTĐT dạng bảng (khóa luận 10 tín) có thể dưới 12 tín: không tính vào mức tối thiểu
    def last_short(mssv, k):
        return k == NUM_SEMESTERS and programs[sv_meta[mssv][1]]["mode"] == "table"
    vals = [v for (m, k), v in per_term.items() if not last_short(m, k)]
    lo, hi = min(vals), max(per_term.values())
    assert MIN_CREDITS <= lo and hi <= MAX_CREDITS, (lo, hi)

    prereq = defaultdict(list)
    for after, before in data["dieu_kien_tien_quyet"]:
        prereq[after].append(before)
    for mssv, lst in by_sv.items():
        p = programs[sv_meta[mssv][1]]
        selectable = {**p["sem_of"], **p["elec_sem"]}
        sem_of = {hp: k for k, hp in lst}
        for k, hp in lst:
            for pre in prereq.get(hp, []):
                if pre in selectable:
                    assert pre in sem_of and sem_of[pre] < k, (mssv, hp, pre)

    # sinh viên đã học đủ 8 kỳ phải đủ tín chỉ tốt nghiệp
    n_grad = 0
    for mssv, lst in by_sv.items():
        c, ma_nganh = sv_meta[mssv]
        if len({k for k, _ in lst}) == NUM_SEMESTERS:
            assert sum(tc_of[h] for _, h in lst) >= programs[ma_nganh]["min_total"], mssv
            n_grad += 1

    ctdt_of_lop = {l[0]: l[3] for l in data["lop_khoa_hoc"]}
    for sv in data["sinh_vien"]:
        c, ma_nganh = sv_meta[sv[0]]
        assert ctdt_of_lop[sv[7]] == ma_ctdt_of(c, ma_nganh)
        assert len(sv[1].split()) >= 3 and len(sv[0]) == 8 and sv[0][2:4] == "02"

    print(f"[OK] Tín chỉ mỗi kỳ: min={lo}, max={hi} (yêu cầu {MIN_CREDITS}-{MAX_CREDITS})")
    print(f"[OK] Mọi sinh viên chỉ học môn thuộc CTĐT đúng ngành, đúng kỳ, đủ tiên quyết")
    print(f"[OK] {n_grad} sinh viên học đủ 8 kỳ đều đạt tổng tín chỉ CTĐT")


# ============================================================
# XÓA DỮ LIỆU CŨ
# ============================================================

def clear_old_data(cursor):
    """Xóa dữ liệu cũ theo thứ tự tránh lỗi FK."""
    tables = [
        "KhenThuongKyLuat",
        "KetQuaHocTap",
        "DieuKienTienQuyet",
        "LopHocPhan",
        "SinhVien",
        "LopKhoaHoc",
        "ChuongTrinhDaoTao",
        "Nganh",
        "HocPhan",
        "Khoa",
    ]
    print("Đang xóa dữ liệu cũ...")
    for table in tables:
        cursor.execute(f"DELETE FROM `{table}`")
    print("Đã xóa dữ liệu cũ.")


# ============================================================
# INSERT DỮ LIỆU
# ============================================================

def insert_data(cursor, data):
    jobs = [
        ("Khoa", "INSERT INTO Khoa (MaKhoa, TenKhoa) VALUES (%s, %s)", "khoa"),
        ("Nganh", "INSERT INTO Nganh (MaNganh, TenNganh, MaKhoa) VALUES (%s, %s, %s)", "nganh"),
        ("ChuongTrinhDaoTao",
         "INSERT INTO ChuongTrinhDaoTao (MaCTDT, TenCTDT, TongTinChi, MaNganh) "
         "VALUES (%s, %s, %s, %s)", "ctdt"),
        ("LopKhoaHoc",
         "INSERT INTO LopKhoaHoc (MaLop, TenLop, KhoaHoc, MaCTDT) "
         "VALUES (%s, %s, %s, %s)", "lop_khoa_hoc"),
        ("SinhVien",
         "INSERT INTO SinhVien (MSSV, HoTen, NgaySinh, GioiTinh, CCCD, Email, "
         "SoDienThoai, MaLop) VALUES (%s, %s, %s, %s, %s, %s, %s, %s)", "sinh_vien"),
        ("HocPhan", "INSERT INTO HocPhan (MaHP, TenHP, SoTinChi) VALUES (%s, %s, %s)", "hoc_phan"),
        ("DieuKienTienQuyet",
         "INSERT INTO DieuKienTienQuyet (MaHP, MaHPTienQuyet) VALUES (%s, %s)",
         "dieu_kien_tien_quyet"),
        ("LopHocPhan",
         "INSERT INTO LopHocPhan (MaLHP, MaHP, HocKy, NamHoc, Nhom, GiangVien) "
         "VALUES (%s, %s, %s, %s, %s, %s)", "lop_hoc_phan"),
        ("KetQuaHocTap",
         "INSERT INTO KetQuaHocTap (MSSV, MaLHP, DiemQT, DiemThi, DiemTongKet, "
         "DiemChu, DiemHe4) VALUES (%s, %s, %s, %s, %s, %s, %s)", "ket_qua_hoc_tap"),
        ("KhenThuongKyLuat",
         "INSERT INTO KhenThuongKyLuat (MSSV, Loai, NoiDung, NgayQuyetDinh, QuyetDinh) "
         "VALUES (%s, %s, %s, %s, %s)", "khen_thuong_ky_luat"),
    ]
    for name, sql, key in jobs:
        rows = data[key]
        for start in range(0, len(rows), 5000):
            cursor.executemany(sql, rows[start:start + 5000])
        print(f"{name}: {len(rows)}")


def _sql_literal(value):
    """Mã hóa một giá trị MySQL an toàn trong file dump UTF-8."""
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "1" if value else "0"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, Decimal):
        return format(value, "f")
    if isinstance(value, float):
        return format(value, ".17g")
    if isinstance(value, datetime):
        return "'" + value.strftime("%Y-%m-%d %H:%M:%S") + "'"
    if isinstance(value, date):
        return "'" + value.isoformat() + "'"
    if isinstance(value, bytes):
        return "X'" + value.hex() + "'"
    if isinstance(value, str):
        # Hex literal giữ nguyên Unicode và dấu nháy/backslash mà không phụ thuộc SQL mode.
        if value == "":
            return "''"
        return "CONVERT(X'" + value.encode("utf-8").hex() + "' USING utf8mb4)"
    raise TypeError(f"Kiểu dữ liệu chưa hỗ trợ khi xuất dump: {type(value).__name__}")


def _sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def activate_generated_seed(cursor):
    """Xuất seed base 10 bảng rồi sao lưu và thay dump thực nghiệm theo cách an toàn."""
    project_root = Path(__file__).resolve().parents[2]
    schema_file = Path(__file__).resolve().with_name("UET_StudentDB.sql")
    active_dump = project_root / "data" / "uet_studentdb.sql"
    archive_dir = project_root / "data" / "archive"
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    temp_dump = active_dump.with_name(active_dump.name + ".synthetic.tmp")

    if not active_dump.is_file():
        raise FileNotFoundError(f"Không tìm thấy seed hiện tại để sao lưu: {active_dump}")
    schema = schema_file.read_text(encoding="utf-8")
    if "uet_studentdb_synthetic" not in schema:
        raise ValueError("Schema nguồn không có tên database uet_studentdb_synthetic như dự kiến.")
    schema = schema.replace("uet_studentdb_synthetic", "uet_studentdb")
    if "uet_studentdb_synthetic" in schema or "CREATE DATABASE IF NOT EXISTS uet_studentdb" not in schema:
        raise ValueError("Không thể xác nhận tên database đích của dump synthetic.")
    cursor.execute("SELECT COUNT(*) FROM KetQuaHocTap")
    grade_count = int(cursor.fetchone()[0])
    if grade_count <= 0:
        raise ValueError("Database synthetic chưa có dòng KetQuaHocTap để xuất thành seed.")

    try:
        with temp_dump.open("w", encoding="utf-8", newline="\n") as output:
            output.write("-- Seed synthetic được tạo từ data/synthetic/generate_data.py.\n")
            output.write("-- Chỉ gồm schema dữ liệu gốc và 10 bảng dữ liệu; stage thực nghiệm tạo LichSuDiem/trigger.\n")
            output.write("SET NAMES utf8mb4;\n")
            output.write(schema.rstrip() + "\n\n")
            for table in SEED_EXPORT_TABLES:
                cursor.execute(f"SELECT * FROM `{table}`")
                column_names = [description[0] for description in cursor.description]
                columns = ", ".join(f"`{column}`" for column in column_names)
                insert_prefix = f"INSERT INTO `{table}` ({columns}) VALUES "
                total_rows = 0
                while True:
                    batch = cursor.fetchmany(SEED_EXPORT_BATCH_SIZE)
                    if not batch:
                        break
                    values = []
                    for row in batch:
                        values.append("(" + ", ".join(_sql_literal(value) for value in row) + ")")
                    output.write(insert_prefix + ",\n".join(values) + ";\n")
                    total_rows += len(batch)
                print(f"Dump {table}: {total_rows} dòng")
            output.write("\n-- Kết thúc seed synthetic; chưa có bảng lịch sử hoặc trigger.\n")

        if temp_dump.stat().st_size < 10_000:
            raise ValueError("Dump tạm không đủ nội dung; giữ nguyên seed hiện tại và kiểm tra dữ liệu nguồn.")
        if "GTID_PURGED" in schema:
            raise ValueError("Dump tạm có GTID_PURGED; giữ nguyên seed hiện tại.")
        new_hash = _sha256(temp_dump)

        archive_dir.mkdir(parents=True, exist_ok=True)
        backup = archive_dir / f"uet_studentdb_before_synthetic_{timestamp}.sql"
        suffix = 1
        while backup.exists():
            backup = archive_dir / f"uet_studentdb_before_synthetic_{timestamp}_{suffix}.sql"
            suffix += 1

        old_hash = _sha256(active_dump)
        shutil.copy2(active_dump, backup)
        if _sha256(backup) != old_hash:
            raise IOError("Không xác minh được bản sao lưu; seed hiện tại chưa bị thay.")

        os.replace(temp_dump, active_dump)
        print("\nĐã chọn bộ dữ liệu synthetic làm seed thực nghiệm.")
        print(f"Dump mới: {active_dump}")
        print(f"Dump cũ đã sao lưu: {backup}")
        print(f"SHA-256 dump cũ: {old_hash}")
        print(f"Số dòng KetQuaHocTap trong seed mới: {grade_count}")
        print(f"SHA-256 dump mới: {new_hash}")
        print("Để nạp vào cụm, chạy lại từ Stage 1; Stage 1 sẽ xóa volume MySQL hiện tại.")
        return backup
    except Exception:
        temp_dump.unlink(missing_ok=True)
        raise


# ============================================================
# MAIN
# ============================================================

def main():
    connection = None
    cursor = None

    try:
        print("=" * 60)
        print("UET_StudentDB - DATA GENERATOR")
        print("=" * 60)

        print("\nĐang sinh dữ liệu Faker...")
        data = build_data()
        verify(data)

        print("\nSố lượng dữ liệu dự kiến:")
        for table, rows in data.items():
            if not table.startswith("_"):
                print(f"  - {table}: {len(rows)}")

        print("\nĐang kết nối MySQL...")
        print("  Host:port : {}:{}   User: {}".format(
            DB_CONFIG["host"], DB_CONFIG["port"], DB_CONFIG["user"]))
        if not DB_CONFIG["password"]:
            print("  [!] DB_PASSWORD đang trống -> copy .env.example thành .env rồi điền mật khẩu.")
        connection = mysql.connector.connect(**DB_CONFIG)
        cursor = connection.cursor()
        print("Kết nối thành công!")
        print(f"Database: {DB_CONFIG['database']}")

        answer = input("\nXóa dữ liệu cũ trước khi INSERT? (y/n): ").strip().lower()
        if answer not in {"y", "n"}:
            print("Chỉ nhập y hoặc n; chưa có dữ liệu nào được ghi.")
            raise SystemExit(2)
        if answer == "y":
            clear_old_data(cursor)   # chưa commit: nếu INSERT lỗi thì rollback, dữ liệu cũ còn nguyên
        else:
            print("Giữ dữ liệu hiện có; chỉ tiếp tục nếu database trống hoặc không trùng khóa.")

        print("\nĐang INSERT dữ liệu...")
        insert_data(cursor, data)
        connection.commit()

        print("\n" + "=" * 60)
        print("HOÀN THÀNH!")
        print("=" * 60)
        print(f"Dữ liệu đã được INSERT thành công vào {DB_CONFIG['database']}.")

        use_as_seed = input(
            "\nBạn có muốn dùng dữ liệu mới này làm seed cho lần chạy thực nghiệm không? (y/n): "
        ).strip().lower()
        if use_as_seed == "y":
            try:
                activate_generated_seed(cursor)
            except Exception as export_error:
                print("\n[SEED EXPORT ERROR] Dump hiện tại chưa bị thay; dữ liệu synthetic vẫn còn trong database nguồn.")
                print(export_error)
        else:
            print("Giữ nguyên data\\uet_studentdb.sql hiện tại; dữ liệu synthetic vẫn nằm trong database riêng.")

    except mysql.connector.Error as err:
        if connection:
            connection.rollback()
        print("\n[MYSQL ERROR]")
        print(err)
        print("\nKiểm tra lại:")
        print("1. MySQL Server đang chạy.")
        print("2. DB_USER / DB_PASSWORD trong file .env đúng.")
        print(f"3. Database {DB_CONFIG['database']} đã được tạo từ UET_StudentDB.sql.")
        print("4. 10 bảng đã được tạo thành công.")
        raise SystemExit(1) from err

    except Exception as err:
        if connection:
            connection.rollback()
        print("\n[ERROR]")
        print(err)
        raise

    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()
            print("\nĐã đóng kết nối MySQL.")


if __name__ == "__main__":
    main()
