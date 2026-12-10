-- Еталонні ситуації та цілісність правил.
SELECT case_id,conclusion,expected,actual_cf,passed FROM kb.run_tests('waste')
ORDER BY case_id,conclusion;
SELECT * FROM kb.check_rules('waste');
