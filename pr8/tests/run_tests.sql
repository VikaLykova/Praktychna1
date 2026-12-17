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

-- Регресійна перевірка: фіксуємо помилковий кеш fill_pct у всіх вимірах BIN-04.
-- Якби view читало кеш, f_max впав би до нуля. Дані відкотимо ROLLBACK.
BEGIN;
DO $$
DECLARE f0 numeric; f1 numeric; n_updated integer;
BEGIN
 SELECT max(value) INTO f0 FROM kb.v_facts_waste
 WHERE obj='BIN-04' AND day='2025-12-04' AND attr='f_max';
 UPDATE airq.fill_reading r SET fill_pct=0
 FROM airq.bin b
 WHERE r.bin_id=b.bin_id AND b.bin_code='BIN-04'
   AND (r.measured_at AT TIME ZONE 'Europe/Kyiv')::date='2025-12-04';
 GET DIAGNOSTICS n_updated = ROW_COUNT;
 IF n_updated<20 THEN RAISE EXCEPTION 'Недостатньо сценарних показань BIN-04: %',n_updated; END IF;
 SELECT max(value) INTO f1 FROM kb.v_facts_waste
 WHERE obj='BIN-04' AND day='2025-12-04' AND attr='f_max';
 IF f0 IS NULL OR f0 IS DISTINCT FROM f1 THEN
  RAISE EXCEPTION 'f_max залежить від кешованого fill_pct: % / %',f0,f1;
 END IF;
 RAISE NOTICE 'OK: fill_pct навмисно обнулено у % записах; f_max з distance_cm незмінний (%)',
               n_updated,f1;
END $$;
ROLLBACK;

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
 IF EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
            AND obj='BIN-04' AND attr IN ('urgent_pickup','change_schedule') AND derived) THEN
   RAISE EXCEPTION 'Завислий датчик BIN-04 не повинен створювати логістичні дії';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
            AND obj='BIN-07' AND attr='maintenance_ticket' AND derived) THEN
   RAISE EXCEPTION 'Зависання 99 %% без стрибка (BIN-07) не створило сервісної заявки';
 END IF;
 IF EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
            AND obj='BIN-07' AND attr IN ('urgent_pickup','add_to_route','change_schedule') AND derived) THEN
   RAISE EXCEPTION 'BIN-07: за зависання 99 %% заборонені логістичні дії';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.v_facts_waste
            WHERE day='2025-12-04' AND obj='BIN-07'
              AND attr='max_jump' AND value<=65) THEN
   RAISE EXCEPTION 'BIN-07 має перевіряти зависання без значного стрибка';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
            AND obj='BIN-04' AND attr='sensor_ok' AND value=0 AND NOT derived) THEN
   RAISE EXCEPTION 'Не позначено ненадійний датчик BIN-04';
 END IF;
 IF EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-02'
            AND obj='BIN-02' AND attr='change_schedule' AND derived) THEN
   RAISE EXCEPTION 'Один день швидкого заповнення не може змінювати графік BIN-02';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM kb.fact WHERE domain='waste' AND day='2025-12-04'
            AND obj='BIN-02' AND attr='change_schedule' AND derived) THEN
   RAISE EXCEPTION 'Повторне швидке заповнення не змінило графік BIN-02';
 END IF;
 RAISE NOTICE 'Інтеграційні перевірки пройдено: маршрут 3/12, надійність датчика, повторюваність';
END $$;
