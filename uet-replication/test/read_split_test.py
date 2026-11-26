#!/usr/bin/env python3
"""
Do thoi gian dap ung truy van bao cao nang khi phan tai doc (muc 4.3 / 5.4).
Cai thu vien:  pip install pymysql cryptography
Chuan bi:      tao file chi chua 1 cau SELECT (vd test\\q1.sql = truy van hoc bong Q1 cua Ngan).
Chay:
  python test\\read_split_test.py --password MAT_KHAU --query-file test\\q1.sql --clients 6 --rounds 2

Kich ban:
  baseline        : 1 client, 1 lan, tren tung node (thoi gian goc cua truy van)
  master_only     : N client chay dong thoi, tat ca vao Master
  slaves_only     : N client chia deu cho Slave1 va Slave2 (Master chi lo ghi)
  master+slaves   : N client chia deu cho ca 3 node
Ket qua co the dua thang vao bang muc 5.4.
"""
import argparse, statistics, threading, time
import pymysql


def connect(a, port):
    return pymysql.connect(host=a.host, port=port, user="root", password=a.password,
                           database=a.db, charset="utf8mb4", autocommit=True)


def run_clients(a, query, ports, clients, rounds):
    lat, errs = [], []

    def work(port):
        try:
            c = connect(a, port)
            cur = c.cursor()
            for _ in range(rounds):
                t = time.perf_counter()
                cur.execute(query)
                cur.fetchall()
                lat.append(time.perf_counter() - t)
            c.close()
        except Exception as e:
            errs.append(str(e)[:80])

    threads = [threading.Thread(target=work, args=(ports[i % len(ports)],)) for i in range(clients)]
    t0 = time.perf_counter()
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    wall = time.perf_counter() - t0
    return lat, errs, wall


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--password", required=True)
    p.add_argument("--db", default="uet_studentdb")
    p.add_argument("--master-port", type=int, default=3306)
    p.add_argument("--slave1-port", type=int, default=3307)
    p.add_argument("--slave2-port", type=int, default=3308)
    p.add_argument("--query-file", required=True)
    p.add_argument("--clients", type=int, default=6)
    p.add_argument("--rounds", type=int, default=2)
    a = p.parse_args()

    query = open(a.query_file, encoding="utf-8").read().strip().rstrip(";")
    m, s1, s2 = a.master_port, a.slave1_port, a.slave2_port

    print("== BASELINE (1 client, 1 lan) ==")
    for name, port in (("Master", m), ("Slave1", s1), ("Slave2", s2)):
        lat, errs, _ = run_clients(a, query, [port], 1, 1)
        print(f"{name:7s}: {lat[0]:.2f}s" if lat else f"{name}: LOI {errs}")

    print(f"\n== PHAN TAI ({a.clients} client x {a.rounds} lan) ==")
    print(f"{'Kich ban':15s} {'so truy van':>11s} {'tong TG (s)':>12s} {'TB (s)':>8s} {'p95 (s)':>8s} {'QPS':>6s}")
    for name, ports in (("master_only", [m]), ("slaves_only", [s1, s2]), ("master+slaves", [m, s1, s2])):
        lat, errs, wall = run_clients(a, query, ports, a.clients, a.rounds)
        if lat:
            srt = sorted(lat)
            p95 = srt[max(int(len(srt) * 0.95) - 1, 0)]
            print(f"{name:15s} {len(lat):11d} {wall:12.2f} {statistics.mean(lat):8.2f} {p95:8.2f} {len(lat)/wall:6.2f}")
        if errs:
            print("  loi:", errs[:2])


if __name__ == "__main__":
    main()
