# -*- coding: utf-8 -*-
"""Tong hop so lieu 5.4 + ve bieu do. Chay tu thu muc goc du an:  python test\\tong_hop.py"""
import re, os, glob, statistics as st
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

EV = "evidence"
OUT = os.path.join(EV, "charts")
os.makedirs(OUT, exist_ok=True)
md = []


def rd(p):
    """Doc file text, tu nhan dien UTF-16 (Tee-Object cua PowerShell 5.1) hoac UTF-8."""
    b = open(p, "rb").read()
    if b[:2] in (b"\xff\xfe", b"\xfe\xff") or b"\x00" in b[:200]:
        return b.decode("utf-16", errors="ignore")
    return b.decode("utf-8-sig", errors="ignore")


def mean(v):
    return sum(v) / len(v) if v else float("nan")


# ------------------------------------------------------------ LAG
def parse_lag(path):
    t = rd(path)
    d = {}
    m = re.search(r"\((\d+) TPS\)", t)
    if not m:
        return None
    d["tps"] = float(m.group(1))
    d["t_master"] = float(re.search(r"Thoi gian ghi tren Master: ([\d.]+)s", t).group(1))
    m = re.search(r"TB ([\d.]+) \| p95 ([\d.]+)", t)
    d["lat_tb"], d["lat_p95"] = float(m.group(1)), float(m.group(2))
    for s in ("slave1", "slave2"):
        m = re.search(s + r": Seconds_Behind_Master max (\d+) \| TB ([\d.]+)", t)
        d[s + "_max"], d[s + "_tb"] = float(m.group(1)), float(m.group(2))
        d[s + "_catch"] = float(re.search(s + r": bat kip sau khi Master ghi xong: ([\d.]+)s", t).group(1))
    d["err"] = int(re.search(r"loi: (\d+)", t).group(1))
    d["csv"] = re.search(r"File CSV: (\S+)", t).group(1)
    return d


runs = {}
for p in sorted(glob.glob(os.path.join(EV, "lag", "*_lan*.txt"))):
    m = re.match(r"(insert|update)_(\d+)_lan(\d+)\.txt", os.path.basename(p))
    if not m:
        continue
    d = parse_lag(p)
    if d:
        runs.setdefault((m.group(1), int(m.group(2))), []).append(d)

keys = sorted(runs, key=lambda k: (k[0] != "insert", k[1]))
label = lambda k: ("Insert " if k[0] == "insert" else "Update ") + f"{k[1]:,}".replace(",", ".")
rows = []
for k in keys:
    r = runs[k]
    rows.append({
        "Kich ban": label(k), "So lan": len(r),
        "TG ghi Master (s)": mean([x["t_master"] for x in r]),
        "TPS": mean([x["tps"] for x in r]),
        "Do tre GD TB (ms)": mean([x["lat_tb"] for x in r]),
        "p95 (ms)": mean([x["lat_p95"] for x in r]),
        "Lag max (s)": mean([x["slave1_max"] for x in r] + [x["slave2_max"] for x in r]),
        "Lag TB (s)": mean([x["slave1_tb"] for x in r] + [x["slave2_tb"] for x in r]),
        "Bat kip (s)": mean([x["slave1_catch"] for x in r] + [x["slave2_catch"] for x in r]),
        "Slave tieu hoa (GD/s)": k[1] / mean([x["slave1_catch"] for x in r] + [x["slave2_catch"] for x in r]),
        "Loi": sum(x["err"] for x in r),
    })
lag = pd.DataFrame(rows)


def to_md(df, nd=2):
    cols = list(df.columns)
    out = ["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    for _, r in df.iterrows():
        out.append("| " + " | ".join(f"{v:.{nd}f}" if isinstance(v, float) else str(v) for v in r) + " |")
    return "\n".join(out)


if not lag.empty:
    md.append("## Bang 1 - Replication lag (trung binh cac lan do)\n")
    md.append(to_md(lag))
    md.append("")

    # bieu do 1: lag theo thoi gian (lan 1)
    plt.figure(figsize=(9, 5))
    for k in keys:
        csvp = os.path.join(EV, "lag", runs[k][0]["csv"])
        if not os.path.exists(csvp):
            continue
        df = pd.read_csv(csvp)
        s1 = df[df["slave"] == "slave1"]
        plt.plot(s1["giay"], s1["Seconds_Behind_Master"], marker=".", label=label(k))
    plt.xlabel("Thời gian từ lúc bắt đầu lấy mẫu (giây)")
    plt.ylabel("Seconds_Behind_Master (giây)")
    plt.title("Replication lag của Slave1 theo thời gian (lần đo 1)")
    plt.grid(alpha=0.3)
    plt.legend()
    plt.tight_layout()
    plt.savefig(os.path.join(OUT, "lag_theo_thoi_gian.png"), dpi=150)
    plt.close()

    # bieu do 2
    ax = lag.set_index("Kich ban")[["Lag max (s)", "Lag TB (s)"]].plot(kind="bar", figsize=(8, 5), rot=0)
    ax.set_ylabel("giây")
    ax.set_xlabel("Kịch bản")
    ax.set_title("Lag lớn nhất và trung bình (TB các lần × 2 slave)")
    plt.tight_layout()
    plt.savefig(os.path.join(OUT, "lag_max_tb.png"), dpi=150)
    plt.close()

    # bieu do 3
    fig, a1 = plt.subplots(figsize=(8, 5))
    a1.bar(lag["Kich ban"], lag["TPS"], color="#4c78a8")
    a1.set_ylabel("TPS trên Master")
    a2 = a1.twinx()
    a2.plot(lag["Kich ban"], lag["Bat kip (s)"], color="#e45756", marker="o")
    a2.set_ylabel("Thời gian Slave bắt kịp (giây)")
    a1.set_title("TPS Master và thời gian Slave bắt kịp")
    plt.tight_layout()
    plt.savefig(os.path.join(OUT, "tps_va_bat_kip.png"), dpi=150)
    plt.close()

# ------------------------------------------------------------ READ SCALE-OUT
SC = ["master_only", "slaves_only", "master+slaves"]
SCL = {"master_only": "Chỉ Master", "slaves_only": "Chỉ 2 Slave", "master+slaves": "Master + Slave"}
rs = {}
base = {}
for p in sorted(glob.glob(os.path.join(EV, "rs", "q*_c*_lan*.txt"))):
    m = re.match(r"(q\d)_c(\d+)_lan(\d+)\.txt", os.path.basename(p))
    if not m:
        continue
    q, c = m.group(1), int(m.group(2))
    t = rd(p)
    for n, v in re.findall(r"^(Master|Slave1|Slave2)\s*:\s*([\d.]+)s", t, re.M):
        base.setdefault((q, c, n), []).append(float(v))
    for s, nq, wall, tb, p95, qps in re.findall(
            r"^(master_only|slaves_only|master\+slaves)\s+(\d+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)", t, re.M):
        rs.setdefault((q, c, s), []).append((int(nq), float(wall), float(tb), float(p95), float(qps)))

if rs:
    rows = []
    for (q, c, s), v in sorted(rs.items()):
        rows.append({"Truy van": q.upper(), "Client": c, "Kich ban": SCL[s], "So lan": len(v),
                     "So truy van": v[0][0], "Tong TG (s)": mean([x[1] for x in v]),
                     "TB (s)": mean([x[2] for x in v]), "p95 (s)": mean([x[3] for x in v]),
                     "QPS": mean([x[4] for x in v])})
    rsd = pd.DataFrame(rows)
    md.append("## Bang 2 - Read Scale-Out (trung binh cac lan do)\n")
    md.append(to_md(rsd))
    md.append("")
    brow = [{"Truy van": q.upper(), "Client": c, "Node": n, "Baseline TB (s)": mean(v), "So lan": len(v)}
            for (q, c, n), v in sorted(base.items())]
    md.append("## Bang 3 - Baseline 1 client\n")
    md.append(to_md(pd.DataFrame(brow)))
    md.append("")
    for c in sorted(rsd["Client"].unique()):
        sub = rsd[rsd["Client"] == c]
        plt.figure(figsize=(8, 5))
        qs = sorted(sub["Truy van"].unique())
        w = 0.8 / max(len(qs), 1)
        for i, qn in enumerate(qs):
            d = sub[sub["Truy van"] == qn].set_index("Kich ban").reindex([SCL[x] for x in SC])
            plt.bar([j + i * w for j in range(3)], d["Tong TG (s)"], width=w, label=qn)
        plt.xticks([j + w * (len(qs) - 1) / 2 for j in range(3)], [SCL[x] for x in SC])
        plt.ylabel("Tổng thời gian (giây)")
        plt.title(f"Read Scale-Out ({c} client × 2 lần, TB các lần đo)")
        plt.legend()
        plt.tight_layout()
        plt.savefig(os.path.join(OUT, f"read_scale_out_c{c}.png"), dpi=150)
        plt.close()

text = "\n".join(md) if md else "Chua co du lieu trong evidence/lag va evidence/rs"
open(os.path.join(EV, "bang_tong_hop.md"), "w", encoding="utf-8").write(text)
print(text)
print("\nBieu do luu o:", OUT)
