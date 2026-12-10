-- Контрольний експеримент: навмисно встановлюємо недосяжний min_cf.
-- Повна транзакція відкочується, тому коректні очікування не змінюються.
BEGIN;
UPDATE kb.test_expect SET min_cf=0.90
WHERE case_id='W-T2' AND conclusion='urgent_pickup';
SELECT * FROM kb.run_tests('waste') WHERE NOT passed;
ROLLBACK;
