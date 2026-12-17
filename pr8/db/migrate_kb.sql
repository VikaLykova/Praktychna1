-- Стандартні версії V7–V9 ПР8 для бази ПР7 з міграціями V1–V6.
-- Якщо у Вашій поточній cityair уже є V7__collection_interval.sql,
-- замість цього файлу використовуйте migrate_kb_pr7_bonus_compatible.sql.
\set ON_ERROR_STOP on
SET client_encoding = 'UTF8';
SET search_path = airq, public;
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 7) AS todo \gset
\if :todo
  \echo 'V7__kb_core.sql: applying'
  BEGIN;
  \ir migration/V7__kb_core.sql
  INSERT INTO schema_history (version, script) VALUES (7, 'V7__kb_core.sql');
  COMMIT;
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 8) AS todo \gset
\if :todo
  \echo 'V8__kb_air_demo.sql: applying'
  BEGIN;
  \ir migration/V8__kb_air_demo.sql
  INSERT INTO schema_history (version, script) VALUES (8, 'V8__kb_air_demo.sql');
  COMMIT;
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 9) AS todo \gset
\if :todo
  \echo 'V9__kb_waste.sql: applying'
  BEGIN;
  \ir migration/V9__kb_waste.sql
  INSERT INTO schema_history (version, script) VALUES (9, 'V9__kb_waste.sql');
  COMMIT;
\endif
SELECT NOT EXISTS (SELECT 1 FROM schema_history WHERE version = 10) AS todo \gset
\if :todo
  \echo 'V10__waste_quality_controls.sql: applying'
  BEGIN;
  \ir migration/V10__waste_quality_controls.sql
  INSERT INTO schema_history (version, script) VALUES (10, 'V10__waste_quality_controls.sql');
  COMMIT;
\endif
SELECT version, script FROM schema_history ORDER BY version;
