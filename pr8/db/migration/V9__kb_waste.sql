-- ПР8, варіант 4. Продукційна база знань для контейнерів відходів.
-- Працює з реальною структурою ПР7: airq.bin та airq.fill_reading.
-- Доба визначається за Europe/Kyiv, пропуски не зникають завдяки календарю.
CREATE VIEW kb.v_facts_waste AS
WITH h AS (
  SELECT b.bin_id, b.bin_code AS obj, b.capacity_l, r.measured_at,
         (r.measured_at AT TIME ZONE 'Europe/Kyiv')::date AS day,
         r.fill_pct,
         lag(r.fill_pct) OVER (PARTITION BY b.bin_id ORDER BY r.measured_at) AS prev_fill
  FROM airq.fill_reading r JOIN airq.bin b ON b.bin_id = r.bin_id
),
cal AS (
  SELECT b.bin_code AS obj, b.capacity_l, d::date AS day
  FROM airq.bin b
  CROSS JOIN generate_series((SELECT min(day) FROM h),
                             (SELECT max(day) FROM h), INTERVAL '1 day') AS d
  WHERE b.is_active
),
daily AS (
  SELECT c.day, c.obj, c.capacity_l,
         count(h.measured_at)::numeric / 24.0 AS completeness,
         max(h.fill_pct) AS f_max,
         count(*) FILTER (WHERE h.fill_pct > 90)::numeric AS hours_over_90,
         max(CASE WHEN h.fill_pct - h.prev_fill BETWEEN 0 AND 60
                  THEN h.fill_pct - h.prev_fill ELSE 0 END) AS fill_rate,
         max(greatest(h.fill_pct - h.prev_fill, 0)) AS max_jump,
         max(CASE WHEN h.prev_fill - h.fill_pct > 50 THEN 1 ELSE 0 END)::numeric AS collected,
         (array_agg(h.fill_pct ORDER BY h.measured_at DESC)
           FILTER (WHERE h.measured_at IS NOT NULL))[1] AS last_fill
  FROM cal c LEFT JOIN h ON h.obj = c.obj AND h.day = c.day
  GROUP BY c.day, c.obj, c.capacity_l
),
feat AS (
  SELECT d.*,
         (100.0 - d.last_fill) / NULLIF(d.fill_rate, 0) AS t100_end,
         d.capacity_l * d.f_max / 100.0 AS capacity_fill_l
  FROM daily d
)
SELECT f.day, f.obj, v.attr, round(v.value::numeric, 3) AS value
FROM feat f
CROSS JOIN LATERAL (VALUES
 ('completeness',f.completeness),
 ('f_max',f.f_max),
 ('hours_over_90',f.hours_over_90),
 ('fill_rate',f.fill_rate),
 ('t100_end',f.t100_end),
 ('collected',f.collected),
 ('max_jump',f.max_jump),
 ('capacity_fill_l',f.capacity_fill_l)
) AS v(attr,value);

INSERT INTO kb.domain (domain,title,facts_view) VALUES
 ('waste','Діагностика наповнення контейнерів відходів','kb.v_facts_waste');

INSERT INTO kb.attribute (domain,attr,kind,unit,description) VALUES
 ('waste','completeness','measured','частка','Частка наявних погодинних вимірювань'),
 ('waste','f_max','measured','%','Найбільший відсоток заповнення за добу'),
 ('waste','hours_over_90','measured','год','Кількість годин із заповненням понад 90 %'),
 ('waste','fill_rate','measured','в.п./год','Максимальне правдоподібне зростання заповнення за годину (0–60 в.п.)'),
 ('waste','t100_end','measured','год','Оцінка часу до повного заповнення від останнього виміру'),
 ('waste','collected','measured','0/1','За добу було падіння заповнення більш ніж на 50 відсоткових пунктів'),
 ('waste','max_jump','measured','в.п.','Максимальний додатний стрибок показу за годину'),
 ('waste','capacity_fill_l','measured','л','Найбільший оцінений обсяг відходів із урахуванням місткості контейнера'),
 ('waste','data_ok','derived',NULL,'Достатньо повна добова історія вимірювань'),
 ('waste','data_gap','derived',NULL,'Недостатня кількість вимірювань за добу'),
 ('waste','overflow','derived',NULL,'Заповнення понад 90 % тривало чотири чи більше годин'),
 ('waste','fast_filling','derived',NULL,'Швидке, але фізично правдоподібне зростання заповнення'),
 ('waste','missed_collection','derived',NULL,'Високе заповнення без ознак вивезення протягом доби'),
 ('waste','urgent_pickup','action',NULL,'Невідкладно відправити сміттєвоз'),
 ('waste','add_to_route','action',NULL,'Додати контейнер до маршруту наступного дня'),
 ('waste','change_schedule','action',NULL,'Переглянути періодичність вивезення'),
 ('waste','maintenance_ticket','action',NULL,'Перевірити датчик, зв’язок або живлення');

-- Пороги 75 % / 90 % / 4 год / 25 в.п. / 65 в.п. — навчальні
-- припущення диспетчерської моделі, які потрібно перевіряти на даних.
-- CF = 1 лише для формальних визначень повноти; для евристик CF < 1.
INSERT INTO kb.rule (rule_id,domain,conclusion,cf,priority,explanation,source) VALUES
 ('W01','waste','data_ok',1.00,10,'Є щонайменше 18 із 24 погодинних показань','Навчальний критерій повноти даних 75 %'),
 ('W02','waste','data_gap',1.00,10,'Є менше 18 із 24 погодинних показань','Навчальний критерій повноти даних 75 %'),
 ('W03','waste','overflow',0.90,5,'Заповнення понад 90 % тривало більш як три години','Модельний поріг диспетчерської; варіант № 4'),
 ('W04','waste','fast_filling',0.80,5,'Зафіксовано швидке зростання без аномального стрибка датчика','Експертне припущення; поріг 25 в.п./год'),
 ('W05','waste','missed_collection',0.85,5,'Контейнер переповнений і не зафіксовано істотного зменшення наповнення','Експертна оцінка відсутності спорожнення'),
 ('W06','waste','urgent_pickup',0.90,1,'Тривале переповнення за достатніх даних вимагає термінового вивезення','Навчальна процедура диспетчеризації'),
 ('W07','waste','add_to_route',0.85,1,'Тривало переповнений контейнер включають у маршрут','Навчальна процедура диспетчеризації'),
 ('W08','waste','add_to_route',0.80,1,'Швидко заповнюваний майже повний контейнер включають у маршрут','Навчальна процедура диспетчеризації'),
 ('W09','waste','change_schedule',0.75,1,'Швидке заповнення потребує перегляду графіка','Навчальна процедура диспетчеризації'),
 ('W10','waste','add_to_route',0.75,1,'Після ймовірно пропущеного вивезення потрібна зупинка за маршрутом','Навчальна процедура диспетчеризації'),
 ('W11','waste','maintenance_ticket',0.90,1,'Додатний стрибок показу понад 65 в.п. вимагає перевірки датчика','Евристична межа фізично підозрілого стрибка'),
 ('W12','waste','maintenance_ticket',0.65,1,'За пропуску вимірювань потрібна перевірка живлення або зв’язку','Навчальна процедура сервісної служби');

INSERT INTO kb.rule_condition (rule_id,attr,op,value) VALUES
 ('W01','completeness','>=',0.75),
 ('W02','completeness','<',0.75),
 ('W03','hours_over_90','>',3),('W03','f_max','>',90),
 ('W04','fill_rate','>',25),('W04','max_jump','<',65),
 ('W05','f_max','>',90),('W05','collected','<',0.5),
 ('W06','overflow','is',NULL),('W06','data_ok','is',NULL),
 ('W07','overflow','is',NULL),('W07','data_ok','is',NULL),
 ('W08','fast_filling','is',NULL),('W08','data_ok','is',NULL),('W08','f_max','>=',85),
 ('W09','fast_filling','is',NULL),('W09','data_ok','is',NULL),
 ('W10','missed_collection','is',NULL),('W10','data_ok','is',NULL),
 ('W11','max_jump','>',65),
 ('W12','data_gap','is',NULL);

-- 6 еталонних випадків: нормальний, переповнений, швидкий,
-- пропущене вивезення, стрибок датчика, збій зв’язку.
INSERT INTO kb.test_case (case_id,domain,title) VALUES
 ('W-T1','waste','Справний контейнер, графік витримано'),
 ('W-T2','waste','Переповнення понад три години'),
 ('W-T3','waste','Швидке заповнення напередодні вивезення'),
 ('W-T4','waste','Ймовірно пропущене вивезення'),
 ('W-T5','waste','Аномальний стрибок датчика'),
 ('W-T6','waste','Недостатньо вимірювань за добу');

INSERT INTO kb.test_fact (case_id,attr,value)
SELECT x.case_id, v.attr, v.value FROM (
 VALUES
 ('W-T1',1.0,85,0,3,5,1,4,935),
 ('W-T2',1.0,96,8,4,1,1,5,1056),
 ('W-T3',1.0,88,0,34,0.35,1,34,968),
 ('W-T4',1.0,96,24,2,2,0,3,1056),
 ('W-T5',1.0,99,1,4,0.25,1,84,1089),
 ('W-T6',0.333,80,0,3,6,1,4,880)
 ) AS x(case_id,completeness,f_max,hours_over_90,fill_rate,t100_end,collected,max_jump,capacity_fill_l)
CROSS JOIN LATERAL (VALUES
 ('completeness',x.completeness),('f_max',x.f_max),('hours_over_90',x.hours_over_90),
 ('fill_rate',x.fill_rate),('t100_end',x.t100_end),('collected',x.collected),
 ('max_jump',x.max_jump),('capacity_fill_l',x.capacity_fill_l)
) AS v(attr,value);

INSERT INTO kb.test_expect (case_id,conclusion,expected,min_cf) VALUES
 ('W-T1','urgent_pickup',false,0),('W-T1','add_to_route',false,0),
 ('W-T1','maintenance_ticket',false,0),('W-T1','change_schedule',false,0),
 ('W-T2','urgent_pickup',true,0.80),('W-T2','add_to_route',true,0.70),
 ('W-T2','maintenance_ticket',false,0),
 ('W-T3','add_to_route',true,0.60),('W-T3','change_schedule',true,0.55),
 ('W-T3','urgent_pickup',false,0),('W-T3','maintenance_ticket',false,0),
 ('W-T4','missed_collection',true,0.80),('W-T4','urgent_pickup',true,0.80),
 ('W-T4','add_to_route',true,0.80),
 ('W-T5','maintenance_ticket',true,0.85),('W-T5','add_to_route',false,0),
 ('W-T5','urgent_pickup',false,0),
 ('W-T6','maintenance_ticket',true,0.60),('W-T6','data_gap',true,1.0),
 ('W-T6','urgent_pickup',false,0),('W-T6','add_to_route',false,0);
