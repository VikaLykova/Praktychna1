-- run_tests.sql — автоматична перевірка бази знань (локально і в GitHub Actions).
-- Для КОЖНОГО зареєстрованого домену: еталонні випадки + перевірка цілісності правил.
-- Якщо хоча б одна перевірка не пройшла — помилка, і конвеєр стає червоним.
\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET search_path = airq, public;

SELECT d.domain, t.case_id, t.conclusion, t.expected, t.actual_cf,
       CASE WHEN t.passed THEN 'OK' ELSE 'FAIL' END AS result
FROM kb.domain d CROSS JOIN LATERAL kb.run_tests(d.domain) t
ORDER BY d.domain, t.case_id, t.conclusion;

SELECT d.domain, c.* FROM kb.domain d CROSS JOIN LATERAL kb.check_rules(d.domain) c;

DO $$
DECLARE n_fail integer; n_prob integer; n_rules integer;
BEGIN
  SELECT count(*) INTO n_fail FROM kb.domain d CROSS JOIN LATERAL kb.run_tests(d.domain) t WHERE NOT t.passed;
  SELECT count(*) INTO n_prob FROM kb.domain d CROSS JOIN LATERAL kb.check_rules(d.domain) c;
  IF n_fail > 0 THEN RAISE EXCEPTION 'Не пройдено перевірок еталонних випадків: %', n_fail; END IF;
  IF n_prob > 0 THEN RAISE EXCEPTION 'Проблем у базі правил: %', n_prob; END IF;
  -- вимога ПР8 до власного домену: 8–12 правил і щонайменше 4 еталонні випадки
  FOR n_rules IN SELECT count(*) FROM kb.rule r WHERE r.domain <> 'air' GROUP BY r.domain LOOP
    IF n_rules NOT BETWEEN 8 AND 12 THEN
      RAISE EXCEPTION 'У домені варіанта має бути 8–12 правил, зараз %', n_rules;
    END IF;
  END LOOP;
  RAISE NOTICE 'Усі перевірки бази знань пройдено';
END $$;

-- Повна інтеграційна перевірка: виміри -> добові ознаки -> висновки -> маршрут.
SELECT * FROM kb.infer('waste',date '2025-12-01',date '2025-12-04');
DO $$
DECLARE n_route integer; n_gap integer; n_sensor integer;
BEGIN
 SELECT count(*) INTO n_route FROM kb.fact
 WHERE domain='waste' AND day='2025-12-04' AND attr='add_to_route' AND derived;
 IF n_route <> 3 THEN
   RAISE EXCEPTION 'Сценарій 04.12: очікувано 3 контейнери у маршруті, отримано %',n_route;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
                 AND obj='BIN-03' AND attr='urgent_pickup' AND derived) THEN
   RAISE EXCEPTION 'Не знайдено термінове вивезення BIN-03';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
                 AND obj='BIN-05' AND attr='missed_collection' AND derived) THEN
   RAISE EXCEPTION 'Не виявлено пропущене вивезення BIN-05';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
                 AND obj='BIN-04' AND attr='maintenance_ticket' AND derived) THEN
   RAISE EXCEPTION 'Не виявлено аномалію датчика BIN-04';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
                 AND obj='BIN-06' AND attr='data_gap' AND derived) THEN
   RAISE EXCEPTION 'Не виявлено втрату даних BIN-06';
 END IF;
 IF EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
                 AND obj IN ('BIN-04','BIN-06') AND attr='add_to_route' AND derived) THEN
   RAISE EXCEPTION 'Помилкова рекомендація маршруту за ненадійними даними';
 END IF;
 RAISE NOTICE 'Інтеграційні перевірки сценаріїв пройдено: маршрут 3/12';
END $$;
