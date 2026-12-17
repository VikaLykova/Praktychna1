-- ПР8, варіант 4. Детерміновані сценарії 01–04.12.2025.
-- Підтримуються лише правдоподібні значення fill_pct 0–100;
-- несправність датчика моделюється різким стрибком усередині цього діапазону.
-- Зерно випадкових чисел не потрібне: random() не використовується.
DELETE FROM airq.fill_reading
WHERE measured_at >= timestamptz '2025-12-01 00:00+02'
  AND measured_at < timestamptz '2025-12-05 00:00+02';

WITH src AS (
 SELECT b.bin_id, b.bin_code, b.height_cm, g.ts,
        (g.ts AT TIME ZONE 'Europe/Kyiv')::date AS day,
        EXTRACT(HOUR FROM g.ts AT TIME ZONE 'Europe/Kyiv')::int AS hr
 FROM airq.bin b
 CROSS JOIN generate_series(timestamptz '2025-12-01 00:00+02',
                            timestamptz '2025-12-04 23:00+02',
                            INTERVAL '1 hour') AS g(ts)
 WHERE b.is_active
),
scenario AS (
 SELECT s.*,
        CASE
          -- Переповнення, яке не зникає протягом 14 год 04.12.
          WHEN bin_code = 'BIN-03' AND day = date '2025-12-04' AND hr >= 10 THEN 96.0
          -- Зросла швидкість наповнення, але без довгого перебування понад 90 %.
          WHEN bin_code = 'BIN-02' AND day IN (date '2025-12-02',date '2025-12-04') AND hr = 10 THEN 80.0
          WHEN bin_code = 'BIN-02' AND day IN (date '2025-12-02',date '2025-12-04') AND hr >= 11 THEN 86.0
          -- Контейнер залишився майже повним: ознак спорожнення немає.
          WHEN bin_code = 'BIN-05' AND day IN (date '2025-12-03',date '2025-12-04') THEN 94.0
          -- Фізично підозрілий стрибок із наступним зависанням на 99 % (6 год).
          WHEN bin_code = 'BIN-04' AND day = date '2025-12-04' AND hr = 9 THEN 12.0
          WHEN bin_code = 'BIN-04' AND day = date '2025-12-04' AND hr BETWEEN 10 AND 15 THEN 99.0
          -- Окремий тест зависання без стрибка: 99 % усі 24 години.
          WHEN bin_code = 'BIN-07' AND day = date '2025-12-04' THEN 99.0
          -- Базовий добовий цикл: нічне спорожнення, потім накопичення.
          ELSE 16.0 + hr * 2.9 + (bin_id % 3) * 0.4
        END::numeric AS pct
 FROM src s
 WHERE NOT (bin_code = 'BIN-06' AND day IN (date '2025-12-03',date '2025-12-04') AND hr >= 8)
)
INSERT INTO airq.fill_reading (bin_id,measured_at,distance_cm,fill_pct)
SELECT bin_id,ts,
       round((height_cm * (100-pct)/100.0)::numeric,1),
       round(pct,2)
FROM scenario;
ANALYZE airq.fill_reading;
SELECT (SELECT count(*) FROM airq.fill_reading WHERE measured_at >= timestamptz '2025-12-01 00:00+02') AS scenario_rows;
