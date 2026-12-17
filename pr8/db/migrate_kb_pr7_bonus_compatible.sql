-- Адаптація лише для існуючої cityair, в якій ПР7 має V7__collection_interval.sql.
-- Не змінює жодної історичної міграції. Логічні V7–V9 ПР8 зареєстровано як 8–10.
\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET search_path = airq, public;
SELECT EXISTS (SELECT 1 FROM schema_history WHERE version=7 AND script='V7__collection_interval.sql') AS bonus_pr7 \gset
\if :bonus_pr7
 \echo 'Знайдено бонусну V7 ПР7; застосовую V8–V10 без зміни попередньої історії.'
\else
 \echo 'Помилка: цей сценарій лише для ПР7 з V7__collection_interval.sql.'
 \quit
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 8) AS todo \gset
\if :todo
 BEGIN;
 \ir migration/V7__kb_core.sql
 INSERT INTO schema_history (version, script) VALUES (8, 'V7__kb_core.sql (compat)');
 COMMIT;
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 9) AS todo \gset
\if :todo
 BEGIN;
 \ir migration/V8__kb_air_demo.sql
 INSERT INTO schema_history (version, script) VALUES (9, 'V8__kb_air_demo.sql (compat)');
 COMMIT;
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 10) AS todo \gset
\if :todo
 BEGIN;
 \ir migration/V9__kb_waste.sql
 INSERT INTO schema_history (version, script) VALUES (10, 'V9__kb_waste.sql (compat)');
 COMMIT;
\endif
-- У локальній ПР7 V7 вже зайнята, тому патч ПР8 має версію 11.
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 11) AS todo \gset
\if :todo
 BEGIN;
 \ir migration/V10__waste_quality_controls.sql
 INSERT INTO schema_history (version, script) VALUES (11, 'V10__waste_quality_controls.sql (compat)');
 COMMIT;
\endif
SELECT version, script FROM schema_history ORDER BY version;
