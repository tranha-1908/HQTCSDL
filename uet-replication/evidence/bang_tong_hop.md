## Bang 1 - Replication lag (trung binh cac lan do)

| Kich ban | So lan | TG ghi Master (s) | TPS | Do tre GD TB (ms) | p95 (ms) | Lag max (s) | Lag TB (s) | Bat kip (s) | Slave tieu hoa (GD/s) | Loi |
|---|---|---|---|---|---|---|---|---|---|---|
| Insert 1.000 | 3 | 2.60 | 381.67 | 58.00 | 132.13 | 2.00 | 0.78 | 2.04 | 489.80 | 0 |
| Insert 3.000 | 3 | 3.97 | 752.67 | 42.43 | 98.37 | 8.50 | 3.80 | 8.24 | 363.86 | 0 |
| Insert 5.000 | 3 | 5.23 | 954.67 | 39.00 | 73.80 | 13.67 | 6.40 | 13.67 | 365.63 | 0 |
| Update 3.000 | 3 | 4.33 | 695.00 | 46.60 | 107.43 | 8.50 | 3.89 | 8.57 | 350.19 | 0 |

## Bang 2 - Read Scale-Out (trung binh cac lan do)

| Truy van | Client | Kich ban | So lan | So truy van | Tong TG (s) | TB (s) | p95 (s) | QPS |
|---|---|---|---|---|---|---|---|---|
| Q1 | 6 | Master + Slave | 3 | 12 | 15.74 | 7.61 | 8.02 | 0.77 |
| Q1 | 6 | Chỉ Master | 3 | 12 | 16.57 | 8.05 | 8.23 | 0.72 |
| Q1 | 6 | Chỉ 2 Slave | 3 | 12 | 15.59 | 7.61 | 7.95 | 0.77 |
| Q1 | 32 | Master + Slave | 3 | 64 | 57.12 | 26.38 | 31.15 | 1.12 |
| Q1 | 32 | Chỉ Master | 3 | 64 | 56.91 | 26.49 | 31.10 | 1.13 |
| Q1 | 32 | Chỉ 2 Slave | 3 | 64 | 57.90 | 26.76 | 30.94 | 1.11 |
| Q2 | 6 | Master + Slave | 3 | 12 | 11.97 | 5.80 | 5.93 | 1.00 |
| Q2 | 6 | Chỉ Master | 3 | 12 | 13.11 | 6.37 | 6.52 | 0.92 |
| Q2 | 6 | Chỉ 2 Slave | 3 | 12 | 12.35 | 6.00 | 6.18 | 0.97 |
| Q2 | 32 | Master + Slave | 3 | 64 | 43.24 | 19.40 | 23.76 | 1.48 |
| Q2 | 32 | Chỉ Master | 3 | 64 | 45.01 | 20.76 | 24.07 | 1.43 |
| Q2 | 32 | Chỉ 2 Slave | 3 | 64 | 44.17 | 20.39 | 23.35 | 1.45 |

## Bang 3 - Baseline 1 client

| Truy van | Client | Node | Baseline TB (s) | So lan |
|---|---|---|---|---|
| Q1 | 6 | Master | 6.31 | 3 |
| Q1 | 6 | Slave1 | 6.04 | 3 |
| Q1 | 6 | Slave2 | 6.10 | 3 |
| Q1 | 32 | Master | 6.72 | 3 |
| Q1 | 32 | Slave1 | 6.37 | 3 |
| Q1 | 32 | Slave2 | 6.59 | 3 |
| Q2 | 6 | Master | 4.74 | 3 |
| Q2 | 6 | Slave1 | 4.63 | 3 |
| Q2 | 6 | Slave2 | 4.55 | 3 |
| Q2 | 32 | Master | 4.49 | 3 |
| Q2 | 32 | Slave1 | 4.42 | 3 |
| Q2 | 32 | Slave2 | 4.44 | 3 |
