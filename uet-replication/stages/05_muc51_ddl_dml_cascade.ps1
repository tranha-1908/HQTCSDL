Write-Stage 'GIAI DOAN 5 - MUC 5.1: DONG BO DDL / DML / CASCADE DELETE'
M -e @'
USE uet_studentdb;
DROP TABLE IF EXISTS t_con, t_cha, t_log;
CREATE TABLE t_cha (id INT PRIMARY KEY, ten VARCHAR(50)) ENGINE=InnoDB;
CREATE TABLE t_con (id INT PRIMARY KEY, id_cha INT,
CONSTRAINT fk_t_con_cha FOREIGN KEY (id_cha) REFERENCES t_cha(id) ON DELETE CASCADE) ENGINE=InnoDB;
CREATE TABLE t_log (msg VARCHAR(100), thoi_diem DATETIME DEFAULT CURRENT_TIMESTAMP) ENGINE=InnoDB;
CREATE TRIGGER trg_t_con_ad AFTER DELETE ON t_con
FOR EACH ROW INSERT INTO t_log(msg) VALUES (CONCAT('trigger xoa con ', OLD.id));
'@
M -e "ALTER TABLE uet_studentdb.t_cha ADD COLUMN ghi_chu VARCHAR(50) NULL;"
WaitSync 120
All3 "SHOW TABLES FROM uet_studentdb LIKE 't\_%'; SELECT TRIGGER_NAME, EVENT_OBJECT_TABLE, ACTION_TIMING, EVENT_MANIPULATION FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='uet_studentdb' AND TRIGGER_NAME='trg_t_con_ad'; SELECT CONSTRAINT_NAME, DELETE_RULE FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE CONSTRAINT_SCHEMA='uet_studentdb' AND TABLE_NAME='t_con'; DESCRIBE uet_studentdb.t_cha;"
Snap '5.1-a DDL' 'Chup ket qua 3 node: co 3 bang t_cha/t_con/t_log, trigger trg_t_con_ad, DELETE_RULE=CASCADE, cot ghi_chu (ALTER) o ca 3 node.'

M -e @'
USE uet_studentdb;
INSERT INTO t_cha(id, ten) VALUES (1,'Cha A'),(2,'Cha B');
INSERT INTO t_con(id, id_cha) VALUES (10,1),(11,1),(12,2);
UPDATE t_cha SET ten='Cha A (da sua)' WHERE id=1;
'@
WaitSync 120
All3 "USE uet_studentdb; SELECT * FROM t_cha; SELECT * FROM t_con; SELECT COUNT(*) AS so_dong_log FROM t_log;"
Snap '5.1-b DML' 'Chup: t_cha co 2 dong (dong 1 da sua), t_con 3 dong, t_log 0 dong, giong nhau o 3 node.'

M -e "USE uet_studentdb; DELETE FROM t_con WHERE id=12;"
WaitSync 120
All3 "USE uet_studentdb; SELECT * FROM t_con; SELECT * FROM t_log;"
Snap '5.1-c xoa truc tiep' 'Chup: t_con con 10,11; t_log co DUNG 1 dong "trigger xoa con 12" o ca 3 node (trigger chay).'

M -e "USE uet_studentdb; DELETE FROM t_cha WHERE id=1;"
WaitSync 120
All3 "USE uet_studentdb; SELECT * FROM t_cha; SELECT * FROM t_con; SELECT * FROM t_log;"
Snap '5.1-d xoa cascade' 'Chup: t_cha con dong 2; t_con RONG (da xoa day chuyen); t_log VAN CHI 1 dong (trigger KHONG chay khi xoa cascade). Ca 3 node giong nhau.'

M -e "USE uet_studentdb; DROP TABLE t_con, t_cha, t_log;"
WaitSync 120
All3 "SHOW TABLES FROM uet_studentdb LIKE 't\_%';"
Write-Host '(3 node deu rong = DROP cung dong bo)' -ForegroundColor Green
