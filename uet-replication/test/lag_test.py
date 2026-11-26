#!/usr/bin/env python3
"""
Do Replication Lag duoi tai ghi lon (muc 5.4).
Cai thu vien:  pip install pymysql cryptography
Chay:          python test\\lag_test.py --password Root@12345 --txn 4000 --workers 50 --mode insert
               python test\\lag_test.py --password Root@12345 --txn 4000 --workers 50 --mode update

  --mode insert : ghi vao bang bench_lag (khong dong vao du lieu that)
  --mode update : sua DiemTongKet ngau nhien -> kich hoat trigger quy doi + ghi LichSuDiem;
                  gia tri goc duoc khoi phuc sau khi do xong.
Ket qua: lag_<mode>_<thoi gian>.csv  (mau lay Seconds_Behind_Master moi --interval giay)
"""
import argparse, csv, datetime, queue, statistics, threading, time
import pymysql


def connect(a, port, autocommit=True):
    return pymysql.connect(host=a.host, port=port, user="root", password=a.password,
                           database=a.db, charset="utf8mb4", autocommit=autocommit,
                           cursorclass=pymysql.cursors.DictCursor)


def replica_status(c):
    with c.cursor() as cur:
        cur.execute("SHOW SLAVE STATUS")
        return cur.fetchone() or {}


def master_pos(c):
    with c.cursor() as cur:
        cur.execute("SHOW MASTER STATUS")
        r = cur.fetchone()
        return r["File"], r["Position"]


def wait_catchup(a, timeout=900):
    """Tra ve so giay moi Slave can de bat kip vi tri binlog hien tai cua Master."""
    m = connect(a, a.master_port)
    target = master_pos(m)
    conns = {"slave1": connect(a, a.slave1_port), "slave2": connect(a, a.slave2_port)}
    t0, done = time.perf_counter(), {}
    while len(done) < len(conns) and time.perf_counter() - t0 < timeout:
        for name, c in conns.items():
            if name in done:
                continue
            s = replica_status(c)
            if (s.get("Relay_Master_Log_File") or "", s.get("Exec_Master_Log_Pos") or 0) >= target:
                done[name] = time.perf_counter() - t0
        time.sleep(0.05)
    return done


class Monitor(threading.Thread):
    def __init__(self, a, t0):
        super().__init__(daemon=True)
        self.a, self.t0, self.rows, self.halt = a, t0, [], threading.Event()

    def run(self):
        conns = {"slave1": connect(self.a, self.a.slave1_port), "slave2": connect(self.a, self.a.slave2_port)}
        while not self.halt.is_set():
            ts = round(time.perf_counter() - self.t0, 2)
            for name, c in conns.items():
                try:
                    s = replica_status(c)
                    self.rows.append((ts, name, s.get("Seconds_Behind_Master"),
                                      s.get("Slave_IO_Running"), s.get("Slave_SQL_Running")))
                except Exception as e:
                    self.rows.append((ts, name, None, "ERR", str(e)[:60]))
            self.halt.wait(self.a.interval)


def worker(q, a, lat, errs):
    c = connect(a, a.master_port, autocommit=False)
    cur = c.cursor()
    while True:
        try:
            item = q.get_nowait()
        except queue.Empty:
            break
        t = time.perf_counter()
        try:
            if a.mode == "insert":
                cur.execute("INSERT INTO bench_lag (payload) VALUES (REPEAT('x', 100))")
            else:
                cur.execute("UPDATE KetQuaHocTap SET DiemTongKet=ROUND(RAND()*10,1) WHERE MSSV=%s AND MaLHP=%s",
                            (item[0], item[1]))
            c.commit()
            lat.append(time.perf_counter() - t)
        except Exception as e:
            c.rollback()
            errs.append(str(e)[:80])
    c.close()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--password", required=True)
    p.add_argument("--db", default="uet_studentdb")
    p.add_argument("--master-port", type=int, default=3306)
    p.add_argument("--slave1-port", type=int, default=3307)
    p.add_argument("--slave2-port", type=int, default=3308)
    p.add_argument("--txn", type=int, default=4000)
    p.add_argument("--workers", type=int, default=50)
    p.add_argument("--interval", type=float, default=0.5)
    p.add_argument("--mode", choices=["insert", "update"], default="insert")
    a = p.parse_args()

    m = connect(a, a.master_port)
    originals = []
    if a.mode == "insert":
        with m.cursor() as cur:
            cur.execute("CREATE TABLE IF NOT EXISTS bench_lag (id BIGINT AUTO_INCREMENT PRIMARY KEY, "
                        "payload VARCHAR(200), created TIMESTAMP(3) DEFAULT CURRENT_TIMESTAMP(3)) ENGINE=InnoDB")
        items = list(range(a.txn))
    else:
        with m.cursor() as cur:
            cur.execute("SELECT MSSV, MaLHP, DiemQT, DiemThi, DiemTongKet FROM KetQuaHocTap "
                        "WHERE DiemTongKet IS NOT NULL ORDER BY RAND() LIMIT %s", (a.txn,))
            originals = cur.fetchall()
        items = [(r["MSSV"], r["MaLHP"]) for r in originals]

    print("Cho Slave dong bo xong truoc khi bat dau (trang thai nen)...")
    wait_catchup(a)

    q = queue.Queue()
    for it in items:
        q.put(it)
    lat, errs = [], []
    t0 = time.perf_counter()
    mon = Monitor(a, t0)
    mon.start()
    threads = [threading.Thread(target=worker, args=(q, a, lat, errs)) for _ in range(a.workers)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    load_time = time.perf_counter() - t0
    print(f"Master ghi xong sau {load_time:.1f}s. Cho Slave bat kip...")
    catch = wait_catchup(a)
    mon.halt.set()
    mon.join()

    if a.mode == "update" and originals:
        with m.cursor() as cur:
            cur.executemany("UPDATE KetQuaHocTap SET DiemQT=%s, DiemThi=%s, DiemTongKet=%s WHERE MSSV=%s AND MaLHP=%s",
                            [(r["DiemQT"], r["DiemThi"], r["DiemTongKet"], r["MSSV"], r["MaLHP"]) for r in originals])
        print("Da khoi phuc diem goc.")

    fn = f"lag_{a.mode}_{datetime.datetime.now():%Y%m%d_%H%M%S}.csv"
    with open(fn, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["giay", "slave", "Seconds_Behind_Master", "IO_Running", "SQL_Running"])
        w.writerows(mon.rows)

    print("\n===== KET QUA =====")
    print(f"Giao dich thanh cong: {len(lat)}/{a.txn}  loi: {len(errs)}  workers: {a.workers}")
    if lat:
        s = sorted(lat)
        print(f"Thoi gian ghi tren Master: {load_time:.1f}s  ({len(lat)/load_time:.0f} TPS)")
        print(f"Do tre moi giao dich (ms): TB {statistics.mean(lat)*1000:.1f} | p95 {s[int(len(s)*0.95)-1]*1000:.1f}")
    for name in ("slave1", "slave2"):
        v = [r[2] for r in mon.rows if r[1] == name and r[2] is not None]
        if v:
            print(f"{name}: Seconds_Behind_Master max {max(v)} | TB {statistics.mean(v):.2f}")
        print(f"{name}: bat kip sau khi Master ghi xong: {catch.get(name, float('nan')):.2f}s")
    if errs:
        print("Loi mau:", errs[:3])
    print("File CSV:", fn)


if __name__ == "__main__":
    main()
