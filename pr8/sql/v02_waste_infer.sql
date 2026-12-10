-- Дії за чотири навчальні доби.
SELECT * FROM kb.infer('waste',date '2025-12-01',date '2025-12-04');
SELECT f.day,f.obj,f.attr AS action,f.cf,
       string_agg(fr.rule_id || ' (' || fr.cf || ')',', ' ORDER BY fr.rule_id) AS by_rules
FROM kb.fact f
JOIN kb.attribute a ON a.domain=f.domain AND a.attr=f.attr AND a.kind='action'
LEFT JOIN kb.rule r ON r.domain=f.domain AND r.conclusion=f.attr
LEFT JOIN kb.firing fr ON fr.rule_id=r.rule_id AND fr.domain=f.domain
                       AND fr.day=f.day AND fr.obj=f.obj
WHERE f.domain='waste' AND f.derived AND f.day BETWEEN '2025-12-01' AND '2025-12-04'
GROUP BY f.day,f.obj,f.attr,f.cf ORDER BY f.day,f.obj,f.attr;
