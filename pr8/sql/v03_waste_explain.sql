-- Відновлення робочої пам’яті й пояснення термінового вивезення BIN-03.
SELECT * FROM kb.infer('waste',date '2025-12-01',date '2025-12-04');
SELECT * FROM kb.explain('waste',date '2025-12-04','BIN-03','urgent_pickup');
SELECT attr,value,cf,derived FROM kb.fact
WHERE domain='waste' AND day=date '2025-12-04' AND obj='BIN-03'
ORDER BY derived,attr;
