-- Добові ознаки контейнерів за 04.12.2025.
SET client_encoding='UTF8';
SELECT obj, day,
 max(value) FILTER (WHERE attr='completeness') AS completeness,
 max(value) FILTER (WHERE attr='f_max') AS f_max,
 max(value) FILTER (WHERE attr='hours_over_90') AS hours_over_90,
 max(value) FILTER (WHERE attr='fill_rate') AS fill_rate,
 max(value) FILTER (WHERE attr='t100_end') AS t100_end,
 max(value) FILTER (WHERE attr='collected') AS collected,
 max(value) FILTER (WHERE attr='max_jump') AS max_jump,
 max(value) FILTER (WHERE attr='capacity_fill_l') AS capacity_fill_l
FROM kb.v_facts_waste
WHERE day=date '2025-12-04'
GROUP BY obj,day ORDER BY obj;
