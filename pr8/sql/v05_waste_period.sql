-- Всі історичні дані ПР7 + сценарії. Виконання самодостатнє.
SELECT * FROM kb.infer('waste',date '2025-11-01',date '2025-12-04');
SELECT f.obj,
 count(*) FILTER (WHERE f.attr='urgent_pickup') AS urgent_days,
 count(*) FILTER (WHERE f.attr='add_to_route') AS route_days,
 count(*) FILTER (WHERE f.attr='change_schedule') AS schedule_days,
 count(*) FILTER (WHERE f.attr='maintenance_ticket') AS maintenance_days
FROM kb.fact f WHERE f.domain='waste' AND f.derived
GROUP BY f.obj ORDER BY f.obj;

-- Завтра = 05.12.2025; рішення за результатами останньої сценарної доби.
WITH route AS (
 SELECT b.bin_code,
        EXISTS (
          SELECT 1 FROM kb.fact f
          WHERE f.domain='waste' AND f.day=date '2025-12-04'
            AND f.obj=b.bin_code AND f.attr='add_to_route' AND f.derived
        ) AS add_to_route
 FROM airq.bin b WHERE b.is_active
)
SELECT count(*) AS total_bins,
       count(*) FILTER (WHERE add_to_route) AS add_tomorrow,
       count(*) FILTER (WHERE NOT add_to_route) AS no_add_recommendation
FROM route;

SELECT f.obj, string_agg(f.attr, ', ' ORDER BY f.attr) AS actions,
       max(f.cf) AS greatest_cf
FROM kb.fact f JOIN kb.attribute a ON a.domain=f.domain AND a.attr=f.attr AND a.kind='action'
WHERE f.domain='waste' AND f.day=date '2025-12-04' AND f.derived
GROUP BY f.obj ORDER BY f.obj;
