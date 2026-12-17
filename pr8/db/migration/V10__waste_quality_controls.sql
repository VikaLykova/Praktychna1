-- V10__waste_quality_controls.sql. Виправлення за зауваженнями викладача.
-- Повторно застосовується лише через систему версій migrate_kb*.sql.
-- Збережені факти ПР7, раніше застосовану V9 та ядро kb НЕ змінюємо.

-- Замість кешованого fill_pct обчислюємо % із відстані та висоти контейнера.
-- Доба і 7-денне вікно визначаються за Europe/Kyiv.
-- t100_end та capacity_fill_l вилучені: у правилах вони не використовувалися.
DROP VIEW kb.v_facts_waste;
CREATE VIEW kb.v_facts_waste AS
WITH readings AS (
  SELECT b.bin_id, b.bin_code AS obj, b.capacity_l, r.measured_at,
         (r.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
         round(greatest(0::numeric,least(100::numeric,
               100.0 * (b.height_cm - r.distance_cm) / nullif(b.height_cm,0))),3) AS pct
  FROM airq.fill_reading r
  JOIN airq.bin b ON b.bin_id=r.bin_id
  WHERE b.height_cm > 0 AND r.distance_cm IS NOT NULL
),
h AS (
  SELECT x.*,
         lag(x.pct) OVER (PARTITION BY x.bin_id ORDER BY x.measured_at) AS prev_pct,
         lag(x.measured_at) OVER (PARTITION BY x.bin_id ORDER BY x.measured_at) AS prev_ts
  FROM readings x
),
steps AS (
  SELECT h.*,
    -- Новий сегмент, коли показник не є продовженням зависання ~99%.
    CASE WHEN pct >= 98 AND prev_pct >= 98 AND abs(pct-prev_pct) <= 0.15
             AND measured_at-prev_ts BETWEEN interval '50 minutes' AND interval '70 minutes'
         THEN 0 ELSE 1 END AS start_segment
  FROM h
),
segments AS (
  SELECT s.*,
         sum(s.start_segment) OVER
           (PARTITION BY s.bin_id ORDER BY s.measured_at ROWS UNBOUNDED PRECEDING) AS segment_id
  FROM steps s
),
plateaus AS (
  SELECT obj,day,max(n) AS high_flat_hours
  FROM (SELECT obj,day,segment_id,count(*) AS n
        FROM segments WHERE pct>=98 GROUP BY obj,day,segment_id) q
  GROUP BY obj,day
),
cal AS (
  SELECT b.bin_code AS obj, b.capacity_l, d::date AS day
  FROM airq.bin b
  CROSS JOIN generate_series((SELECT min(day) FROM readings),
                             (SELECT max(day) FROM readings), interval '1 day') AS d
  WHERE b.is_active
),
daily AS (
 SELECT c.day,c.obj,
        count(s.measured_at)::numeric / 24.0 AS completeness,
        max(s.pct) AS f_max,
        count(s.measured_at) FILTER (WHERE s.pct>90)::numeric AS hours_over_90,
        max(CASE WHEN s.measured_at-s.prev_ts <= interval '2 hours'
                     AND s.pct-s.prev_pct BETWEEN 0 AND 60
                 THEN s.pct-s.prev_pct ELSE 0 END) AS fill_rate,
        max(CASE WHEN s.measured_at-s.prev_ts <= interval '2 hours'
                 THEN greatest(s.pct-s.prev_pct,0) ELSE 0 END) AS max_jump,
        max(CASE WHEN s.measured_at-s.prev_ts <= interval '2 hours'
                     AND s.prev_pct-s.pct > 50 THEN 1 ELSE 0 END)::numeric AS collected,
        coalesce(max(p.high_flat_hours),0) AS high_flat_hours
 FROM cal c
 LEFT JOIN segments s ON s.obj=c.obj AND s.day=c.day
 LEFT JOIN plateaus p ON p.obj=c.obj AND p.day=c.day
 GROUP BY c.day,c.obj
),
quality AS (
  SELECT d.*,
         CASE WHEN coalesce(d.max_jump,0)>65 OR d.high_flat_hours>=4
              THEN 0::numeric ELSE 1::numeric END AS sensor_ok
  FROM daily d
),
feat AS (
 SELECT q.*,
        count(*) FILTER (
           WHERE q.completeness>=0.75 AND q.sensor_ok=1
             AND q.fill_rate>25 AND q.f_max>=85) OVER
          (PARTITION BY q.obj ORDER BY q.day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)::numeric
          AS exceed_days_7
 FROM quality q
)
SELECT f.day,f.obj,v.attr,round(v.value::numeric,3) AS value
FROM feat f
CROSS JOIN LATERAL (VALUES
 ('completeness',f.completeness), ('f_max',f.f_max),
 ('hours_over_90',f.hours_over_90), ('fill_rate',f.fill_rate),
 ('collected',f.collected), ('max_jump',f.max_jump),
 ('sensor_ok',f.sensor_ok), ('exceed_days_7',f.exceed_days_7)
) AS v(attr,value);

-- Не зберігаємо ознаки, які ніяк не впливають на висновки.
DELETE FROM kb.test_fact WHERE attr IN ('t100_end','capacity_fill_l')
  AND case_id IN (SELECT case_id FROM kb.test_case WHERE domain='waste');
DELETE FROM kb.attribute WHERE domain='waste' AND attr IN ('t100_end','capacity_fill_l');
INSERT INTO kb.attribute(domain,attr,kind,unit,description) VALUES
 ('waste','sensor_ok','measured','0/1',
  '1 = немає аномального стрибка і тривалого зависання на 98–100 %; 0 = підозрілий датчик'),
 ('waste','exceed_days_7','measured','діб',
  'Кількість діб швидкого заповнення з достовірними даними за останні 7 календарних діб');

-- Вимірюваний sensor_ok = 0 блокуватиме рекомендації W06–W10.
-- W11 тепер описує також зависання сенсора на ~99 %, а не тільки стрибок.
UPDATE kb.rule SET explanation='Стрибок понад 65 в.п. або тривале зависання на 98–100 %: перевірити датчик',
                   source='Діагностика стрибків та стабільного аномально високого сигналу'
 WHERE rule_id='W11' AND domain='waste';
UPDATE kb.rule SET explanation='За повторюваного швидкого наповнення (не менше двох діб із семи) переглянути графік'
 WHERE rule_id='W09' AND domain='waste';
DELETE FROM kb.rule_condition WHERE rule_id='W11' AND attr='max_jump';
INSERT INTO kb.rule_condition(rule_id,attr,op,value) VALUES
 ('W11','sensor_ok','<',0.5),
 ('W06','sensor_ok','>=',0.5),
 ('W07','sensor_ok','>=',0.5),
 ('W08','sensor_ok','>=',0.5),
 ('W09','sensor_ok','>=',0.5),
 ('W10','sensor_ok','>=',0.5),
 ('W09','exceed_days_7','>=',2);

-- Еталонні факти: одноденний випадок не змінює графік.
INSERT INTO kb.test_fact(case_id,attr,value)
SELECT c.case_id,v.attr,v.value
FROM kb.test_case c
CROSS JOIN LATERAL (VALUES
 ('sensor_ok', CASE WHEN c.case_id='W-T5' THEN 0::numeric ELSE 1::numeric END),
 ('exceed_days_7',CASE WHEN c.case_id='W-T3' THEN 1::numeric ELSE 0::numeric END)
) v(attr,value)
WHERE c.domain='waste';
UPDATE kb.test_expect SET expected=false,min_cf=0
WHERE case_id='W-T3' AND conclusion='change_schedule';

-- Повторюваний швидкий приріст: графік змінюється тільки при >= 2 добах із 7.
INSERT INTO kb.test_case(case_id,domain,title) VALUES
 ('W-T7','waste','Повторюване швидке заповнення щонайменше двічі за тиждень'),
 ('W-T8','waste','Датчик завис на 99 % протягом кількох годин');
INSERT INTO kb.test_fact(case_id,attr,value) VALUES
 ('W-T7','completeness',1),('W-T7','f_max',88),('W-T7','hours_over_90',0),
 ('W-T7','fill_rate',34),('W-T7','collected',1),('W-T7','max_jump',34),
 ('W-T7','sensor_ok',1),('W-T7','exceed_days_7',3),
 ('W-T8','completeness',1),('W-T8','f_max',99),('W-T8','hours_over_90',12),
 ('W-T8','fill_rate',1),('W-T8','collected',0),('W-T8','max_jump',0),
 ('W-T8','sensor_ok',0),('W-T8','exceed_days_7',0);
INSERT INTO kb.test_expect(case_id,conclusion,expected,min_cf) VALUES
 ('W-T7','fast_filling',true,0.80),
 ('W-T7','add_to_route',true,0.60),
 ('W-T7','change_schedule',true,0.55),
 ('W-T7','maintenance_ticket',false,0),
 ('W-T8','maintenance_ticket',true,0.85),
 ('W-T8','urgent_pickup',false,0),
 ('W-T8','add_to_route',false,0),
 ('W-T8','change_schedule',false,0);
